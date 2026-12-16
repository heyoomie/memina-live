import AVFoundation
import Foundation
import Observation

@MainActor @Observable
final class AudioPlayerService: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false {
        didSet { MeminaPlaybackDisplay.shared.update(sessionID, active: isPlaying && MeminaAppPreferences.shared.keepScreenAwake) }
    }
    private(set) var progress: Double = 0
    private(set) var duration: TimeInterval = 0
    private(set) var rate = 1.0
    var errorMessage: String?

    /// The display clock reads the audio engine directly between published progress samples.
    /// Keep the captured position while paused, including the endpoint after playback finishes.
    var currentTime: TimeInterval {
        guard duration > 0 else { return 0 }
        let time = isPlaying ? (player?.currentTime ?? progress * duration) : progress * duration
        return min(duration, max(0, time))
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var filename: String?
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private let sessionID = UUID()

    override init() {
        super.init()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                == AVAudioSession.InterruptionType.began.rawValue
            guard began else { return }
            Task { @MainActor [weak self] in self?.pause() }
        }
    }

    isolated deinit {
        progressTask?.cancel()
        player?.stop()
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        AudioSessionOwnership.shared.release(sessionID)
        MeminaPlaybackDisplay.shared.update(sessionID, active: false)
    }

    func toggle(filename: String) {
        if self.filename == filename, isPlaying {
            pause()
            return
        }
        errorMessage = nil
        do { try load(filename: filename) }
        catch { stop(); errorMessage = String(memina: "Could not open the audio file"); return }
        guard AudioSessionOwnership.shared.acquire(sessionID, recording: false, stopPlayback: { [weak self] in self?.stop() }) else {
            errorMessage = String(memina: "Finish recording before playing audio")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            guard let player, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
            if progress >= 1 { player.currentTime = 0; progress = 0 }
            guard player.prepareToPlay(), player.play() else { throw CocoaError(.fileReadUnknown) }
            isPlaying = true
            beginProgress()
        } catch {
            stop()
            errorMessage = String(memina: "Could not open the audio file")
        }
    }

    /// Prepare the source without starting playback or acquiring the audio session.
    /// This allows an initial waveform and seeking before the first Play tap.
    func prepare(filename: String) {
        errorMessage = nil
        do { try load(filename: filename) }
        catch { stop(); errorMessage = String(memina: "Could not open the audio file") }
    }

    private func load(filename: String) throws {
        guard self.filename != filename || player == nil else { return }
        let loaded = try AVAudioPlayer(contentsOf: AudioService.playbackURL(filename: filename))
        loaded.enableRate = true
        loaded.rate = Float(rate)
        #if DEBUG
        // UI automation exercises the real playback clock without audible output.
        if MeminaLaunchOptions.current.contains(.uiSilentAudio) { loaded.volume = 0 }
        #endif
        guard loaded.duration.isFinite, loaded.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        stop()
        player = loaded
        self.filename = filename
        loaded.delegate = self
        duration = loaded.duration
        progress = 0
    }

    func stop() {
        progressTask?.cancel()
        progressTask = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        filename = nil
        isPlaying = false
        progress = 0
        duration = 0
        AudioSessionOwnership.shared.release(sessionID)
    }

    func seek(to fraction: Double) {
        guard let player, duration > 0, fraction.isFinite else { return }
        progress = min(1, max(0, fraction))
        player.currentTime = duration * progress
    }

    func setRate(_ value: Double) {
        guard value.isFinite else { return }
        rate = min(2, max(0.5, value))
        player?.rate = Float(rate)
    }

    func pause() {
        if let player, duration > 0 { progress = min(1, max(0, player.currentTime / duration)) }
        player?.pause()
        isPlaying = false
        progressTask?.cancel()
        progressTask = nil
        AudioSessionOwnership.shared.release(sessionID)
    }

    private func beginProgress() {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.sample()
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
    }

    private func sample() {
        guard let player, duration > 0 else { return }
        progress = min(1, max(0, player.currentTime / duration))
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.pause()
            self.progress = flag ? 1 : self.progress
            if !flag { self.errorMessage = String(memina: "Playback stopped because of an audio error") }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.stop()
            self.errorMessage = String(memina: "Could not read the audio file")
        }
    }
}
