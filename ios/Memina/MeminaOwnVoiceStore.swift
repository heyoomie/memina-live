import AVFoundation
import Foundation
import Observation

/// Account voice is independent of People, demo libraries and unfinished guest enrollments.
@MainActor @Observable
final class MeminaOwnVoiceStore {
    struct Sample: Codable {
        var filename: String
        var duration: TimeInterval
    }
    struct Pending: Codable {
        var sample: Sample
        var name: String
        var requestID = UUID()
        var jobID: UUID?
        var failed = false
        var attemptedUpload = false
    }
    struct Deletion: Codable {
        var profileIDs: [UUID]
    }
    struct Record: Codable {
        var personID = UUID()
        var serverIdentity: String?
        var serverAddress: String?
        var profiles: [ServerVoiceProfile] = []
        var sample: Sample?
        var pending: Pending?
        var updatedAt: Date?
        var deletion: Deletion?
    }
    enum Activity { case idle, saving, deleting }

    private(set) var record = Record()
    private(set) var activity: Activity = .idle
    private(set) var stage = ""
    private(set) var isChecking = false
    var errorMessage: String?
    let audio = AudioService()
    let player = AudioPlayerService()
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let recordingsDirectory: URL?
    @ObservationIgnored private var writable = true
    @ObservationIgnored private var recordingName = "My voice"
    @ObservationIgnored private var checkID: UUID?
    @ObservationIgnored private var checkTask: Task<[ServerVoiceProfile], Error>?

    var isBusy: Bool { activity != .idle }
    var hasProfile: Bool { !record.profiles.isEmpty }
    var pending: Pending? { record.pending }
    var canDiscard: Bool { pending.map { !$0.attemptedUpload || $0.failed } ?? false }
    var playableSample: Sample? { record.pending?.sample ?? record.sample }
    var speechSeconds: Double { record.profiles.reduce(0) { $0 + $1.speechSeconds } }
    var sampleCount: Int { record.profiles.reduce(0) { $0 + $1.sampleCount } }
    var processingTitle: String {
        switch stage {
        case "queued": String(memina: "Waiting for the server")
        case "uploading": String(memina: "Sending your sample")
        default: String(memina: "Preparing your voice profile")
        }
    }
    var status: String {
        if record.deletion != nil { return activity == .deleting ? String(memina: "Deleting voice profile") : String(memina: "Deletion needs to finish") }
        if activity == .saving { return processingTitle }
        if let pending { return pending.attemptedUpload && !pending.failed ? String(memina: "Voice setup in progress") : String(memina: "Sample ready to save") }
        return hasProfile ? String(memina: "Voice profile saved") : String(memina: "Not set up yet")
    }

