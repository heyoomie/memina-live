#if DEBUG
import SwiftUI

struct MeminaOnboardingDoneView: View {
    let back: () -> Void
    let finish: () -> Void

    @Environment(\.meminaPieceReduceMotion) private var reduced
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var peekVisible = false

    var body: some View {
        VStack(spacing: 0) {
            MeminaOnboardingHeader(backLabel: "Back", backIdentifier: "onboarding-done-back",
                                   back: back, step: MeminaOnboardingSteps.total)
            completion
            Button(action: finish) {
                Text(memina: LocalizedStringResource("Open Memina", table: "MeminaEntry"))
            }
            .buttonStyle(T3LoginButtonStyle(variant: .primary))
            .accessibilityIdentifier("onboarding-done-primary")
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding-done")
    }

    private var completion: some View {
        GeometryReader { viewport in
            let illustrationWidth = viewport.size.width * 0.34
            let stageHeight = viewport.size.height * 0.54
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(memina: LocalizedStringResource("Congratulations,\nyou’re all set!", table: "MeminaEntry"))
                        .meminaText(.screenTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                        .accessibilityIdentifier("onboarding-done-heading")
                    HStack(spacing: 20) {
                        Text(memina: LocalizedStringResource("See you in chat!", table: "MeminaEntry"))
                            .meminaText(.body)
                            .foregroundStyle(T3LoginTheme.muted)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(decorative: "MiOnboardingSidePeek")
                            .resizable()
                            .scaledToFit()
                            .frame(height: min(181, stageHeight))
                            .fixedSize(horizontal: true, vertical: false)
                            .offset(x: reduced || peekVisible ? 0 : illustrationWidth)
                    }
                    .padding(.leading, 24)
                    .frame(maxWidth: .infinity, minHeight: stageHeight, alignment: .trailing)
                    .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.top, 20)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            headingFocused = true
            withAnimation(reduced ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.2)) {
                peekVisible = true
            }
        }
        .onDisappear { peekVisible = false }
    }
}
#endif
