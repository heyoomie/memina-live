import Foundation
import Observation

/// An explicit real-data workspace, separate from every demo-library level.
@MainActor @Observable
final class MeminaLibraryWorkspace {
    let store: PeopleStore
    let enrollment: VoiceEnrollmentModel
    let capture: ConversationCaptureModel
    var ownVoice: MeminaOwnVoiceStore?
    private(set) var profiles: [ServerVoiceProfile] = []
    private(set) var checkedServer: String?
    private(set) var checking = false
    private(set) var analyzing = false
    private(set) var summarizing = false
    var errorMessage: String?
    var selectedTalkID: UUID?
    /// Processing was requested on the recording page, so its errors belong there.
    private(set) var processRequested = false
    var busy: Bool { capture.isBusy || capture.isRefreshing || enrollment.isBusy || analyzing || summarizing }
    /// Recording and processing run here, not in the page, so opening the transcript or the
    /// Server connection on top of the page never cancels them.
    @ObservationIgnored private var recordingTask: Task<Void, Never>?
    @ObservationIgnored private var processingTask: Task<Void, Never>?
    @ObservationIgnored private weak var pairing: LocalServerPairing?
    @ObservationIgnored private var bandInboxTask: Task<Void, Never>?
    @ObservationIgnored private var bandRetryAfter = Date.distantPast

    static var productDirectory: URL { URL.applicationSupportDirectory.appending(path: "Flow/DevMode") }

    init(inMemory: Bool = false, directory: URL? = nil, recordingsDirectory: URL? = nil,
         opened: PeopleStoreSnapshot.Opened? = nil) {
        let root = directory ?? Self.productDirectory
        store = PeopleStore(directory: root, inMemory: inMemory, opened: opened)
        enrollment = VoiceEnrollmentModel(inMemory: inMemory, directory: root, recordingsDirectory: recordingsDirectory,
                                          restoresOnDemand: directory == nil && recordingsDirectory == nil)
        capture = ConversationCaptureModel(inMemory: inMemory, directory: root, recordingsDirectory: recordingsDirectory,
                                           recoversInBackground: directory == nil && recordingsDirectory == nil)
        capture.onLimitFinished = { [weak self] in self?.processSavedTake() }
        capture.audio.onBandConnected = { [store] in store.noteBandDay() }
    }

    private(set) var preparingRecording = false
    /// Only automatic inbox processing yields to an explicit recording request.
    var canBeginRecording: Bool {
        !preparingRecording && recordingTask == nil && processingTask == nil
            && (!busy || bandInboxTask != nil) && !enrollment.isBusy && !analyzing && !summarizing
            && capture.audio.state == .idle && !capture.audio.isStarting && !capture.audio.isFinishing
    }

    func prepareNewRecording() async -> Bool {
        guard canBeginRecording else { return false }
        _ = store.recoverAfterReadFailure()
        preparingRecording = true
        defer { preparingRecording = false }
        if let task = bandInboxTask {
            task.cancel()
            await task.value
        }
        guard !Task.isCancelled else { return false }
        return capture.newRecording()
    }

    /// Starts a take on the page's behalf. `source` nil uses the microphone chosen in App settings.
    func startRecording(pairing: LocalServerPairing, source: AudioCaptureSource? = nil) {
        guard recordingTask == nil else { return }
        self.pairing = pairing
        processRequested = false
        let owner = pairing.client.flatMap { store.accountOwners(on: $0.serverIdentity).first }
        recordingTask = Task { [weak self] in
            guard let self else { return }
            await self.capture.start(owner: owner, source: source)
            self.recordingTask = nil
        }
    }

    /// Stops a band that is still connecting. A take already recording is not affected.
    func cancelStart() {
        guard capture.audio.isStarting else { return }
        capture.audio.cancel()
    }

    /// Saves the take, then sends it to the server when one is connected.
    func finishRecording(pairing: LocalServerPairing) {
        self.pairing = pairing
        Task { [weak self] in
            guard let self else { return }
            await self.capture.finish()
            self.processSavedTake()
        }
    }

    /// Sends the saved take when a server is paired; otherwise it waits in Talks.
    private func processSavedTake() {
        guard capture.pending != nil, capture.pending?.rejected != true, let pairing, let client = pairing.client else { return }
        startProcessing(using: client, serverURL: pairing.baseURLText)
    }

