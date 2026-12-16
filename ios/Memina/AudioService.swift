import AVFoundation
import Foundation
import Observation
import UIKit

/// A recorder clock must advance; UI time never substitutes for missing audio.
struct AudioCaptureProgress {
    private var lastTime: TimeInterval = 0
    private var lastAdvance: TimeInterval = 0

    mutating func reset(elapsed: TimeInterval, now: TimeInterval) {
        lastTime = elapsed
        lastAdvance = now
    }

    mutating func isStalled(elapsed: TimeInterval, now: TimeInterval) -> Bool {
        if elapsed.isFinite, elapsed > lastTime {
            lastTime = elapsed
            lastAdvance = now
        }
        return now - lastAdvance >= 2
    }
}

enum AudioCaptureSource: Equatable, Sendable {
    case phone, band
    var eventName: String { self == .band ? "band" : "iphone" }
    /// The name the interface shows for the microphone in use.
    var title: String { self == .band ? "Memina band" : "iPhone" }
}

nonisolated struct RecordedAudio: Sendable, Equatable {
    let filename: String
    let duration: TimeInterval
}

/// Share of band packets that arrived over the last few seconds, shown as signal bars.
struct BandLinkQuality {
    private var samples: [(time: TimeInterval, received: Int, lost: Int)] = []
    static let window: TimeInterval = 3

    mutating func record(received: Int, lost: Int, at time: TimeInterval) {
        samples.append((time, received, lost))
        if samples.count > 256 || (samples.first.map { time - $0.time > Self.window } ?? false) {
            samples.removeAll { time - $0.time > Self.window }
            // A burst of buffered packets must not make every later reading slower.
            if samples.count > 256 { samples.removeFirst(samples.count - 256) }
        }
    }

    mutating func reset() { samples = [] }

    /// 0 means no recent audio, 3 means every packet arrived.
    func bars(at time: TimeInterval) -> Int {
        let recent = samples.filter { time - $0.time <= Self.window }
        let received = recent.reduce(0) { $0 + $1.received }, lost = recent.reduce(0) { $0 + $1.lost }
        guard received > 0 else { return 0 }
        let loss = Double(lost) / Double(received + lost)
        return loss == 0 ? 3 : loss < 0.05 ? 2 : 1
    }
}

