import Foundation

struct MeminaTalkParticipantSelection: Hashable {
    let id: String
    let name: String
    let lineIDs: Set<UUID>

    init(_ voice: TalkVoicesContent.Voice) {
        id = voice.id
        name = voice.name
        lineIDs = voice.lineIDs
    }

    /// A transcript passage changes its whole source cluster, as the earlier full-page picker did.
    init(id: String, name: String, lineIDs: Set<UUID>) {
        self.id = id
        self.name = name
        self.lineIDs = lineIDs
    }
}

enum MeminaTalkParticipantSearch {
    static func matches(_ name: String, query: String) -> Bool {
        let name = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace).allSatisfy { name.contains($0) }
    }

    /// Foundation returns ranges in the original string, preserving accents and composed characters.
    static func highlightedRanges(in name: String, query: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for token in query.split(whereSeparator: \.isWhitespace) {
            var start = name.startIndex
            while start < name.endIndex,
                  let range = name.range(of: String(token), options: [.caseInsensitive, .diacriticInsensitive],
                                         range: start..<name.endIndex, locale: .current), !range.isEmpty {
                ranges.append(range)
                start = range.upperBound
            }
        }
        var merged: [Range<String.Index>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else { merged.append(range) }
        }
        return merged
    }
}

struct MeminaTalkParticipantSuggestion: Identifiable, Equatable {
    enum Reason: String {
        case voice = "Voice match", present = "In this talk", recent = "Recent talks"
        /// The label in the app language; the raw value stays as written.
        var title: String {
            switch self {
            case .voice: String(memina: "Voice match")
            case .present: String(memina: "In this talk")
            case .recent: String(memina: "Recent talks")
            }
        }
    }
    let id: UUID
    let reason: Reason

    /// Saved voice evidence takes priority; contextual suggestions are explicitly labelled as such.
    /// This ranks existing data only and never claims a new biometric comparison.
    static func ranked(selection: MeminaTalkParticipantSelection, talk: ProfileTalk,
                       people: [PersonProfile], history: [ProfileTalk]) -> [Self] {
        let links = Dictionary(grouping: people.flatMap { person in person.voiceProfileIDs.map { ($0, person.id) } }, by: { $0.0 })
        let uniqueLinks = links.compactMapValues { values -> UUID? in
            let ids = Set(values.map(\.1))
            return ids.count == 1 ? ids.first : nil
        }
        let available = Set(people.map(\.id))
        var output: [Self] = []
        var seen = Set<UUID>()
        func append(_ id: UUID?, reason: Reason) {
            guard let id, available.contains(id), id.uuidString != selection.id, seen.insert(id).inserted else { return }
            output.append(.init(id: id, reason: reason))
        }
        for line in talk.transcript where selection.lineIDs.contains(line.id) && !TalkVoicesContent.isUnresolvedOverlap(line) {
            append(line.matchedVoiceProfileID.flatMap { uniqueLinks[$0] }, reason: .voice)
        }
        for original in (talk.speakerCorrections ?? []).flatMap(\.originals) where selection.lineIDs.contains(original.lineID) {
            append((original.matchedVoiceProfileID ?? original.voiceID).flatMap { uniqueLinks[$0] }, reason: .voice)
        }
        func participants(_ item: ProfileTalk) -> [UUID] {
            let ids = Set(item.voiceIDs.compactMap { uniqueLinks[$0] })
                .union(item.transcript.compactMap(\.confirmedPersonID))
            return people.filter { ids.contains($0.id) }.sorted {
                $0.fullName.localizedStandardCompare($1.fullName) == .orderedAscending
            }.map(\.id)
        }
        for id in participants(talk) { append(id, reason: .present) }
        let currentID = UUID(uuidString: selection.id)
        for other in history.filter({ $0.id != talk.id }).sorted(by: { $0.startedAt > $1.startedAt }).prefix(40) {
            let ids = participants(other)
            // For a known participant prefer people from their shared conversations.
            if let currentID, !ids.contains(currentID) { continue }
            for id in ids { append(id, reason: .recent) }
            if output.count >= 3 { break }
        }
        return Array(output.prefix(3))
    }
}

