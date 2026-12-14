import Foundation

/// A LAN address may change, but a saved recording's authenticated origin may not.
@MainActor enum SavedTalkServerRead {
    enum Failure: LocalizedError {
        case origin
        case source
        var errorDescription: String? {
            switch self {
            case .origin: String(memina: "Reconnect to the server that processed this recording")
            case .source: String(memina: "The server returned a different recording\nYour saved talk has not changed")
            }
        }
    }

    static func fetch(_ id: UUID, using client: LocalAudioClient, serverURL: String,
                      store: PeopleStore, allowsTranscriptUpdate: Bool = false) async throws -> TranscriptionJob {
        guard !store.isDemo, client.usesServer(serverURL),
              let original = store.profileTalks.first(where: { $0.id == id }),
              let jobID = original.serverJobID else { throw Failure.origin }
        let moving = original.serverAddress != serverURL
        if let identity = original.serverCredentialIdentity {
            guard identity == client.serverIdentity else { throw Failure.origin }
        } else if moving {
            // No mutable voice list can establish a missing earlier credential.
            throw Failure.origin
        }
        let job = try await client.transcriptionJob(id: jobID)
        try Task.checkCancellation()
        guard let current = store.profileTalks.first(where: { $0.id == id }),
              TalkAnalysisImport.sameSource(original, current),
              current.serverCredentialIdentity == original.serverCredentialIdentity,
              job.id == jobID, job.kind == "transcription", job.status == "completed" else { throw Failure.source }
        try validate(job, for: current, requiresTime: moving, allowsTranscriptUpdate: allowsTranscriptUpdate && !moving)
        if moving {
            var rebound = current
            rebound.serverAddress = serverURL
            rebound.serverCredentialIdentity = client.serverIdentity
            rebound.recordingTimeZoneID = current.recordingTimeZoneID ?? job.timeZone
            guard store.saveProfileTalk(rebound) else { throw CocoaError(.fileWriteUnknown) }
        }
        return job
    }

    static func validate(_ job: TranscriptionJob, for talk: ProfileTalk, requiresTime: Bool = false,
                         allowsTranscriptUpdate: Bool = false) throws {
        guard job.id == talk.serverJobID, job.kind == "transcription", job.status == "completed" else { throw Failure.source }
        if !allowsTranscriptUpdate {
            // Segment IDs are unique, so one lookup per line replaces scanning every segment.
            let segments = Dictionary(job.segments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard !talk.isTranscriptExcerpt, let duration = job.durationSeconds,
                  abs(duration - talk.duration) < 0.001,
                  job.segments.count == talk.transcript.count,
                  segments.count == job.segments.count,
                  talk.transcript.allSatisfy({ line in
                      guard let segment = segments[line.id] else { return false }
                      return segment.text == line.text
                          && abs(segment.start - line.offset) < 0.001
                          && line.endOffset.map { abs(min(segment.end, duration) - $0) < 0.001 } == true
                          && (line.sourceSpeakerID == nil || line.sourceSpeakerID == segment.speakerID)
                  }) else { throw Failure.source }
        }
        try validateSourceTime(job, talk: talk, required: requiresTime || (!allowsTranscriptUpdate && talk.recordingTimeZoneID != nil))
    }

    static func pinEarlierOrigins(in store: PeopleStore, address: String, identity: String) {
        // Call only for the previously saved pairing, or after authenticating this
        // exact existing address. Never infer this pin from a new profile import.
        store.pinEarlierTalkOrigins(address: address, identity: identity)
    }

    static func validateSourceTime(_ job: TranscriptionJob, talk: ProfileTalk, required: Bool) throws {
        func matches(_ value: String) -> Bool {
            let plain = ISO8601DateFormatter()
            if !value.contains(".") {
                // Earlier uploads used this exact whole-second wire representation.
                guard let date = plain.date(from: value),
                      let canonical = plain.date(from: plain.string(from: talk.startedAt)) else { return false }
                return date == canonical
            }
            plain.formatOptions.insert(.withFractionalSeconds)
            guard let date = plain.date(from: value),
                  let canonical = plain.date(from: plain.string(from: talk.startedAt)) else { return false }
            return date == canonical
        }
        let storedZone = talk.recordingTimeZoneID ?? talk.analysis?.timeZone ?? (required ? nil : job.timeZone)
        if required || job.recordedAt != nil || job.timeZone != nil {
            guard let value = job.recordedAt, matches(value),
                  let zone = job.timeZone, zone == storedZone else { throw Failure.source }
        }
        if let analysis = job.analysis {
            if required || analysis.recordedAt != nil || analysis.timeZone != nil {
                guard let value = analysis.recordedAt, matches(value),
                      analysis.timeZone == storedZone else { throw Failure.source }
            }
        }
    }
}

extension ConversationCaptureModel {
    /// An explicit GET for one saved Talk. Never uploads audio or recreates a deleted Talk.
    func refreshSavedTalk(_ id: UUID, using client: LocalAudioClient, serverURL: String,
                          store: PeopleStore) async throws -> ProfileTalk {
        guard !isBusy, !store.isDemo,
              let original = store.profileTalks.first(where: { $0.id == id }),
              original.serverJobID != nil else {
            throw LocalAudioClientError.invalidResponse
        }
        let job = try await SavedTalkServerRead.fetch(id, using: client, serverURL: serverURL, store: store, allowsTranscriptUpdate: true)
        try Task.checkCancellation()
        guard !isBusy, !store.isDemo,
              let current = store.profileTalks.first(where: { $0.id == id }),
              current.serverJobID == original.serverJobID, current.serverAddress == serverURL else {
            throw LocalAudioClientError.invalidResponse
        }
        var updated = try TalkImport.refresh(job: job, existing: current, people: store.identityPeople, owners: store.accountOwners(on: client.serverIdentity))
        updated.serverCredentialIdentity = client.serverIdentity
        updated.recordingTimeZoneID = current.recordingTimeZoneID ?? job.timeZone
        guard store.saveProfileTalk(updated) else { throw CocoaError(.fileWriteUnknown) }
        return updated
    }
}
