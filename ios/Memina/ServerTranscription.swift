import Foundation
import CryptoKit

nonisolated struct ServerTranscriptSegment: Codable, Sendable {
    let id: UUID
    let start: Double
    let end: Double
    let text: String
    let speakerID: String?
    let speakerName: String?
    let personID: UUID?
    let voiceProfileID: UUID?
    let identityStatus: String
    let overlap: Bool
    let timingStatus: String
    var overlapResolved: Bool? = nil
    /// Words recovered from speech the main transcript missed; the server asks for a check.
    var needsReview: Bool? = nil

    var unresolvedOverlap: Bool { overlap && (overlapResolved != true || speakerID == nil) }

    enum CodingKeys: String, CodingKey {
        case id, start, end, text, overlap
        case speakerID = "speaker_id", speakerName = "speaker_name", personID = "person_id"
        case voiceProfileID = "voice_profile_id", identityStatus = "identity_status", timingStatus = "timing_status"
        case overlapResolved = "overlap_resolved"
        case needsReview = "transcription_needs_review"
    }
}

nonisolated struct TranscriptionJob: Codable, Sendable {
    let id: UUID
    let kind: String
    let status: String
    let stage: String
    let durationSeconds: Double?
    let segments: [ServerTranscriptSegment]
    let summary: String?
    let summaryStatus: String
    let error: ServerJobError?
    var analysis: TalkAnalysis? = nil
    var analysisStatus: String? = nil
    var analysisError: ServerJobError? = nil
    var analysisIsCurrent: Bool? = nil
    var summaryDetails: TalkSummaryDetails? = nil
    var summaryError: ServerJobError? = nil
    var recordedAt: String? = nil
    var timeZone: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, status, stage, segments, summary, error
        case durationSeconds = "duration_seconds", summaryStatus = "summary_status"
        case analysis, analysisStatus = "analysis_status", analysisError = "analysis_error"
        case analysisIsCurrent = "analysis_is_current", summaryDetails = "summary_details", summaryError = "summary_error"
        case recordedAt = "recorded_at", timeZone = "time_zone"
    }
}

enum TalkImport {
    /// Explicit replacement of one saved transcript, separate from summary polling.
    static func refresh(job: TranscriptionJob, existing: ProfileTalk, people: [PersonProfile], owners: [PersonProfile] = []) throws -> ProfileTalk {
        guard existing.serverJobID == job.id else { throw LocalAudioClientError.invalidResponse }
        let owner = people.first { person in
            existing.ownerVoiceProfileID.map { person.voiceProfileIDs.contains($0) } == true
        }
        let pending = ConversationCaptureModel.Pending(talkID: existing.id,
            filename: existing.audioFilename ?? "unavailable.m4a", duration: existing.duration,
            startedAt: existing.startedAt, ownerPersonID: owner?.id,
            ownerVoiceIDs: existing.ownerVoiceProfileID.map { [$0] } ?? [],
            requestID: UUID(), jobID: job.id, serverURL: existing.serverAddress)
        let imported = try make(job: job, pending: pending, people: people, owners: owners)
        var updated = existing
        updated.transcript = imported.transcript.map { line in
            var line = line
            line.isHighlighted = existing.transcript.contains { old in
                guard old.isHighlighted else { return false }
                if old.id == line.id { return true }
                guard old.overlap == true || old.sourceSpeakerID == line.sourceSpeakerID else { return false }
                guard let oldEnd = old.endOffset, let newEnd = line.endOffset else {
                    return abs(old.offset - line.offset) < 0.001
                }
                return min(oldEnd, newEnd) > max(old.offset, line.offset)
            }
            return line
        }
        updated.voiceIDs = imported.voiceIDs
        updated.participantCount = imported.participantCount
        updated.ownerVoiceProfileID = imported.ownerVoiceProfileID
        updated.summaryStatus = job.summaryStatus
        updated.summaryError = job.summaryError
        if job.summaryStatus == "completed" {
            updated.summary = job.summary ?? ""
            updated.summaryDetails = job.summaryDetails
        }
        updated = try TalkAnalysisImport.applying(job, to: updated)
        return updated
    }

