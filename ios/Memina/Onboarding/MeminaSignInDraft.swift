import Foundation

/// Transient input only. Passwords never enter onboarding preferences or AccountStore.
nonisolated struct MeminaSignInDraft {
    static var requiredEmailMessage: String { String(memina: "Enter your email address") }
    static var invalidEmailMessage: String { String(memina: "Check your email address") }
    static var requiredPasswordMessage: String { String(memina: "Enter your password") }

    var email = ""
    var password = ""

    var emailError: String? {
        let value = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return Self.requiredEmailMessage }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
              !value.contains(where: \.isWhitespace), parts[1].contains("."),
              !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else {
            return Self.invalidEmailMessage
        }
        return nil
    }

    var passwordError: String? { password.isEmpty ? Self.requiredPasswordMessage : nil }
}
