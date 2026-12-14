import AVFoundation
import Foundation
import Observation

/// One recording revision owns audio, measured peaks, speakers and timed words.
/// Callers must supply their actual alignment; no word offsets are inferred here.
nonisolated struct MeminaConversationAudio: Equatable, Sendable {
    struct Speaker: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let colorHex: UInt
    }
    struct Word: Identifiable, Equatable, Sendable {
        let id: String
        let text: String
        let start: Double
        let end: Double
    }
    struct Segment: Identifiable, Equatable, Sendable {
        let id: String
        let speakerID: String
        let start: Double
        let end: Double
        let text: String
        let words: [Word]
    }
    let recordingID: UUID
    let revision: UUID
    let title: String
    let audioURL: URL
    let duration: Double
    let peaks: [Double]
    let speakers: [Speaker]
    let segments: [Segment]

    var validationError: String? {
        guard duration.isFinite, duration > 0, audioURL.isFileURL else { return String(memina: "Recording unavailable") }
        guard !peaks.isEmpty, peaks.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return String(memina: "Waveform unavailable") }
        let identities = Set(speakers.map(\.id))
        guard identities.count == speakers.count, !identities.isEmpty,
              Set(segments.map(\.id)).count == segments.count else { return String(memina: "Conversation information is incomplete") }
        var allWords = Set<String>()
        var previousStart = -1.0
        for segment in segments {
            guard identities.contains(segment.speakerID), segment.start.isFinite, segment.end.isFinite,
                  segment.start >= 0, segment.start >= previousStart, segment.end > segment.start,
                  segment.end <= duration + 0.05 else { return String(memina: "Conversation timing is unavailable") }
            previousStart = segment.start
            var previousWordEnd = segment.start
            for word in segment.words {
                guard allWords.insert(word.id).inserted, !word.text.isEmpty,
                      word.start.isFinite, word.end.isFinite, word.start >= previousWordEnd - 0.001,
                      word.end > word.start, word.end <= segment.end + 0.001 else { return String(memina: "Word timing is unavailable") }
                previousWordEnd = word.end
            }
        }
        return nil
    }
    func speaker(_ id: String) -> Speaker? { speakers.first { $0.id == id } }
    func segment(at time: Double) -> Segment? {
        segments.first { $0.start <= time && time < $0.end }
    }
}

/// Local audio transport. The player clock is authoritative, including rate
/// changes. Changing rate never restarts the file or rewinds to a word boundary.
@MainActor @Observable final class MeminaConversationTransport: NSObject, AVAudioPlayerDelegate {
    enum Phase: Equatable { case ready, playing, paused, ended, failed }
    private(set) var phase: Phase = .ready {
        didSet { MeminaPlaybackDisplay.shared.update(sessionID, active: phase == .playing && MeminaAppPreferences.shared.keepScreenAwake) }
    }
    private(set) var time = 0.0
    private(set) var rate = 1.0
    private(set) var epoch = 0
    private(set) var error: String?
    private(set) var data: MeminaConversationAudio
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private let sessionID = UUID()

    init(data: MeminaConversationAudio, initialTime: Double = 0) {
        self.data = data
        rate = 1
        time = initialTime.isFinite && data.duration.isFinite && data.duration > 0
            ? min(data.duration, max(0, initialTime)) : 0
        super.init()
        error = data.validationError
        if error != nil { phase = .failed }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] notification in
            guard (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor [weak self] in self?.pause() }
        }
    }
    isolated deinit {
        clockTask?.cancel()
        player?.stop()
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        AudioSessionOwnership.shared.release(sessionID)
        MeminaPlaybackDisplay.shared.update(sessionID, active: false)
    }
    func replace(_ data: MeminaConversationAudio) {
        stop()
        self.data = data
        error = data.validationError
        phase = error == nil ? .ready : .failed
    }
    func play() {
        guard phase != .playing else { return }
        guard data.validationError == nil else { fail(data.validationError ?? String(memina: "Recording unavailable")); return }
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: false,
            stopPlayback: { [weak self] in self?.pause() }) else { fail(String(memina: "Finish recording before playing audio")); return }
        do {
            if player == nil {
                let loaded = try AVAudioPlayer(contentsOf: data.audioURL)
                guard abs(loaded.duration - data.duration) <= max(0.12, data.duration * 0.002) else {
                    fail(String(memina: "Recording and transcript do not match")); return
                }
                loaded.delegate = self
                loaded.enableRate = true
                player = loaded
            }
            guard let player else { fail(String(memina: "Recording unavailable")); return }
            if phase == .ended || time >= data.duration { time = 0; epoch += 1 }
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            player.currentTime = time
            player.rate = Float(rate)
            guard player.prepareToPlay(), player.play() else { fail(String(memina: "Could not play recording")); return }
            error = nil
            phase = .playing
            clockTask?.cancel()
            clockTask = Task { [weak self] in
                while !Task.isCancelled {
                    self?.sample()
                    do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                }
            }
        } catch { fail(String(memina: "Could not open recording")) }
    }
    func pause() {
        if let player { time = min(data.duration, max(0, player.currentTime)); player.pause() }
        clockTask?.cancel(); clockTask = nil
        if phase == .playing { phase = .paused }
        AudioSessionOwnership.shared.release(sessionID)
    }
    func stop() {
        pause(); player?.delegate = nil; player?.stop(); player = nil
        time = 0; epoch += 1; phase = .ready
    }
    func seek(_ position: Double) {
        guard position.isFinite else { return }
        time = min(data.duration, max(0, position)); player?.currentTime = time
        epoch += 1
        if phase == .ended { phase = .paused }
    }
    func setRate(_ value: Double) {
        guard value.isFinite else { return }
        sample()
        rate = min(2, max(0.5, value)); player?.rate = Float(rate)
    }
    private func sample() {
        guard phase == .playing, let player else { return }
        time = min(data.duration, max(0, player.currentTime))
    }
    private func fail(_ message: String) { pause(); error = message; phase = .failed }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.pause()
            if flag { self.time = self.data.duration; self.phase = .ended }
            else { self.fail(String(memina: "Recording stopped unexpectedly")) }
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.fail(String(memina: "Could not read recording"))
        }
    }
}
