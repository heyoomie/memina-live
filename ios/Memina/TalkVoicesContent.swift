import Foundation

/// Presentation-only identities scoped to one saved recording
/// Never treats an overlapping mixture or an ambiguous person link as a person
struct TalkVoicesContent {
    struct Voice: Identifiable {
        enum Kind { case owner, person, unknown }
        let id: String
        let name: String
        let kind: Kind
        let avatar: AvatarRecipe
        var photoData: Data?
        var lineIDs: Set<UUID> = []
        var suggested = false
        var confirmed = false
        private static let emptyPortrait = VoicePortraitSignature(seed: "empty")
        var portrait = Voice.emptyPortrait
        var status: String {
            if suggested { return String(memina: "Suggested match") }
            if confirmed { return String(memina: "Confirmed by you") }
            switch kind {
            case .owner: return String(memina: "Your voice")
            case .person: return String(memina: "Saved voice")
            case .unknown: return String(memina: "Not matched")
            }
        }
        var passageCount: String { String(memina: "\(lineIDs.count) passages") }
    }

    let voices: [Voice]
    let overlapLineIDs: Set<UUID>
    let additionalParticipants: Int
    let lines: [ProfileTranscriptLine]

    init(talk: ProfileTalk, people: [PersonProfile], owner: AccountProfile? = nil, newVoices: [UnassignedVoice] = [], includePortraits: Bool = true) {
        var result: [Voice] = []
        var seen = Set<UUID>()
        var overlap = Set<UUID>()
        let ownerIDs = Set(talk.transcript.filter { $0.voiceID == nil }.compactMap(\.matchedVoiceProfileID))
            .union(talk.transcript.contains(where: { $0.voiceID == nil }) ? [talk.ownerVoiceProfileID].compactMap { $0 } : [])
            .union((talk.speakerCorrections ?? []).filter(\.isOwner).flatMap { $0.originals.compactMap(\.voiceID) })
        let mixedIDs = Set(talk.transcript.filter(Self.isUnresolvedOverlap).compactMap(\.voiceID))
        var unknownNumber = 0

        func identity(_ voiceID: UUID?, suggested: Bool) -> Voice {
            guard let voiceID else {
                let fallback = AvatarRecipe(voiceID: talk.ownerVoiceProfileID ?? UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)))
                return Voice(id: "owner", name: String(memina: "You"), kind: .owner, avatar: owner?.avatar ?? fallback, photoData: owner?.photoData, suggested: suggested)
            }
            let matches = people.filter { $0.voiceProfileIDs.contains(voiceID) }
            if Set(matches.map(\.id)).count == 1, let person = matches.first {
                return Voice(id: person.id.uuidString, name: person.fullName, kind: .person, avatar: person.avatar, photoData: person.photoData, suggested: suggested)
            }
            let id = "unknown-\(voiceID)"
            if let existing = result.first(where: { $0.id == id }) { return existing }
            unknownNumber += 1
            return Voice(id: id, name: String(memina: "Unknown \(unknownNumber)"), kind: .unknown, avatar: newVoices.first { $0.id == voiceID }?.avatar ?? AvatarRecipe(voiceID: voiceID))
        }
        func append(_ voice: Voice, lineID: UUID? = nil) {
            if let index = result.firstIndex(where: { $0.id == voice.id }) {
                if let lineID { result[index].lineIDs.insert(lineID) }
                result[index].suggested = result[index].suggested || voice.suggested
                result[index].confirmed = result[index].confirmed && voice.confirmed
            } else {
                var voice = voice
                if let lineID { voice.lineIDs.insert(lineID) }
                result.append(voice)
            }
        }
        // Preserve original order for simultaneous passages at identical offsets
        lines = talk.transcript.enumerated().sorted {
            let lhs = Self.validOffset($0.element.offset), rhs = Self.validOffset($1.element.offset)
            return lhs == rhs ? $0.offset < $1.offset : lhs < rhs
        }.map(\.element)
        for line in lines {
            if Self.isUnresolvedOverlap(line) { overlap.insert(line.id); continue }
            if let id = line.voiceID { seen.insert(id) }
            if let id = line.confirmedPersonID, let person = people.first(where: { $0.id == id }) {
                append(Voice(id: person.id.uuidString, name: person.fullName, kind: .person,
                             avatar: person.avatar, photoData: person.photoData, confirmed: true), lineID: line.id)
            } else {
                var voice = identity(line.voiceID, suggested: line.identityStatus == "candidate")
                voice.confirmed = line.identityStatus == "confirmed"
                append(voice, lineID: line.id)
            }
        }
        for id in talk.voiceIDs where seen.insert(id).inserted && !ownerIDs.contains(id) && !mixedIDs.contains(id) {
            append(identity(id, suggested: false))
        }
        if includePortraits {
            for index in result.indices {
                let voice = result[index]
                result[index].portrait = VoicePortraitSignature(seed: "\(voice.avatar.seed)", passages: lines.filter { voice.lineIDs.contains($0.id) }, duration: talk.duration)
            }
        }
        voices = result
        overlapLineIDs = overlap
        additionalParticipants = max(0, talk.participantCount - result.count)
    }

    func voice(for line: ProfileTranscriptLine) -> Voice? { voices.first { $0.lineIDs.contains(line.id) } }

    /// A pause does not make a new speaker. Keep uncertainty changes explicit.
    func continuesSpeaker(_ line: ProfileTranscriptLine, after previous: ProfileTranscriptLine?) -> Bool {
        guard let previous, let voice = voice(for: line),
              voice.id == self.voice(for: previous)?.id,
              !Self.isUnresolvedOverlap(line), !Self.isUnresolvedOverlap(previous) else { return false }
        return line.identityStatus == previous.identityStatus && line.overlapResolved == previous.overlapResolved
    }

    /// Copied transcripts keep each passage's time and speaker so the pasted text stays readable.
    func transcriptText() -> String {
        lines.map { line in
            let name = Self.isUnresolvedOverlap(line) ? String(memina: "Overlapping voices") : voice(for: line)?.name ?? String(memina: "Unknown speaker")
            return "\(Self.timestamp(line.offset))  \(name)\n\(line.text)"
        }.joined(separator: "\n\n")
    }

    func filtered(by id: String?) -> [ProfileTranscriptLine] {
        guard let id else { return lines }
        let ids = id == "overlap" ? overlapLineIDs : voices.first { $0.id == id }?.lineIDs ?? []
        return lines.filter { ids.contains($0.id) }
    }
    nonisolated static func isUnresolvedOverlap(_ line: ProfileTranscriptLine) -> Bool { line.overlap == true && line.overlapResolved != true }
    static func validOffset(_ time: TimeInterval) -> TimeInterval { time.isFinite ? min(315_360_000, max(0, time)) : 0 }
    static func timestamp(_ time: TimeInterval) -> String {
        let seconds = Int(validOffset(time))
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    /// VoiceOver reads positions as words ("1 minute 5 seconds"), never as a raw count of seconds.
    static func spokenTime(_ time: TimeInterval) -> String {
        let seconds = Int(validOffset(time))
        let hours = seconds / 3600, minutes = seconds / 60 % 60, rest = seconds % 60
        var parts: [String] = []
        if hours > 0 { parts.append(String(memina: "\(hours) hours")) }
        if minutes > 0 { parts.append(String(memina: "\(minutes) minutes")) }
        // Seconds are read when nothing larger is present, so the start reads "0 seconds".
        if rest > 0 || seconds < 60 { parts.append(String(memina: "\(rest) seconds")) }
        return parts.joined(separator: " ")
    }
}
