import SwiftUI
import Observation

struct MeminaInfoDetail: Identifiable {
    let title: String
    let text: String
    var id: String { title }
}

@Observable final class MeminaInfoPresenter {
    struct Message: Identifiable {
        let id = UUID()
        let title: String
        let details: [MeminaInfoDetail]
    }
    var message: Message?
    func show(_ title: String, _ details: [MeminaInfoDetail]) {
        message = .init(title: title, details: details)
    }
}

struct MeminaInfoButton: View {
    let title: String
    let details: [MeminaInfoDetail]
    var identifier = "info-button"
    var glyphSize: CGFloat = 18
    @Environment(MeminaInfoPresenter.self) private var presenter
    var body: some View {
        Button { presenter.show(title, details) } label: {
            MeminaPieceIcon("info-circle", size: glyphSize, scales: false)
                .foregroundStyle(MeminaPieceTheme.muted).frame(width: 44, height: 44).contentShape(.rect)
        }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel(title).accessibilityIdentifier(identifier)
    }
}

/// A section title above the chart card; the info hit target stays in the title row.
struct MeminaHomeChartHeading: View {
    let title: String
    let explanation: [MeminaInfoDetail]
    let identifier: String
    var titleIdentifier = ""
    var body: some View {
        Text(title).meminaText(.section).accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(titleIdentifier)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 44).padding(.horizontal, 4).padding(.vertical, 12)
            .overlay(alignment: .trailing) {
                MeminaInfoButton(title: title, details: explanation, identifier: identifier, glyphSize: 18)
                    .padding(.trailing, 4)
            }
    }
}

private struct MeminaInfoHost: ViewModifier {
    @State private var presenter = MeminaInfoPresenter()
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .contain)
            .accessibilityHidden(presenter.message != nil)
            .allowsHitTesting(presenter.message == nil)
            .overlay {
                if let message = presenter.message {
                    MeminaInfoPanel(message: message) { presenter.message = nil }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(100)
                }
            }
            .environment(presenter)
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.24, bounce: 0), value: presenter.message?.id)
    }
}

private struct MeminaInfoPanel: View {
    let message: MeminaInfoPresenter.Message
    let dismiss: () -> Void
    @AccessibilityFocusState private var focused: Bool
    var body: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea().onTapGesture(perform: dismiss).accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }.scrollBounceBehavior(.basedOnSize)
            }.frame(maxWidth: 400).padding(24)
                .accessibilityAddTraits(.isModal).accessibilityAction(.escape, dismiss)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("memina-info-overlay")
            .onAppear { focused = true }
    }
    private var panel: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(message.title).meminaText(.section)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: dismiss) {
                    MeminaPieceIcon("x", size: 16, scales: false)
                        .foregroundStyle(MeminaPieceTheme.muted)
                        // User rule: the close glyph has no backdrop; keep its invisible 44 pt hit target.
                        .frame(width: 44, height: 44).contentShape(.rect)
                }.buttonStyle(MeminaSoftPressStyle())
                    .accessibilityLabel("Close information").accessibilityIdentifier("info-close")
            }.padding(.leading, 21).padding(.trailing, 8).padding(.top, 5).padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 16) {
                ForEach(message.details) { detail in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail.title).meminaText(.label)
                        Text(detail.text).meminaText(.secondary)
                            .foregroundStyle(MeminaPieceTheme.muted)
                    }.fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                }
            }.padding(16)
                .background(MeminaPieceTheme.raised, in: RoundedRectangle(cornerRadius: MeminaRim.inner, style: .continuous))
                .padding(MeminaRim.width)
        }.foregroundStyle(MeminaPieceTheme.text)
            .meminaPanel(radius: MeminaRim.outer)
            .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
    }
}

extension View {
    func meminaInfoHost() -> some View { modifier(MeminaInfoHost()) }
}
