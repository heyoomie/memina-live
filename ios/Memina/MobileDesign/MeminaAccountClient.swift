import Foundation

/// One instance per signed-in account. Only the login service can supply this
/// origin and session. A band pairing credential is never a user credential.
@MainActor final class MeminaAccountClient: MeminaAccountSecurityService {
    typealias Transport = (URLRequest) async throws -> (Data, HTTPURLResponse)

    private struct Security: Decodable {
        let twoFactorEnabled: Bool
        let pendingEmail: String?
        let emailChangedAt: Date?
        let passwordChangedAt: Date?
        let devices: MeminaAccountActivity.Devices?
    }

    private struct Enrollment: Decodable {
        let setupId: String
        let key: String
        let provisioningUri: String
        let expiresAt: Date
    }

    private struct Approval: Decodable {
        let reauthToken: String
        let expiresAt: Date
    }

    private let base: URL
    private var bearer: String?
    private let send: Transport
    private var retryAfter: Date?
    private let onSessionEnded: () -> Void
    private var enrollment: (id: String, expires: Date)?
    private(set) var activity = MeminaAccountActivity()
    private(set) var isTwoFactorEnabled = false
    var isAvailable: Bool { bearer != nil }
    var canRecoverPassword: Bool { true }

    init(origin: URL, userSession: String?, onSessionEnded: @escaping () -> Void,
         transport: Transport? = nil) throws {
        guard origin.scheme?.lowercased() == "https", origin.host?.isEmpty == false,
              origin.path.isEmpty || origin.path == "/", origin.user == nil, origin.password == nil,
              origin.query == nil, origin.fragment == nil,
              userSession.map(Self.validToken) ?? true else { throw Failure.invalidResponse }
        base = origin.appending(path: "v1/account")
        bearer = userSession
        self.onSessionEnded = onSessionEnded
        if let transport {
            send = transport
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.urlCache = nil
            config.urlCredentialStorage = nil
            let session = URLSession(configuration: config)
            send = { request in
                let (data, response) = try await session.data(for: request, delegate: NoRedirect())
                guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
                return (data, http)
            }
        }
    }

    func refresh() async throws {
        try await update("security", body: nil)
    }

    func changeEmail(_ email: String, password: String) async throws {
        let previous = activity.emailChangedAt
        try await update("email", body: ["email": email, "password": password])
        guard activity.pendingEmail?.isEmpty == false || (activity.emailChangedAt != nil && previous != activity.emailChangedAt)
        else { throw Failure.invalidResponse }
    }

    func changePassword(current: String, new: String) async throws {
        try await update("password", body: ["current_password": current, "new_password": new])
    }

    func recoverPassword(email: String) async throws {
        _ = try await request("password/recovery", body: ["email": email], status: 204)
    }

    func begin() async throws -> MeminaAuthenticatorSetup {
        cancelSetup()
        let data = try await request("2fa/setup", body: [:])
        let setup = try decode(Enrollment.self, data)
        guard !setup.setupId.isEmpty, !setup.key.isEmpty, setup.expiresAt > .now,
              let uri = URLComponents(string: setup.provisioningUri),
              uri.scheme == "otpauth", uri.host == "totp",
              uri.queryItems?.filter({ $0.name == "secret" }).map(\.value) == [setup.key] else {
            throw Failure.invalidResponse
        }
        enrollment = (setup.setupId, setup.expiresAt)
        if Task.isCancelled { cancelSetup(); throw CancellationError() }
        return .init(key: setup.key, provisioningURI: setup.provisioningUri)
    }

    func activate(code: String) async throws {
        guard let enrollment, enrollment.expires > .now else { throw MeminaAccountSecurityError.missingSetup }
        try await update("2fa/activate", body: ["setup_id": enrollment.id, "code": code])
        guard isTwoFactorEnabled else { throw Failure.invalidResponse }
        self.enrollment = nil
    }

    func verify(code: String) async throws {
        let data = try await request("2fa/verify", body: ["code": code], allowNoContent: true)
        if !data.isEmpty { try apply(data) }
    }

    func disable(code: String) async throws {
        try await update("2fa/disable", body: ["code": code])
        guard !isTwoFactorEnabled else { throw Failure.invalidResponse }
    }

