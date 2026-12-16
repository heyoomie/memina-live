import SwiftUI

/// The panel grows out of the control that opened it; with Reduce Motion it only fades.
struct MeminaMenuPanelReveal: AnimatableModifier {
    var progress: CGFloat
    let reduced: Bool
    var anchor: UnitPoint = .topTrailing
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content
            .opacity(max(0, min(1, progress * 2)))
            .scaleEffect(reduced ? 1 : 0.9 + 0.1 * progress, anchor: anchor)
            .offset(y: reduced ? 0 : -6 * (1 - progress))
            .blur(radius: reduced ? 0 : max(0, 4 * (1 - progress)))
    }
}
