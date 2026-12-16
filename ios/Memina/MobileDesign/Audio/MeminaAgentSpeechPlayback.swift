import Accelerate
import AVFoundation
import Foundation
import NaturalLanguage
import Observation
import Synchronization

nonisolated enum MeminaAgentSpeechEvent: Sendable {
    case started
    case meter(level: Double, waveform: [Double])
    case finished
    case interrupted
    case failed(String)
}

@MainActor protocol MeminaAgentSpeechOutput: AnyObject {
    func start(_ text: String, receive: @escaping @MainActor (MeminaAgentSpeechEvent) -> Void) throws
    func pause()
    func resume() throws
    func stop()
    /// The share of the reply's audio already heard, once its whole length is known.
    func playedFraction() -> Double?
}

extension MeminaAgentSpeechOutput {
    func playedFraction() -> Double? { nil }
}

/// Explicit Read reply playback. Metered PCM and finite drain determine its state,
/// never a text-length timer, synthetic sine wave or assumed backend speech.
@MainActor @Observable final class MeminaAgentSpeechPlayback {
    enum Phase: Equatable { case idle, preparing, speaking, paused, failed }
    private(set) var phase: Phase = .idle
    private(set) var level = 0.0
    private(set) var waveform = Array(repeating: 0.0, count: 56)
    private(set) var meterRevision = 0
    private(set) var errorMessage: String?
    private(set) var text: String?
    @ObservationIgnored private let output: any MeminaAgentSpeechOutput
    @ObservationIgnored private var generation = UUID()

    init(output: any MeminaAgentSpeechOutput = MeminaNativeSpeechOutput()) { self.output = output }
    isolated deinit { output.stop() }
    var isActive: Bool { phase == .preparing || phase == .speaking || phase == .paused }
    /// How much of the reply has been heard, 0...1, from the audio actually played; nil until known.
    func heardFraction() -> Double? { isActive ? output.playedFraction() : nil }

    func speak(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        stop()
        guard clean.count <= 8_000 else { fail(String(memina: "This reply is too long to read aloud")); return }
        let ticket = generation
        self.text = clean
        phase = .preparing
        do {
            try output.start(clean) { [weak self] event in
                guard let self, self.generation == ticket else { return }
                self.receive(event)
            }
        } catch { fail((error as? LocalizedError)?.errorDescription ?? String(memina: "Could not start speech playback")) }
    }

    func pause() {
        guard phase == .speaking else { return }
        output.pause()
        phase = .paused
    }
    func resume() {
        guard phase == .paused else { return }
        do { try output.resume(); phase = .speaking } catch {
            fail((error as? LocalizedError)?.errorDescription ?? String(memina: "Could not resume speech playback"))
        }
    }
    /// An inactive scene must never let a delayed first synthesis buffer begin
    /// playback. Already audible speech pauses while preserving the last meter.
    func suspendForInactiveScene() {
        switch phase {
        case .preparing: stop()
        case .speaking: pause()
        case .idle, .paused, .failed: break
        }
    }
    func stop() {
        generation = UUID()
        output.stop()
        phase = .idle
        level = 0
        waveform = Array(repeating: 0, count: 56)
        errorMessage = nil
        text = nil
        meterRevision += 1
    }

    private func receive(_ event: MeminaAgentSpeechEvent) {
        switch event {
        case .started:
            guard phase == .preparing else { return }
            phase = .speaking
        case .meter(let level, let values):
            guard phase == .speaking else { return }
            self.level = level.isFinite ? min(1, max(0, level)) : 0
            waveform = Array(values.prefix(56)).map { $0.isFinite ? min(1, max(-1, $0)) : 0 }
            if waveform.count < 56 { waveform += Array(repeating: 0, count: 56 - waveform.count) }
            meterRevision += 1
        case .finished, .interrupted: stop()
        case .failed(let message): fail(message)
        }
    }
    private func fail(_ message: String) {
        generation = UUID()
        output.stop()
        phase = .failed
        level = 0
        waveform = Array(repeating: 0, count: 56)
        errorMessage = message
    }
}

nonisolated private enum MeminaAgentSpeechError: LocalizedError {
    case recording, voice, format, duration
    var errorDescription: String? {
        switch self {
        case .recording: String(memina: "Stop recording before reading a reply aloud")
        case .voice: String(memina: "Speech playback is unavailable for this language")
        case .format: String(memina: "The speech audio could not be played")
        case .duration: String(memina: "This reply is too long to read aloud")
        }
    }
}

