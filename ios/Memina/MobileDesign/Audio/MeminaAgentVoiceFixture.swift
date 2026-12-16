#if DEBUG
import Foundation

/// Only the explicitly launched, isolated Simulator workflow uses this input.
/// Production voice input always uses the native on-device recognition adapter.
@MainActor final class MeminaAgentVoiceFixture: MeminaAgentVoiceInput {
    private struct AccessDenied: LocalizedError {
        var errorDescription: String? { "Allow microphone access in iPhone Settings" }
    }
    private var receive: (@MainActor (MeminaAgentVoiceEvent) -> Void)?
    private var eventTask: Task<Void, Never>?
    private var isPaused = false
    private var elapsed = 0.0
    func requestAccess() async throws {
        if MeminaLaunchOptions.current.contains(.agentVoiceDenied) {
            throw AccessDenied()
        }
    }
    func start(receive: @escaping @MainActor (MeminaAgentVoiceEvent) -> Void) throws {
        eventTask?.cancel()
        self.receive = receive
        isPaused = false
        elapsed = 0
        eventTask = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            if MeminaLaunchOptions.current.contains(.agentVoicePartialFailure) {
                receive(.transcript("Summarize my latest talk", final: false))
                receive(.failed("Recognition stopped"))
                return
            }
            // Partial results grow a word at a time, as on-device recognition reports them.
            let words = ["Summarize", "my", "latest", "talk"]
            var frame = 0
            while !Task.isCancelled {
                if self?.isPaused == false {
                    if frame % 9 == 0, frame / 9 < words.count {
                        receive(.transcript(words.prefix(frame / 9 + 1).joined(separator: " "), final: false))
                    }
                    frame += 1
                }
                self?.emitFrame()
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            }
        }
    }
    func pause() { isPaused = true }
    func resume() throws { isPaused = false }
    func finish() {
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            self?.receive?(.transcript("Summarize my latest talk", final: true))
        }
    }
    func cancel() { eventTask?.cancel(); eventTask = nil; receive = nil }

    /// Explicit test input, shaped as the min/max PCM pairs supplied by the real adapter.
    /// The production renderer never owns this clock or generates its own audio activity.
    private func emitFrame() {
        guard !isPaused else { return }
        let values = (0..<28).flatMap { index -> [Double] in
            let x = Double(index) / 27
            let first = exp(-pow((x - (0.38 + 0.16 * sin(elapsed * 0.8))) / 0.13, 2))
            let second = exp(-pow((x - 0.77) / 0.08, 2)) * 0.34
            let energy = 0.10 + 0.70 * pow(sin(elapsed * 0.9), 2)
            let amplitude = (first + second) * energy
            return [-amplitude * 0.93, amplitude]
        }
        let peak = values.map(abs).max() ?? 0
        let rms = sqrt(values.reduce(0) { $0 + $1 * $1 } / Double(values.count))
        // Production converts unscaled PCM RMS to its -55dB...0dB display range.
        // These bounded extrema represent that same PCM after the adapter's 5x gain.
        let level = min(1, max(0, (20 * log10(max(0.000_001, rms / 5)) + 55) / 55))
        receive?(.meter(level: level, peak: peak, waveform: values))
        elapsed += 0.04
    }
}
#endif
