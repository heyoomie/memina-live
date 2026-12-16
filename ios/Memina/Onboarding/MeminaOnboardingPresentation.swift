import SwiftUI

private struct MeminaOnboardingDockOrbVisibility: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    @Entry var startMeminaOnboardingPreview: (() -> Void)? = nil

    var meminaOnboardingHidesDockOrb: Bool {
        get { self[MeminaOnboardingDockOrbVisibility.self] }
        set { self[MeminaOnboardingDockOrbVisibility.self] = newValue }
    }
}

/// Keeps Home and local data mounted behind the account entry screen.
struct MeminaOnboardingPresentation: ViewModifier {
    @Environment(AppSession.self) private var session
    @State private var model: MeminaOnboardingModel
    @State private var developerPreview = false
    @State private var replayID = UUID()
    @Environment(\.meminaPieceReduceMotion) private var still

    init(enabled: Bool) {
        let defaults: UserDefaults
        if MeminaOnboardingLaunch.testing {
            guard let isolated = UserDefaults(suiteName: "memina.onboarding.ui-tests") else {
                preconditionFailure("The isolated onboarding test preferences must be available")
            }
            defaults = isolated
        } else { defaults = .standard }
        _model = State(initialValue: MeminaOnboardingModel(defaults: defaults,
            enabled: enabled || MeminaOnboardingLaunch.forced,
            force: MeminaOnboardingLaunch.forced, reset: MeminaOnboardingLaunch.testing && MeminaOnboardingLaunch.reset))
    }

    private var startDeveloperPreview: (() -> Void)? {
        #if DEBUG
        return {
            guard !model.presented else { return }
            developerPreview = true
            replayID = UUID()
            withAnimation(still || MeminaOnboardingLaunch.still ? nil : .easeOut(duration: 0.2)) {
                model.startForDevelopment()
            }
        }
        #else
        return nil
        #endif
    }

    private var developerContinue: (() -> Void)? {
        #if DEBUG
        guard developerPreview || session.usesOwnLibrary || MeminaOnboardingLaunch.developer else { return nil }
        return {
            withAnimation(still || MeminaOnboardingLaunch.still ? nil : .easeOut(duration: 0.2)) {
                model.continueForDevelopment(enabled: developerPreview || session.usesOwnLibrary || MeminaOnboardingLaunch.developer)
                developerPreview = false
            }
        }
        #else
        return nil
        #endif
    }

    func body(content: Content) -> some View {
        ZStack {
            content
                .environment(\.startMeminaOnboardingPreview, startDeveloperPreview)
                .environment(\.meminaPieceReduceMotion, still || model.presented)
                .environment(\.meminaOnboardingHidesDockOrb, model.presented)
                .allowsHitTesting(!model.presented)
                .accessibilityHidden(model.presented)
            if model.presented {
                MeminaOnboardingView(developerContinue: developerContinue)
                .id(replayID)
                .environment(\.meminaPieceReduceMotion, still || MeminaOnboardingLaunch.still)
                .transition(.opacity)
                .zIndex(1)
            }
        }
    }
}
