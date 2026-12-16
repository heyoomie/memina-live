import SwiftUI

/// The app language comes first after the consents. The caller owns the draft and navigation.
struct MeminaSetupOnboardingView: View {
    @Binding var draft: MeminaOnboardingProfileDraft
    let back: () -> Void
    let finish: () -> Void

    @State private var previewedLanguage: MeminaAppLanguage?

    var body: some View {
        VStack(spacing: 0) {
            MeminaOnboardingHeader(backLabel: "Back", backIdentifier: "setup-back", back: goBack,
                                   step: 1, rollingLanguage: draft.appLanguage)
            languageContent
            Button(action: next) {
                MeminaOnboardingLanguageLabel("Continue", language: draft.appLanguage, alignment: .center, delay: 0.105)
            }
            .buttonStyle(T3LoginButtonStyle(variant: .primary))
            .accessibilityIdentifier("setup-continue")
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .foregroundStyle(T3LoginTheme.text)
        .tint(T3LoginTheme.primary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("setup-language")
    }

    private var languageContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            MeminaOnboardingLanguageLabel("App language", language: draft.appLanguage, delay: 0.06)
                .meminaText(.screenTitle)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("setup-heading")
                .padding(.top, 20).padding(.bottom, 12)
            MeminaLanguageWheel(selection: Binding(get: { draft.appLanguage }, set: { language in
                draft.appLanguage = language
                MeminaLanguage.shared.current = language
            }), onPreview: { previewedLanguage = $0 })
        }
        .padding(.horizontal, 24)
    }

    private func acceptPreviewedLanguage() {
        guard let previewedLanguage else { return }
        draft.appLanguage = previewedLanguage
        MeminaLanguage.shared.current = previewedLanguage
        self.previewedLanguage = nil
    }

    private func next() {
        acceptPreviewedLanguage()
        finish()
    }

    private func goBack() {
        acceptPreviewedLanguage()
        back()
    }
}