/// Keeps the app running while a take is saved, also when the iPhone was just locked.
@MainActor
final class BackgroundTaskAssertion {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init(_ name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

/// One owner controls the process-wide audio session at a time
@MainActor
final class AudioSessionOwnership {
    static let shared = AudioSessionOwnership()
    private var owner: UUID?
    private var isRecording = false
    private var stopPreviousPlayback: (() -> Void)?

    func acquire(_ id: UUID, recording: Bool, stopPlayback: (() -> Void)? = nil) -> Bool {
        if owner == id { return true }
        guard !isRecording else { return false }
        stopPreviousPlayback?()
        owner = id
        isRecording = recording
        stopPreviousPlayback = stopPlayback
        return true
    }

    func release(_ id: UUID) {
        guard owner == id else { return }
        owner = nil
        isRecording = false
        stopPreviousPlayback = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

@MainActor @Observable
final class AudioService: NSObject, AVAudioRecorderDelegate {
    enum State { case idle, recording, paused }

    private(set) var state: State = .idle
    private(set) var elapsed: TimeInterval = 0
    private(set) var level: Double = 0
    private(set) var peakLevel: Double = 0
    private(set) var meterRevision = 0
    private(set) var isStarting = false
    /// The take is being written to its final file.
    private(set) var isFinishing = false
    var errorMessage: String?
    /// Chosen before start; the band streams over Bluetooth and is saved as 16 kHz WAV.
    var source: AudioCaptureSource = .phone
    private(set) var recordingSource: AudioCaptureSource = .phone
    /// Where the band link stands, for staged connect text and the device screen.
    private(set) var bandPhase: BandAudioLink.Phase = .idle
    /// The reason the band could not start or continue, cleared by the next attempt.
    private(set) var bandFailure: BandAudioLink.Failure?
    /// Resume was tapped and the band is reconnecting; the take stays paused until audio flows.
    private(set) var isResuming = false
    /// Packets of this take that never arrived and became silence.
    private(set) var bandLostPackets = 0
    /// 0 to 3, from the share of recent band packets that arrived.
    private(set) var bandSignalBars = 0

    /// The take stops itself here; the capture model saves it.
    @ObservationIgnored var maximumDuration: TimeInterval = .infinity
    @ObservationIgnored var onLimitReached: (() -> Void)?
    /// Written next to a band take so a later launch can return it to the right journal.
    @ObservationIgnored var bandMarker: BandRecorder.Marker?
    @ObservationIgnored var makeBandTransport: () -> any BandTransport = { CoreBluetoothBandTransport() }
    @ObservationIgnored var bandTimeouts = BandAudioLink.Timeouts()
    /// Where new takes are written. Nil uses the app's Recordings folder; tests use their own.
    @ObservationIgnored var recordingsFolder: URL?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var currentURL: URL?
    @ObservationIgnored private var meterTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var startGeneration = UUID()
    @ObservationIgnored private var encodingFailed = false
    @ObservationIgnored private var pausedByInterruption = false
    @ObservationIgnored private var limitReported = false
    @ObservationIgnored private var progress = AudioCaptureProgress()
    @ObservationIgnored private let sessionID = UUID()
    @ObservationIgnored private var band: BandAudioLink?
    @ObservationIgnored private var bandRecorder: BandRecorder?
    @ObservationIgnored private var bandAccepting = false
    @ObservationIgnored private var bandStart: CheckedContinuation<BandAudioLink.Failure?, Never>?
    @ObservationIgnored private var linkQuality = BandLinkQuality()
    /// Runs each time the band holds a connection to this iPhone.
    @ObservationIgnored var onBandConnected: (() -> Void)?

    /// The band as the device screen shows it. The band does not report its battery yet.
    var bandStatus: MeminaBandStatus { MeminaBandStatus(batteryPercent: nil, connected: bandPhase.isConnected) }

    /// The take was paused by the person, not by an interruption that may still end.
    var isPausedByUser: Bool { state == .paused && !pausedByInterruption && !isResuming }

    override init() {
        super.init()
        #if DEBUG
        if SimulatedBandTransport.isRequested { makeBandTransport = { SimulatedBandTransport() } }
        #endif
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let began = (info?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            let resumes = options.contains(.shouldResume)
            Task { @MainActor [weak self] in self?.handleInterruption(began: began, shouldResume: resumes) }
        })
    }

    isolated deinit {
        meterTask?.cancel()
        recorder?.stop()
        band?.disconnect()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        AudioSessionOwnership.shared.release(sessionID)
    }

    /// Playback can read a bundled example; recording and deletion always use user storage.
    static func playbackURL(filename: String) -> URL {
        MeminaDemoTalkAudio.bundledURL(filename: filename) ?? recordingURL(filename: filename)
    }

    static func recordingURL(filename: String) -> URL {
        #if DEBUG
        if let root = MeminaLaunchOptions.current.developerLiveRoot {
            return root.appending(path: "audio")
                .appending(path: (filename as NSString).lastPathComponent, directoryHint: .notDirectory)
        }
        #endif
        return URL.applicationSupportDirectory
            .appending(path: "Recordings", directoryHint: .isDirectory)
            .appending(path: (filename as NSString).lastPathComponent, directoryHint: .notDirectory)
    }

    static var recordingsDirectory: URL { recordingURL(filename: "probe").deletingLastPathComponent() }

    private func fileURL(_ filename: String) -> URL {
        recordingsFolder?.appending(path: filename, directoryHint: .notDirectory) ?? Self.recordingURL(filename: filename)
    }

    func start() async {
        guard state == .idle, !isStarting, !isFinishing else { return }
        errorMessage = nil
        isStarting = true
        let generation = UUID()
        startGeneration = generation
        defer { if startGeneration == generation { isStarting = false } }
        limitReported = false
        pausedByInterruption = false
        if source == .band { await startBand(generation); return }

        let allowed = await AVAudioApplication.requestRecordPermission()
        guard startGeneration == generation, !Task.isCancelled else { return }
        guard allowed else {
            errorMessage = String(memina: "Allow microphone access in iPhone Settings")
            logFailure()
            return
        }
        // The permission callback can arrive while its system sheet is still closing.
        // Opening the audio device there can leave a zero-length, paused recorder.
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while UIApplication.shared.applicationState != .active, ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            guard startGeneration == generation else { return }
        }
        guard startGeneration == generation, !Task.isCancelled else { return }
        guard UIApplication.shared.applicationState == .active else {
            errorMessage = String(memina: "Return to the app and try recording again")
            return
        }
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: true) else {
            errorMessage = String(memina: "Another recording is using the microphone")
            return
        }

        let url = fileURL(UUID().uuidString + ".m4a")
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try activateRecordingSession()
            let next = try makeRecorder(at: url)
            guard next.record() else {
                throw CocoaError(.fileWriteUnknown)
            }
            recorder = next
            currentURL = url
            recordingSource = .phone
            encodingFailed = false
            elapsed = 0
            level = 0
            peakLevel = 0
            state = .recording
            beginMetering()
            logRecording("recording_started", "Recording started")
        } catch {
            try? FileManager.default.removeItem(at: url)
            AudioSessionOwnership.shared.release(sessionID)
            errorMessage = String(memina: "Could not start recording\nCheck storage and microphone access")
            logFailure()
        }
    }

