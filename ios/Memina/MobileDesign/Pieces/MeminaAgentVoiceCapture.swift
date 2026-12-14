import Accelerate
import AVFoundation
import Foundation
import Observation
// The Objective-C Speech request has no Sendable annotation. Its append/endAudio
// bridge is explicitly serialized below; no request escapes back to UI state.
@preconcurrency import Speech
import Synchronization
import UIKit

/// Value-only input crosses the audio callback boundary. Speech stays on the device.
nonisolated enum MeminaAgentVoiceEvent: Sendable {
    case meter(level: Double, peak: Double, waveform: [Double])
    case transcript(String, final: Bool)
    case interrupted
    case failed(String)
}

/// The native input and an isolated test adapter share exactly the same lifecycle.
@MainActor protocol MeminaAgentVoiceInput: AnyObject {
    func requestAccess() async throws
    func start(receive: @escaping @MainActor (MeminaAgentVoiceEvent) -> Void) throws
    func pause()
    func resume() throws
    func finish()
    func cancel()
}

/// A voice message is only a composer draft. This model never submits a question.
@MainActor @Observable final class MeminaAgentVoiceCapture {
    nonisolated enum Phase: Equatable, Sendable { case idle, listening, paused, processing, failed }

    private(set) var phase: Phase = .idle
    private(set) var isStarting = false
    private(set) var transcript = ""
    private(set) var finalTranscript: String?
    private(set) var completionRevision = 0
    private(set) var level = 0.0
    private(set) var peak = 0.0
    private(set) var waveform = Array(repeating: 0.0, count: 56)
    private(set) var meterRevision = 0
    private(set) var errorMessage: String?

    @ObservationIgnored private let input: any MeminaAgentVoiceInput
    @ObservationIgnored private var generation = UUID()

    init(input: any MeminaAgentVoiceInput = MeminaOnDeviceVoiceInput()) { self.input = input }

    isolated deinit { input.cancel() }

