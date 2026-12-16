import Foundation
import Observation
import UIKit

@MainActor @Observable
final class ConversationCaptureModel {
    enum Phase { case ready, review, uploading, processing, complete }
    nonisolated struct Pending: Codable, Identifiable, Equatable, Sendable {
        var id: UUID { talkID }
        let talkID: UUID
        let filename: String
        let duration: TimeInterval
        let startedAt: Date
        let ownerPersonID: UUID?
        let ownerVoiceIDs: [UUID]
        var requestID: UUID
        var jobID: UUID?
        var serverURL: String?
        var failedOnServer = false
        var imported: Bool?
        var recordingTimeZoneID: String?
        // Optional for journals written before automatic extraction was durable.
        var automaticallyAnalyze: Bool?
        var analysisSubmissionAttempted: Bool?
        /// Too long to process. Kept so it can still be played and deleted by choice.
        var rejected: Bool?
        /// Returned from disk after memina closed during the take.
        var recovered: Bool?
        /// A conversation assembled from durable protocol-v2 pieces, independently of live recording.
        var bandArchiveID: UUID?
        var bandTimeEstimated: Bool?
    }
    /// Why the journal of saved recordings cannot be written right now.
    enum JournalProblem: Equatable {
        /// The file could not be read, for example while the iPhone was locked. Reading is retried.
        case unavailable
        /// The file could be read but not understood, and no copy of it could be kept.
        case unreadable
    }

    /// The auto-stop point, a few seconds under the 30 minute processing limit.
    static let recordingLimit: TimeInterval = LocalAudioClient.maximumConversationSeconds - 5

    let audio = AudioService()
    let player = AudioPlayerService()
    private(set) var pending: Pending?
    private(set) var waiting: [Pending] = []
    private struct Journal: Codable { var active: Pending?; var waiting: [Pending] }
    var recordings: [Pending] { ([pending].compactMap { $0 } + waiting).sorted { $0.startedAt > $1.startedAt } }
    private(set) var phase: Phase = .ready
    private(set) var stage = ""
    private(set) var savedTalkID: UUID?
    private(set) var isRefreshing = false
    private(set) var journalProblem: JournalProblem?
    /// A calm line for something that went right on its own, such as a recovered take.
    private(set) var notice: String?
    var errorMessage: String?
    /// Called after the 30 minute limit saved a take by itself.
    @ObservationIgnored var onLimitFinished: (() -> Void)?
    @ObservationIgnored private let pendingURL: URL?
    @ObservationIgnored private let recordingsDirectory: URL?
    @ObservationIgnored private let recoversInBackground: Bool
    @ObservationIgnored private var recoveryTask: Task<Void, Never>?
    @ObservationIgnored private var recoveryNeedsRetry = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var recordingTimeZoneID: String?
    @ObservationIgnored private var owner: PersonProfile?
    @ObservationIgnored private var backgroundSave: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var isBusy: Bool { phase == .uploading || phase == .processing }
    var elapsed: TimeInterval { pending?.duration ?? (audio.state == .idle ? 0 : audio.elapsed) }
    var canDiscard: Bool { !isBusy && pending != nil && pending?.imported != true }
    var statusText: String {
        if phase == .uploading { return String(memina: "Sending to the server") }
        switch stage {
        case "queued": return String(memina: "Waiting for the server")
        case "decoding": return String(memina: "Preparing the recording")
        case "loading_models": return String(memina: "Preparing speech models")
        case "identifying_speakers": return String(memina: "Finding the speakers")
        case "transcribing": return String(memina: "Transcribing your talk")
        case "separating_voices": return String(memina: "Separating simultaneous voices")
        case "summary": return String(memina: "Transcript saved\nPreparing the summary")
        case "analysis": return String(memina: "Finding the details")
        default: return String(memina: "Processing your talk")
        }
    }