    func pause() {
        pausedByInterruption = false
        if recordingSource == .band, state == .recording { pauseBand(); return }
        guard state == .recording, let recorder else { return }
        elapsed = max(elapsed, recorder.currentTime)
        recorder.pause()
        state = .paused
        level = 0
        peakLevel = 0
        meterTask?.cancel()
        meterTask = nil
        logRecording("recording_paused", "Recording paused")
    }

    func resume() {
        pausedByInterruption = false
        if recordingSource == .band, state == .paused { resumeBand(); return }
        guard state == .paused, var recorder, !encodingFailed else { return }
        do {
            try activateRecordingSession()
            if elapsed == 0, recorder.currentTime == 0, let currentURL {
                // Recover a device that never began capturing, without replacing any recorded audio.
                recorder.delegate = nil
                recorder.stop()
                recorder = try makeRecorder(at: currentURL)
                self.recorder = recorder
            }
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            errorMessage = nil
            state = .recording
            beginMetering()
            logRecording("recording_resumed", "Recording resumed")
        } catch {
            errorMessage = String(memina: "Could not resume recording\nKeep the audio already recorded")
            logFailure()
        }
    }

    /// Saves the take. A band take is finalized off the main thread. Both run inside a background
    /// task, so locking the iPhone at that moment does not lose the end of the take.
    func finishRecording() async -> RecordedAudio? {
        guard state != .idle, !isFinishing else { return nil }
        isFinishing = true
        let assertion = BackgroundTaskAssertion("memina.finish-recording")
        defer { assertion.end(); isFinishing = false }
        if recordingSource == .band {
            guard let recorder = detachBand() else { return completeBand(nil) }
            return completeBand(await Self.finalize(recorder))
        }
        return finish()
    }

    /// Synchronous save, for voice samples and other short phone takes.
    func finish() -> RecordedAudio? {
        if recordingSource == .band, state != .idle {
            guard let recorder = detachBand() else { return completeBand(nil) }
            return completeBand(Result { try recorder.finish() })
        }
        guard let recorder, let url = currentURL else { return nil }
        elapsed = max(elapsed, recorder.currentTime)
        recorder.delegate = nil
        recorder.stop()
        meterTask?.cancel()
        meterTask = nil
        self.recorder = nil
        currentURL = nil
        state = .idle
        level = 0
        peakLevel = 0
        pausedByInterruption = false
        AudioSessionOwnership.shared.release(sessionID)
        // Opening the finalized container catches missing, empty and corrupt files
        do {
            let verification = try AVAudioPlayer(contentsOf: url)
            guard verification.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
            elapsed = verification.duration
            // An encoder error after audio was written still leaves a playable take; keep it.
            errorMessage = encodingFailed ? String(memina: "Part of the recording could not be saved\nThe audio before that is kept") : nil
            logFinished(url: url, duration: verification.duration, source: .phone)
            return RecordedAudio(filename: url.lastPathComponent, duration: verification.duration)
        } catch {
            // Nothing playable was written, so removing the empty file loses no audio.
            try? FileManager.default.removeItem(at: url)
            errorMessage = String(memina: "Could not save audio\nCheck available storage on your iPhone")
            logFailure(source: .phone)
            return nil
        }
    }

