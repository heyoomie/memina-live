import Foundation
import Observation

@MainActor @Observable
final class VoiceEnrollmentModel {
    enum Phase { case ready, review, uploading, processing, complete }
    struct Pending: Codable {
        let personID: UUID
        let name: String
        let filename: String
        let duration: TimeInterval
        var requestID: UUID
        var jobID: UUID?
        var serverURL: String?
        var failedOnServer = false
        var capturePosition: VoiceCapturePosition?
    }

    let audio = AudioService()
    let player = AudioPlayerService()
    private(set) var phase: Phase {
        get { journal.phase }
        set { journal.phase = newValue }
    }
    private(set) var script: EnrollmentScript?
    private(set) var pending: Pending? {
        get { journal.pending }
        set { journal.pending = newValue }
    }
    private(set) var profile: ServerVoiceProfile?
    private(set) var capturePlan: VoiceCapturePlan? {
        get { journal.capturePlan }
        set { journal.capturePlan = newValue }
    }
    private(set) var isLoadingScript = false
    private(set) var stage = ""
    var processingTitle: String {
        if phase == .uploading { return String(memina: "Sending your voice") }
        switch stage {
        case "queued": return String(memina: "Waiting for the server")
        case "decoding", "loading_models": return String(memina: "Preparing your recording")
        case "identifying_speakers": return String(memina: "Learning your voice")
        default: return String(memina: "Preparing your voice profile")
        }
    }
    var errorMessage: String? {
        get { journal.errorMessage }
        set { journal.errorMessage = newValue }
    }
    @ObservationIgnored private let pendingURL: URL?
    @ObservationIgnored private let recordingsDirectory: URL?
    @ObservationIgnored private let capturePlanURL: URL?
    @ObservationIgnored private var recordingPerson: PersonProfile?

    private struct Journal {
        var phase: Phase = .ready
        var pending: Pending?
        var capturePlan: VoiceCapturePlan?
        var errorMessage: String?
    }

    // A restored journal has no uploads in flight. The dock can inspect isBusy and audio
    // without opening enrollment files. Reading the initial snapshot does not publish changes.
    @ObservationIgnored private lazy var openedJournal = readJournal()
    private var updatedJournal: Journal?
    private var journal: Journal {
        get { updatedJournal ?? openedJournal }
        set { updatedJournal = newValue }
    }

    var isBusy: Bool { updatedJournal?.phase == .uploading || updatedJournal?.phase == .processing }
    var elapsed: TimeInterval { pending?.duration ?? audio.elapsed }
    var resumePersonID: UUID? { pending?.personID ?? capturePlan?.personID }
    var capturePosition: VoiceCapturePosition { pending?.capturePosition ?? capturePlan?.position ?? .nearPhone }
    var needsSecondSample: Bool { capturePlan?.firstSampleAccepted == true && capturePlan?.completed != true }

    #if DEBUG
    func prepareReadingUITestFixture() {
        script = EnrollmentScript(language: "ru", recommendedSeconds: 35, minimumSpeechSeconds: 12,
            instructions: "Read naturally", paragraphs: [
                "Сегодня мы проверяем, как мой голос звучит в обычном разговоре. Я говорю спокойно, делаю короткие паузы и не стараюсь менять привычную интонацию.",
                "Утром за окном шумели машины, а на кухне закипал чайник. Я открыл тетрадь, записал несколько мыслей и решил обсудить новый проект с друзьями.",
                "В четверг мы встретимся после занятий, посмотрим чертежи и выберем удобное решение. Если что-нибудь окажется непонятным, я задам вопрос и объясню свою идею другими словами."
            ], note: "UI fixture only")
    }
    #endif

    init(inMemory: Bool = false, directory: URL? = nil, recordingsDirectory: URL? = nil,
         restoresOnDemand: Bool = false) {
        self.recordingsDirectory = recordingsDirectory
        pendingURL = inMemory ? nil : (directory ?? URL.applicationSupportDirectory.appending(path: "Flow"))
            .appending(path: "voice-enrollment.json")
        capturePlanURL = inMemory ? nil : (directory ?? URL.applicationSupportDirectory.appending(path: "Flow"))
            .appending(path: "voice-capture-plan.json")
        if !restoresOnDemand { _ = openedJournal }
    }

