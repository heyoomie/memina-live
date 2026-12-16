#if DEBUG
import Foundation
import CryptoKit
import Security

/// Simulator interaction preview only. No account, credentials, records or
/// authentication policy are persisted or changed. Release cannot use this adapter.
@MainActor final class MeminaAccountSecurityPreviewService: MeminaAccountSecurityService {
    private(set) var isTwoFactorEnabled: Bool
    private(set) var activity: MeminaAccountActivity
    private var hasPendingSetup = false
    private let secret: Data
    private let testCode: String?
    private(set) var performed: [MeminaSensitiveAction] = []

    init(isTwoFactorEnabled: Bool = false, testCode: String? = nil) {
        self.isTwoFactorEnabled = isTwoFactorEnabled
        self.testCode = testCode
        let now = Date.now
        let calendar = Calendar.current
        activity = MeminaAccountActivity(
            emailChangedAt: calendar.date(byAdding: .day, value: -7, to: now),
            passwordChangedAt: calendar.date(byAdding: .month, value: -1, to: now),
            devices: .init(count: 1, lastSignInAt: now)
        )
        var bytes = [UInt8](repeating: 0, count: 20)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        secret = Data(bytes)
    }
    func begin() async throws -> MeminaAuthenticatorSetup {
        hasPendingSetup = true
        let key = MeminaPreviewTOTP.base32(secret)
        return .init(key: key, provisioningURI: "otpauth://totp/memina:Account?secret=\(key)&issuer=memina&algorithm=SHA1&digits=6&period=30")
    }
    func activate(code: String) async throws {
        guard hasPendingSetup else { throw MeminaAccountSecurityError.missingSetup }
        try validate(code)
        isTwoFactorEnabled = true
        hasPendingSetup = false
    }
    func verify(code: String) async throws {
        guard isTwoFactorEnabled else { throw MeminaAccountSecurityError.missingSetup }
        try validate(code)
    }
    func disable(code: String) async throws {
        try await verify(code: code)
        isTwoFactorEnabled = false
    }
    func cancelSetup() { hasPendingSetup = false }
    func changeEmail(_ email: String, password: String) async throws {
        activity.emailChangedAt = .now
    }
    func changePassword(current: String, new: String) async throws {
        activity.passwordChangedAt = .now
    }
    func recoverPassword(email: String) async throws {}
    func perform(_ action: MeminaSensitiveAction, password: String, code: String) async throws {
        performed.append(action)
        switch action {
        case .resetData:
            break
        case .signOutDevices:
            activity.devices = .init(count: 0, lastSignInAt: activity.devices?.lastSignInAt)
        case .deleteAccount:
            isTwoFactorEnabled = false
            hasPendingSetup = false
            activity = MeminaAccountActivity()
        }
    }
    private func validate(_ code: String) throws {
        guard code.count == 6, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw MeminaAccountSecurityError.incorrectCode }
        if let testCode {
            guard code == testCode else { throw MeminaAccountSecurityError.incorrectCode }
        } else {
            let now = Date.now.timeIntervalSince1970
            guard (-1...1).contains(where: { MeminaPreviewTOTP.code(secret: secret, time: now + Double($0 * 30)) == code })
            else { throw MeminaAccountSecurityError.incorrectCode }
        }
    }
}

/// RFC 6238 mechanics for the in-memory preview, not the application's sign-in verifier.
nonisolated enum MeminaPreviewTOTP {
    static func code(secret: Data, time: TimeInterval, digits: Int = 6) -> String {
        var counter = UInt64(max(0, time) / 30).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: secret)))
        let offset = Int(hash.last! & 15)
        let value = (UInt32(hash[offset] & 127) << 24) | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8) | UInt32(hash[offset + 3])
        let divisor: UInt32 = digits == 8 ? 100_000_000 : 1_000_000
        return String(format: digits == 8 ? "%08u" : "%06u", value % divisor)
    }
    static func base32(_ data: Data) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var buffer = 0, bits = 0, result = ""
        for byte in data {
            buffer = (buffer << 8) | Int(byte); bits += 8
            while bits >= 5 { bits -= 5; result.append(alphabet[(buffer >> bits) & 31]) }
            buffer &= (1 << bits) - 1
        }
        if bits > 0 { result.append(alphabet[(buffer << (5 - bits)) & 31]) }
        return result
    }
}
#endif
