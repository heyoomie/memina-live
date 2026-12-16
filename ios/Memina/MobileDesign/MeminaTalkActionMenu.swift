// Interaction adapted from Swift Pieces GlassActionMenu, Saivion Hayes, 2026
// Reference commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: Licenses/SwiftPieces.txt
// memina: labelled Talk actions grow from the card's menu control.
import SwiftUI
import UIKit

struct MeminaTalkActionMenu: View {
    let talk: ProfileTalk
    let anchor: CGRect
    let stage: CGSize
    let close: () -> Void
    let bookmark: () -> Void
    let read: () -> Void
    let copy: () -> Void
    var delete: (() -> Void)?
    var onClosing: (() -> Void)? = nil
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: MeminaTextRole.button.style) private var actionFontSize = MeminaTextRole.button.size
    @State private var revealed = false
    @State private var closing = false
    @State private var measuredHeight: CGFloat = 0
    @AccessibilityFocusState private var focusedAction: String?

    private let panelInset: CGFloat = 4
    private let actionInset: CGFloat = 8
    private let minimumRowHeight: CGFloat = 44
    private let iconSize: CGFloat = 16
    private let iconGap: CGFloat = 8

    private var actions: [MeminaIconActionMenu.Action] {
        let readTranscript = MeminaIconActionMenu.Action(id: "transcript", title: String(memina: "Read transcript"),
            icon: "file-text", color: MeminaT3.text, perform: read)
        var items = [readTranscript]
        if !talk.transcript.isEmpty {
            items.append(.init(id: "copy", title: String(memina: "Copy transcript"), icon: "copy",
                               color: MeminaT3.text, perform: copy))
        }
        items.append(bookmarkAction)
        if let delete {
            items.append(.init(id: "delete", title: String(memina: "Delete talk"), icon: "trash-2",
                               color: MeminaT3.error, perform: delete))
        }
        return items
    }

    private var bookmarkAction: MeminaIconActionMenu.Action {
        let favorite = talk.isBookmarked == true
        let title = favorite ? String(memina: LocalizedStringResource("Remove from Favorites", table: "Talks"))
                             : String(memina: LocalizedStringResource("Add to Favorites", table: "Talks"))
        let icon = favorite ? "bookmark-filled" : "bookmark"
        return .init(id: "bookmark", title: title, icon: icon, color: MeminaT3.text, perform: bookmark)
    }

    private var width: CGFloat {
        let available = max(44, stage.width - 32)
        let font = UIFont(name: MDSFont.name(MeminaTextRole.button.weight), size: actionFontSize) ?? .systemFont(ofSize: actionFontSize, weight: .semibold)
        let titleWidth = actions.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return min(ceil(titleWidth) + iconSize + iconGap + 2 * (panelInset + actionInset), available)
    }
    private var left: CGFloat { max(16, min(stage.width - width - 16, anchor.maxX - width)) }
    private var panelHeight: CGFloat {
        let natural = CGFloat(actions.count) * minimumRowHeight + 2 * panelInset
        return min(measuredHeight > 0 ? measuredHeight : natural, max(44, stage.height - 32))
    }
    /// A card low on the screen opens its actions upward, so the close button at the card's
    /// menu control never lands on the first action.
    private var opensUp: Bool {
        anchor.maxY + 6 + panelHeight > stage.height - 12 && anchor.minY - 6 - panelHeight >= 12
    }
    private var top: CGFloat {
        opensUp ? anchor.minY - 6 - panelHeight : max(12, min(anchor.maxY + 6, stage.height - panelHeight - 12))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button { dismiss() } label: {
                Color.black.opacity(revealed ? 0.16 : 0).contentShape(.rect)
            }
                .buttonStyle(.plain).ignoresSafeArea()
                .accessibilityLabel("Close actions").accessibilityIdentifier("talk-menu-dismiss")

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(actions) { item in
                        action(item).accessibilityFocused($focusedAction, equals: item.id)
                    }
                }
                .padding(panelInset)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: width, height: panelHeight)
            .meminaPanel()
            .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
            .modifier(MeminaMenuPanelReveal(progress: revealed ? 1 : 0, reduced: reduceMotion,
                                            anchor: opensUp ? .bottomTrailing : .topTrailing))
            .offset(x: left, y: top)
            .allowsHitTesting(!closing)

            Button { dismiss() } label: {
                // The card draws its menu glyph at this same location.
                Color.clear.frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(MeminaButtonGestureFeedbackStyle())
            .offset(x: max(0, min(stage.width - 44, anchor.minX)), y: max(0, anchor.minY))
            .accessibilityLabel("Close talk actions").accessibilityIdentifier("talk-menu-close")
            .allowsHitTesting(!closing)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: revealed) { _, isOpen in isOpen }
        .task {
            await Task.yield()
            guard !Task.isCancelled, !closing else { return }
            withAnimation(reduceMotion ? nil : MeminaMotion.panel) {
                revealed = true
            }
            focusedAction = actions.first?.id
        }
    }

    private func action(_ item: MeminaIconActionMenu.Action) -> some View {
        Button { dismiss(perform: item.perform) } label: {
            HStack(spacing: iconGap) {
                T3LoginIcon(name: item.icon, size: iconSize)
                Text(verbatim: item.title)
                    .meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(item.color)
            .padding(.horizontal, actionInset)
            .frame(maxWidth: .infinity, minHeight: minimumRowHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: panelInset)))
        .accessibilityLabel(item.title).accessibilityIdentifier("talk-menu-\(item.id)")
    }

    private func dismiss(perform action: (() -> Void)? = nil) {
        guard !closing else { return }
        closing = true
        onClosing?()
        withAnimation(reduceMotion ? nil : MeminaMotion.panel, completionCriteria: .logicallyComplete) {
            revealed = false
        } completion: {
            close()
            action?()
        }
    }
}
