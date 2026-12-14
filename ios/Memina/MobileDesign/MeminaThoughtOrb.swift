// Adapted from Swift Pieces ThoughtOrb by Saivion Hayes
// MIT + Commons Clause; see Licenses/SwiftPieces.txt
import SwiftUI

/// Decorative assistant entry, not an assertion that a request is processing
struct MeminaThoughtOrb: View {
    let size: CGFloat
    var reduceMotionOverride = false
    var palette: MeminaOrbPalette?
    @Environment(\.meminaPieceReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var appeared = Date()
    @State private var isVisible = false
    private var reduced: Bool { systemReduceMotion || reduceMotionOverride }

    var body: some View {
        let colors = shaderColors
        TimelineView(.animation(minimumInterval: 1.0 / 30,
                                paused: reduced || scenePhase != .active || !isVisible)) { context in
            let time = reduced ? Float(0.55) : Float(context.date.timeIntervalSince(appeared))
            Circle().fill(.black)
                .colorEffect(ShaderLibrary.thoughtOrbSiriWave(
                    .boundingRect, .float(time),
                    colors[0], colors[1], colors[2], colors[3],
                    colors[4], colors[5], colors[6], colors[7]))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { appeared = Date(); isVisible = true }
        .onDisappear { isVisible = false }
    }

    private var shaderColors: [Shader.Argument] {
        guard let palette else {
            return [rgb(0x2B5CFF), rgb(0xFF4FA3), rgb(0xFF6A2B), rgb(0xE3170A),
                    rgb(0x12082E), rgb(0xFFFFFF), rgb(0x4D8AFF), rgb(0xFF4A1A)]
        }
        let emission = palette.emission
        func color(_ value: SIMD4<Float>, scale: Float = 1) -> Shader.Argument {
            .float3(value.x * scale, value.y * scale, value.z * scale)
        }
        return [color(emission.particle), color(emission.secondary), color(emission.core), color(emission.particle),
                color(emission.halo, scale: 0.14), rgb(0xFFFFFF), color(emission.secondary), color(emission.particle)]
    }

    private func rgb(_ hex: UInt32) -> Shader.Argument {
        .float3(Float((hex >> 16) & 0xFF) / 255,
                Float((hex >> 8) & 0xFF) / 255,
                Float(hex & 0xFF) / 255)
    }
}