    func cancelSetup() {
        guard let enrollment else { return }
        self.enrollment = nil
        Task {
            // The server also expires abandoned enrollments, including after offline cancellation.
            _ = try? await request("2fa/cancel", body: ["setup_id": enrollment.id], status: 204)
        }
    }

    func perform(_ action: MeminaSensitiveAction, password: String, code: String) async throws {
        let purpose = switch action {
        case .resetData: "reset-data"
        case .deleteAccount: "delete"
        case .signOutDevices: "sessions/revoke-all"
        }
        guard !password.isEmpty, !isTwoFactorEnabled || !code.isEmpty else { throw Failure.reauthorize }
        var body = ["password": password, "purpose": purpose]
        if isTwoFactorEnabled { body["code"] = code }
        let data = try await request("reauth", body: body)
        let approval = try decode(Approval.self, data)
        guard approval.expiresAt > .now, Self.validToken(approval.reauthToken) else { throw Failure.reauthorize }
        try Task.checkCancellation()
        _ = try await request(purpose, body: [:], status: 204, approval: approval.reauthToken)
        if action != .resetData { endSession() }
    }

    private func endSession() {
        guard bearer != nil else { return }
        bearer = nil
        enrollment = nil
        activity = .init()
        isTwoFactorEnabled = false
        onSessionEnded()
    }

    private func update(_ path: String, body: [String: String]?) async throws {
        let data = try await request(path, body: body)
        try apply(data)
    }

    private func apply(_ data: Data) throws {
        let state = try decode(Security.self, data)
        guard (state.devices?.count ?? 0) >= 0 else { throw Failure.invalidResponse }
        activity = .init(pendingEmail: state.pendingEmail, emailChangedAt: state.emailChangedAt,
                         passwordChangedAt: state.passwordChangedAt, devices: state.devices)
        isTwoFactorEnabled = state.twoFactorEnabled
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { input in
            let value = try input.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) { return date }
            return try Date.ISO8601FormatStyle().parse(value)
        }
        guard let result = try? decoder.decode(type, from: data) else { throw Failure.invalidResponse }
        return result
    }

    nonisolated private static func validToken(_ token: String) -> Bool {
        !token.isEmpty && token.utf8.allSatisfy { (33...126).contains($0) }
    }

    private func request(_ path: String, body: [String: String]?, status: Int = 200,
                         allowNoContent: Bool = false, approval: String? = nil) async throws -> Data {
        if let retryAfter, retryAfter > .now { throw Failure.rateLimited }
        var request = URLRequest(url: base.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let authenticated = path != "password/recovery"
        if authenticated {
            guard let bearer else { throw Failure.signedOut }
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        if let approval { request.setValue(approval, forHTTPHeaderField: "X-Memina-Reauth") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await send(request)
        if authenticated && bearer == nil { throw Failure.signedOut }
        if allowNoContent && response.statusCode == 204 { return Data() }
        guard response.statusCode == status else {
            switch response.statusCode {
            case 401 where authenticated: endSession(); throw Failure.signedOut
            case 403: throw Failure.reauthorize
            case 409: throw Failure.conflict
            case 422 where path.hasPrefix("2fa/"): throw MeminaAccountSecurityError.incorrectCode
            case 422: throw Failure.invalidFields
            case 429:
                if let header = response.value(forHTTPHeaderField: "Retry-After"), let seconds = Int(header), seconds > 0 {
                    retryAfter = Date.now.addingTimeInterval(TimeInterval(seconds))
                }
                throw Failure.rateLimited
            default: throw Failure.invalidResponse
            }
        }
        guard status != 200 || !data.isEmpty else { throw Failure.invalidResponse }
        return data
    }

    private nonisolated final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    nonisolated enum Failure: LocalizedError {
        case signedOut, reauthorize, conflict, invalidFields, rateLimited, invalidResponse
        var errorDescription: String? {
            switch self {
            case .signedOut: String(memina: "Sign in again")
            case .reauthorize: String(memina: "Confirm your identity again")
            case .conflict: String(memina: "Account settings changed. Reopen this page.")
            case .invalidFields: String(memina: "Check your details and try again")
            case .rateLimited: String(memina: "Too many attempts. Try again later.")
            case .invalidResponse: String(memina: "Could not verify the account service response")
            }
        }
    }
}