    init(inMemory: Bool = false, directory: URL? = nil, recordingsDirectory: URL? = nil,
         recoversInBackground: Bool = false) {
        self.recordingsDirectory = recordingsDirectory
        self.recoversInBackground = recoversInBackground
        pendingURL = inMemory ? nil : (directory ?? URL.applicationSupportDirectory.appending(path: "Flow"))
            .appending(path: "conversation-capture.json")
        audio.maximumDuration = Self.recordingLimit
        audio.recordingsFolder = recordingsDirectory
        audio.onLimitReached = { [weak self] in self?.limitReached() }
        loadJournal()
        recoverUnfinishedTakes()
        guard pendingURL != nil else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.movedToBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.returnedToForeground() }
        })
    }

    isolated deinit {
        recoveryTask?.cancel()
        backgroundSave?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// A journal that cannot be read is never overwritten: an unreadable one is copied first,
    /// and one that cannot be read at all blocks writes until it can.
    private func loadJournal() {
        guard let pendingURL, FileManager.default.fileExists(atPath: pendingURL.path) else { return }
        let data: Data
        do { data = try Data(contentsOf: pendingURL) } catch {
            journalProblem = .unavailable
            errorMessage = Self.unavailableJournal
            return
        }
        do {
            let decoder = JSONDecoder()
            let journal: Journal
            if let current = try? decoder.decode(Journal.self, from: data) { journal = current }
            else { journal = Journal(active: try decoder.decode(Pending.self, from: data), waiting: []) }
            let values = [journal.active].compactMap { $0 } + journal.waiting
            guard values.allSatisfy(Self.valid), Set(values.map(\.talkID)).count == values.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            pending = journal.active
            waiting = journal.waiting
            if pending?.imported == true { savedTalkID = pending?.talkID }
            phase = pending == nil ? .ready : .review
            journalProblem = nil
        } catch {
            let backup = pendingURL.deletingPathExtension()
                .appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            do {
                try data.write(to: backup, options: [.withoutOverwriting, .completeFileProtectionUnlessOpen])
                // The original bytes are safe in the copy, so new takes can be saved again.
                journalProblem = nil
                errorMessage = String(memina: "Earlier recordings could not be read\nA copy of the list is kept on this iPhone")
            } catch {
                journalProblem = .unreadable
                errorMessage = Self.unreadableJournal
            }
        }
    }

    /// Reads the journal again after it was unavailable, for example after the iPhone was unlocked.
    func reloadJournalIfNeeded() {
        guard journalProblem == .unavailable, !isBusy, audio.state == .idle else { return }
        errorMessage = nil
        loadJournal()
        if journalProblem == nil { recoverUnfinishedTakes() }
    }

    /// Band takes are written to disk as they record. One that never finished, because memina
    /// closed or iOS ended it, returns here as a saved recording.
    private func recoverUnfinishedTakes() {
        guard let pendingURL, journalProblem == nil, recoveryTask == nil else { return }
        recoveryNeedsRetry = false
        let directory = recordingsDirectory ?? AudioService.recordingsDirectory
        let journal = pendingURL.path
        if recoversInBackground {
            let alreadyTracked = trackedRecordingFilenames
            recoveryTask = Task { [weak self] in
                await BandRecorder.recoverInBackground(journal: journal, in: directory) { [weak self] takes in
                    self?.commitRecoveredTakes(takes, previouslyTracked: alreadyTracked) ?? false
                }
                self?.recoveryTask = nil
            }
        } else {
            let takes = BandRecorder.recover(journal: journal, in: directory)
            if commitRecoveredTakes(takes) { BandRecorder.completeRecovery(takes, in: directory) }
        }
    }

    private var trackedRecordingFilenames: Set<String> {
        var filenames = Set(waiting.lazy.map(\.filename))
        if let pending { filenames.insert(pending.filename) }
        return filenames
    }

    private func commitRecoveredTakes(_ takes: [BandRecorder.Recovered], previouslyTracked: Set<String> = []) -> Bool {
        guard !takes.isEmpty else { return false }
        defer {
            // The band may still stream for the take that ended with the app.
            Task { [weak self] in self?.audio.releaseRestoredBand() }
        }
        // Already tracked takes stay accounted for if the user removes their journal entry during the scan.
        var known = trackedRecordingFilenames.union(previouslyTracked)
        let waitingCount = waiting.count
        for take in takes where known.insert(take.audio.filename).inserted {
            var value = Pending(talkID: UUID(), filename: take.audio.filename, duration: take.audio.duration,
                                startedAt: take.marker.startedAt, ownerPersonID: take.marker.ownerPersonID,
                                ownerVoiceIDs: take.marker.ownerVoiceIDs, requestID: UUID(),
                                recordingTimeZoneID: take.marker.timeZoneID)
            value.recovered = true
            if !Self.valid(value) { value.rejected = true }
            waiting.append(value)
        }
        let added = waiting.count - waitingCount
        // A prior launch may already have written these entries before marker cleanup.
        guard added > 0 else { return true }
        guard persist() else {
            waiting.removeLast(added)
            recoveryNeedsRetry = true
            return false
        }
        notice = added == 1 ? String(memina: "A talk recorded before Memina closed is saved") : String(memina: "\(added) talks recorded before Memina closed are saved")
        return true
    }

    private var canStart: Bool {
        !isBusy && pending == nil && audio.state == .idle && !audio.isStarting && !audio.isFinishing
    }

    /// Starts a take with the chosen microphone, using the platform default in production.
    func start(owner: PersonProfile?, source: AudioCaptureSource? = nil) async {
        guard canStart else { return }
        reloadJournalIfNeeded()
        // The scanner must finish before a new take can create its recovery marker.
        await recoveryTask?.value
        guard !Task.isCancelled, canStart else { return }
        guard journalProblem == nil else {
            errorMessage = journalProblem == .unavailable ? Self.unavailableJournal : Self.unreadableJournal
            return
        }
        self.owner = owner
        errorMessage = nil
        notice = nil
        savedTalkID = nil
        phase = .ready
        player.stop()
        #if DEBUG
        let prefersBand = SimulatedBandTransport.isRequested || MeminaAppPreferences.shared.recordsWithBand
        #else
        let prefersBand = MeminaAppPreferences.bandIsDefaultSource
        #endif
        audio.source = source ?? (prefersBand ? .band : .phone)
        let zone = TimeZone.current.identifier
        audio.bandMarker = pendingURL.map {
            BandRecorder.Marker(journal: $0.path, startedAt: .now, timeZoneID: zone,
                                ownerPersonID: owner?.id, ownerVoiceIDs: owner?.voiceProfileIDs ?? [])
        }
        await audio.start()
        if audio.state == .recording { startedAt = .now; recordingTimeZoneID = zone }
    }

    /// The band could not be used; the same take starts on the iPhone microphone instead.
    func startWithPhone(owner: PersonProfile?) async {
        await start(owner: owner, source: .phone)
    }

    private func limitReached() {
        Task { [weak self] in
            guard let self else { return }
            await self.finish()
            if self.pending != nil {
                self.notice = String(memina: "Recording stopped at 30 minutes and is saved")
                self.onLimitFinished?()
            }
        }
    }

    /// A take paused by the person on the iPhone microphone is saved if memina stays in the
    /// background, because iOS may end a suspended app and its unfinished file with it.
    /// Recording itself continues in the background.
    private func movedToBackground() {
        player.stop()
        backgroundSave?.cancel()
        guard audio.recordingSource == .phone, audio.isPausedByUser else { return }
        let assertion = BackgroundTaskAssertion("memina.paused-take")
        backgroundSave = Task { [weak self] in
            defer { assertion.end() }
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.audio.recordingSource == .phone, self.audio.isPausedByUser else { return }
            await self.finish()
            if self.pending != nil { self.notice = String(memina: "Your paused talk was saved while Memina was in the background") }
        }
    }

    private func returnedToForeground() {
        backgroundSave?.cancel()
        backgroundSave = nil
        reloadJournalIfNeeded()
        if recoveryNeedsRetry { recoverUnfinishedTakes() }
    }

    @discardableResult
    func newRecording() -> Bool {
        guard !isBusy, audio.state == .idle, !audio.isStarting else { return false }
        let previous = pending
        if let pending { waiting.append(pending) }
        pending = nil
        guard persist() else {
            pending = previous
            if previous != nil { waiting.removeLast() }
            return false
        }
        player.stop()
        phase = .ready
        savedTalkID = nil
        errorMessage = nil
        return true
    }

    @discardableResult
    func openRecording(_ id: UUID) -> Bool {
        guard !isBusy, audio.state == .idle, !audio.isStarting else { return false }
        if pending?.talkID == id { return true }
        guard let index = waiting.firstIndex(where: { $0.talkID == id }) else { return false }
        let previous = pending
        let originalWaiting = waiting
        pending = waiting.remove(at: index)
        if let previous { waiting.append(previous) }
        guard persist() else { pending = previous; waiting = originalWaiting; return false }
        player.stop()
        phase = .review
        savedTalkID = pending?.imported == true ? pending?.talkID : nil
        errorMessage = nil
        return true
    }

    /// Remove pending tracking first so a later poll cannot resurrect a deleted Talk
    @discardableResult
    func removeRecording(_ id: UUID, store: PeopleStore) -> Bool {
        guard !isBusy, audio.state == .idle, !audio.isStarting,
              let target = recordings.first(where: { $0.talkID == id }) else { return false }
        let previous = pending
        let originalWaiting = waiting
        if pending?.talkID == id { pending = nil }
        waiting.removeAll { $0.talkID == id }
        guard persist() else { pending = previous; waiting = originalWaiting; return false }
        player.stop()
        if !recordings.contains(where: { $0.filename == target.filename }), !store.profileTalks.contains(where: { $0.audioFilename == target.filename }) {
            try? FileManager.default.removeItem(at: recordingURL(target.filename))
        }
        if previous?.talkID == id { phase = .ready; savedTalkID = nil }
        return true
    }

    /// Saves the running take into the journal. Writing the file runs inside a background task.
    func finish() async {
        guard audio.state != .idle, !audio.isFinishing else { return }
        let startedAt = self.startedAt ?? .now
        let zone = recordingTimeZoneID ?? TimeZone.current.identifier
        let owner = self.owner
        self.startedAt = nil
        recordingTimeZoneID = nil
        self.owner = nil
        guard let recording = await audio.finishRecording() else {
            errorMessage = audio.errorMessage
            return
        }
        let warning = audio.errorMessage
        acceptRecording(recording, startedAt: startedAt, owner: owner, timeZoneID: zone)
        if errorMessage == nil { errorMessage = warning }
    }

    /// The same finalized recording and request ID survive a failed connection or app restart.
    /// A take over the processing limit is kept as a playable entry, never left as a lone file.
    @discardableResult
    func acceptRecording(_ recording: RecordedAudio, startedAt: Date, owner: PersonProfile?,
                         timeZoneID: String = TimeZone.current.identifier) -> Bool {
        guard pending == nil, !isBusy else { return false }
        var value = Pending(talkID: UUID(), filename: recording.filename, duration: recording.duration,
                            startedAt: startedAt, ownerPersonID: owner?.id,
                            ownerVoiceIDs: owner?.voiceProfileIDs ?? [], requestID: UUID(),
                            recordingTimeZoneID: timeZoneID)
        if !Self.valid(value) {
            value.rejected = true
            guard Self.valid(value) else {
                errorMessage = String(memina: "This recording has no audio to keep")
                return false
            }
        }
        pending = value
        phase = .review
        let saved = persist()
        if value.rejected == true { errorMessage = Self.rejectedMessage }
        return saved && value.rejected != true
    }

    /// Appends one batch without replacing the active recording. Only durable IDs may be acknowledged.
    func importBandConversations(_ conversations: [BandArchiveStore.Conversation]) -> Set<UUID> {
        guard !conversations.isEmpty else { return [] }
        reloadJournalIfNeeded()
        guard journalProblem == nil else { return [] }
        var knownIDs = Set(waiting.lazy.map(\.talkID))
        if let pending { knownIDs.insert(pending.talkID) }
        let alreadySaved = Set(conversations.lazy.map(\.id).filter(knownIDs.contains))
        let zone = TimeZone.current.identifier
        var additions: [Pending] = []
        for conversation in conversations where !knownIDs.contains(conversation.id) {
            var value = Pending(talkID: conversation.id, filename: conversation.filename, duration: conversation.duration,
                                startedAt: conversation.startedAt, ownerPersonID: nil, ownerVoiceIDs: [], requestID: conversation.id,
                                recordingTimeZoneID: zone, automaticallyAnalyze: true,
                                bandArchiveID: conversation.id, bandTimeEstimated: conversation.timeEstimated)
            if conversation.duration > LocalAudioClient.maximumConversationSeconds { value.rejected = true }
            guard Self.valid(value), FileManager.default.fileExists(atPath: recordingURL(value.filename).path) else { continue }
            additions.append(value)
            knownIDs.insert(value.talkID)
        }
        guard !additions.isEmpty else { return alreadySaved }
        let previous = waiting
        waiting.append(contentsOf: additions)
        guard persist() else { waiting = previous; return alreadySaved }
        return alreadySaved.union(additions.lazy.map(\.talkID))
    }

    func process(using client: LocalAudioClient, serverURL: String, store: PeopleStore,
                 pollInterval: Duration = .seconds(2), useCurrentServer: Bool = false,
                 automaticallyAnalyze: Bool = false) async {
        guard var sample = pending, !isBusy, !isRefreshing else { return }
        guard store.recoverAfterReadFailure() else {
            errorMessage = store.errorMessage
            return
        }
        guard sample.rejected != true else {
            errorMessage = Self.rejectedMessage
            return
        }
        guard !store.isDemo else {
            errorMessage = String(memina: "Switch to Your recordings to process a real conversation")
            return
        }
        guard sample.serverURL == nil || sample.serverURL == serverURL || useCurrentServer else {
            errorMessage = String(memina: "Reconnect to the server that received this recording")
            return
        }
        player.stop()
        errorMessage = nil
        sample.serverURL = serverURL
        if automaticallyAnalyze { sample.automaticallyAnalyze = true }
        if sample.failedOnServer {
            sample.requestID = UUID()
            sample.jobID = nil
            sample.failedOnServer = false
            sample.analysisSubmissionAttempted = nil
        }
        pending = sample
        guard persist() else { return }
        phase = sample.jobID == nil ? .uploading : .processing
        defer { if phase != .complete { phase = .review } }
        do {
            var job: TranscriptionJob
            if let id = sample.jobID {
                job = try await client.transcriptionJob(id: id)
            } else {
                let audioURL = recordingURL(sample.filename)
                var started: [String: ClientEvent.Value] = ["request_id": .text(sample.requestID.uuidString.lowercased()),
                                                            "duration_s": .number(sample.duration.rounded())]
                if let size = try? audioURL.resourceValues(forKeys: [.fileSizeKey]).fileSize { started["bytes"] = .number(Double(size)) }
                MeminaClientEvents.shared.record(.upload, "upload_started", "Uploading recording to the server", details: started)
                job = try await client.transcribe(fileURL: audioURL, requestID: sample.requestID,
                                                 recordedAt: sample.startedAt, timeZoneID: sample.recordingTimeZoneID)
                guard job.kind == "transcription" else { throw LocalAudioClientError.invalidResponse }
                pending?.jobID = job.id
                MeminaClientEvents.shared.record(.upload, "upload_accepted", "The server accepted the recording",
                                                 details: ["job_id": .text(job.id.uuidString.lowercased())])
                guard persist() else { return }
            }
            var reportedStatus = ""
            while true {
                try Task.checkCancellation()
                guard job.kind == "transcription", job.id == pending?.jobID else { throw LocalAudioClientError.invalidResponse }
                let status = "\(job.status) \(job.stage)"
                if status != reportedStatus {
                    reportedStatus = status
                    MeminaClientEvents.shared.record(.upload, "upload_status", "Processing \(job.status)",
                                                     details: ["job_id": .text(job.id.uuidString.lowercased()),
                                                               "status": .text(job.status), "stage": .text(job.stage)])
                }
                stage = job.stage
                switch job.status {
                case "completed":
                    guard var current = pending else { return }
                    let talk = try completedTalk(job, sample: current, store: store, client: client)
                    guard store.saveProfileTalk(talk) else {
                        errorMessage = store.errorMessage ?? String(memina: "Could not save the talk on this iPhone")
                        return
                    }
                    savedTalkID = talk.id
                    current.imported = true
                    pending = current
                    guard persist() else { return }
                    if let submitted = try await submitAnalysisIfNeeded(job, sample: current, client: client) {
                        job = submitted
                        continue
                    }
                    if ["pending", "processing", "queued"].contains(job.summaryStatus) {
                        stage = "summary"
                        phase = .processing
                    } else if current.automaticallyAnalyze == true,
                              ["pending", "processing", "queued"].contains(job.analysisStatus ?? "") {
                        stage = "analysis"
                        phase = .processing
                    } else {
                        guard ["completed", "failed", "not_requested"].contains(job.summaryStatus) else {
                            throw LocalAudioClientError.invalidResponse
                        }
                        if current.automaticallyAnalyze == true,
                           !["completed", "failed"].contains(job.analysisStatus ?? "") {
                            errorMessage = Self.unconfirmedAnalysis
                            return
                        }
                        guard clearJournal() else { return }
                        MeminaClientEvents.shared.record(.upload, "upload_completed", "Talk processed and saved on this iPhone",
                                                         details: ["job_id": .text(job.id.uuidString.lowercased())])
                        phase = .complete
                        return
                    }
                case "failed":
                    pending?.failedOnServer = true
                    _ = persist()
                    errorMessage = job.error?.message ?? String(memina: "The server could not process this recording\nYour audio is saved for retry")
                    MeminaClientEvents.shared.record(.upload, "upload_failed", level: .error, "The server could not process the recording",
                                                     details: ["job_id": .text(job.id.uuidString.lowercased()),
                                                               "error": .text(job.error?.code ?? "failed")])
                    return
                case "queued", "processing": phase = .processing
                default: throw LocalAudioClientError.invalidResponse
                }
                try await Task.sleep(for: pollInterval)
                job = try await client.transcriptionJob(id: job.id)
            }
        } catch {
            guard !Task.isCancelled else { return }
            var failure: [String: ClientEvent.Value] = ["error": .text(error.localizedDescription)]
            if case LocalAudioClientError.http(let status, _) = error { failure["http_status"] = .number(Double(status)) }
            if let jobID = pending?.jobID { failure["job_id"] = .text(jobID.uuidString.lowercased()) }
            MeminaClientEvents.shared.record(.upload, "upload_failed", level: .error, "Sending the recording failed", details: failure)
            if case LocalAudioClientError.http(status: 404, detail: _) = error {
                // A missing job is recoverable only through another explicit Process talk action
                pending?.failedOnServer = true
                _ = persist()
                errorMessage = String(memina: "The server no longer has this processing job\nYour audio is saved\nProcess the talk again to create a new job")
                return
            }
            errorMessage = error.localizedDescription
        }
    }

    /// Leaving the recording page saves a running take and stops a start in progress.
    /// Locking the iPhone or switching apps does not call this; the take keeps recording.
    func suspend() {
        player.stop()
        if audio.state != .idle { Task { await finish() } }
        else if audio.isStarting { audio.cancel() }
    }

    /// Continues the durable recording pipeline independently of the capture page.
    /// Never uploads audio, retries failed generations, or changes servers.
    @discardableResult
    func refreshSubmitted(using client: LocalAudioClient, serverURL: String, store: PeopleStore,
                          automaticallyAnalyze: Bool = false) async -> Bool {
        guard !isBusy, !isRefreshing, !store.isDemo else { return false }
        let submitted = recordings.filter { $0.jobID != nil && !$0.failedOnServer && $0.serverURL == serverURL }
        guard !submitted.isEmpty else { return true }
        isRefreshing = true
        defer { isRefreshing = false }
        var succeeded = true
        for sample in submitted {
            guard !Task.isCancelled, !isBusy, let jobID = sample.jobID else { return false }
            do {
                var job = try await client.transcriptionJob(id: jobID)
                // Deletion, a manual retry, or opening a new take can happen
                // during the request. Re-read the journal before applying it.
                guard !Task.isCancelled, !isBusy, !store.isDemo,
                      var current = recordings.first(where: { $0.id == sample.id }),
                      current.jobID == jobID, current.requestID == sample.requestID,
                      current.serverURL == serverURL, !current.failedOnServer,
                      job.id == jobID, job.kind == "transcription" else { continue }
                if job.status == "failed" { succeeded = false; continue }
                guard job.status == "completed" else { continue }
                if automaticallyAnalyze, current.automaticallyAnalyze != true {
                    current.automaticallyAnalyze = true
                    guard replacePending(current) else { succeeded = false; continue }
                }
                var talk = try completedTalk(job, sample: current, store: store, client: client)
                // Save the transcript even if the following POST loses its connection.
                guard store.saveProfileTalk(talk) else { succeeded = false; continue }
                current.imported = true
                guard replacePending(current) else { succeeded = false; continue }
                if let submitted = try await submitAnalysisIfNeeded(job, sample: current, client: client) {
                    job = submitted
                    guard !Task.isCancelled,
                          let latest = recordings.first(where: { $0.id == sample.id }),
                          latest.requestID == sample.requestID, latest.jobID == jobID,
                          latest.serverURL == serverURL else { continue }
                    current = latest
                    talk = try completedTalk(job, sample: current, store: store, client: client)
                    guard store.saveProfileTalk(talk) else { succeeded = false; continue }
                }
                let previous = pending
                let originalWaiting = waiting
                let summaryFinished = ["completed", "failed", "not_requested"].contains(job.summaryStatus)
                let analysisFinished = current.automaticallyAnalyze != true || ["completed", "failed"].contains(job.analysisStatus ?? "")
                let finished = summaryFinished && analysisFinished
                if current.automaticallyAnalyze == true, (job.analysisStatus ?? "not_requested") == "not_requested" {
                    succeeded = false
                }
                if pending?.id == current.id {
                    if finished { pending = nil } else { pending?.imported = true }
                } else if let index = waiting.firstIndex(where: { $0.id == current.id }) {
                    if finished { waiting.remove(at: index) } else { waiting[index].imported = true }
                }
                guard persist() else { pending = previous; waiting = originalWaiting; succeeded = false; continue }
                if previous?.id == current.id {
                    savedTalkID = talk.id
                    if finished { phase = .complete; stage = "completed"; errorMessage = nil }
                }
            } catch {
                // A lost LAN connection leaves the journal intact. The next
                // foreground refresh or explicit Check processing can retry.
                if Task.isCancelled { return false }
                succeeded = false
            }
        }
        return succeeded
    }

    private static var unconfirmedAnalysis: String { String(memina: "Analysis has not started\nOpen Tasks and check analysis to try again") }

    private func completedTalk(_ job: TranscriptionJob, sample: Pending, store: PeopleStore, client: LocalAudioClient) throws -> ProfileTalk {
        var talk = try TalkImport.make(job: job, pending: sample, people: store.identityPeople, owners: store.accountOwners(on: client.serverIdentity))
        if let existing = store.profileTalks.first(where: { $0.id == sample.talkID }) {
            if let identity = existing.serverCredentialIdentity, identity != client.serverIdentity {
                throw LocalAudioClientError.invalidResponse
            }
            // Polling preserves the transcript, title, highlights and review decisions.
            talk = existing
            talk.summary = job.summaryStatus == "completed" ? job.summary ?? "" : existing.summary
            talk.summaryStatus = job.summaryStatus
            talk.summaryError = job.summaryError
            if job.summaryStatus == "completed" { talk.summaryDetails = job.summaryDetails }
        }
        if sample.automaticallyAnalyze == true {
            talk = try TalkAnalysisImport.applying(job, to: talk)
            if sample.analysisSubmissionAttempted == true, talk.analysisStatus == "not_requested" {
                talk.analysisError = .init(code: "analysis_request_unconfirmed", message: String(memina: "Analysis has not started\nOpen Tasks and check analysis to try again", in: .english))
            }
        }
        talk.serverCredentialIdentity = client.serverIdentity
        return talk
    }

    private func submitAnalysisIfNeeded(_ job: TranscriptionJob, sample: Pending,
                                        client: LocalAudioClient) async throws -> TranscriptionJob? {
        try Task.checkCancellation()
        guard job.id == sample.jobID, job.kind == "transcription", job.status == "completed" else {
            throw LocalAudioClientError.invalidResponse
        }
        guard sample.automaticallyAnalyze == true, sample.analysisSubmissionAttempted != true,
              (job.analysisStatus ?? "not_requested") == "not_requested" else { return nil }
        var submitted = sample
        submitted.analysisSubmissionAttempted = true
        // Commit before POST: after cancellation or an ambiguous response we GET,
        // never silently issue another generation. A retry requires an explicit tap.
        guard replacePending(submitted) else { throw CocoaError(.fileWriteUnknown) }
        let response = try await client.analyzeTranscription(id: job.id)
        try Task.checkCancellation()
        guard response.id == job.id, response.kind == "transcription", response.status == "completed" else {
            throw LocalAudioClientError.invalidResponse
        }
        return response
    }

    private func replacePending(_ sample: Pending) -> Bool {
        let previous = pending
        let originalWaiting = waiting
        if pending?.id == sample.id { pending = sample }
        else if let index = waiting.firstIndex(where: { $0.id == sample.id }) { waiting[index] = sample }
        else { return false }
        guard persist() else { pending = previous; waiting = originalWaiting; return false }
        return true
    }

    #if DEBUG
    func prepareListUITestFixture(importedTalk: ProfileTalk) {
        guard MeminaLaunchOptions.current.contains(.devRecordingList) else { return }
        pending = Pending(talkID: importedTalk.id, filename: "isolated-list-fixture.m4a", duration: importedTalk.duration,
                          startedAt: importedTalk.startedAt, ownerPersonID: nil, ownerVoiceIDs: [],
                          requestID: UUID(), jobID: UUID(), imported: true)
        waiting = [Pending(talkID: UUID(), filename: "isolated-pending-fixture.m4a", duration: 45,
                           startedAt: .now, ownerPersonID: nil, ownerVoiceIDs: [], requestID: UUID())]
    }
    #endif

    func resetCompleted() {
        guard phase == .complete else { return }
        phase = .ready
        savedTalkID = nil
        stage = ""
        errorMessage = nil
    }

    /// An unsaved take may be discarded only after explicit UI confirmation
    func discard(store: PeopleStore) {
        guard canDiscard, let sample = pending, !store.profileTalks.contains(where: { $0.id == sample.talkID }) else { return }
        player.stop()
        guard clearJournal() else { return }
        try? FileManager.default.removeItem(at: recordingURL(sample.filename))
        phase = .ready
        errorMessage = nil
    }

    private static func valid(_ value: Pending) -> Bool {
        !value.filename.isEmpty && value.filename != "." && value.filename != ".."
            && value.filename == (value.filename as NSString).lastPathComponent
            && value.duration.isFinite && value.duration > 0
            && (value.duration <= LocalAudioClient.maximumConversationSeconds || value.rejected == true)
            && value.startedAt.timeIntervalSince1970.isFinite
    }

    private static var rejectedMessage: String { String(memina: "This recording is longer than 30 minutes and cannot be processed\nIt is kept on this iPhone so you can listen to it") }
    private static var unavailableJournal: String { String(memina: "Saved recordings are not available right now\nUnlock your iPhone and open this page again") }
    private static var unreadableJournal: String { String(memina: "Saved recordings could not be read\nThey stay unchanged on this iPhone, so new recordings are paused") }

    private func persist() -> Bool {
        guard let pendingURL else { return true }
        guard journalProblem == nil else {
            errorMessage = journalProblem == .unavailable ? Self.unavailableJournal : Self.unreadableJournal
            return false
        }
        do {
            if pending == nil && waiting.isEmpty {
                if FileManager.default.fileExists(atPath: pendingURL.path) { try FileManager.default.removeItem(at: pendingURL) }
                return true
            }
            try FileManager.default.createDirectory(at: pendingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Journal(active: pending, waiting: waiting)).write(to: pendingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            errorMessage = String(memina: "Could not save the recording for later\nFree some storage before sending")
            return false
        }
    }

    private func clearJournal() -> Bool {
        let previous = pending
        pending = nil
        guard persist() else { pending = previous; return false }
        return true
    }

    private func recordingURL(_ filename: String) -> URL {
        recordingsDirectory?.appending(path: filename) ?? AudioService.recordingURL(filename: filename)
    }
}
