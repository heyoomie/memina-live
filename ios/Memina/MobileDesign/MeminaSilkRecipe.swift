import Foundation
import simd

/// Version 1 of the personal artwork. Uses the account's already persisted seed,
/// independently of name, photo, selected dates and the demonstration library.
nonisolated struct MeminaSilkRecipe: Equatable, Sendable {
    let sheets: [Sheet]
    let colors: [SIMD4<Float>]
    let anchors: [SIMD4<Float>]

    /// Float4 groups have the same layout in Swift and Metal.
    struct Sheet: Equatable, Sendable {
        var placement: SIMD4<Float> // angle, center x/y, strand count
        var wave: SIMD4<Float> // amplitude 1/2, frequency 1/2
        var phase: SIMD4<Float> // major phases, fold phases
        var fold: SIMD4<Float> // amplitudes, frequencies
        var fan: SIMD4<Float> // spacing, phase per strand 1/2, envelope frequency
        var envelope: SIMD4<Float> // envelope phase
    }

    init(seed: UInt32, usesChangelogPalette: Bool = false) {
        // The same two-sheet construction as reps.trading's share/lines.ts.
        // Geometry and material use separate streams so palette changes cannot
        // unexpectedly reshuffle an existing user's composition.
        var shape = Random(seed: seed)
        sheets = [false, true].map { flip in
            let count = 40 + floor(shape.next() * 14)
            let gap = 4.2 + shape.next() * 2.2
            let theta = (flip ? -1 : Float(1)) * (6 + shape.next() * 20) * .pi / 180
            let cx = (0.3 + shape.next() * 0.4) * 1200
            let cy = (flip ? 0.55 + shape.next() * 0.3 : 0.15 + shape.next() * 0.3) * 630
            let a1 = 630 * (0.2 + shape.next() * 0.14)
            let k1 = 1.3 + shape.next() * 1.2
            let p1 = shape.next() * .pi * 2
            let a2 = 630 * (0.06 + shape.next() * 0.07)
            let k2 = 2.6 + shape.next() * 1.8
            let p2 = shape.next() * .pi * 2
            let s1 = 24 + shape.next() * 26
            let w1 = (2.2 + shape.next() * 2) * .pi
            let f1 = shape.next() * .pi * 2
            let d1 = 0.1 + shape.next() * 0.18
            let s2 = 10 + shape.next() * 14
            let w2 = (4.2 + shape.next() * 3) * .pi
            let f2 = shape.next() * .pi * 2
            let d2 = 0.16 + shape.next() * 0.2
            let envK = 1 + shape.next() * 1.4
            let envP = shape.next() * .pi * 2
            return Sheet(placement: .init(theta, cx, cy, count), wave: .init(a1, a2, k1, k2),
                         phase: .init(p1, p2, f1, f2), fold: .init(s1, s2, w1, w2),
                         fan: .init(gap, d1, d2, envK), envelope: .init(envP, 0, 0, 0))
        }
        var material = Random(seed: seed ^ 0x51ed270b)
        let pastels = [MeminaClayColors.sage, MeminaClayColors.blue, MeminaClayColors.mauve,
                       MeminaClayColors.sand, MeminaClayColors.terracotta]
        let first = Int(material.next() * Float(pastels.count))
        let second = (first + 1 + Int(material.next() * Float(pastels.count - 1))) % pastels.count
        colors = usesChangelogPalette
            ? [Self.rgb(UInt32(MeminaReferenceColors.blue)), Self.rgb(UInt32(MeminaReferenceColors.mist)), Self.rgb(UInt32(MeminaReferenceColors.coral))]
            : [Self.rgb(UInt32(MeminaReferenceColors.blue)), Self.rgb(pastels[first]), Self.rgb(pastels[second])]
        anchors = [SIMD4(0.08 + material.next() * 0.30, 0.1 + material.next() * 0.8, 0, 0),
                   SIMD4(0.58 + material.next() * 0.34, 0.1 + material.next() * 0.8, 0, 0),
                   SIMD4(0.3 + material.next() * 0.4, material.next(), 0, 0)]
    }

    private static func rgb(_ hex: UInt32) -> SIMD4<Float> {
        .init(Float((hex >> 16) & 255) / 255, Float((hex >> 8) & 255) / 255, Float(hex & 255) / 255, 1)
    }

    // Port of mulberry32, with wrapping integer arithmetic (no Swift Hasher).
    private struct Random {
        var seed: UInt32
        mutating func next() -> Float {
            seed &+= 0x6d2b79f5
            var t = (seed ^ (seed >> 15)) &* (1 | seed)
            t = t &+ ((t ^ (t >> 7)) &* (61 | t)) ^ t
            return min(0.99999994, Float(Double(t ^ (t >> 14)) / 4_294_967_296))
        }
    }
}

/// Instant microphone envelope. All strands respond together, without horizontal travel.
nonisolated struct MeminaSilkTimeline {
    private(set) var time: Float = 0
    private(set) var energy: Float = 0

    mutating func advance(delta: Float, level: Float, running: Bool) {
        guard running, delta.isFinite, delta > 0 else { return }
        let dt = min(delta, 0.05)
        let input = level.isFinite ? min(1, max(0, level)) : 0
        // Remove the room-noise floor, expand ordinary speech, then attack quickly.
        let target = pow(min(1, max(0, (input - 0.06) / 0.76)), 0.8)
        energy += (target - energy) * (1 - exp(-dt / (target > energy ? 0.035 : 0.16)))
        time += dt
    }
}
