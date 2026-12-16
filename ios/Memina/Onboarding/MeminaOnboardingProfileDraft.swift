import Foundation

/// This draft belongs to the introduction, never to the signed-in local account.
/// Developer replays discard it without changing profile data or completion.
nonisolated struct MeminaOnboardingProfileDraft: Equatable {
    var firstName = ""
    var lastName = ""
    var photoData: Data?
    var birthday: DateComponents?

    /// English to start with, whatever the iPhone language; a language already chosen in memina stays.
    var appLanguage = MeminaLanguage.shared.current
    var summaryMinutes = MeminaClock.summary
    /// Taken from the iPhone and shown for confirmation.
    var city = MeminaCity.current
    /// Given on the page after sign-up.
    var consents = MeminaConsents()

    static var nameLimitMessage: String { String(memina: "Use 80 characters or fewer") }
    static var firstNameMessage: String { String(memina: "Enter your first name") }
    static var lastNameMessage: String { String(memina: "Enter your last name") }
    var firstNameError: String? { nameError(firstName, required: Self.firstNameMessage) }
    var lastNameError: String? { nameError(lastName, required: Self.lastNameMessage) }
    var isValid: Bool { firstNameError == nil && lastNameError == nil }
    /// Both names contain text after trimming.
    var isFilled: Bool { !normalized.firstName.isEmpty && !normalized.lastName.isEmpty }

    var normalized: Self {
        var result = self
        result.firstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        result.lastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    private func nameError(_ value: String, required: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return required }
        return name.count > 80 ? Self.nameLimitMessage : nil
    }
}
