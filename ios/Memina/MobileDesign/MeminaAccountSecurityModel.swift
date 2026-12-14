import Foundation
import Observation

nonisolated struct MeminaAuthenticatorSetup: Sendable {
    let key: String
    var provisioningURI: String { "otpauth://totp/memina:Account?secret=\(key)&issuer=memina&algorithm=SHA1&digits=6&period=30" }
}

nonisolated enum MeminaSensitiveAction: String, Identifiable, Sendable {
    case resetData, signOutDevices, deleteAccount
    var id: String { rawValue }
    var title: String {
        switch self {
        case .resetData: String(memina: "Reset account data")
        case .signOutDevices: String(memina: "Sign out of all devices")
        case .deleteAccount: String(memina: "Delete account")
        }
    }
    var message: String {
        switch self {
        case .resetData: String(memina: "Delete all conversations, people and saved results\nYour account and security settings stay\nThis cannot be undone")
        case .signOutDevices: String(memina: "End your sessions on every device\nYou will need to sign in again")
        case .deleteAccount: String(memina: "Permanently delete your account, conversations and saved data\nThis cannot be undone")
        }
    }
}

nonisolated struct MeminaAccountActivity: Equatable, Sendable {
    struct Devices: Equatable, Sendable {
        let count: Int
        let lastSignInAt: Date?
    }

    var emailChangedAt: Date?
    var passwordChangedAt: Date?
    var devices: Devices?
}

/// An authenticated service must implement these operations before real account
/// state can change. The view never writes AccountStore, PeopleStore or pairing.
@MainActor protocol MeminaAccountSecurityService: AnyObject {
    /// False until a real account backend exists; the screen then disables every action.
    var isAvailable: Bool { get }
    var isTwoFactorEnabled: Bool { get }
    var activity: MeminaAccountActivity { get }
    func begin() async throws -> MeminaAuthenticatorSetup
    func activate(code: String) async throws
    func verify(code: String) async throws
    func disable(code: String) async throws
    func cancelSetup()
    func changeEmail(_ email: String, password: String) async throws
    func changePassword(current: String, new: String) async throws
    func recoverPassword(email: String) async throws
    func perform(_ action: MeminaSensitiveAction) async throws
}

nonisolated enum MeminaAccountSecurityError: LocalizedError {
    case unavailable, incorrectCode, missingSetup
    var errorDescription: String? {
        switch self {
        case .unavailable: MeminaAccountSecurityModel.unavailableMessage
        case .incorrectCode: String(memina: "That code did not match\nTry the latest code from your app")
        case .missingSetup: String(memina: "Start authenticator setup again")
        }
    }
}

extension MeminaAccountSecurityService {
    var isAvailable: Bool { true }
}

/// There is no account backend yet. Every operation reports that honestly instead of a connection failure.
@MainActor final class MeminaUnconfiguredAccountService: MeminaAccountSecurityService {
    var isAvailable: Bool { false }
    var isTwoFactorEnabled: Bool { false }
    let activity = MeminaAccountActivity()
    func begin() async throws -> MeminaAuthenticatorSetup { throw MeminaAccountSecurityError.unavailable }
    func activate(code: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func verify(code: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func disable(code: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func cancelSetup() {}
    func changeEmail(_ email: String, password: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func changePassword(current: String, new: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func recoverPassword(email: String) async throws { throw MeminaAccountSecurityError.unavailable }
    func perform(_ action: MeminaSensitiveAction) async throws { throw MeminaAccountSecurityError.unavailable }
}

@MainActor @Observable final class MeminaAccountSecurityModel {
    nonisolated static var unavailableMessage: String { String(memina: "Account features are not available yet") }
    let isAvailable: Bool
    private(set) var isTwoFactorEnabled: Bool
    private(set) var activity: MeminaAccountActivity
    private(set) var setup: MeminaAuthenticatorSetup?
    private(set) var busy = false
    var error: String?
    var notice: String?
    @ObservationIgnored private let service: any MeminaAccountSecurityService

    init(service: any MeminaAccountSecurityService) {
        self.service = service
        isAvailable = service.isAvailable
        isTwoFactorEnabled = service.isTwoFactorEnabled
        activity = service.activity
    }

    static func forCurrentLaunch() -> MeminaAccountSecurityModel {
        return .init(service: MeminaUnconfiguredAccountService())
    }

    static func validEmail(_ text: String) -> Bool {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".")
            && !text.contains(where: { $0.isWhitespace })
    }

    func begin() async -> Bool {
        await run { self.setup = try await self.service.begin() }
    }
    func activate(code: String) async -> Bool {
        await run {
            try await self.service.activate(code: code)
            self.isTwoFactorEnabled = self.service.isTwoFactorEnabled
            self.setup = nil
        }
    }
    func verify(code: String) async -> Bool {
        await run { try await self.service.verify(code: code); self.notice = String(memina: "Authenticator checked") }
    }
    func disable(code: String) async -> Bool {
        await run {
            try await self.service.disable(code: code)
            self.isTwoFactorEnabled = self.service.isTwoFactorEnabled
        }
    }
    func cancelSetup() {
        guard !busy else { return }
        service.cancelSetup(); setup = nil; error = nil
    }
    func changeEmail(_ email: String, password: String) async -> Bool {
        await run { try await self.service.changeEmail(email, password: password); self.notice = String(memina: "Email updated") }
    }
    func changePassword(current: String, new: String) async -> Bool {
        await run { try await self.service.changePassword(current: current, new: new); self.notice = String(memina: "Password updated") }
    }
    func recoverPassword(email: String) async -> Bool {
        await run { try await self.service.recoverPassword(email: email); self.notice = String(memina: "Check your email for a reset link") }
    }
    func perform(_ action: MeminaSensitiveAction) async -> Bool {
        await run {
            try await self.service.perform(action)
            self.isTwoFactorEnabled = self.service.isTwoFactorEnabled
            switch action {
            case .resetData: self.notice = String(memina: "Account data reset")
            case .signOutDevices: self.notice = String(memina: "Signed out of all devices")
            case .deleteAccount: self.notice = String(memina: "Account deleted")
            }
        }
    }

    private func run(_ operation: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        guard isAvailable else { error = Self.unavailableMessage; notice = nil; return false }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        do {
            try await operation()
            activity = service.activity
            return true
        }
        catch { self.error = error.localizedDescription; return false }
    }
}
