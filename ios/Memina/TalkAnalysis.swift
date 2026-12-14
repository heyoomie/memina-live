import Foundation

nonisolated struct TalkEvidence: Codable, Equatable, Sendable {
    let segmentID: UUID
    let start: Double
    let end: Double
    let quote: String
    var speakerName: String?
    var identityStatus: String?
    var text: String?
    var startChar: Int?
    var endChar: Int?
    var offsetUnit: String?

    enum CodingKeys: String, CodingKey {
        case start, end, quote, text
        case segmentID = "segment_id", speakerName = "speaker_name", identityStatus = "identity_status"
        case startChar = "start_char", endChar = "end_char", offsetUnit = "offset_unit"
    }
}

nonisolated struct TalkTimeResolution: Codable, Equatable, Sendable {
    let status: String
    let reviewState: String
    var reason: String?
    var localDate: String?
    var localTime: String?
    var isoDatetime: String?
    var timeZone: String?
    var sourceISODatetime: String?

    enum CodingKeys: String, CodingKey {
        case status, reason
        case reviewState = "review_state", localDate = "local_date", localTime = "local_time"
        case isoDatetime = "iso_datetime", timeZone = "time_zone", sourceISODatetime = "source_iso_datetime"
    }
}

nonisolated struct TalkAnalysisPoint: Codable, Equatable, Sendable {
    let text: String
    let evidence: [TalkEvidence]
    var currentEvidence: [TalkEvidence]?
    enum CodingKeys: String, CodingKey { case text, evidence, currentEvidence = "current_evidence" }
}

nonisolated struct TalkAnalysisEvent: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let sourceJobID: UUID
    let analysisRevision: String
    let kind: String
    let conversationStatus: String
    let title: String
    let reviewState: String
    let evidence: [TalkEvidence]
    var currentText: String?
    var currentEvidence: [TalkEvidence]?
    var proposalEvidence: TalkEvidence?
    var fieldEvidence: [String: [TalkEvidence]]?
    var whenText: String?
    var locationText: String?
    var previousWhenText: String?
    var previousLocationText: String?
    var timeResolution: TalkTimeResolution?
    var targetID: UUID?
    var linkStatus: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, title, evidence
        case sourceJobID = "source_job_id", analysisRevision = "analysis_revision"
        case conversationStatus = "conversation_status", reviewState = "review_state"
        case currentText = "current_text", currentEvidence = "current_evidence"
        case proposalEvidence = "proposal_evidence", fieldEvidence = "field_evidence"
        case whenText = "when_text", locationText = "location_text"
        case previousWhenText = "previous_when_text", previousLocationText = "previous_location_text"
        case timeResolution = "time_resolution", targetID = "target_id", linkStatus = "link_status"
    }
}

nonisolated struct TalkAnalysisTask: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let sourceJobID: UUID
    let analysisRevision: String
    let conversationStatus: String
    let title: String
    let reviewState: String
    let actionText: String
    let actionEvidence: [TalkEvidence]
    let evidence: [TalkEvidence]
    let currentText: String
    let currentEvidence: [TalkEvidence]
    var assigneeText: String?
    var assigneeEvidence: TalkEvidence?
    var assigneeID: UUID?
    var dueText: String?
    var dueEvidence: TalkEvidence?
    var dueEvidenceParts: [TalkEvidence]?
    var dueResolution: TalkTimeResolution?

    enum CodingKeys: String, CodingKey {
        case id, title, evidence
        case sourceJobID = "source_job_id", analysisRevision = "analysis_revision"
        case conversationStatus = "conversation_status", reviewState = "review_state"
        case actionText = "action_text", actionEvidence = "action_evidence"
        case currentText = "current_text", currentEvidence = "current_evidence"
        case assigneeText = "assignee_text", assigneeEvidence = "assignee_evidence", assigneeID = "assignee_id"
        case dueText = "due_text", dueEvidence = "due_evidence", dueEvidenceParts = "due_evidence_parts"
        case dueResolution = "due_resolution"
    }
}