    var isActive: Bool { isStarting || phase == .listening || phase == .paused || phase == .processing }
    /// Only unresolved dictation may be recovered into the composer. A final
    /// transcript has already crossed completionRevision and must not be added
    /// again on backgrounding, dismissal, or a later message submission.
    var recoverableTranscript: String? {
        guard finalTranscript == nil,
              phase == .listening || phase == .paused || phase == .processing || phase == .failed else { return nil }
        let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    func start() async {
        guard !isActive else { return }
        cancel()
        let ticket = generation
        isStarting = true
        defer { if ticket == generation { isStarting = false } }
        do {
            try await input.requestAccess()
            try Task.checkCancellation()
            guard ticket == generation else { return }
            try input.start { [weak self] event in
                guard let self, self.generation == ticket else { return }
                self.receive(event)
            }
            guard ticket == generation else { return }
            phase = .listening
        } catch {
            guard ticket == generation else { return }
            if error is CancellationError { cancel(); return }
            fail((error as? LocalizedError)?.errorDescription ?? String(memina: "Could not start voice input"))
        }
    }

    func pause() {
        guard phase == .listening else { return }
        input.pause()
        phase = .paused
        // Hold the exact last measured line and light, including under Reduce Motion.
    }

    func resume() {
        guard phase == .paused else { return }
        do {
            try input.resume()
            errorMessage = nil
            phase = .listening
        } catch {
            fail((error as? LocalizedError)?.errorDescription ?? String(memina: "Could not resume voice input"))
        }
    }

    func finish() {
        guard phase == .listening || phase == .paused else { return }
        phase = .processing
        input.finish()
    }

    func cancel() {
        generation = UUID()
        input.cancel()
        isStarting = false
        phase = .idle
        transcript = ""
        finalTranscript = nil
        level = 0
        peak = 0
        waveform = Array(repeating: 0, count: 56)
        errorMessage = nil
        meterRevision += 1
    }

    private func receive(_ event: MeminaAgentVoiceEvent) {
        switch event {
        case .meter(let level, let peak, let values):
            guard phase == .listening else { return }
            self.level = Self.unit(level)
            self.peak = Self.unit(peak)
            waveform = Array(values.prefix(56)).map { $0.isFinite ? min(1, max(-1, $0)) : 0 }
            if waveform.count < 56 { waveform += Array(repeating: 0, count: 56 - waveform.count) }
            meterRevision += 1
        case .transcript(let text, let final):
            guard phase == .listening || phase == .paused || phase == .processing else { return }
            transcript = text
            guard final else { return }
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { fail(String(memina: "No speech was captured\nTry again or type your question")); return }
            generation = UUID()
            input.cancel()
            phase = .idle
            level = 0
            peak = 0
            waveform = Array(repeating: 0, count: 56)
            finalTranscript = clean
            completionRevision += 1
        case .interrupted:
            guard phase == .listening else { return }
            pause()
            errorMessage = String(memina: "Voice input paused after an audio interruption")
        case .failed(let message):
            guard isActive else { return }
            fail(message)
        }
    }

    private func fail(_ message: String) {
        generation = UUID()
        input.cancel()
        isStarting = false
        phase = .failed
        level = 0
        peak = 0
        waveform = Array(repeating: 0, count: 56)
        errorMessage = message
    }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}

nonisolated private enum MeminaAgentVoiceError: LocalizedError {
    case microphoneDenied, speechDenied, unavailable, inputBusy, invalidFormat, inactive
    var errorDescription: String? {
        switch self {
        case .microphoneDenied: String(memina: "Allow microphone access in iPhone Settings")
        case .speechDenied: String(memina: "Allow speech recognition in iPhone Settings")
        case .unavailable: String(memina: "On-device speech recognition is unavailable for this language\nYou can type your question")
        case .inputBusy: String(memina: "Another recording is using the microphone")
        case .invalidFormat: String(memina: "No microphone input is available\nCheck your audio connection")
        case .inactive: String(memina: "Return to the app and try voice input again")
        }
    }
}

/// AVAudioEngine's tap is not a main-actor callback. Confine the speech request and
/// waveform to one mutex; no buffer, request or audio pointer escapes this adapter.
nonisolated private final class MeminaAgentVoiceTap: Sendable {
    struct Snapshot: Sendable {
        var level = 0.0
        var peak = 0.0
        var waveform = Array(repeating: 0.0, count: 56)
        var revision = 0
    }
    nonisolated private struct Storage {
        var request: SFSpeechAudioBufferRecognitionRequest?
        var accepting = true
        var snapshot = Snapshot()
    }
    private let storage: Mutex<Storage>
    init(request: SFSpeechAudioBufferRecognitionRequest) { storage = Mutex(Storage(request: request)) }

    func receive(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var rms: Float = 0, peak: Float = 0
        let count = Int(buffer.frameLength)
        vDSP_rmsqv(channel, 1, &rms, vDSP_Length(count))
        vDSP_maxmgv(channel, 1, &peak, vDSP_Length(count))
        func normalized(_ value: Float) -> Double {
            Double(min(1, max(0, (20 * log10(max(value, 0.000_001)) + 55) / 55)))
        }
        // Actual PCM extrema, not an oscillation invented from a running UI clock.
        // The alternating extrema preserve the measured envelope at icon scale.
        let values: [Double] = (0..<56).map { index in
            let lower = index * count / 56, upper = max(lower + 1, (index + 1) * count / 56)
            var low: Float = 0, high: Float = 0
            for offset in lower..<min(count, upper) {
                low = min(low, channel[offset]); high = max(high, channel[offset])
            }
            let value = index.isMultiple(of: 2) ? low : high
            return Double(min(1, max(-1, value * 5)))
        }
        storage.withLock { state in
            guard state.accepting else { return }
            state.request?.append(buffer)
            state.snapshot.level = normalized(rms)
            state.snapshot.peak = normalized(peak)
            state.snapshot.waveform = values
            state.snapshot.revision += 1
        }
    }

    func snapshot() -> Snapshot { storage.withLock { $0.snapshot } }
    func setAccepting(_ accepting: Bool) { storage.withLock { $0.accepting = accepting } }
    func endAudio() {
        storage.withLock { state in state.accepting = false; state.request?.endAudio() }
    }
    func discard() { storage.withLock { state in state.accepting = false; state.request = nil } }
}

/// Speech-to-text is deliberately local. The server still owns memina's agent.
@MainActor final class MeminaOnDeviceVoiceInput: MeminaAgentVoiceInput {
    private let locale: Locale
    private let sessionID = UUID()
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var tap: MeminaAgentVoiceTap?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var meterTask: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    private var interruption: NSObjectProtocol?
    private var receive: (@MainActor (MeminaAgentVoiceEvent) -> Void)?

