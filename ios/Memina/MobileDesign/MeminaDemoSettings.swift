import SwiftUI

/// A bounded size control inside the library section, shown only for examples.
struct MeminaDemoSettings: View {
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var selection
    private var level: Int { min(5, max(1, session.demoLevel)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            header {
                Text("Sample size").font(MeminaPieceFont.footnote)
                    .foregroundStyle(MeminaPieceTheme.muted)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(memina: "\(MeminaDemoData.counts[level - 1]) talks")
                    .font(MeminaPieceFont.footnote.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("demo-level-count")
            }.fixedSize(horizontal: false, vertical: true)

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                ForEach(1...5, id: \.self) { step in
                    Button { select(step) } label: {
                        Text(shortCount(step)).font(MeminaPieceFont.caption.weight(.semibold))
                            .monospacedDigit().frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(step == level ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
                            .background {
                                if step == level {
                                    RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 6)).fill(MeminaT3.input)
                                        .matchedGeometryEffect(id: "sample-size", in: selection)
                                }
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(MeminaButtonGestureFeedbackStyle())
                    .accessibilityLabel(Text(memina: "\(MeminaDemoData.counts[step - 1]) sample talks"))
                    .accessibilityAddTraits(step == level ? .isSelected : [])
                    .accessibilityIdentifier("demo-level-\(step)")
                }
            }
            .padding(6).meminaPanel()
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("app-demo-library")
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0), value: level)
        .sensoryFeedback(.selection, trigger: level)
        .accessibilityAction(named: "More sample talks") { select(min(5, level + 1)) }
        .accessibilityAction(named: "Fewer sample talks") { select(max(1, level - 1)) }
    }

    private func shortCount(_ step: Int) -> String {
        step == 5 ? "1.2k" : String(MeminaDemoData.counts[step - 1])
    }
    private func select(_ value: Int) {
        guard isEnabled, !session.usesOwnLibrary, value != session.demoLevel else { return }
        session.setDemoLevel(value)
    }
}
