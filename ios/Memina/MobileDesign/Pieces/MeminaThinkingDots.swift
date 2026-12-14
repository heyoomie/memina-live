import SwiftUI

/// One continuous wave, with no modulo resets or clipped peaks.
struct MeminaThinkingDots: View {
    var size: CGFloat = 4
    var spacing: CGFloat = 4
    var reduceMotion = false
    var colors: [Color] = [MeminaPieceTheme.ice]
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || scenePhase != .active)) { tick in
            let time = tick.date.timeIntervalSince(start)
            HStack(spacing: spacing) {
                ForEach(0..<3) { index in
                    let wave = reduceMotion ? 1 : 0.5 + 0.5 * sin(time * 2 * .pi / 1.6 - Double(index) * 0.65)
                    Circle()
                        .fill(colors.isEmpty ? MeminaPieceTheme.ice : colors[index % colors.count])
                        .frame(width: size, height: size)
                        .opacity(0.35 + 0.65 * wave)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