extension PeopleStore {
    /// Replace exactly the displayed participant's saved passages in one durable commit.
    /// Multiple source clusters and lines without a cluster ID remain separate correction records.
    @discardableResult
    func correctTalkParticipant(talkID: UUID, lineIDs: Set<UUID>, personID: UUID?, owner: Bool = false) -> Bool {
        guard var talk = profileTalks.first(where: { $0.id == talkID }), !lineIDs.isEmpty,
              owner || personID != nil else {
            errorMessage = String(memina: "This participant has no available passages")
            return false
        }
        let selected = talk.transcript.filter { lineIDs.contains($0.id) }
        guard selected.count == lineIDs.count, !selected.contains(where: TalkVoicesContent.isUnresolvedOverlap) else {
            errorMessage = String(memina: "These passages have changed. Open the participant again")
            return false
        }
        let person = personID.flatMap { self.person($0) }
        guard owner || (person.map { !pendingDeletionIDs.contains($0.id) && !deletingPersonIDs.contains($0.id) } ?? false) else {
            errorMessage = String(memina: "This person is no longer available")
            return false
        }
        let missingParticipants = TalkVoicesContent(talk: talk, people: people, includePortraits: false).additionalParticipants
        var remaining: [TalkSpeakerCorrection] = []
        for old in talk.speakerCorrections ?? [] {
            var selectedOriginals = old
            selectedOriginals.originals = old.originals.filter { lineIDs.contains($0.lineID) }
            talk = selectedOriginals.restoring(in: talk)
            var unselectedOriginals = old
            unselectedOriginals.originals.removeAll { lineIDs.contains($0.lineID) }
            if !unselectedOriginals.originals.isEmpty { remaining.append(unselectedOriginals) }
        }
        let groups = Dictionary(grouping: talk.transcript.filter { lineIDs.contains($0.id) }, by: TalkSpeakerCorrection.key)
        for key in groups.keys.sorted() {
            remaining.append(TalkSpeakerCorrection(key: key, personID: owner ? nil : personID,
                voiceProfileID: owner ? talk.ownerVoiceProfileID : person?.voiceProfileIDs.first,
                isOwner: owner, name: owner ? "You" : person?.fullName ?? "",
                originals: (groups[key] ?? []).map(TalkSpeakerCorrection.original)))
        }
        talk = TalkSpeakerCorrection.retaining(remaining, in: talk)
        talk.participantCount = TalkVoicesContent(talk: talk, people: people, includePortraits: false).voices.count + missingParticipants
        return saveProfileTalk(talk)
    }

    /// The picker shows its own failure. The shared store message is restored, so a failed
    /// correction never reappears later at the top of the Talks list out of context.
    /// Returns nil on success or the text to show inside the picker.
    func applyTalkParticipantChange(talkID: UUID, lineIDs: Set<UUID>, personID: UUID?, owner: Bool) -> String? {
        keepingSharedError { correctTalkParticipant(talkID: talkID, lineIDs: lineIDs, personID: personID, owner: owner) }
    }

    /// Whether any of these passages carries a manual speaker decision that can be undone.
    func hasTalkParticipantCorrection(talkID: UUID, lineIDs: Set<UUID>) -> Bool {
        profileTalks.first { $0.id == talkID }?.speakerCorrections?.contains { correction in
            correction.originals.contains { lineIDs.contains($0.lineID) }
        } == true
    }

    /// Restores the automatic speaker for every correction that touches the selection, in one commit.
    func restoreAutomaticTalkParticipant(talkID: UUID, lineIDs: Set<UUID>) -> String? {
        keepingSharedError {
            guard var talk = profileTalks.first(where: { $0.id == talkID }) else {
                errorMessage = String(memina: "This talk is no longer available")
                return false
            }
            let corrections = talk.speakerCorrections ?? []
            let affected = corrections.filter { $0.originals.contains { lineIDs.contains($0.lineID) } }
            guard !affected.isEmpty else {
                errorMessage = String(memina: "These passages already use the automatic result")
                return false
            }
            let missingParticipants = TalkVoicesContent(talk: talk, people: people, includePortraits: false).additionalParticipants
            for correction in affected { talk = correction.restoring(in: talk) }
            let remaining = corrections.filter { !affected.contains($0) }
            talk = TalkSpeakerCorrection.retaining(remaining, in: talk)
            // An explicit empty array distinguishes undo from an incoming server refresh.
            talk.speakerCorrections = remaining
            talk.participantCount = TalkVoicesContent(talk: talk, people: people, includePortraits: false).voices.count + missingParticipants
            return saveProfileTalk(talk)
        }
    }

    private func keepingSharedError(_ change: () -> Bool) -> String? {
        let previous = errorMessage
        guard !change() else { return nil }
        let message = errorMessage ?? String(memina: "Could not save this change")
        errorMessage = previous
        return message
    }
}