    private func readJournal() -> Journal {
        var state = Journal()
        if let capturePlanURL, let data = try? Data(contentsOf: capturePlanURL) {
            state.capturePlan = try? JSONDecoder().decode(VoiceCapturePlan.self, from: data)
            if state.capturePlan?.completed == true { state.phase = .complete }
        }
        if let pendingURL, let data = try? Data(contentsOf: pendingURL) {
            do {
                let saved = try JSONDecoder().decode(Pending.self, from: data)
                guard saved.filename == (saved.filename as NSString).lastPathComponent,
                      !saved.filename.isEmpty, !saved.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      saved.duration.isFinite, saved.duration > 0,
                      saved.duration <= LocalAudioClient.maximumEnrollmentSeconds,
                      FileManager.default.fileExists(atPath: recordingURL(filename: saved.filename).path)
                else { throw CocoaError(.fileReadCorruptFile) }
                state.pending = saved
                state.phase = .review
            } catch {
                state.errorMessage = String(memina: "The previous sample could not be opened\nRecord a new sample to continue")
            }
        }
        return state
    }

    func loadScript(using client: LocalAudioClient) async {
        guard !isLoadingScript else { return }
        isLoadingScript = true
        defer { isLoadingScript = false }
        do {
            let result = try await client.enrollmentScript()
            try Task.checkCancellation()
            guard !result.paragraphs.isEmpty, result.paragraphs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  result.recommendedSeconds > 0, result.minimumSpeechSeconds > 0
            else { throw LocalAudioClientError.invalidResponse }
            script = result
            if pending == nil { errorMessage = nil }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = String(memina: "Could not load the reading text\n\(error.localizedDescription)")
        }
    }

    func start(person: PersonProfile) async {
        guard !isBusy, pending == nil, audio.state == .idle, !audio.isStarting else { return }
        guard prepareCapture(for: person.id) else { return }
        errorMessage = nil
        profile = nil
        player.stop()
        recordingPerson = person
        phase = .ready
        await audio.start()
    }

    func finish() {
        guard let person = recordingPerson else { return }
        guard let recording = audio.finish() else {
            errorMessage = audio.errorMessage
            return
        }
        recordingPerson = nil
        acceptRecording(recording, person: person)
    }

    @discardableResult
    func acceptRecording(_ recording: RecordedAudio, person: PersonProfile) -> Bool {
        guard !isBusy, pending == nil, recording.duration.isFinite, recording.duration > 0,
              recording.duration <= LocalAudioClient.maximumEnrollmentSeconds,
              recording.filename == (recording.filename as NSString).lastPathComponent,
              !recording.filename.isEmpty, recording.filename != ".", recording.filename != ".." else { return false }
        pending = Pending(personID: person.id, name: person.fullName, filename: recording.filename,
                          duration: recording.duration, requestID: UUID(),
                          capturePosition: capturePlan?.personID == person.id ? capturePlan?.position : nil)
        phase = .review
        return persist()
    }

    /// Deleting a person also retires their unfinished enrollment, never another person's take
    @discardableResult
    func discardRemovedPerson(in store: PeopleStore) -> Bool {
        if let plan = capturePlan, store.person(plan.personID) == nil, !isBusy {
            guard setCapturePlan(nil) else { return false }
            if pending == nil { phase = .ready; profile = nil }
        }
        guard let pending, store.person(pending.personID) == nil, !isBusy else { return false }
        return recordAgain()
    }

