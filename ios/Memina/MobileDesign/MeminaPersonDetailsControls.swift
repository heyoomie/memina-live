import SwiftUI

struct MeminaPersonDetailsPage<Content: View>: View {
    let title: LocalizedStringResource
    let backLabel: LocalizedStringResource
    var contextTitle: String? = nil
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    HStack(spacing: 6) {
                        MeminaPieceIcon("chevron-left", size: 20)
                        Text(memina: title).meminaText(.label)
                    }.frame(minHeight: 44).padding(.horizontal, 8).contentShape(.rect)
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel(Text(memina: backLabel)).accessibilityIdentifier("details-back")
                Spacer(minLength: 4)
                if let contextTitle {
                    Text(contextTitle).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
                        .lineLimit(1).truncationMode(.tail)
                        .accessibilityIdentifier("details-context-title").padding(.trailing, 8)
                }
            }.padding(.horizontal, 12).padding(.vertical, 4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar).preference(key: BandDockHiddenPreference.self, value: true)
            .background(BandNavigationGestures().frame(width: 0, height: 0))
    }
}

struct MeminaDetailsAction: View {
    let title: LocalizedStringResource
    var icon: String? = nil
    let identifier: String
    var disabled = false
    var destructive = false
    var secondary = false
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // At 18 the drawing is as tall as the label's capitals, and its line as heavy as the letters.
                if let icon { MeminaPieceIcon(icon, size: 18) }
                Text(memina: title).fixedSize(horizontal: false, vertical: true)
            }
        }.buttonStyle(MDSActionStyle(role: destructive ? .destructive : secondary ? .secondary : .primary, expands: fillsWidth))
            .disabled(disabled)
            .accessibilityIdentifier(identifier)
    }
}

struct MeminaDetailDeletionOverlay: View {
    /// What is being deleted, so the dialog never asks about an unnamed detail.
    let detail: String
    let cancel: () -> Void
    let confirm: () -> Void
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture(perform: cancel).accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }.scrollBounceBehavior(.basedOnSize)
            }.frame(maxWidth: 320).padding(20)
                .accessibilityAddTraits(.isModal).accessibilityAction(.escape, cancel)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea(.keyboard)
            .onAppear { focused = true }
    }
    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                MeminaPieceIcon("trash", size: 18).foregroundStyle(MeminaPieceTheme.error)
                Text("Delete detail").meminaText(.label)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focused)
            }
            Text(detail).meminaText(.label).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("memory-delete-name")
            Text("This detail will stop being used\nSources and history are kept")
                .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                MeminaDetailsAction(title: "Keep", identifier: "cancel-memory-detail", secondary: true, action: cancel)
                MeminaDetailsAction(title: "Delete", identifier: "confirm-memory-detail", destructive: true, action: confirm)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(16).foregroundStyle(MeminaPieceTheme.text)
            .meminaPanel(radius: MeminaMobileCorners.largeContainer)
            .accessibilityElement(children: .contain).accessibilityIdentifier("memory-delete-dialog")
    }
}

struct MeminaMemoryConfirmationToast: View {
    let memory: MeminaPersonMemory
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        let count = memory.undoableConfirmations.count
        Group {
            if count > 0 {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text(count == 1 ? "Detail confirmed" : "\(count) details confirmed")
                        .meminaText(.secondary).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        if memory.undoConfirmations() {
                            AccessibilityNotification.Announcement(String(memina: "Confirmation undone")).post()
                        }
                    } label: {
                        Text(count == 1 ? "Undo" : "Undo all").frame(minWidth: 44)
                    }.buttonStyle(MDSActionStyle(role: .text)).accessibilityIdentifier("memory-confirm-undo")
                        .accessibilityHint("Available for five seconds after each confirmation")
                }.padding(.horizontal, 16).padding(.vertical, 6)
                    .foregroundStyle(MeminaPieceTheme.text)
                    .meminaPanel(fill: MeminaT3.raised)
                    .accessibilityElement(children: .contain).accessibilityIdentifier("memory-confirm-toast")
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
            }
        }.animation(.easeOut(duration: reduceMotion ? 0.12 : 0.2), value: count > 0)
            .onChange(of: memory.undoableConfirmations.map(\.id)) { _, ids in
                if !ids.isEmpty { AccessibilityNotification.Announcement(String(memina: "Detail confirmed. Undo available for five seconds")).post() }
            }
    }
}
