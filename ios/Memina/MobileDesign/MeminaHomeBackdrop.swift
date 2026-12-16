import SwiftUI

/// The glyph field sits under the floating Home header and fades as the cards scroll up.
struct MeminaHomeBackdrop: View {
    let fade: MeminaHomeScrollFade
    let isVisible: Bool
    var taps: MeminaHomeGlyphTaps?

    var body: some View {
        GeometryReader { geometry in
            let height = min(geometry.size.width * 1.25, geometry.size.height * 0.6)
            if fade.opacity > 0 {
                MeminaT3GlyphField(placement: .home, isVisible: isVisible, taps: taps)
                    .frame(width: geometry.size.width, height: height)
                    .opacity(fade.opacity)
            }
        }
        .background(T3LoginTheme.background)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Home glyph field") {
    MeminaHomeBackdrop(fade: MeminaHomeScrollFade(), isVisible: true).ignoresSafeArea()
}