    init(locale: Locale = .current) { self.locale = locale }

    isolated deinit { cancel() }

    func requestAccess() async throws {
        let ticket = generation
        guard await AVAudioApplication.requestRecordPermission() else { throw MeminaAgentVoiceError.microphoneDenied }
        try Task.checkCancellation()
        guard ticket == generation else { throw CancellationError() }
        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in continuation.resume(returning: status.rawValue) }
        }
        try Task.checkCancellation()
        guard ticket == generation else { throw CancellationError() }
        guard authorization == SFSpeechRecognizerAuthorizationStatus.authorized.rawValue else {
            throw MeminaAgentVoiceError.speechDenied
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while UIApplication.shared.applicationState != .active, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            guard ticket == generation else { throw CancellationError() }
        }
        guard UIApplication.shared.applicationState == .active else { throw MeminaAgentVoiceError.inactive }
    }

    func start(receive: @escaping @MainActor (MeminaAgentVoiceEvent) -> Void) throws {
        cancel()
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition,
              recognizer.isAvailable else { throw MeminaAgentVoiceError.unavailable }
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: true) else { throw MeminaAgentVoiceError.inputBusy }
        let ticket = generation
        self.receive = receive
        self.recognizer = recognizer
        do {
            try activateSession()
            let next = AVAudioEngine(), input = next.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw MeminaAgentVoiceError.invalidFormat }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            request.taskHint = .dictation
            let stream = MeminaAgentVoiceTap(request: request)
            tap = stream
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in stream.receive(buffer) }
            engine = next
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.generation == ticket else { return }
                    if let text { self.receive?(.transcript(text, final: final)) }
                    if failed, !final {
                        self.receive?(.failed(String(memina: "Voice recognition stopped\nTry again or type your question")))
                    }
                }
            }
            next.prepare()
            try next.start()
            meterTask = Task { @MainActor [weak self] in
                var previousRevision = 0
                while !Task.isCancelled {
                    let snapshot = stream.snapshot()
                    if snapshot.revision != previousRevision {
                        previousRevision = snapshot.revision
                        self?.receive?(.meter(level: snapshot.level, peak: snapshot.peak, waveform: snapshot.waveform))
                    }
                    do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                }
            }
            interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                object: nil, queue: .main) { [weak self] notification in
                    let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                        == AVAudioSession.InterruptionType.began.rawValue
                    guard began else { return }
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == ticket else { return }
                        self.receive?(.interrupted)
                    }
                }
        } catch { cancel(); throw error }
    }

    func pause() { tap?.setAccepting(false); engine?.pause() }

    func resume() throws {
        guard let engine, let tap else { throw MeminaAgentVoiceError.invalidFormat }
        try activateSession()
        tap.setAccepting(true)
        do { try engine.start() } catch { tap.setAccepting(false); throw error }
    }

    func finish() {
        tap?.endAudio()
        stopAudio()
        let ticket = generation
        finishTask?.cancel()
        finishTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            guard let self, self.generation == ticket else { return }
            self.receive?(.failed(String(memina: "Voice message could not finish\nTry again or type your question")))
        }
    }

    func cancel() {
        generation = UUID()
        receive = nil
        finishTask?.cancel(); finishTask = nil
        tap?.discard()
        stopAudio()
        recognition?.cancel(); recognition = nil
        recognizer = nil
        tap = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
    }

    private func stopAudio() {
        meterTask?.cancel(); meterTask = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        AudioSessionOwnership.shared.release(sessionID)
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        if let mic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try session.setPreferredInput(mic)
        }
    }
}