    func cancel() {
        startGeneration = UUID()
        isStarting = false
        isResuming = false
        bandStart?.resume(returning: nil); bandStart = nil
        band?.disconnect(); band = nil
        bandRecorder?.discard(); bandRecorder = nil
        bandAccepting = false
        resetBandIndicators()
        meterTask?.cancel()
        meterTask = nil
        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil
        if let currentURL { try? FileManager.default.removeItem(at: currentURL) }
        currentURL = nil
        state = .idle
        recordingSource = .phone
        elapsed = 0
        level = 0
        peakLevel = 0
        errorMessage = nil
        pausedByInterruption = false
        AudioSessionOwnership.shared.release(sessionID)
    }

    /// A call, Siri or an alarm takes the microphone. The take pauses and continues by itself when
    /// iOS allows it; the audio recorded so far stays in the file either way.
    func handleInterruption(began: Bool, shouldResume: Bool) {
        guard recordingSource == .phone else { return }
        if began {
            guard state == .recording else { return }
            pause()
            pausedByInterruption = true
            errorMessage = String(memina: "Recording paused by an interruption\nIt continues on its own when that ends")
            MeminaClientEvents.shared.record(.recording, "recording_interrupted", level: .warning, "Recording paused by an audio interruption",
                                             details: ["source": .text(recordingSource.eventName), "duration_s": .number(elapsed.rounded())])
        } else {
            guard pausedByInterruption, state == .paused else { return }
            pausedByInterruption = false
            if shouldResume { resume() }
            if state == .paused { errorMessage = String(memina: "Recording paused after an interruption\nTap Resume to continue") }
        }
    }

    private func beginMetering() {
        meterTask?.cancel()
        progress.reset(elapsed: elapsed, now: ProcessInfo.processInfo.systemUptime)
        meterTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.sample()
                do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
            }
        }
    }

    private func sample() {
        if recordingSource == .band { sampleBand(); return }
        guard state == .recording, let recorder else { return }
        let currentTime = recorder.currentTime
        if progress.isStalled(elapsed: currentTime, now: ProcessInfo.processInfo.systemUptime) {
            pause()
            errorMessage = String(memina: "The microphone stopped\nTap Resume to try again")
            logFailure()
            return
        }
        elapsed = max(elapsed, currentTime)
        recorder.updateMeters()
        let decibels = Double(recorder.averagePower(forChannel: 0))
        level = min(1, max(0, (decibels + 55) / 55))
        let peak = Double(recorder.peakPower(forChannel: 0))
        peakLevel = min(1, max(0, (peak + 55) / 55))
        meterRevision += 1
        checkLimit()
    }

    private func checkLimit() {
        guard state == .recording, !limitReported, elapsed >= maximumDuration else { return }
        limitReported = true
        MeminaClientEvents.shared.record(.recording, "recording_limit_reached", "Recording reached the time limit",
                                         details: ["source": .text(recordingSource.eventName), "duration_s": .number(elapsed.rounded())])
        onLimitReached?()
    }

    private func activateRecordingSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
    }

    private func makeRecorder(at url: URL) throws -> AVAudioRecorder {
        let next = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ])
        next.isMeteringEnabled = true
        next.delegate = self
        guard next.prepareToRecord() else { throw CocoaError(.fileWriteUnknown) }
        return next
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let identity = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, let current = self.recorder, ObjectIdentifier(current) == identity else { return }
            self.pause()
            self.encodingFailed = true
            self.errorMessage = String(memina: "Recording stopped because the audio could not be saved")
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let identity = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, let current = self.recorder, ObjectIdentifier(current) == identity,
                  !flag || !current.isRecording else { return }
            self.pause()
            if !flag {
                self.encodingFailed = true
                self.errorMessage = String(memina: "Recording stopped because the audio could not be saved")
            }
        }
    }
}

// MARK: - memina band over Bluetooth

extension AudioService {
    private func makeLink() -> BandAudioLink {
        let link = BandAudioLink(transport: makeBandTransport(), timeouts: bandTimeouts)
        link.onPacket = { [weak self] packet in self?.receiveBand(packet) }
        link.onStreaming = { [weak self] in self?.bandStreaming() }
        link.onFailure = { [weak self] failure in self?.bandFailed(failure) }
        link.onPhase = { [weak self] phase in
            self?.bandPhase = phase
            if phase.isConnected { self?.onBandConnected?() }
        }
        return link
    }