    func startProcessing(using client: LocalAudioClient, serverURL: String) {
        guard processingTask == nil, !busy else { return }
        processRequested = true
        processingTask = Task { [weak self] in
            guard let self else { return }
            await self.process(using: client, serverURL: serverURL)
            self.processingTask = nil
        }
    }

    /// Saved band audio waits here when the server is offline. Uses the existing stable request IDs
    /// and serial capture pipeline; never interrupts a manual take or retries failed model work.
    func processBandInbox(pairing: LocalServerPairing) {
        guard store.recoverAfterReadFailure() else { return }
        guard !preparingRecording, recordingTask == nil, bandInboxTask == nil, processingTask == nil, !busy,
              capture.audio.state == .idle, !capture.audio.isStarting, !capture.audio.isFinishing,
              enrollment.audio.state == .idle, !enrollment.audio.isStarting,
              Date.now >= bandRetryAfter, let client = pairing.client else { return }
        let previousSelection = capture.pending?.talkID
        guard let next = capture.recordings.sorted(by: { $0.startedAt < $1.startedAt }).first(where: {
            $0.bandArchiveID != nil && $0.rejected != true && !$0.failedOnServer && $0.imported != true
                && ($0.serverURL == nil || $0.serverURL == pairing.baseURLText)
        }), capture.openRecording(next.talkID) else { return }
        bandRetryAfter = .now.addingTimeInterval(60)
        let address = pairing.baseURLText
        bandInboxTask = Task { [weak self, weak pairing] in
            guard let self else { return }
            let assertion = BackgroundTaskAssertion("memina.band-upload")
            defer {
                if let previousSelection, previousSelection != next.talkID { _ = self.capture.openRecording(previousSelection) }
                assertion.end(); self.bandInboxTask = nil
            }
            await self.capture.process(using: client, serverURL: address, store: self.store, automaticallyAnalyze: true)
            if self.store.profileTalks.contains(where: { $0.id == next.talkID }) {
                self.bandRetryAfter = .distantPast
            }
            // The next status notification, foreground wake or idle check continues the queue.
            if pairing == nil { self.bandRetryAfter = .distantFuture }
        }
    }

