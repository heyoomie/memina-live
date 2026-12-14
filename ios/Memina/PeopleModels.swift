import Foundation

nonisolated enum ConversationLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case english, russian, spanish, french, german, portuguese, italian, ukrainian, chinese, japanese, korean, arabic, hindi, turkish

    var id: Self { self }
    /// The language's name in the app language.
    var title: String {
        switch self {
        case .english: String(memina: "English")
        case .russian: String(memina: "Russian")
        case .spanish: String(memina: "Spanish")
        case .french: String(memina: "French")
        case .german: String(memina: "German")
        case .portuguese: String(memina: "Portuguese")
        case .italian: String(memina: "Italian")
        case .ukrainian: String(memina: "Ukrainian")
        case .chinese: String(memina: "Chinese")
        case .japanese: String(memina: "Japanese")
        case .korean: String(memina: "Korean")
        case .arabic: String(memina: "Arabic")
        case .hindi: String(memina: "Hindi")
        case .turkish: String(memina: "Turkish")
        }
    }
    // A language marker, never an inference about the speaker's nationality
    var flagAsset: String {
        switch self {
        case .english: "FlagGB"
        case .russian: "FlagRU"
        case .spanish: "FlagES"
        case .french: "FlagFR"
        case .german: "FlagDE"
        case .portuguese: "FlagPT"
        case .italian: "FlagIT"
        case .ukrainian: "FlagUA"
        case .chinese: "FlagCN"
        case .japanese: "FlagJP"
        case .korean: "FlagKR"
        case .arabic: "FlagSA"
        case .hindi: "FlagIN"
        case .turkish: "FlagTR"
        }
    }
}

struct PersonProfile: Identifiable, nonisolated Codable, Equatable {
    var id = UUID()
    var voiceProfileIDs: [UUID]
    var firstName: String
    var lastName = ""
    var relationship = ""
    var languages: [ConversationLanguage] = []
    var lastConversationAt: Date?
    var isFavorite = false
    var avatar: AvatarRecipe
    var photoData: Data?
    var groups: [PersonGroup] = []
    var details = PersonDetails()
    var voiceServerKeys: [UUID: String] = [:]

    nonisolated var fullName: String { [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ") }
}

// Decode the old single-group field without losing existing memberships
extension PersonProfile {
    private enum CodingKeys: String, CodingKey {
        case id, voiceProfileIDs, firstName, lastName, relationship, languages, lastConversationAt
        case isFavorite, avatar, photoData, groups, group, details, voiceServerKeys
    }
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        voiceProfileIDs = try c.decode([UUID].self, forKey: .voiceProfileIDs)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = try c.decodeIfPresent(String.self, forKey: .lastName) ?? ""
        relationship = try c.decodeIfPresent(String.self, forKey: .relationship) ?? ""
        languages = try c.decodeIfPresent([ConversationLanguage].self, forKey: .languages) ?? []
        lastConversationAt = try c.decodeIfPresent(Date.self, forKey: .lastConversationAt)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        avatar = try c.decode(AvatarRecipe.self, forKey: .avatar)
        photoData = try c.decodeIfPresent(Data.self, forKey: .photoData)
        if let saved = try c.decodeIfPresent([PersonGroup].self, forKey: .groups) { groups = saved }
        else { groups = try c.decodeIfPresent(PersonGroup.self, forKey: .group).map { [$0] } ?? [] }
        details = try c.decodeIfPresent(PersonDetails.self, forKey: .details) ?? PersonDetails()
        voiceServerKeys = try c.decodeIfPresent([UUID: String].self, forKey: .voiceServerKeys) ?? [:]
    }
    nonisolated func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(voiceProfileIDs, forKey: .voiceProfileIDs)
        try c.encode(firstName, forKey: .firstName)
        try c.encode(lastName, forKey: .lastName)
        try c.encode(relationship, forKey: .relationship)
        try c.encode(languages, forKey: .languages)
        try c.encodeIfPresent(lastConversationAt, forKey: .lastConversationAt)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(avatar, forKey: .avatar)
        try c.encodeIfPresent(photoData, forKey: .photoData)
        try c.encode(groups, forKey: .groups)
        try c.encode(details, forKey: .details)
        try c.encode(voiceServerKeys, forKey: .voiceServerKeys)
    }
}

