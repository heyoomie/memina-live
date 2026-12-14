import Foundation

struct TalkSpeakerCorrection: nonisolated Codable, Equatable {
    struct Original: nonisolated Codable, Equatable {
        var lineID: UUID
        var voiceID: UUID?
        var matchedVoiceProfileID: UUID?
        var speakerLabel: String?
        var identityStatus: String?
    }
    var key: String
    var personID: UUID?
    var voiceProfileID: UUID?
    var isOwner: Bool
    var name: String
    var originals: [Original]

    static func key(for line: ProfileTranscriptLine) -> String {
        if let source = line.sourceSpeakerID, !source.isEmpty { return "speaker:\(source)" }
        return "line:\(line.id.uuidString)"
    }

    /// Apply only to the same source passages. A refresh may return a newly split cluster.
    static func retaining(_ corrections: [Self], in incoming: ProfileTalk) -> ProfileTalk {
        var talk = incoming
        var retained: [Self] = []
        for var correction in corrections {
            let ids = Set(correction.originals.map(\.lineID))
            let indices = talk.transcript.indices.filter {
                ids.contains(talk.transcript[$0].id)
                    && key(for: talk.transcript[$0]) == correction.key
                    && !TalkVoicesContent.isUnresolvedOverlap(talk.transcript[$0])
            }
            // Keep the decision, but never silently extend it to new passages.
            for index in indices {
                let line = talk.transcript[index]
                if line.confirmedPersonID == nil, line.identityStatus != "confirmed",
                   let originalIndex = correction.originals.firstIndex(where: { $0.lineID == line.id }) {
                    correction.originals[originalIndex] = original(line)
                }
                talk.transcript[index].voiceID = correction.isOwner ? nil : correction.voiceProfileID ?? correction.personID
                talk.transcript[index].confirmedPersonID = correction.personID
                talk.transcript[index].matchedVoiceProfileID = nil
                talk.transcript[index].speakerLabel = correction.name
                talk.transcript[index].identityStatus = "confirmed"
            }
            retained.append(correction)
        }
        talk.speakerCorrections = retained.isEmpty ? nil : retained
        // Transcript-bearing talks derive participation from effective speaker assignments.
        if !talk.transcript.isEmpty {
            talk.voiceIDs = Array(Set(talk.transcript.compactMap(\.voiceID))).sorted { $0.uuidString < $1.uuidString }
            if talk.voiceIDs.isEmpty, let owner = talk.ownerVoiceProfileID ?? incoming.voiceIDs.first { talk.voiceIDs = [owner] }
        }
        return talk
    }

    static func original(_ line: ProfileTranscriptLine) -> Original {
        Original(lineID: line.id, voiceID: line.voiceID, matchedVoiceProfileID: line.matchedVoiceProfileID,
                 speakerLabel: line.speakerLabel, identityStatus: line.identityStatus)
    }

    func restoring(in talk: ProfileTalk) -> ProfileTalk {
        var result = talk
        for original in originals {
            guard let index = result.transcript.firstIndex(where: { $0.id == original.lineID
                && Self.key(for: $0) == key && $0.identityStatus == "confirmed" }) else { continue }
            result.transcript[index].voiceID = original.voiceID
            result.transcript[index].matchedVoiceProfileID = original.matchedVoiceProfileID
            result.transcript[index].speakerLabel = original.speakerLabel
            result.transcript[index].identityStatus = original.identityStatus
            result.transcript[index].confirmedPersonID = nil
        }
        return result
    }
}