    static func make(job: TranscriptionJob, pending: ConversationCaptureModel.Pending, people: [PersonProfile], owners: [PersonProfile] = []) throws -> ProfileTalk {
        guard job.kind == "transcription", job.status == "completed",
              let duration = job.durationSeconds, duration.isFinite, duration > 0,
              duration <= LocalAudioClient.maximumConversationSeconds,
              abs(duration - pending.duration) < 3,
              !job.segments.isEmpty, Set(job.segments.map(\.id)).count == job.segments.count,
              job.segments.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end > $0.start && $0.end <= duration + 0.1 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { throw LocalAudioClientError.invalidResponse }

        var voiceIDs: [UUID] = []
        var ownerID: UUID?
        var unknownNames: [String: String] = [:]
        let lines = job.segments.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { _, segment in
            let matches = people.filter { person in
                person.id == segment.personID && segment.voiceProfileID.map { person.voiceProfileIDs.contains($0) } == true
            }
            let linked = !segment.unresolvedOverlap && segment.identityStatus == "candidate" && matches.count == 1
                && people.filter({ person in segment.voiceProfileID.map { person.voiceProfileIDs.contains($0) } == true }).count == 1
            let cluster = segment.unresolvedOverlap ? "overlap" : segment.speakerID ?? "unassigned-\(segment.id)"
            let voiceID = linked ? segment.voiceProfileID! : unknownID(jobID: job.id, cluster: cluster)
            if !voiceIDs.contains(voiceID) { voiceIDs.append(voiceID) }
            let accountOwner = owners.contains { $0.id == segment.personID && $0.voiceProfileIDs.contains(voiceID) }
            let isOwner = linked && (accountOwner || (pending.ownerPersonID == segment.personID && pending.ownerVoiceIDs.contains(voiceID)))
            if isOwner { ownerID = voiceID }
            if !linked, unknownNames[cluster] == nil, !segment.unresolvedOverlap { unknownNames[cluster] = "Unknown \(unknownNames.count + 1)" }
            return ProfileTranscriptLine(id: segment.id, offset: segment.start, voiceID: isOwner ? nil : voiceID,
                text: segment.text, endOffset: min(segment.end, duration),
                speakerLabel: linked ? nil : segment.unresolvedOverlap ? "Overlapping voices" : unknownNames[cluster],
                identityStatus: linked ? "candidate" : "unknown", overlap: segment.overlap,
                timingStatus: segment.timingStatus, sourceSpeakerID: segment.speakerID,
                matchedVoiceProfileID: linked ? segment.voiceProfileID : nil,
                overlapResolved: segment.overlap && !segment.unresolvedOverlap,
                needsReview: segment.needsReview == true ? true : nil)
        }
        let speakerCount = Set(lines.filter { $0.overlap != true || $0.overlapResolved == true }.compactMap { $0.voiceID ?? $0.matchedVoiceProfileID }).count
        return ProfileTalk(id: pending.talkID, title: String(memina: "Talk on \(ProfileCopy.date(pending.startedAt, format: "MMM d"))"),
            startedAt: pending.startedAt, duration: duration, voiceIDs: voiceIDs,
            participantCount: speakerCount, languages: [.russian],
            summary: job.summaryStatus == "completed" ? job.summary ?? "" : "", transcript: lines,
            audioFilename: pending.filename, serverJobID: job.id, serverAddress: pending.serverURL,
            summaryStatus: job.summaryStatus, ownerVoiceProfileID: ownerID, recordingTimeZoneID: pending.recordingTimeZoneID,
            summaryDetails: job.summaryStatus == "completed" ? job.summaryDetails : nil, summaryError: job.summaryError)
    }

    /// Unknown voices remain local to this recording, never biometric profiles
    private static func unknownID(jobID: UUID, cluster: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data("\(jobID)/\(cluster)".utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