nonisolated struct PersonGroup: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var name: String
    var tone: GroupTone
    var icon: String?
    var colorHex: String?

    var symbol: String {
        if let icon { return icon }
        switch id {
        case "finance": return "creditcard.fill"
        case "payroll": return "doc.text.fill"
        case "university": return "graduationcap.fill"
        default: return "folder.fill"
        }
    }

    static let icons = ["folder.fill", "briefcase.fill", "graduationcap.fill", "creditcard.fill", "doc.text.fill", "person.2.fill", "house.fill", "heart.fill", "star.fill", "lightbulb.fill", "paintbrush.fill", "wrench.and.screwdriver.fill"]
    static let iconNames = ["Folder", "Work", "Study", "Finance", "Document", "People", "Home", "Heart", "Star", "Idea", "Design", "Tools"]

    static let suggestions: [PersonGroup] = [
        .init(id: "design", name: "Design", tone: .blue),
        .init(id: "finance", name: "Finance", tone: .violet),
        .init(id: "payroll", name: "Payroll", tone: .rose),
        .init(id: "university", name: "University", tone: .green),
        .init(id: "friends", name: "Friends", tone: .amber)
    ]
}

enum GroupTone: String, nonisolated Codable, CaseIterable, Identifiable {
    case violet, blue, rose, green, amber, gray
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// A logical recording, not a transport chunk or a speaker's individual speaking time
struct ConversationMetric: Identifiable, nonisolated Codable, Equatable {
    let id: UUID
    var voiceIDs: [UUID]
    var duration: TimeInterval
}

struct PersonEditUndo: Identifiable {
    let id = UUID()
    let before: PersonProfile
    let after: PersonProfile
    var startedAt: Date?
    static let duration: TimeInterval = 5
    var expiresAt: Date? { startedAt?.addingTimeInterval(Self.duration) }
}

enum ConversationDuration {
    static func text(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return String(memina: "No data") }
        return MeminaDurationFormat.standard(seconds)
    }
}

struct UnassignedVoice: Identifiable, nonisolated Codable, Equatable {
    let id: UUID
    let number: Int
    var languages: [ConversationLanguage]
    var lastConversationAt: Date
    let avatar: AvatarRecipe

    var temporaryName: String { String(memina: "Speaker \(number)") }
}

nonisolated enum AvatarPalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case ocean, iris, rose, ember, moss, jade
    var id: Self { self }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    // Compatibility shape for the older mesh renderer; all stops now share Clay.
    var colors: [UInt32] {
        let stops = portraitColors
        return [stops[0], stops[0], stops[1], stops[2], stops[1], stops[3], stops[2], stops[3]]
    }

    var grainientScheme: [UInt32] { portraitColors }
}

nonisolated struct AvatarRecipe: Codable, Hashable, Sendable {
    static let currentVersion = 3
    let version: Int
    let seed: UInt32
    var palette: AvatarPalette

    init(voiceID: UUID, palette: AvatarPalette? = nil) {
        // Swift Hasher is process-randomized, FNV keeps this identity stable across launches
        let value = voiceID.uuidString.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        seed = value
        version = Self.currentVersion
        self.palette = palette ?? AvatarPalette.allCases[Int(value % UInt32(AvatarPalette.allCases.count))]
    }

    private enum CodingKeys: String, CodingKey { case version, seed, palette }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let storedVersion = try values.decode(Int.self, forKey: .version)
        guard (1...Self.currentVersion).contains(storedVersion) else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: values, debugDescription: "Unsupported avatar renderer")
        }
        // Upgrade only presentation, retaining the saved identity and color family
        version = Self.currentVersion
        seed = try values.decode(UInt32.self, forKey: .seed)
        palette = try values.decode(AvatarPalette.self, forKey: .palette)
    }
}