/// Copy the synthesis buffer into value-only PCM at the callback boundary. The
/// sequence stamp preserves order even if MainActor tasks arrive out of order.
nonisolated private final class MeminaSpeechPackets: Sendable {
    struct Packet: Sendable {
        enum Content: Sendable { case audio(sampleRate: Double, channels: [[Float]]), end, invalid }
        let index: Int
        let content: Content
    }
    private let nextIndex = Mutex(0)
    func packet(_ audio: AVAudioBuffer) -> Packet {
        let index = nextIndex.withLock { value in defer { value += 1 }; return value }
        guard let buffer = audio as? AVAudioPCMBuffer else { return Packet(index: index, content: .invalid) }
        guard buffer.frameLength > 0 else { return Packet(index: index, content: .end) }
        let count = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard count <= 262_144, (1...8).contains(channels), buffer.format.sampleRate > 0 else {
            return Packet(index: index, content: .invalid)
        }
        let interleaved = buffer.format.isInterleaved
        let values: [[Float]] = (0..<channels).map { channel in
            (0..<count).map { frame in
                let index = interleaved ? frame * channels + channel : frame
                let lane = interleaved ? 0 : channel
                switch buffer.format.commonFormat {
                case .pcmFormatFloat32: return buffer.floatChannelData?[lane][index] ?? 0
                case .pcmFormatFloat64:
                    let list = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
                    guard let pointer = list[lane].mData?.assumingMemoryBound(to: Double.self) else { return 0 }
                    return Float(pointer[index])
                case .pcmFormatInt16: return Float(buffer.int16ChannelData?[lane][index] ?? 0) / 32_768
                case .pcmFormatInt32: return Float(buffer.int32ChannelData?[lane][index] ?? 0) / 2_147_483_648
                default: return 0
                }
            }
        }
        guard buffer.format.commonFormat != .otherFormat else { return Packet(index: index, content: .invalid) }
        return Packet(index: index, content: .audio(sampleRate: buffer.format.sampleRate, channels: values))
    }
}

/// This meter receives the mixer output that is actually going to the speaker.
nonisolated private final class MeminaAgentSpeechMeter: Sendable {
    struct Sample: Sendable { var level = 0.0; var waveform = Array(repeating: 0.0, count: 56); var revision = 0 }
    private let storage = Mutex(Sample())
    func receive(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        var rms: Float = 0
        vDSP_rmsqv(channel, 1, &rms, vDSP_Length(count))
        let values = (0..<56).map { index -> Double in
            let lower = index * count / 56, upper = max(lower + 1, (index + 1) * count / 56)
            var low: Float = 0, high: Float = 0
            for offset in lower..<min(count, upper) { low = min(low, channel[offset]); high = max(high, channel[offset]) }
            return Double(min(1, max(-1, (index.isMultiple(of: 2) ? low : high) * 5)))
        }
        storage.withLock { state in
            state.level = Double(min(1, max(0, (20 * log10(max(rms, 0.000_001)) + 55) / 55)))
            state.waveform = values
            state.revision += 1
        }
    }
    func sample() -> Sample { storage.withLock { $0 } }
}

@MainActor final class MeminaNativeSpeechOutput: MeminaAgentSpeechOutput {
    private let sessionID = UUID()
    private var generation = UUID()
    private var synthesizer: AVSpeechSynthesizer?
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var meter: MeminaAgentSpeechMeter?
    private var meterTask: Task<Void, Never>?
    private var readinessTask: Task<Void, Never>?
    private var interruption: NSObjectProtocol?
    private var receive: (@MainActor (MeminaAgentSpeechEvent) -> Void)?
    private var packets: [Int: MeminaSpeechPackets.Packet] = [:]
    private var expectedPacket = 0
    private var pendingBuffers = 0
    private var scheduledSeconds = 0.0
    private var synthesisFinished = false
    private var started = false
    private var paused = false
    private var heard = 0.0

    isolated deinit { stop() }

    /// Read from the player's own clock against the length synthesis produced, so buffering and
    /// pauses stay honest. A paused player keeps the last position.
    func playedFraction() -> Double? {
        guard started, synthesisFinished, scheduledSeconds > 0, let format else { return nil }
        if !paused, let player, let now = player.lastRenderTime, let time = player.playerTime(forNodeTime: now) {
            heard = min(1, max(0, Double(time.sampleTime) / format.sampleRate / scheduledSeconds))
        }
        return heard
    }