    init(inMemory: Bool = false, directory: URL? = nil, recordingsDirectory: URL? = nil) {
        self.recordingsDirectory = recordingsDirectory
        fileURL = inMemory ? nil : (directory ?? URL.applicationSupportDirectory.appending(path: "Flow/OwnVoice"))
            .appending(path: "profile.json")
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let saved = try JSONDecoder().decode(Record.self, from: Data(contentsOf: fileURL))
            guard [saved.sample, saved.pending?.sample].compactMap({ $0 }).allSatisfy(Self.valid),
                  saved.profiles.allSatisfy({ Self.valid($0, personID: saved.personID) }),
                  saved.pending.map({ !$0.name.isEmpty && $0.name.count <= 80 }) ?? true else {
                throw CocoaError(.fileReadCorruptFile)
            }
            record = saved
        } catch {
            writable = false
            errorMessage = String(memina: "Could not open your saved voice profile\nYour existing data has been kept")
        }
    }

    func belongs(to client: LocalAudioClient) -> Bool {
        record.serverIdentity == nil || record.serverIdentity == client.serverIdentity
    }

    // Explicit migration authorized by the owner on 4 October 2026.
    // Exact existing IDs, never a name-based guess about another user.
    static let legacyPersonID = UUID(uuidString: "B9BCA0AB-12F6-4A3C-8019-86ED18EEA4E1")!
    static let legacyProfileID = UUID(uuidString: "89E08F7D-F2A6-4EF4-A3C1-0E71974BBAE8")!

    @discardableResult
    func adoptLegacyIdentity(from people: [PersonProfile], serverIdentity: String) -> Bool {
        guard record.serverIdentity == nil, record.profiles.isEmpty,
              record.pending?.attemptedUpload != true, !isBusy,
              people.contains(where: { $0.id == Self.legacyPersonID
                  && $0.voiceProfileIDs.contains(Self.legacyProfileID)
                  && $0.voiceServerKeys[Self.legacyProfileID] == serverIdentity }) else { return false }
        var next = record
        next.personID = Self.legacyPersonID
        next.serverIdentity = serverIdentity
        return commit(next)
    }

    @discardableResult
    func reconcileRegisteredProfiles(_ profiles: [ServerVoiceProfile], serverIdentity: String) -> Bool {
        guard writable, activity != .saving,
              record.serverIdentity == nil || record.serverIdentity == serverIdentity else { return false }
        // A list response cannot resolve a previously requested deletion. Only its receipt can.
        guard record.deletion == nil else { return true }
        var next = record
        if next.serverIdentity == nil, next.profiles.isEmpty, next.pending?.attemptedUpload != true,
           profiles.contains(where: { $0.personID == Self.legacyPersonID && $0.id == Self.legacyProfileID }) {
            next.personID = Self.legacyPersonID
        }
        let own = profiles.filter { $0.personID == next.personID }
        guard own.allSatisfy({ Self.valid($0, personID: next.personID) }),
              Set(own.map(\.id)).count == own.count else { return false }
        guard !own.isEmpty || next.serverIdentity != nil else { return true }
        next.serverIdentity = serverIdentity
        next.profiles = own
        return commit(next)
    }

    func start(name: String) async {
        guard writable, !isBusy, record.deletion == nil, pending == nil, audio.state == .idle else { return }
        cancelCheck()
        player.stop()
        errorMessage = nil
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        recordingName = clean.isEmpty ? "My voice" : String(clean.prefix(80))
        await audio.start()
    }

    func finish() {
        guard let take = audio.finish() else { return }
        _ = accept(take, name: recordingName)
    }

    @discardableResult
    func accept(_ take: RecordedAudio, name: String) -> Bool {
        let sample = Sample(filename: take.filename, duration: take.duration)
        guard writable, !isBusy, record.deletion == nil, pending == nil, Self.valid(sample) else { return false }
        cancelCheck()
        var next = record
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.pending = Pending(sample: sample, name: clean.isEmpty ? "My voice" : String(clean.prefix(80)))
        return commit(next)
    }

    func suspend() {
        cancelCheck()
        player.stop()
        if audio.state != .idle { finish() }
        else if audio.isStarting { audio.cancel() }
    }

    @discardableResult
    func discardTake() -> Bool {
        guard !isBusy, let take = pending, canDiscard else { return false }
        cancelCheck()
        player.stop()
        var next = record
        next.pending = nil
        guard commit(next) else { return false }
        try? FileManager.default.removeItem(at: recordingURL(take.sample.filename))
        errorMessage = nil
        return true
    }

    func save(using client: LocalAudioClient, address: String, pollInterval: Duration = .seconds(2)) async {
        guard writable, !isBusy, record.deletion == nil, audio.state == .idle, var take = pending else { return }
        guard belongs(to: client) else { differentServer(); return }
        cancelCheck()
        player.stop()
        errorMessage = nil
        if take.failed { take.requestID = UUID(); take.jobID = nil; take.failed = false }
        take.attemptedUpload = true
        var pinned = record
        pinned.serverIdentity = client.serverIdentity
        pinned.serverAddress = address
        pinned.pending = take
        guard commit(pinned) else { return }
        activity = .saving
        stage = "uploading"
        defer { activity = .idle }
        do {
            var job: EnrollmentJob
            if let id = take.jobID { job = try await client.job(id: id) }
            else {
                job = try await client.enroll(fileURL: recordingURL(take.sample.filename), name: take.name,
                                              personID: record.personID, requestID: take.requestID)
                var submitted = record
                submitted.pending?.jobID = job.id
                guard commit(submitted) else { return }
            }
            while true {
                try Task.checkCancellation()
                stage = job.stage
                switch job.status {
                case "completed":
                    guard let profile = job.profile, Self.valid(profile, personID: record.personID) else {
                        throw LocalAudioClientError.invalidResponse
                    }
                    var saved = record
                    saved.profiles.removeAll { $0.id == profile.id }
                    saved.profiles.append(profile)
                    let previous = saved.sample
                    saved.sample = take.sample
                    saved.pending = nil
                    saved.updatedAt = .now
                    guard commit(saved) else { return }
                    if let previous, previous.filename != take.sample.filename {
                        try? FileManager.default.removeItem(at: recordingURL(previous.filename))
                    }
                    return
                case "failed":
                    var failed = record
                    failed.pending?.failed = true
                    guard commit(failed) else { return }
                    errorMessage = job.error?.message ?? String(memina: "This sample could not be processed\nRecord a new sample or try again")
                    return
                case "queued", "processing":
                    try await Task.sleep(for: pollInterval)
                    job = try await client.job(id: job.id)
                default: throw LocalAudioClientError.invalidResponse
                }
            }
        } catch {
            // An explicit rejection before a job exists is safe to retry or discard.
            // Lost responses, timeout/5xx and errors while polling retain the request.
            if take.jobID == nil, record.pending?.jobID == nil,
               case let LocalAudioClientError.http(status, _) = error,
               [400, 401, 403, 404, 409, 413, 415, 422, 429].contains(status) {
                var rejected = record
                rejected.pending?.failed = true
                guard commit(rejected) else { return }
            }
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    /// A background read must never own the microphone or block a local take.
    func refresh(using client: LocalAudioClient) async {
        guard writable, !isBusy, !isChecking, audio.state == .idle, !audio.isStarting else { return }
        guard belongs(to: client) else { differentServer(); return }
        if record.deletion != nil {
            await remove(using: client)
            return
        }
        let id = UUID()
        let task = Task { try await client.voiceProfiles() }
        checkID = id
        checkTask = task
        isChecking = true
        defer { if checkID == id { cancelCheck() } }
        do {
            let profiles = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
            try Task.checkCancellation()
            // Ignore a response superseded by a recording, save, delete or newer check.
            guard checkID == id, !isBusy, audio.state == .idle, !audio.isStarting else { return }
            guard reconcileRegisteredProfiles(profiles, serverIdentity: client.serverIdentity) else {
                throw LocalAudioClientError.invalidResponse
            }
            errorMessage = nil
        } catch {
            if checkID == id, !Task.isCancelled {
                errorMessage = String(memina: "Could not check your saved voice\n\(error.localizedDescription)")
            }
        }
    }

    private func cancelCheck() {
        checkID = nil
        isChecking = false
        checkTask?.cancel()
        checkTask = nil
    }

    func remove(using client: LocalAudioClient) async {
        guard writable, !isBusy, pending == nil, hasProfile || record.deletion != nil else { return }
        guard belongs(to: client) else { differentServer(); return }
        cancelCheck()
        player.stop()
        if record.deletion == nil {
            var deleting = record
            deleting.deletion = Deletion(profileIDs: record.profiles.map(\.id))
            guard commit(deleting) else { return }
        }
        guard let deletion = record.deletion else { return }
        activity = .deleting
        defer { activity = .idle }
        do {
            try await client.deleteVoiceProfiles(personID: record.personID, profileIDs: deletion.profileIDs)
            let sample = record.sample
            // The server retires deleted person IDs; a future enrollment receives a new identity.
            guard commit(Record()) else { return }
            if let sample { try? FileManager.default.removeItem(at: recordingURL(sample.filename)) }
            errorMessage = nil
        } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
    }

    private func commit(_ next: Record) -> Bool {
        guard writable else { return false }
        do {
            if let fileURL {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(next).write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            }
            record = next
            return true
        } catch {
            errorMessage = String(memina: "Could not save your voice sample\nFree some storage and try again")
            return false
        }
    }

    private func differentServer() { errorMessage = String(memina: "Reconnect to the server where you saved this voice profile") }
    private func recordingURL(_ filename: String) -> URL {
        recordingsDirectory?.appending(path: filename) ?? AudioService.recordingURL(filename: filename)
    }
    private static func valid(_ sample: Sample) -> Bool {
        sample.filename == (sample.filename as NSString).lastPathComponent && !["", ".", ".."].contains(sample.filename)
            && sample.duration.isFinite && sample.duration > 0 && sample.duration <= LocalAudioClient.maximumEnrollmentSeconds
    }
    private static func valid(_ profile: ServerVoiceProfile, personID: UUID) -> Bool {
        profile.personID == personID && profile.sampleCount > 0 && profile.speechSeconds.isFinite && profile.speechSeconds > 0
    }

    #if DEBUG
    func prepareUITestFixture(options: MeminaLaunchOptions) {
        guard fileURL == nil, options.contains(.ownVoiceSaved) || options.contains(.ownVoiceReview) else { return }
        if let source = Bundle.main.url(forResource: "voices-narrator", withExtension: "m4a"),
           let duration = (try? AVAudioPlayer(contentsOf: source))?.duration {
            let filename = "own-voice-ui-sample.m4a"
            let target = AudioService.recordingURL(filename: filename)
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: source) {
                try? data.write(to: target, options: .atomic)
                let sample = Sample(filename: filename, duration: duration)
                if options.contains(.ownVoiceReview) { record.pending = Pending(sample: sample, name: "Your voice"); return }
                record.sample = sample
            }
        }
        record.profiles = [ServerVoiceProfile(id: UUID(), personID: record.personID, name: "Your voice",
                                              modelID: "ui-fixture", sampleCount: 1, speechSeconds: 32)]
        record.updatedAt = .now
    }
    #endif
}