    #if DEBUG
    func prepareUITestFixture(options: MeminaLaunchOptions) {
        let failed = options.contains(.devFailed)
        MeminaTalkCardFixtures.populate(store)
        if let talk = store.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
            capture.prepareListUITestFixture(importedTalk: talk)
        }
        profiles = store.people.compactMap { person in
            person.voiceProfileIDs.first.map { ServerVoiceProfile(id: $0, personID: person.id, name: person.fullName,
                modelID: "ui-fixture", sampleCount: 2, speechSeconds: 38) }
        }
        if failed, var talk = store.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
            if options.contains(.devRetryArrives) {
                // A retry seen from the talk, without a server: the work starts after six seconds and its
                // results arrive four seconds later, as the server would report them (placement 43).
                let original = talk
                Task { @MainActor [store] in
                    try? await Task.sleep(for: .seconds(6))
                    guard var working = store.profileTalks.first(where: { $0.id == original.id }) else { return }
                    working.summaryStatus = "pending"; working.summaryError = nil
                    working.analysisStatus = "pending"; working.analysisError = nil
                    _ = store.saveProfileTalk(working)
                    try? await Task.sleep(for: .seconds(4))
                    _ = store.saveProfileTalk(original)
                }
            }
            talk.summary = ""; talk.summaryDetails = nil; talk.summaryStatus = "failed"
            talk.summaryError = .init(code: "fixture", message: "Summary is unavailable\nThe transcript is saved")
            talk.analysis = nil; talk.analysisStatus = "failed"; talk.analysisIsCurrent = false
            talk.analysisError = .init(code: "fixture", message: "The analysis model is unavailable on the server")
            _ = store.saveProfileTalk(talk)
        }
        if options.contains(.devAnalysisNotStarted),
           var talk = store.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
            talk.analysis = nil; talk.analysisStatus = "not_requested"
            talk.analysisIsCurrent = false; talk.analysisError = nil
            _ = store.saveProfileTalk(talk)
        }
        if options.contains(.devSpeakerAlias),
           var talk = store.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
            talk.summary = "Голос 2 подготовит исследовательские заметки к обсуждению новой версии"
            talk.summaryDetails = nil
            _ = store.saveProfileTalk(talk)
        }
    }
    #endif

    func refreshProfiles(using client: LocalAudioClient) async {
        guard !checking else { return }
        checking = true
        errorMessage = nil
        if checkedServer != client.serverIdentity { profiles = [] }
        defer { checking = false }
        do {
            let result = try await client.voiceProfiles()
            try Task.checkCancellation()
            guard store.importRegisteredVoices(result, serverIdentity: client.serverIdentity) else {
                throw LocalAudioClientError.invalidResponse
            }
            if let ownVoice, ownVoice.record.serverIdentity == nil || ownVoice.record.serverIdentity == client.serverIdentity {
                ownVoice.adoptLegacyIdentity(from: store.identityPeople, serverIdentity: client.serverIdentity)
                guard ownVoice.reconcileRegisteredProfiles(result, serverIdentity: client.serverIdentity),
                      synchronizeAccountVoice(in: store, ownVoice: ownVoice, serverIdentity: client.serverIdentity) else {
                    throw LocalAudioClientError.invalidResponse
                }
            }
            profiles = result
            checkedServer = client.serverIdentity
        } catch {
            guard !Task.isCancelled else { return }
            checkedServer = nil
            profiles = []
            errorMessage = error.localizedDescription
        }
    }

    /// Stopping the microphone hands finalized bytes to the existing durable journal.
    func process(using client: LocalAudioClient, serverURL: String, pollInterval: Duration = .seconds(2)) async {
        guard !busy else { return }
        errorMessage = nil
        await capture.process(using: client, serverURL: serverURL, store: store,
                              pollInterval: pollInterval, automaticallyAnalyze: true)
        guard !Task.isCancelled, let id = capture.savedTalkID else { return }
        selectedTalkID = id
    }

    /// Reads existing server work first. A successful extraction is never requested twice.
    func analyze(_ talkID: UUID, using client: LocalAudioClient, serverURL: String,
                 pollInterval: Duration = .seconds(2)) async {
        guard !busy else { return }
        guard let talk = store.profileTalks.first(where: { $0.id == talkID }),
              let jobID = talk.serverJobID else {
            errorMessage = "Reconnect to the server that processed this recording"
            return
        }
        analyzing = true
        errorMessage = nil
        defer { analyzing = false }
        do {
            var job = try await SavedTalkServerRead.fetch(talkID, using: client, serverURL: serverURL, store: store)
            try Task.checkCancellation()
            guard job.id == jobID, job.kind == "transcription", job.status == "completed" else {
                throw LocalAudioClientError.invalidResponse
            }
            if job.status == "completed", !["pending", "processing", "queued"].contains(job.analysisStatus ?? ""),
               !(job.analysisStatus == "completed" && job.analysisIsCurrent == true) {
                job = try await client.analyzeTranscription(id: jobID)
            }
            while true {
                try Task.checkCancellation()
                guard let current = store.profileTalks.first(where: { $0.id == talkID }),
                      current.serverJobID == jobID, current.serverAddress == serverURL,
                      job.id == jobID, job.kind == "transcription", job.status == "completed" else {
                    throw LocalAudioClientError.invalidResponse
                }
                try SavedTalkServerRead.validate(job, for: current)
                var updated = try TalkAnalysisImport.applying(job, to: current)
                updated.serverCredentialIdentity = client.serverIdentity
                updated.recordingTimeZoneID = current.recordingTimeZoneID ?? job.timeZone
                updated.summaryStatus = job.summaryStatus
                updated.summaryError = job.summaryError
                if job.summaryStatus == "completed" {
                    updated.summary = job.summary ?? ""
                    updated.summaryDetails = job.summaryDetails
                }
                if updated != current { guard store.saveProfileTalk(updated) else { throw CocoaError(.fileWriteUnknown) } }
                if ["completed", "failed"].contains(updated.analysisStatus ?? "") { return }
                guard ["pending", "processing", "queued"].contains(updated.analysisStatus ?? "") else {
                    throw LocalAudioClientError.invalidResponse
                }
                try await Task.sleep(for: pollInterval)
                job = try await client.transcriptionJob(id: jobID)
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Opening a Talk reads already running work, without creating or retrying a job.
    func refreshResults(_ talkID: UUID, using client: LocalAudioClient, serverURL: String,
                        pollInterval: Duration = .seconds(2)) async {
        guard let talk = store.profileTalks.first(where: { $0.id == talkID }),
              let jobID = talk.serverJobID else { return }
        do {
            while !Task.isCancelled {
                guard store.profileTalks.contains(where: { $0.id == talkID && $0.serverJobID == jobID }) else { return }
                if busy {
                    try await Task.sleep(for: pollInterval)
                    continue
                }
                let job = try await SavedTalkServerRead.fetch(talkID, using: client, serverURL: serverURL, store: store)
                try Task.checkCancellation()
                if busy { try await Task.sleep(for: pollInterval); continue }
                guard let current = store.profileTalks.first(where: { $0.id == talkID }),
                      current.serverJobID == jobID, current.serverAddress == serverURL,
                      job.id == jobID, job.kind == "transcription", job.status == "completed" else { return }
                try SavedTalkServerRead.validate(job, for: current)
                var updated = try TalkAnalysisImport.applying(job, to: current)
                updated.serverCredentialIdentity = client.serverIdentity
                updated.recordingTimeZoneID = current.recordingTimeZoneID ?? job.timeZone
                updated.summaryStatus = job.summaryStatus
                updated.summaryError = job.summaryError
                if job.summaryStatus == "completed" {
                    updated.summary = job.summary ?? ""
                    updated.summaryDetails = job.summaryDetails
                }
                // Polling while nothing changed must not rewrite the whole store every few seconds.
                if updated != current { guard store.saveProfileTalk(updated) else { return } }
                errorMessage = nil
                let waiting = ["pending", "processing", "queued"]
                if !waiting.contains(job.summaryStatus) && !waiting.contains(job.analysisStatus ?? "") { return }
                try await Task.sleep(for: pollInterval)
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Explicit recovery only. Polling resumes existing work and never retries a failed generation itself.
    func retrySummary(_ talkID: UUID, using client: LocalAudioClient, serverURL: String,
                      retryFailed: Bool = true, pollInterval: Duration = .seconds(2)) async {
        guard !busy else { return }
        guard let talk = store.profileTalks.first(where: { $0.id == talkID }),
              let jobID = talk.serverJobID else {
            errorMessage = "Reconnect to the server that processed this recording"
            return
        }
        summarizing = true
        errorMessage = nil
        defer { summarizing = false }
        do {
            var job = try await SavedTalkServerRead.fetch(talkID, using: client, serverURL: serverURL, store: store)
            try Task.checkCancellation()
            guard job.id == jobID, job.kind == "transcription", job.status == "completed" else {
                throw LocalAudioClientError.invalidResponse
            }
            if retryFailed && job.summaryStatus == "failed" {
                job = try await client.summarizeTranscription(id: jobID)
            }
            while true {
                try Task.checkCancellation()
                guard let stored = store.profileTalks.first(where: { $0.id == talkID }),
                      stored.serverJobID == jobID, stored.serverAddress == serverURL,
                      job.id == jobID, job.kind == "transcription", job.status == "completed",
                      ["pending", "processing", "queued", "completed", "failed"].contains(job.summaryStatus) else {
                    throw LocalAudioClientError.invalidResponse
                }
                var current = stored
                // Summary recovery cannot overwrite independently completed analysis or local review state.
                try SavedTalkServerRead.validate(job, for: current)
                current.serverCredentialIdentity = client.serverIdentity
                current.recordingTimeZoneID = current.recordingTimeZoneID ?? job.timeZone
                current.summaryStatus = job.summaryStatus
                current.summaryError = job.summaryStatus == "completed" ? nil : job.summaryError
                if job.summaryStatus == "completed" {
                    current.summary = job.summary ?? ""
                    current.summaryDetails = job.summaryDetails
                }
                if current != stored { guard store.saveProfileTalk(current) else { throw CocoaError(.fileWriteUnknown) } }
                if ["completed", "failed"].contains(job.summaryStatus) { return }
                try await Task.sleep(for: pollInterval)
                job = try await client.transcriptionJob(id: jobID)
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