nonisolated struct TalkAnalysis: Codable, Equatable, Sendable {
    let revision: String
    let sourceJobID: UUID
    let reviewState: String
    let experimental: Bool
    let omittedUncertainSpeech: Bool
    /// Decoded for libraries written by older versions. Not an active result.
    let points: [TalkAnalysisPoint]
    let events: [TalkAnalysisEvent]
    var tasks: [TalkAnalysisTask]?
    var pipeline: String?
    var recordedAt: String?
    var timeZone: String?
    var formatRepairs: [String]?
    var uncertainties: [TalkAnalysisQuestion]?
    var importance: TalkImportanceFacts?
    var agreementEventIDs: [UUID]?

    enum CodingKeys: String, CodingKey {
        case revision, experimental, points, events, tasks, pipeline, uncertainties, importance
        case agreementEventIDs = "agreement_event_ids"
        case sourceJobID = "source_job_id", reviewState = "review_state"
        case omittedUncertainSpeech = "omitted_uncertain_speech"
        case recordedAt = "recorded_at", timeZone = "time_zone", formatRepairs = "format_repairs"
    }
}

/// Remembers the source check per talk revision. The check compares every quote with the
/// saved transcript, so screens that read a talk's analysis several times per render reuse
/// one answer until the analysis, transcript, job or duration of that talk changes.
enum TalkAnalysisValidation {
    private struct Entry {
        let analysis: TalkAnalysis
        let jobID: UUID?
        let duration: Double
        let transcript: [ProfileTranscriptLine]
        let valid: Bool
    }
    private static var entries: [UUID: Entry] = [:]

    static func isValid(_ analysis: TalkAnalysis, for talk: ProfileTalk) -> Bool {
        // Saved values share storage until they change, so these comparisons are usually pointer checks.
        if let entry = entries[talk.id], entry.jobID == talk.serverJobID, entry.duration == talk.duration,
           entry.analysis == analysis, entry.transcript == talk.transcript {
            return entry.valid
        }
        let valid = (try? TalkAnalysisImport.validate(analysis, for: talk)) != nil
        if entries.count >= 512 { entries.removeAll(keepingCapacity: true) }
        entries[talk.id] = Entry(analysis: analysis, jobID: talk.serverJobID, duration: talk.duration,
                                 transcript: talk.transcript, valid: valid)
        return valid
    }

    /// The current, source-validated analysis or nil. Never generates or repairs a result.
    static func current(for talk: ProfileTalk) -> TalkAnalysis? {
        guard talk.analysisStatus == "completed", talk.analysisIsCurrent == true,
              let value = talk.analysis, isValid(value, for: talk) else { return nil }
        return value
    }
}

/// Wire values remain drafts, validated against the phone's saved transcript.
enum TalkAnalysisImport {
    static func validate(_ analysis: TalkAnalysis, for talk: ProfileTalk) throws {
        guard analysis.sourceJobID == talk.serverJobID, !analysis.revision.isEmpty,
              analysis.reviewState == "draft", analysis.experimental,
              analysis.events.count <= 24,
              (analysis.tasks?.count ?? 0) <= 24,
              Set(analysis.events.map(\.id)).count == analysis.events.count,
              Set((analysis.tasks ?? []).map(\.id)).count == (analysis.tasks?.count ?? 0)
        else { throw LocalAudioClientError.invalidResponse }
        let lines = Dictionary(uniqueKeysWithValues: talk.transcript.map { ($0.id, $0) })
        func check(_ source: TalkEvidence) throws {
            guard let line = lines[source.segmentID], source.quote == line.text,
                  source.start.isFinite, source.end.isFinite,
                  abs(source.start - line.offset) < 0.001,
                  source.end > source.start, source.end <= talk.duration + 0.1,
                  line.endOffset.map({ abs(min(source.end, talk.duration) - $0) < 0.001 }) ?? true,
                  line.overlap != true || line.overlapResolved == true
            else { throw LocalAudioClientError.invalidResponse }
            if source.text != nil || source.startChar != nil || source.endChar != nil || source.offsetUnit != nil {
                guard let phrase = source.text, let start = source.startChar, let end = source.endChar,
                      source.offsetUnit == "unicode_codepoints", start >= 0, end > start else {
                    throw LocalAudioClientError.invalidResponse
                }
                let scalars = Array(source.quote.unicodeScalars)
                guard end <= scalars.count,
                      String(String.UnicodeScalarView(scalars[start..<end])) == phrase else {
                    throw LocalAudioClientError.invalidResponse
                }
            }
        }
        func checkSources(_ sources: [TalkEvidence], within parent: [TalkEvidence]? = nil) throws {
            guard sources.count <= 128 else { throw LocalAudioClientError.invalidResponse }
            let allowed = parent.map { Set($0.map(\.segmentID)) }
            for source in sources {
                if let allowed, !allowed.contains(source.segmentID) { throw LocalAudioClientError.invalidResponse }
                try check(source)
            }
        }
        let agreed = Set(analysis.events.filter { $0.conversationStatus == "agreed" }.map(\.id))
        guard Set(analysis.agreementEventIDs ?? []).isSubset(of: agreed) else {
            throw LocalAudioClientError.invalidResponse
        }
        let eventStates = ["meeting": Set(["proposed", "conditional", "agreed", "declined", "unclear"]),
                           "agreement_change": Set(["proposed", "conditional", "agreed", "declined", "unclear"]),
                           "decision": Set(["proposed", "decided", "rejected", "unclear"])]
        for event in analysis.events {
            guard event.sourceJobID == analysis.sourceJobID, event.analysisRevision == analysis.revision,
                  event.reviewState == "draft", !event.evidence.isEmpty, event.targetID == nil,
                  eventStates[event.kind]?.contains(event.conversationStatus) == true else {
                throw LocalAudioClientError.invalidResponse
            }
            try checkSources(event.evidence)
            try checkSources(event.currentEvidence ?? [], within: event.evidence)
            if let proposal = event.proposalEvidence { try checkSources([proposal], within: event.evidence) }
            for (name, phrases) in event.fieldEvidence ?? [:] {
                guard ["when", "location", "previous_when", "previous_location"].contains(name) else {
                    throw LocalAudioClientError.invalidResponse
                }
                try checkSources(phrases, within: event.evidence)
            }
            try checkTime(event.timeResolution)
        }
        for task in analysis.tasks ?? [] {
            guard task.sourceJobID == analysis.sourceJobID, task.analysisRevision == analysis.revision,
                  task.reviewState == "draft", !task.evidence.isEmpty, !task.actionEvidence.isEmpty,
                  task.assigneeID == nil,
                  ["requested", "promised", "conditional", "declined", "cancelled", "done", "unclear"].contains(task.conversationStatus)
            else { throw LocalAudioClientError.invalidResponse }
            try checkSources(task.evidence)
            try checkSources(task.currentEvidence, within: task.evidence)
            try checkSources(task.actionEvidence, within: task.evidence)
            try checkSources(task.dueEvidenceParts ?? [], within: task.evidence)
            if let due = task.dueEvidence { try checkSources([due], within: task.evidence) }
            if let assignee = task.assigneeEvidence { try checkSources([assignee], within: task.evidence) }
            try checkTime(task.dueResolution)
        }
    }