    /// Retrying transport errors keeps the same request ID and finalized bytes
    func save(using client: LocalAudioClient, serverURL: String, store: PeopleStore) async {
        guard var sample = pending, !isBusy else { return }
        guard !store.isDemo else {
            errorMessage = String(memina: "Switch to Your recordings before saving a voice profile")
            return
        }
        guard store.person(sample.personID) != nil else {
            errorMessage = String(memina: "This person was removed\nChoose another person and record a new sample")
            return
        }
        guard sample.serverURL == nil || sample.serverURL == serverURL else {
            errorMessage = String(memina: "This sample belongs to a different server\nReconnect to that server or record again")
            return
        }
        if let plan = capturePlan, plan.personID == sample.personID,
           let identity = plan.serverIdentity, identity != client.serverIdentity {
            errorMessage = String(memina: "Reconnect to the server that saved the first sample")
            return
        }
        player.stop()
        errorMessage = nil
        sample.serverURL = serverURL
        if sample.failedOnServer {
            sample.requestID = UUID()
            sample.jobID = nil
            sample.failedOnServer = false
        }
        pending = sample
        guard persist() else { return }
        phase = sample.jobID == nil ? .uploading : .processing
        defer { if phase != .complete { phase = .review } }
        do {
            var job: EnrollmentJob
            if let id = sample.jobID {
                job = try await client.job(id: id)
            } else {
                job = try await client.enroll(fileURL: recordingURL(filename: sample.filename),
                                              name: sample.name, personID: sample.personID, requestID: sample.requestID)
                pending?.jobID = job.id
                guard persist() else { return }
            }
            while true {
                try Task.checkCancellation()
                stage = job.stage
                switch job.status {
                case "completed":
                    guard let saved = job.profile, saved.personID == sample.personID else {
                        errorMessage = String(memina: "The server returned an unexpected profile\nYour person has not been changed")
                        return
                    }
                    guard store.attachEnrolledVoice(saved.id, to: saved.personID, serverIdentity: client.serverIdentity) else {
                        errorMessage = store.errorMessage
                        return
                    }
                    if let position = sample.capturePosition {
                        var plan = capturePlan ?? VoiceCapturePlan(personID: sample.personID)
                        guard plan.personID == sample.personID else { throw LocalAudioClientError.invalidResponse }
                        plan.serverIdentity = client.serverIdentity
                        if position == .nearPhone {
                            plan.firstSampleAccepted = true
                            plan.position = .armsLength
                            plan.firstAcceptedSampleCount = saved.sampleCount
                        } else {
                            guard let count = plan.firstAcceptedSampleCount, saved.sampleCount > count else {
                                errorMessage = String(memina: "This take is already saved\nRecord a new sample at arm’s length")
                                return
                            }
                            plan.completed = true
                        }
                        guard setCapturePlan(plan) else { return }
                    }
                    guard clearPending() else { return }
                    profile = saved
                    phase = .complete
                    return
                case "failed":
                    pending?.failedOnServer = true
                    _ = persist()
                    errorMessage = job.error?.message ?? String(memina: "The sample could not be processed\nTry recording again")
                    return
                case "queued", "processing":
                    phase = .processing
                    try await Task.sleep(for: .seconds(2))
                    job = try await client.job(id: job.id)
                default:
                    errorMessage = String(memina: "The server returned an unknown status\nYour sample is saved for retry")
                    return
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func recordAgain() -> Bool {
        guard !isBusy else { return false }
        player.stop()
        audio.cancel()
        recordingPerson = nil
        guard clearPending() else { return false }
        profile = nil
        errorMessage = nil
        stage = ""
        phase = .ready
        return true
    }

    @discardableResult
    func prepareCapture(for personID: UUID) -> Bool {
        guard !isBusy, pending == nil else { return false }
        if capturePlan?.personID == personID, capturePlan?.completed != true { return true }
        var plan = VoiceCapturePlan(personID: personID)
        #if DEBUG
        if MeminaLaunchOptions.current.contains(.voiceRecorderFixture)
            && MeminaLaunchOptions.current.contains(.voiceSecondDistance) {
            plan.position = .armsLength
            plan.firstSampleAccepted = true
        }
        #endif
        return setCapturePlan(plan)
    }

    /// The first accepted sample remains on the server when the second take is replaced.
    @discardableResult
    func continueWithSecondSample() -> Bool {
        guard needsSecondSample, pending == nil, !isBusy else { return false }
        profile = nil
        errorMessage = nil
        phase = .ready
        return true
    }

    @discardableResult
    func finishCapturePlan() -> Bool {
        guard !isBusy, pending == nil else { return false }
        guard setCapturePlan(nil) else { return false }
        return recordAgain()
    }

    private func setCapturePlan(_ plan: VoiceCapturePlan?) -> Bool {
        do {
            if let capturePlanURL {
                if let plan {
                    try FileManager.default.createDirectory(at: capturePlanURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try JSONEncoder().encode(plan).write(to: capturePlanURL, options: [.atomic, .completeFileProtectionUnlessOpen])
                } else if FileManager.default.fileExists(atPath: capturePlanURL.path) {
                    try FileManager.default.removeItem(at: capturePlanURL)
                }
            }
            capturePlan = plan
            return true
        } catch {
            errorMessage = String(memina: "Could not save the recording step\nCheck available storage and try again")
            return false
        }
    }

    func suspend() {
        player.stop()
        if audio.state != .idle { finish() }
        else if audio.isStarting { audio.cancel() }
    }

    private func persist() -> Bool {
        guard let pendingURL, let pending else { return true }
        do {
            try FileManager.default.createDirectory(at: pendingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(pending).write(to: pendingURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            return true
        } catch {
            errorMessage = String(memina: "Could not save the sample for later\nFree some storage before sending")
            return false
        }
    }

    private func clearPending() -> Bool {
        let saved = pending
        do {
            if let pendingURL, FileManager.default.fileExists(atPath: pendingURL.path) {
                try FileManager.default.removeItem(at: pendingURL)
            }
        } catch {
            errorMessage = String(memina: "Could not reset this recording\nCheck the available storage and try again")
            return false
        }
        if let saved { try? FileManager.default.removeItem(at: recordingURL(filename: saved.filename)) }
        pending = nil
        return true
    }

    private func recordingURL(filename: String) -> URL {
        recordingsDirectory?.appending(path: filename) ?? AudioService.recordingURL(filename: filename)
    }
}
