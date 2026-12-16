import SwiftUI

struct MeminaOnboardingPressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(still ? .easeOut(duration: 0.12) : .spring(duration: 0.18, bounce: 0.02), value: configuration.isPressed)
    }
}

/// The dock publishes Mi's bounds under this key (MeminaBottomBar). Nothing reads it now that the
/// introduction scenes are gone; remove it together with that anchorPreference.
struct MeminaOnboardingAgentAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
