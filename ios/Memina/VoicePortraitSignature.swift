import Foundation

/// A decorative portrait of saved passages, not acoustic amplitude or a biometric
nonisolated struct VoicePortraitSignature: Equatable, Sendable {
    let samples: [Double]

    @MainActor init(seed: String, passages: [ProfileTranscriptLine] = [], duration: TimeInterval = 0) {
        var random = GrainientRandom(seed: seed + "|rays")
        let knots = (0..<11).map { _ in random.next() }
        let extent = max(1, duration.isFinite ? duration : 0, passages.map { $0.offset.isFinite ? max(0, $0.offset) : 0 }.max() ?? 0)
        let events = passages.filter { $0.offset.isFinite && $0.offset >= 0 }.map { line in
            (position: min(0.999, line.offset / extent), weight: min(1, sqrt(Double(max(1, line.text.split(whereSeparator: \.isWhitespace).count))) / 6))
        }
        let activity = (0..<64).map { index in
            let position = Double(index) / 64
            return events.reduce(0.0) { value, event in
                let delta = abs(event.position - position)
                let distance = min(delta, 1 - delta)
                return value + exp(-pow(distance / 0.055, 2)) * event.weight
            }
        }
        let maximum = max(1, activity.max() ?? 0)
        samples = (0..<64).map { index in
            let location = Double(index) / 64 * Double(knots.count)
            let floorIndex = Int(location)
            let t = location - Double(floorIndex)
            let ease = t * t * (3 - 2 * t)
            let base = knots[floorIndex % knots.count] * (1 - ease) + knots[(floorIndex + 1) % knots.count] * ease
            return min(1, 0.18 + base * 0.46 + activity[index] / maximum * 0.32 + random.next() * 0.04)
        }
    }
}
