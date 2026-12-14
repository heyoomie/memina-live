import Foundation

/// A continuous microphone envelope, independent of the display's refresh rate
/// Retargeting preserves the current value and the travelled reflection phase
nonisolated struct VoiceOrbResponse {
    struct Frame: Equatable {
        var energy: Double
        var accent: Double
        var flow: Double
    }

    private var startEnergy = 0.0
    private var target = 0.0
    private var accent = 0.0
    private var flow = 0.0
    private var updatedAt = 0.0
    private var response = 0.045

    static func drive(level: Double, peak: Double) -> Double {
        // AudioService maps -55...0 dB to 0...1
        // Keep quiet microphone hiss still, without changing the recorded audio
        func shaped(_ value: Double, floor: Double, range: Double) -> Double {
            guard value.isFinite else { return 0 }
            return pow(min(1, max(0, (value - floor) / range)), 0.8)
        }
        return max(shaped(level, floor: 0.18, range: 0.64),
                   shaped(peak, floor: 0.28, range: 0.64) * 0.72)
    }

    mutating func receive(level: Double, peak: Double, at time: Double, isRecording: Bool = true) {
        guard isRecording else { return }
        let now = max(updatedAt, time)
        let current = frame(at: now)
        let next = Self.drive(level: level, peak: peak)
        accent = max(current.accent, min(1, max(0, next - target) * 2.4))
        startEnergy = current.energy
        flow = current.flow
        response = next > current.energy ? 0.045 : 0.18
        target = next
        updatedAt = now
    }

    func frame(at time: Double, reducedMotion: Bool = false) -> Frame {
        // Reduced Motion renders the measured light directly without a running clock
        // Paused recorder resets are ignored above, so this exact light is retained
        if reducedMotion { return Frame(energy: target, accent: 0, flow: 0) }
        let dt = max(0, time - updatedAt)
        let decay = exp(-dt / response)
        let energy = target + (startEnergy - target) * decay
        // Integrating the envelope makes the reflection speed up on speech
        // Multiplying absolute time by the current level would make it jump
        let integral = target * dt + (startEnergy - target) * response * (1 - decay)
        return Frame(energy: min(1, max(0, energy)),
                     accent: accent * exp(-dt / 0.12),
                     flow: flow + integral * 3.2)
    }
}