    private static func checkTime(_ time: TalkTimeResolution?) throws {
        guard let time else { return }
        guard time.reviewState == "draft", ["resolved", "unresolved", "date_only"].contains(time.status),
              time.timeZone.map({ TimeZone(identifier: $0) != nil }) ?? true else {
            throw LocalAudioClientError.invalidResponse
        }
        if time.status == "resolved" {
            guard let iso = time.isoDatetime, ISO8601DateFormatter().date(from: iso) != nil else {
                throw LocalAudioClientError.invalidResponse
            }
        } else if time.isoDatetime != nil { throw LocalAudioClientError.invalidResponse }
    }

    static func applying(_ job: TranscriptionJob, to talk: ProfileTalk) throws -> ProfileTalk {
        guard job.id == talk.serverJobID, job.kind == "transcription", job.status == "completed" else {
            throw LocalAudioClientError.invalidResponse
        }
        var updated = talk
        updated.analysisStatus = job.analysisStatus ?? "not_requested"
        updated.analysisError = job.analysisError
        updated.analysisIsCurrent = job.analysisIsCurrent
        if job.analysisStatus == "completed" {
            do {
                guard let analysis = job.analysis else { throw LocalAudioClientError.invalidResponse }
                try validate(analysis, for: talk)
                updated.analysis = analysis
            } catch {
                updated.analysisStatus = "failed"
                updated.analysisIsCurrent = false
                updated.analysisError = ServerJobError(code: "invalid_analysis", message: "Analysis sources do not match this transcript")
            }
        }
        if let saved = updated.analysis, (try? validate(saved, for: updated)) == nil {
            updated.analysisIsCurrent = false
        }
        return updated
    }

    /// Highlights are presentation state and do not invalidate an in-flight read.
    static func sameSource(_ lhs: ProfileTalk, _ rhs: ProfileTalk) -> Bool {
        func source(_ talk: ProfileTalk) -> [ProfileTranscriptLine] {
            talk.transcript.map { line in var line = line; line.isHighlighted = false; return line }
        }
        return lhs.serverJobID == rhs.serverJobID && lhs.serverAddress == rhs.serverAddress
            && lhs.startedAt == rhs.startedAt && lhs.recordingTimeZoneID == rhs.recordingTimeZoneID
            && source(lhs) == source(rhs)
    }
}
