import SwiftUI

/// The look shared by the Talks and People action menus: each action in its own card rectangle
/// with the flat rim, stacked one under another, its icon bare in the action's colour, arriving
/// one after another and lit when pressed. Placement, focus and dismissal stay with each menu.

/// One row's content. Rows rise into place one after another when the menu opens and
/// leave together when it closes.
struct MeminaActionMenuRow: View {
    let item: MeminaIconActionMenu.Action
    let index: Int
    let revealed: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = 52.0

    private var destructive: Bool { item.id == "delete" }

    var body: some View {
        HStack(spacing: 13) {
            MeminaPieceIcon(item.icon, size: 20).foregroundStyle(item.color).accessibilityHidden(true)
            Text(item.title).meminaText(.button)
                .foregroundStyle(destructive ? MeminaPieceTheme.error : MeminaPieceTheme.text)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: rowHeight - 2 * MeminaRim.width, alignment: .leading)
        .meminaRim()
        .contentShape(RoundedRectangle(cornerRadius: MeminaRim.outer, style: .continuous))
        .opacity(revealed ? 1 : 0)
        .offset(y: revealed || reduceMotion ? 0 : 8)
        .animation(revealed
                   ? (reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.22).delay(0.05 + 0.035 * Double(index)))
                   : .easeOut(duration: 0.1),
                   value: revealed)
    }
}

/// A light wash over the pressed action's rectangle, with a slight inward press.
struct MeminaMenuRowPressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: MeminaRim.outer, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed ? 0.06 : 0)).allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.2), value: configuration.isPressed)
    }
}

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
