import SwiftUI

/// One continuous accent line for the whole introduction after sign-in, with the step count beside
/// it: languages 1 (first since 22 Oct, so the rest is read in the chosen language),
/// birthday and profile 2, and the closing step 3.
/// Sign-in is not counted.
struct MeminaOnboardingSteps: View {
    static let total = 3
    let step: Int
    var rollingLanguage: MeminaAppLanguage? = nil
    @Environment(\.meminaPieceReduceMotion) private var reduced

    private var share: Double { Double(min(max(step, 0), Self.total)) / Double(Self.total) }

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(T3LoginTheme.control)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    // A sized capsule keeps its round caps; scaling one would flatten them.
                    GeometryReader { geometry in
                        Capsule().fill(T3LoginTheme.primary)
                            .frame(width: max(4, geometry.size.width * share))
                    }
                }
            stepLabel
                .meminaText(.counter)
                .foregroundStyle(T3LoginTheme.muted)
                .monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize()
        }
        .animation(reduced ? nil : T3LoginTheme.transition, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Onboarding progress")
        .accessibilityValue("Step \(step) of \(Self.total)")
        .accessibilityIdentifier("onboarding-progress")
    }

    @ViewBuilder private var stepLabel: some View {
        if let rollingLanguage {
            MeminaOnboardingLanguageLabel("Step \(step) of \(Self.total)", language: rollingLanguage,
                                          alignment: .trailing, delay: 0.025)
        } else {
            Text("Step \(step) of \(Self.total)")
        }
    }
}

/// The top of every step after sign-in: Back, then the progress line across the rest of the row.
struct MeminaOnboardingHeader: View {
    let backLabel: LocalizedStringResource
    let backIdentifier: String
    let back: () -> Void
    let step: Int
    var rollingLanguage: MeminaAppLanguage? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Button(action: back) {
                HStack(spacing: 6) {
                    MeminaNavigationArrow.back.frame(width: 18, height: 18)
                    if let rollingLanguage {
                        MeminaOnboardingLanguageLabel("Back", language: rollingLanguage)
                    } else {
                        Text("Back")
                    }
                }
                .fixedSize(horizontal: rollingLanguage != nil, vertical: false)
            }
            .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
            .accessibilityLabel(Text(memina: backLabel))
                .accessibilityIdentifier(backIdentifier)
            MeminaOnboardingSteps(step: step, rollingLanguage: rollingLanguage)
                .padding(.leading, typeSize.isAccessibilitySize ? 15 : 0)
        }
        .padding(.leading, 9).padding(.trailing, 24).padding(.top, 8)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}
