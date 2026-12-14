// Interaction adapted from Swift Pieces GlassActionMenu, Saivion Hayes, 2026
// MIT + Commons Clause: Licenses/SwiftPieces.txt
import SwiftUI

/// Shared left-opening icon actions. Holding explains an action without performing it.
struct MeminaIconActionMenu: View {
    struct Action: Identifiable {
        let id: String
        let title: String
        let icon: String
        let color: Color
        let perform: () -> Void
    }
    let actions: [Action]
    let anchor: CGRect
    let stage: CGSize
    let primaryID: String
    let identifierPrefix: String
    let closeIdentifier: String
    let closeLabel: String
    let close: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var revealed = false
    @State private var hintID: String?
    @AccessibilityFocusState private var focusedAction: String?
    @Namespace private var glass

    private var width: CGFloat { CGFloat(actions.count) * 60 + 44 }
    private var left: CGFloat { max(16, min(stage.width - width - 16, anchor.maxX - width)) }
    private var top: CGFloat { max(0, min(stage.height - 52, anchor.midY - 26)) }
    private var hintWidth: CGFloat { min(220, stage.width - 32) }
    private var hintAbove: Bool { top > stage.height / 2 }
    private var hint: Action? { actions.first { $0.id == hintID } }

    private func hintLeft(_ id: String) -> CGFloat {
        let index = actions.firstIndex { $0.id == id } ?? 0
        let center = left + CGFloat(index) * 60 + 26
        return max(16, min(stage.width - hintWidth - 16, center - hintWidth / 2)) - left
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: close) { Color.black.opacity(0.38).contentShape(.rect) }
                .buttonStyle(.plain).ignoresSafeArea()
                .accessibilityLabel("Close actions").accessibilityIdentifier("\(identifierPrefix)-dismiss")
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 8) {
                    ForEach(actions) { item in
                        action(item).accessibilityFocused($focusedAction, equals: item.id)
                    }
                    Button(action: close) {
                        MeminaPieceIcon("xmark", size: 19).foregroundStyle(MeminaPieceTheme.ice)
                            .frame(width: 44, height: 44)
                            .background(MeminaPieceTheme.control, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(MeminaSoftPressStyle())
                    .accessibilityLabel(closeLabel).accessibilityIdentifier(closeIdentifier)
                }
            }
            .frame(width: width, height: 52)
            .overlay(alignment: hintAbove ? .bottomLeading : .topLeading) {
                if let hint {
                    Text(hint.title).font(MeminaPieceFont.subheadline)
                        .foregroundStyle(MeminaPieceTheme.text)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .frame(width: hintWidth, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(MeminaPieceTheme.raised, in: RoundedRectangle(cornerRadius: 14))
                        .offset(x: hintLeft(hint.id), y: hintAbove ? -64 : 64)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: hintAbove ? 4 : -4)))
                        .allowsHitTesting(false).accessibilityIdentifier("\(identifierPrefix)-hint-\(hint.id)")
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: hintID)
            .offset(x: left, y: top)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .sensoryFeedback(.selection, trigger: hintID)
        .onAppear { revealed = true; focusedAction = primaryID }
        .onDisappear { revealed = false }
    }

    private func action(_ item: Action) -> some View {
        let index = actions.count - 1 - (actions.firstIndex { $0.id == item.id } ?? 0)
        return Button(action: item.perform) {
            MeminaPieceIcon(item.icon, size: 22).foregroundStyle(MeminaPieceTheme.ink)
                .frame(width: 52, height: 52)
                .background(item.color, in: RoundedRectangle(cornerRadius: 17)).contentShape(.rect)
        }
        .buttonStyle(MeminaSoftPressStyle())
        .modifier(MeminaIconActionGlass(enabled: !reduceTransparency, id: item.id, namespace: glass))
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.4, maximumDistance: 12).exclusively(before: TapGesture())
                .onEnded { result in
                    switch result {
                    case .first(true): hintID = item.id
                    case .second: item.perform()
                    default: break
                    }
                }
        )
        .accessibilityLabel(item.title).accessibilityIdentifier("\(identifierPrefix)-\(item.id)")
        .frame(width: 52, height: 52)
        .opacity(revealed ? 1 : 0)
        .offset(x: revealed || reduceMotion ? 0 : 14)
        .scaleEffect(revealed || reduceMotion ? 1 : 0.9, anchor: .trailing)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.12).delay(Double(index) * 0.035), value: revealed)
    }
}

private struct MeminaIconActionGlass: ViewModifier {
    let enabled: Bool
    let id: String
    let namespace: Namespace.ID
    func body(content: Content) -> some View {
        if enabled {
            content.glassEffect(.clear.interactive(), in: .rect(cornerRadius: 17)).glassEffectID(id, in: namespace)
        } else { content }
    }
}
