import Foundation

struct PersonDetails: nonisolated Codable, Equatable {
    var company = ""
    var role = ""
    var projects = ""
    var phone = ""
    var email = ""
    var website = ""
    var isEmpty: Bool { [company, role, projects, phone, email, website].allSatisfy { $0.isEmpty } }
}

struct ProfileTranscriptLine: Identifiable, nonisolated Codable, Equatable {
    var id = UUID()
    var offset: TimeInterval
    // nil is the owner, not an unknown speaker
    var voiceID: UUID?
    var text: String
    var isHighlighted = false
    var endOffset: TimeInterval?
    var speakerLabel: String?
    var identityStatus: String?
    var overlap: Bool?
    var timingStatus: String?
    var sourceSpeakerID: String?
    var matchedVoiceProfileID: UUID?
    var overlapResolved: Bool?
    // Explicit user selection, separate from a biometric model match.
    var confirmedPersonID: UUID?
    /// The server recovered these words from speech its main transcript missed and asks for a check.
    var needsReview: Bool?
}

struct ProfileTalk: Identifiable, nonisolated Codable, Equatable {
    var id = UUID()
    var title: String
    var startedAt: Date
    var duration: TimeInterval
    var voiceIDs: [UUID]
    var participantCount = 2
    var languages: [ConversationLanguage] = []
    var summary = ""
    var transcript: [ProfileTranscriptLine] = []
    var audioFilename: String?
    var isTranscriptExcerpt = false
    var serverJobID: UUID?
    /// Sample results carry a job id only so their analysis validates, no server named their voices.
    nonisolated var voicesNamedByServer: Bool { serverJobID != nil && analysis?.revision != MeminaDemoResults.revision }
    var serverAddress: String?
    // Stable credential digest, never the pairing token. Optional for earlier records.
    var serverCredentialIdentity: String?
    var summaryStatus: String?
    var ownerVoiceProfileID: UUID?
    var recordingTimeZoneID: String?
    var analysis: TalkAnalysis?
    var analysisStatus: String?
    var analysisError: ServerJobError?
    var analysisIsCurrent: Bool?
    // Optional for decoding conversations saved before bookmarks were introduced
    var isBookmarked: Bool? = nil
    var summaryDetails: TalkSummaryDetails? = nil
    var summaryError: ServerJobError? = nil
    var speakerCorrections: [TalkSpeakerCorrection]? = nil
    var decisionReviews: [UUID: MeminaDecisionReview]? = nil

    func includes(_ person: PersonProfile) -> Bool {
        !Set(voiceIDs).isDisjoint(with: person.voiceProfileIDs)
            || transcript.contains { $0.confirmedPersonID == person.id }
    }
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || ([title, summary] + transcript.map(\.text)).contains {
            $0.localizedStandardContains(query)
        }
    }
}

enum ProfilePlanKind: String, nonisolated Codable, CaseIterable {
    case meeting, task
    // Retain the stored value for libraries written by earlier versions.
    case legacyNote = "note"
    static let allCases: [Self] = [.meeting, .task]
    var isActive: Bool { self != .legacyNote }
    var title: String {
        switch self { case .meeting: String(memina: "Meeting"); case .task: String(memina: "Task"); case .legacyNote: String(memina: "Details") }
    }
    var icon: String {
        switch self { case .meeting: "calendar"; case .task: "checklist"; case .legacyNote: "note.text" }
    }
}

nonisolated struct ProfilePlanEvidence: Codable, Equatable, Hashable {
    let talkID: UUID
    let lineID: UUID
    let quote: String
}

struct ProfilePlan: Identifiable, nonisolated Codable, Equatable {
    static let taskImportanceRange = 10...100

    var id = UUID()
    var kind: ProfilePlanKind
    var personIDs: [UUID]
    var title = ""
    var date: Date?
    var location = ""
    var notes = ""
    var isDone = false
    var isConfirmed = false
    var sourceTalkID: UUID?
    var dismissedAt: Date?
    // Optional so plans saved by earlier app versions decode without migration
    var evidence: [ProfilePlanEvidence]? = nil
    var requestedByPersonID: UUID? = nil
    /// Tenths of a point on the 1.0–10.0 importance scale.
    var taskImportanceTenths: Int? = nil
    var taskImportanceFifths: Int? = nil // Legacy persisted field.
    var taskDueDateOnly: Bool? = nil

    var isPendingTask: Bool {
        kind == .task && isConfirmed && !isDone && dismissedAt == nil
    }

    var ratedTaskImportanceTenths: Int? {
        guard kind == .task else { return nil }
        if let score = taskImportanceTenths {
            return Self.taskImportanceRange.contains(score) ? score : nil
        }
        guard let legacy = taskImportanceFifths, (5...25).contains(legacy) else { return nil }
        // Map the old endpoints to 1.0 and 10.0 and round to the nearest tenth.
        return Self.taskImportanceRange.lowerBound + (9 * (legacy - 5) + 1) / 2
    }
}

enum ProfileCopy {
    private struct DateContext: Equatable {
        let calendar: Calendar
        let language: MeminaAppLanguage
    }

    private static var dateContext: DateContext?
    private static var dateFormatters: [String: DateFormatter] = [:]

    /// Month names follow the app language and its word order; English and number-only formats stay as written.
    static func date(_ date: Date?, format: String = "MMM d, yyyy",
                     in language: MeminaAppLanguage = MeminaLanguage.shared.current,
                     calendar: Calendar = .current) -> String {
        guard let date else { return String(memina: "No data") }
        let context = DateContext(calendar: calendar, language: language)
        if dateContext != context {
            dateContext = context
            dateFormatters.removeAll(keepingCapacity: true)
        }
        if let formatter = dateFormatters[format] { return formatter.string(from: date) }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        if language != .english, format.contains("MMM") {
            formatter.locale = language.locale
            if !format.contains("'") { formatter.setLocalizedDateFormatFromTemplate(format) }
        }
        dateFormatters[format] = formatter
        return formatter.string(from: date)
    }
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "—", with: ", ").replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "·", with: ", ").replacingOccurrences(of: ".", with: "")
    }
}
