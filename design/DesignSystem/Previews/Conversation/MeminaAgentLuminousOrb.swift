#if DEBUG
import SwiftUI

/// The agent's silver light sphere. Idle has a quiet horizontal filament;
/// only supplied measured audio changes the ribbon. Button semantics belong
/// to its caller, so this artwork stays independent of microphone ownership.
struct MeminaAgentLuminousOrb: View {
    let size: CGFloat
    let level: Double
    let waveform: [Double]

    init(size: CGFloat = 44, level: Double = 0, waveform: [Double] = []) {
        self.size = size
        self.level = level
        self.waveform = waveform
    }

    private var diameter: CGFloat { size.isFinite ? min(160, max(1, size)) : 44 }
    private var energy: Double { level.isFinite ? min(1, max(0, level)) : 0 }

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(hex: 0xEDF0F4), Color(hex: 0xA9AFB8), Color(hex: 0x3F444E)],
                center: .init(x: 0.44, y: 0.39), startRadius: 0, endRadius: diameter * 0.67))
            .overlay {
                Circle().fill(LinearGradient(colors: [.white.opacity(0.15), .clear, .black.opacity(0.12)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                Canvas { context, canvas in
                    let samples = energy > 0 ? waveform : []
                    let upper = MeminaAgentVoiceLine.points(samples: samples,
                        width: canvas.width, height: canvas.height, level: energy)
                    let ribbon = MeminaAgentVoiceLine.envelopePath(upper, height: canvas.height)
                    let spine = MeminaAgentVoiceLine.spinePath(samples: [],
                        width: canvas.width, height: canvas.height)
                    let scale = diameter / 34

                    context.drawLayer { light in
                        light.addFilter(.blur(radius: 2.4 * scale))
                        light.fill(ribbon, with: .color(.white.opacity(0.75)))
                        light.stroke(spine, with: .color(.white.opacity(0.7)), lineWidth: 3.1 * scale)
                    }
                    context.fill(ribbon, with: .color(.white.opacity(0.95)))
                    context.stroke(spine, with: .color(.white), lineWidth: 1.2 * scale)
                }
                .frame(width: diameter, height: diameter * 0.32)
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.black.opacity(0.65), lineWidth: diameter * 0.047))
            .overlay(Circle().strokeBorder(.white.opacity(0.19), lineWidth: max(0.5, diameter * 0.013)))
            .frame(width: diameter, height: diameter)
            .shadow(color: .white.opacity(0.045 + energy * 0.14), radius: diameter * (0.09 + energy * 0.1))
            .accessibilityHidden(true)
    }
}

#Preview("Agent light sphere") {
    HStack(spacing: 28) {
        MeminaAgentLuminousOrb(size: 24)
        MeminaAgentLuminousOrb(size: 44)
        MeminaAgentLuminousOrb(size: 56)
        MeminaAgentLuminousOrb(size: 72)
    }
    .padding(32)
    .background(MeminaPieceTheme.background)
}
#endif
