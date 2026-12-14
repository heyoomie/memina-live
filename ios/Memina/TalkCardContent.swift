import Foundation

struct TalkCardContent {
    let title: String
    let summary: String?
    let participants: [PersonProfile]
    let participantCount: Int
    let participantLabel: String
    let participantAccessibilityLabel: String

    /// The qualification after a name, in the app language. The card splits a label on it to restyle it.
    static var possibleMatchMarker: String { String(memina: "(possible match)") }

    static func displayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(memina: "Untitled talk") : trimmed
    }

    static func summaryPreview(for talk: ProfileTalk) -> String? {
        guard MeminaTalkOverviewContent.hasReadySummary(talk) else { return nil }
        let narrative = MeminaTalkOverviewContent.narrative(for: talk)
        guard let paragraph = narrative.split(whereSeparator: \.isNewline).first else { return nil }
        let limit = 126
        guard paragraph.count > limit else { return String(paragraph) }
        let prefix = paragraph.prefix(limit + 1)
        if let end = prefix.indices.last(where: { index in
            guard ".!?。！？".contains(paragraph[index]) else { return false }
            let next = paragraph.index(after: index)
            return next == paragraph.endIndex || paragraph[next].isWhitespace
        }) {
            return String(paragraph[...end])
        }
        guard let cutoff = prefix.lastIndex(where: \.isWhitespace) else { return String(paragraph.prefix(limit)) }
        return String(prefix[..<cutoff])
    }

    init(talk: ProfileTalk, people: [PersonProfile]) {
        title = Self.displayTitle(talk.title)
        let trimmedSummary = talk.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        summary = trimmedSummary.isEmpty ? nil : trimmedSummary

        var seenVoices = Set<UUID>()
        var seenPeople = Set<UUID>()
        var resolvedPeople: [PersonProfile] = []
        var unresolvedVoices = 0
        var ownerVoices = Set((talk.speakerCorrections ?? []).filter(\.isOwner)
            .flatMap { $0.originals.compactMap(\.voiceID) })
        var transcriptVoices = Set<UUID>()
        var candidateVoices = Set<UUID>()
        var overlapVoices = Set<UUID>()
        var selectedIDsByVoice: [UUID: Set<UUID>] = [:]
        var hasOwner = false
        var ownerIsCandidate = false

        for line in talk.transcript {
            let isCandidate = line.identityStatus == "candidate"
            if isCandidate, let voice = line.voiceID ?? line.matchedVoiceProfileID {
                candidateVoices.insert(voice)
            }
            if let voice = line.voiceID {
                transcriptVoices.insert(voice)
                if TalkVoicesContent.isUnresolvedOverlap(line) {
                    overlapVoices.insert(voice)
                } else if let person = line.confirmedPersonID {
                    selectedIDsByVoice[voice, default: []].insert(person)
                }
            } else {
                // A line with no voiceID belongs to the owner, even if its match is provisional.
                hasOwner = true
                ownerIsCandidate = ownerIsCandidate || isCandidate
                if let matched = line.matchedVoiceProfileID { ownerVoices.insert(matched) }
            }
        }
        ownerVoices.subtract(transcriptVoices)
        for voiceID in talk.voiceIDs where seenVoices.insert(voiceID).inserted {
            if ownerVoices.contains(voiceID) || overlapVoices.contains(voiceID) { continue }
            let selectedIDs = selectedIDsByVoice[voiceID] ?? []
            let matches = people.filter { selectedIDs.isEmpty ? $0.voiceProfileIDs.contains(voiceID) : selectedIDs.contains($0.id) }
            // One voice linked to different people is ambiguous, even if one name
            // happens to appear in the title, summary or transcript
            guard Set(matches.map(\.id)).count == 1, let person = matches.first else {
                unresolvedVoices += 1
                continue
            }
            if seenPeople.insert(person.id).inserted {
                resolvedPeople.append(person)
            }
        }
        participants = resolvedPeople

        // ProfileTranscriptLine explicitly defines nil voiceID as the owner
        // An excerpt without such a line does not establish the owner's identity
        let supportedCount = resolvedPeople.count + unresolvedVoices + (hasOwner ? 1 : 0)
        participantCount = max(0, talk.participantCount, supportedCount)
        let names = (hasOwner ? [ownerIsCandidate ? "\(String(memina: "You")) \(Self.possibleMatchMarker)" : String(memina: "You")] : []) + resolvedPeople.compactMap { person in
            let name = [person.firstName, person.lastName]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !name.isEmpty else { return nil }
            return person.voiceProfileIDs.contains(where: candidateVoices.contains)
                ? "\(name) \(Self.possibleMatchMarker)" : name
        }
        let unknownCount = participantCount - names.count

        if names.isEmpty {
            participantLabel = participantCount > 0
                ? String(memina: "\(participantCount) participants")
                : String(memina: "Participants unavailable")
        } else {
            let visibleNames = Array(names.prefix(2))
            let remaining = participantCount - visibleNames.count
            participantLabel = remaining > 0
                ? "\(visibleNames.joined(separator: ", ")) +\(remaining)"
                : Self.join(visibleNames)
        }

        var accessibleNames = names
        if unknownCount > 0 {
            accessibleNames.append(String(memina: "\(unknownCount) unknown participants"))
        }
        participantAccessibilityLabel = accessibleNames.isEmpty
            ? String(memina: "Participants unavailable")
            : Self.join(accessibleNames)
    }

    private static func join(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return String(memina: "\(names.dropLast().joined(separator: ", ")) and \(last)")
    }
}