    private func startBand(_ generation: UUID) async {
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: true) else {
            errorMessage = String(memina: "Another recording is using the microphone")
            return
        }
        bandFailure = nil
        resetBandIndicators()
        // The file exists before the stream starts, so no early packet waits in memory.
        let recorder: BandRecorder
        do {
            recorder = try BandRecorder(url: fileURL(UUID().uuidString + ".wav"), marker: bandMarker)
        } catch {
            AudioSessionOwnership.shared.release(sessionID)
            errorMessage = String(memina: "Could not start recording\nCheck available storage on your iPhone")
            logFailure(source: .band)
            return
        }
        bandRecorder = recorder
        let link = band ?? makeLink()
        band = link
        let failure = await withCheckedContinuation { continuation in
            bandStart = continuation
            link.startStreaming()
        }
        // cancel() already released everything for a start the person stopped.
        guard startGeneration == generation else { return }
        if let failure {
            bandAccepting = false
            link.disconnect(); band = nil
            recorder.discard(); bandRecorder = nil
            AudioSessionOwnership.shared.release(sessionID)
            bandFailure = failure
            errorMessage = failure.message
            logFailure(source: .band)
            return
        }
        recordingSource = .band
        elapsed = recorder.duration; level = 0; peakLevel = 0
        state = .recording
        beginMetering()
        logRecording("recording_started", "Recording started")
    }

    private func bandStreaming() {
        bandAccepting = true
        progress.reset(elapsed: elapsed, now: ProcessInfo.processInfo.systemUptime)
        if let bandStart { bandStart.resume(returning: nil); self.bandStart = nil; return }
        guard isResuming, state == .paused else { return }
        isResuming = false
        errorMessage = nil
        state = .recording
        beginMetering()
        logRecording("recording_resumed", "Recording resumed")
    }

    private func bandFailed(_ failure: BandAudioLink.Failure) {
        if let bandStart { bandStart.resume(returning: failure); self.bandStart = nil; return }
        guard recordingSource == .band, state != .idle else { return }
        bandFailure = failure
        let kept = failure == .disconnected ? failure.message : failure.message + "\n" + String(memina: "The audio so far is kept")
        if isResuming {
            isResuming = false
            errorMessage = kept
            logFailure(source: .band)
            return
        }
        // A band that drops while paused is reconnected by Resume.
        guard state == .recording else { return }
        pauseBand()
        errorMessage = kept
        logFailure(source: .band)
    }

    private func receiveBand(_ packet: Data) {
        guard bandAccepting, let recorder = bandRecorder, let decoded = BandAudioFormat.decode(packet) else { return }
        let lostBefore = recorder.lostPackets
        let accepted: Bool
        do {
            accepted = try recorder.append(sequence: decoded.sequence, samples: decoded.samples)
        } catch {
            pauseBand()
            errorMessage = String(memina: "Recording paused because the audio could not be saved\nFree some storage, then tap Resume")
            logFailure(source: .band)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        linkQuality.record(received: accepted ? 1 : 0, lost: recorder.lostPackets - lostBefore, at: now)
        updateBandIndicators(now: now)
        guard accepted else { return }
        elapsed = recorder.duration
        if !decoded.samples.isEmpty {
            var sum = 0.0, peak = 0.0
            for sample in decoded.samples {
                let value = Double(sample) / 32_768
                sum += value * value
                peak = max(peak, abs(value))
            }
            let rms = (sum / Double(decoded.samples.count)).squareRoot()
            level = min(1, max(0, (20 * log10(max(rms, 1e-6)) + 55) / 55))
            peakLevel = min(1, max(0, (20 * log10(max(peak, 1e-6)) + 55) / 55))
            meterRevision += 1
        }
        checkLimit()
    }

    private func sampleBand() {
        guard state == .recording, bandAccepting else { return }
        let now = ProcessInfo.processInfo.systemUptime
        updateBandIndicators(now: now)
        if progress.isStalled(elapsed: elapsed, now: now) {
            pauseBand()
            errorMessage = String(memina: "Memina band stopped sending audio\nTap Resume to try again")
            MeminaClientEvents.shared.record(.recording, "band_audio_stalled", level: .warning,
                                             "memina band stopped sending audio",
                                             details: ["duration_s": .number(elapsed.rounded())])
        }
    }

    private func updateBandIndicators(now: TimeInterval) {
        let lost = bandRecorder?.lostPackets ?? 0
        if lost != bandLostPackets { bandLostPackets = lost }
        let bars = linkQuality.bars(at: now)
        if bars != bandSignalBars { bandSignalBars = bars }
    }

    private func resetBandIndicators() {
        linkQuality.reset()
        if bandLostPackets != 0 { bandLostPackets = 0 }
        if bandSignalBars != 0 { bandSignalBars = 0 }
    }

    private func pauseBand() {
        bandAccepting = false
        isResuming = false
        band?.stopStreaming(lostPackets: bandRecorder?.segmentLostPackets ?? 0)
        do { try bandRecorder?.closeSegment() } catch {
            errorMessage = String(memina: "Part of the recording could not be saved\nFree some storage on your iPhone")
        }
        elapsed = bandRecorder?.duration ?? elapsed
        state = .paused
        level = 0; peakLevel = 0
        if bandSignalBars != 0 { bandSignalBars = 0 }
        meterTask?.cancel(); meterTask = nil
        logRecording("recording_paused", "Recording paused")
    }

    private func resumeBand() {
        guard !isResuming else { return }
        errorMessage = nil
        bandFailure = nil
        isResuming = true
        let link = band ?? makeLink()
        band = link
        link.startStreaming()
    }

    /// Stops reconnecting after Resume. The take stays paused with all its audio.
    func cancelResume() {
        guard isResuming else { return }
        isResuming = false
        band?.stopStreaming()
    }

    /// Takes the recorder away from the link and the meters before the file is finalized.
    private func detachBand() -> BandRecorder? {
        bandAccepting = false
        isResuming = false
        let recorder = bandRecorder
        band?.disconnect(lostPackets: recorder?.segmentLostPackets ?? 0); band = nil
        bandRecorder = nil
        meterTask?.cancel(); meterTask = nil
        return recorder
    }

    @concurrent
    private nonisolated static func finalize(_ recorder: BandRecorder) async -> Result<RecordedAudio, any Error> {
        Result { try recorder.finish() }
    }

    private func completeBand(_ result: Result<RecordedAudio, any Error>?) -> RecordedAudio? {
        let lostPackets = bandLostPackets
        state = .idle
        level = 0; peakLevel = 0
        recordingSource = .phone
        resetBandIndicators()
        AudioSessionOwnership.shared.release(sessionID)
        switch result {
        case .success(let audio) where audio.duration > 0:
            elapsed = audio.duration
            errorMessage = nil
            logFinished(url: fileURL(audio.filename), duration: audio.duration, source: .band, lostPackets: lostPackets)
            return audio
        case .success(let audio):
            try? FileManager.default.removeItem(at: fileURL(audio.filename))
            errorMessage = String(memina: "No audio arrived from Memina band")
        case .failure:
            // The file and its marker stay on disk; the next launch returns the take.
            errorMessage = String(memina: "Could not finish saving the audio\nMemina returns it the next time it opens")
        case nil:
            errorMessage = String(memina: "No audio arrived from Memina band")
        }
        logFailure(source: .band)
        return nil
    }

    /// After a relaunch returned an unfinished band take, lets the band stop streaming.
    func releaseRestoredBand() {
        guard band == nil, state == .idle, !isStarting else { return }
        let link = makeLink()
        band = link
        link.releaseRestoredBand()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.band === link, self.state == .idle, !self.isStarting else { return }
            self.band = nil
        }
    }

    // MARK: Client events for the server log viewer

    private func logRecording(_ event: String, _ message: String) {
        MeminaClientEvents.shared.record(.recording, event, message,
                                         details: ["source": .text(recordingSource.eventName), "duration_s": .number(elapsed.rounded())])
    }

    private func logFailure(source: AudioCaptureSource? = nil) {
        let reason = (errorMessage ?? "Recording failed").replacingOccurrences(of: "\n", with: ". ")
        MeminaClientEvents.shared.record(.recording, "recording_failed", level: .error, reason,
                                         details: ["source": .text((source ?? self.source).eventName)])
    }

    private func logFinished(url: URL, duration: TimeInterval, source: AudioCaptureSource, lostPackets: Int? = nil) {
        var details: [String: ClientEvent.Value] = ["source": .text(source.eventName), "duration_s": .number((duration * 10).rounded() / 10)]
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { details["bytes"] = .number(Double(size)) }
        if let lostPackets { details["lost_packets"] = .number(Double(lostPackets)) }
        MeminaClientEvents.shared.record(.recording, "recording_finished", "Recording finished", details: details)
    }
}