    func start(_ text: String, receive: @escaping @MainActor (MeminaAgentSpeechEvent) -> Void) throws {
        stop()
        let detector = NLLanguageRecognizer()
        detector.processString(text)
        let language = detector.dominantLanguage?.rawValue ?? Locale.current.identifier
        guard let voice = AVSpeechSynthesisVoice(language: language) else { throw MeminaAgentSpeechError.voice }
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: false, stopPlayback: { [weak self] in
            self?.terminate(.interrupted)
        }) else { throw MeminaAgentSpeechError.recording }
        self.receive = receive
        let ticket = generation, packets = MeminaSpeechPackets()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        let writer = AVSpeechSynthesizer()
        synthesizer = writer
        writer.write(utterance) { [weak self] audio in
            let packet = packets.packet(audio)
            Task { @MainActor [weak self] in
                guard let self, self.generation == ticket else { return }
                self.accept(packet, ticket: ticket)
            }
        }
        readinessTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard let self, self.generation == ticket, !self.started else { return }
            self.terminate(.failed(String(memina: "Speech audio was not available\nTry again or read the reply")))
        }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] notification in
                let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    == AVAudioSession.InterruptionType.began.rawValue
                guard began else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.generation == ticket else { return }
                    self.terminate(.interrupted)
                }
            }
    }

    private func accept(_ packet: MeminaSpeechPackets.Packet, ticket: UUID) {
        packets[packet.index] = packet
        while let next = packets.removeValue(forKey: expectedPacket), generation == ticket {
            expectedPacket += 1
            do {
                switch next.content {
                case .invalid: throw MeminaAgentSpeechError.format
                case .end:
                    synthesisFinished = true
                    if !started { throw MeminaAgentSpeechError.voice }
                    finishIfDrained()
                case .audio(let sampleRate, let channels):
                    guard !synthesisFinished, let count = channels.first?.count, count > 0 else {
                        throw MeminaAgentSpeechError.format
                    }
                    scheduledSeconds += Double(count) / sampleRate
                    guard scheduledSeconds <= 600 else { throw MeminaAgentSpeechError.duration }
                    if engine == nil { try prepareEngine(sampleRate: sampleRate, channels: channels.count) }
                    guard let format, let player, format.sampleRate == sampleRate,
                          Int(format.channelCount) == channels.count,
                          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                          let lanes = buffer.floatChannelData else { throw MeminaAgentSpeechError.format }
                    buffer.frameLength = AVAudioFrameCount(count)
                    for channel in channels.indices {
                        guard channels[channel].count == count else { throw MeminaAgentSpeechError.format }
                        for frame in 0..<count { lanes[channel][frame] = channels[channel][frame] }
                    }
                    pendingBuffers += 1
                    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == ticket else { return }
                            self.pendingBuffers = max(0, self.pendingBuffers - 1)
                            self.finishIfDrained()
                        }
                    }
                    if !started {
                        started = true
                        readinessTask?.cancel(); readinessTask = nil
                        player.play()
                        beginMetering()
                        receive?(.started)
                    }
                }
            } catch {
                terminate(.failed((error as? LocalizedError)?.errorDescription ?? String(memina: "The speech audio could not be played")))
                return
            }
        }
    }

    private func prepareEngine(sampleRate: Double, channels: Int) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                        channels: AVAudioChannelCount(channels), interleaved: false) else {
            throw MeminaAgentSpeechError.format
        }
        try activateSession()
        let next = AVAudioEngine(), player = AVAudioPlayerNode(), meter = MeminaAgentSpeechMeter()
        next.attach(player)
        next.connect(player, to: next.mainMixerNode, format: format)
        // UI checks play replies without sound.
        if MeminaLaunchOptions.current.contains(.uiSilentAudio) { player.volume = 0 }
        next.mainMixerNode.installTap(onBus: 0, bufferSize: 512, format: nil) { @Sendable buffer, _ in meter.receive(buffer) }
        self.engine = next; self.player = player; self.format = format; self.meter = meter
        next.prepare()
        try next.start()
    }

    func pause() {
        guard started, !paused else { return }
        player?.pause()
        synthesizer?.pauseSpeaking(at: .immediate)
        paused = true
        meterTask?.cancel(); meterTask = nil
    }
    func resume() throws {
        guard paused, let engine, let player else { throw MeminaAgentSpeechError.format }
        try activateSession()
        if !engine.isRunning { try engine.start() }
        paused = false
        synthesizer?.continueSpeaking()
        player.play()
        beginMetering()
    }
    func stop() {
        generation = UUID()
        receive = nil
        readinessTask?.cancel(); readinessTask = nil
        meterTask?.cancel(); meterTask = nil
        synthesizer?.stopSpeaking(at: .immediate); synthesizer = nil
        player?.stop(); player = nil
        engine?.stop(); engine?.mainMixerNode.removeTap(onBus: 0); engine = nil
        format = nil; meter = nil
        packets.removeAll(); expectedPacket = 0; pendingBuffers = 0; scheduledSeconds = 0
        synthesisFinished = false; started = false; paused = false; heard = 0
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        AudioSessionOwnership.shared.release(sessionID)
    }
    private func finishIfDrained() {
        guard synthesisFinished, pendingBuffers == 0 else { return }
        terminate(.finished)
    }
    private func terminate(_ event: MeminaAgentSpeechEvent) {
        let callback = receive
        stop()
        callback?(event)
    }
    private func activateSession() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
    }
    private func beginMetering() {
        meterTask?.cancel()
        guard let meter else { return }
        let ticket = generation
        meterTask = Task { @MainActor [weak self] in
            var previousRevision = 0
            while !Task.isCancelled {
                let sample = meter.sample()
                if sample.revision != previousRevision {
                    previousRevision = sample.revision
                    guard let self, self.generation == ticket else { return }
                    self.receive?(.meter(level: sample.level, waveform: sample.waveform))
                }
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            }
        }
    }
}
