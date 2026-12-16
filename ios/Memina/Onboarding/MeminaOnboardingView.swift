import SafariServices
import SwiftUI
import UIKit

/// The ocean never changes its frame. The sign-in panel slides over it.
struct MeminaOnboardingView: View {
    @Environment(\.meminaPieceReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var emailMode = false
    /// The sign-in choices' own height; the panel rises to fit them at any text size.
    @State private var providersHeight: CGFloat = 256
    @State private var profileMode = MeminaOnboardingLaunch.profile
    /// The consents right after sign-up, before the steps.
    @State private var consentMode = MeminaOnboardingLaunch.consent
    #if DEBUG
    @State private var finishMode = false
    @State private var birthdayMode = false
    #endif
    @State private var profileDraft = MeminaOnboardingProfileDraft()
    @State private var languageMode = MeminaOnboardingLaunch.setupLanguage
    @State private var emailAction: EmailAction = .signIn
    var developerContinue: (() -> Void)? = nil
    @State private var draft = MeminaSignInDraft()
    @State private var submitted = false
    @State private var revealsPassword = false
    @State private var notice: String?
    @State private var keyboardInset: CGFloat = 0
    @State private var focused: Field?
    @State private var legalPage: MeminaLegalPage?
    private enum Field: Hashable { case email, password }
    private enum EmailAction: String, CaseIterable {
        // Sign up comes first; Sign in stays the starting choice.
        case signUp = "signup", signIn = "signin"
        var title: LocalizedStringResource { self == .signIn ? "Sign in" : "Sign up" }
        var unavailableMessage: String {
            self == .signIn ? String(memina: "Sign-in is not available yet") : String(memina: "Sign-up is not available yet")
        }
    }
    private let panelColor = T3LoginTheme.background
    private let muted = T3LoginTheme.muted
    private let accent = T3LoginTheme.primary
    private var unavailableMessage: String { emailMode ? emailAction.unavailableMessage : EmailAction.signIn.unavailableMessage }
    private var ambientStill: Bool { still || MeminaOnboardingLaunch.quiet }
    private var slide: Animation? { still ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.2) }
    #if DEBUG
    private var birthdayFade: Animation? { still ? nil : .smooth(duration: 0.45) }
    #endif

    var body: some View {
        Group {
            #if DEBUG
            if finishMode, let developerContinue {
                MeminaOnboardingDoneView(
                    back: { withAnimation(slide) { finishMode = false; profileMode = true } },
                    finish: developerContinue)
                    .compositingGroup()
                    .transition(.opacity)
            } else if birthdayMode {
                MeminaBirthdayPicker(initial: profileDraft.birthday,
                    back: { withAnimation(birthdayFade) { birthdayMode = false; languageMode = true } },
                    finish: { birthday in
                        withAnimation(birthdayFade) {
                            profileDraft.birthday = birthday
                            birthdayMode = false
                            profileMode = true
                        }
                    })
                    .compositingGroup()
                    .transition(.opacity)
            } else if languageMode {
                MeminaSetupOnboardingView(draft: $profileDraft,
                    back: {
                        withAnimation(slide) {
                            languageMode = false
                            consentMode = true
                        }
                    },
                    finish: {
                        withAnimation(birthdayFade) {
                            languageMode = false
                            birthdayMode = true
                        }
                    })
                    .compositingGroup()
                    .transition(.opacity)
            } else {
                profileOrAccount
            }
            #else
            profileOrAccount
            #endif
        }
        // Steps cross-fade over the page color, so Home never shows through the middle of a change.
        .background(T3LoginTheme.background.ignoresSafeArea())
        .environment(\.meminaGlyphAccent, T3LoginTheme.primary)
    }

    private var profileOrAccount: some View {
        Group {
            if profileMode {
                MeminaProfileOnboardingView(draft: $profileDraft,
                    back: {
                        #if DEBUG
                        if developerContinue != nil {
                            withAnimation(birthdayFade) { profileMode = false; birthdayMode = true }
                            return
                        }
                        #endif
                        withAnimation(slide) {
                            profileMode = false; consentMode = true
                        }
                    },
                    continueOnboarding: {
                        #if DEBUG
                        guard developerContinue != nil else { return }
                        withAnimation(slide) { profileMode = false; finishMode = true }
                        #endif
                    },
                    exitPreview: developerContinue)
                    .compositingGroup()
                    .transition(.opacity)
            } else if consentMode {
                MeminaConsentOnboardingView(consents: $profileDraft.consents,
                    back: { withAnimation(slide) { consentMode = false } },
                    agree: {
                        withAnimation(slide) {
                            consentMode = false
                            #if DEBUG
                            // The app language comes first, so the name and everything after it read in it.
                            if developerContinue != nil { languageMode = true; return }
                            #endif
                            profileMode = true
                        }
                    })
                    .compositingGroup()
                    .transition(.opacity)
            } else {
                // One layer while it fades, so the ocean under the sign-in panel never shows through it.
                accountEntry.compositingGroup().transition(.opacity)
            }
        }
    }

    private var accountEntry: some View {
        GeometryReader { geometry in
            // Keep the full rounded corner above the ocean's bottom edge, and the whole panel on screen
            // (24 above the choices and 12 below them inside the panel).
            let collapsedTop = max(0, min(geometry.size.width + 30, geometry.size.height - providersHeight - 36))
            let top = emailMode ? -geometry.safeAreaInsets.top : collapsedTop
            ZStack(alignment: .top) {
                MeminaFooterWater(active: !emailMode && !ambientStill)
                    .frame(width: geometry.size.width,
                           height: collapsedTop + geometry.safeAreaInsets.top + MeminaMobileCorners.largeContainer)
                    .offset(y: -geometry.safeAreaInsets.top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(emailMode)
                panel
                    // The surface reaches the screen edge; controls stay below the status bar.
                    .padding(.top, emailMode ? geometry.safeAreaInsets.top : 0)
                    .frame(width: geometry.size.width, height: max(0, geometry.size.height - top))
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: emailMode ? 0 : MeminaMobileCorners.largeContainer,
                                               topTrailingRadius: emailMode ? 0 : MeminaMobileCorners.largeContainer)
                            .fill(panelColor)
                            .ignoresSafeArea(.container, edges: .bottom)

                    }
                    .offset(y: top)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("signin-panel")
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
                guard let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
                let overlap = max(0, geometry.frame(in: .global).maxY - frame.minY)
                let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
                withAnimation(still ? nil : .easeOut(duration: duration)) { keyboardInset = overlap }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(T3LoginTheme.background.ignoresSafeArea())
        .foregroundStyle(T3LoginTheme.text)
        .tint(accent)
        .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
        .task(id: emailMode) {
            guard emailMode else { return }
            do { try await Task.sleep(for: .milliseconds(still ? 0 : 300)) }
            catch { return }
            guard !Task.isCancelled, emailMode, !profileMode else { return }
            focused = .email
        }
        .onDisappear { draft.password = "" }
        .fullScreenCover(item: $legalPage) { page in
            MeminaWebPage(url: page.url) { legalPage = nil }
                .ignoresSafeArea()
                .accessibilityIdentifier("auth-legal-page")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memina-onboarding")
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if emailMode {
                HStack {
                    Button { closeEmail() } label: {
                        HStack(spacing: 8) {
                            MeminaNavigationArrow.back.frame(width: 18, height: 18)
                            Text("Back to sign-in options", tableName: "MeminaEntry")
                                .meminaText(.button)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
                    .accessibilityIdentifier("signin-back")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, keyboardInset > 0 ? 12 : 4)
            }
            GeometryReader { available in
                ScrollView {
                    VStack(spacing: 0) {
                        if emailMode { emailForm } else { providers }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, emailMode ? 12 : 24)
                    .padding(.bottom, 12)
                    // Use spare height for a higher optical center without crowding the keyboard.
                    .padding(.bottom, emailMode ? min(64, max(0, available.size.height - 440)) : 0)
                    .frame(width: available.size.width)
                    .frame(minHeight: available.size.height, alignment: emailMode ? .center : .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.never)
            }
            #if DEBUG
            if emailMode, developerContinue != nil {
                Button {
                    focused = nil
                    withAnimation(slide) { consentMode = true }
                } label: {
                    Text("Continue preview", tableName: "MeminaEntry")
                }
                .buttonStyle(T3LoginButtonStyle(variant: .ghost))
                .padding(.horizontal, 24)
                .accessibilityIdentifier("onboarding-dev-continue")
            }
            #endif
        }
        .padding(.bottom, keyboardInset)
    }

    private var providers: some View {
        VStack(spacing: 0) {
            Text("Welcome to Memina")
                .meminaText(.screenTitle)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("signin-heading")
                .padding(.bottom, 24)
            VStack(spacing: 10) {
                providerButton("Continue with Google", asset: "MeminaSignInGoogle", identifier: "signin-google") {
                    showUnavailableSignIn()
                }
                providerButton("Continue with Apple", asset: "MeminaSignInApple", identifier: "signin-apple") {
                    showUnavailableSignIn()
                }
                Button { openEmail() } label: {
                    HStack(spacing: 12) {
                        T3LoginIcon(name: "mail")
                        Text("Use email and password")
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(T3LoginButtonStyle())
                .accessibilityIdentifier("signin-email-option")
            }
            // Right under the buttons that caused it; the line is reserved, so nothing below moves.
            reservedMessage(notice, candidates: [EmailAction.signIn.unavailableMessage],
                            identifier: "signin-notice", alignment: .center)
                .padding(.top, 10)
            MeminaOnboardingSocials()
                .padding(.top, 6)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { providersHeight = $0 }
    }

    private func providerButton(_ title: LocalizedStringResource, asset: String, identifier: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(asset).resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
                Text(memina: title)
            }
        }
        .buttonStyle(T3LoginButtonStyle(variant: .outline))
        .accessibilityIdentifier(identifier)
    }

    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            emailActionPicker
                .padding(.bottom, 24)

            VStack(spacing: 12) {
                signInField("Email", field: .email, error: submitted ? draft.emailError : nil) {
                    MeminaSignInTextField(text: $draft.email, kind: .email,
                        focused: Binding(get: { focused == .email },
                                         set: { if $0 { focused = .email } else if focused == .email { focused = nil } }),
                        submit: { focused = .password })
                        .accessibilityLabel("Email")
                        .accessibilityIdentifier("signin-email")
                }
                signInField("Password", field: .password, error: submitted ? draft.passwordError : nil) {
                    MeminaSignInTextField(text: $draft.password, kind: .password, revealed: revealsPassword,
                        focused: Binding(get: { focused == .password },
                                         set: { if $0 { focused = .password } else if focused == .password { focused = nil } }),
                        submit: submitEmail)
                }
            }
            Button { submitEmail() } label: {
                MeminaEmailSubmitLabel(signUp: String(memina: EmailAction.signUp.title),
                                       signIn: String(memina: EmailAction.signIn.title),
                                       isSigningIn: emailAction == .signIn, motion: slide)
            }
            .buttonStyle(T3LoginButtonStyle())
            .accessibilityRepresentation {
                Button(action: submitEmail) { Text(memina: emailAction.title) }
                    .accessibilityIdentifier("signin-submit")
            }
            .padding(.top, 12)

            // The answer to the button sits right under it, before the policy link.
            reservedMessage(notice, candidates: EmailAction.allCases.map(\.unavailableMessage),
                            identifier: "signin-notice", alignment: .center)
                .padding(.top, 10)
            legalLinks
        }
    }

    private var emailActionPicker: some View {
        HStack(spacing: 2) {
            ForEach(EmailAction.allCases, id: \.self) { action in
                Button {
                    guard emailAction != action else { return }
                    submitted = false
                    notice = nil
                    emailAction = action
                } label: {
                    Text(memina: action.title)
                }
                .buttonStyle(T3LoginButtonStyle(variant: .segmented, selected: emailAction == action,
                                               drawsSelectionBackground: false))
                .accessibilityAddTraits(emailAction == action ? .isSelected : [])
                .accessibilityIdentifier("auth-mode-\(action.rawValue)")
            }
        }
        .background {
            GeometryReader { geometry in
                let segmentWidth = max(0, (geometry.size.width - 2) / 2)
                RoundedRectangle(cornerRadius: T3OnboardingGeometry.insetRadius, style: .continuous)
                    .fill(T3LoginTheme.input.opacity(0.72))
                    .frame(width: segmentWidth, height: geometry.size.height)
                    .offset(x: emailAction == .signIn ? segmentWidth + 2 : 0)
                    .animation(slide, value: emailAction)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .padding(T3OnboardingGeometry.cardInset)
        .background(T3LoginTheme.input.opacity(0.4), in: .rect(cornerRadius: MeminaMobileCorners.container))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Account access")
    }

    /// Terms of Use beside the Privacy Policy; both open their pages on the memina website,
    /// in an in-app browser so onboarding stays where it was.
    private var legalLinks: some View {
        let terms = legalLink("Terms of Use", hint: "Opens the terms of use on the Memina website", identifier: "auth-terms") { legalPage = .terms }
        let privacy = legalLink("Privacy Policy", hint: "Opens the privacy policy on the Memina website", identifier: "auth-privacy") { legalPage = .privacy }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { terms; privacy }
            VStack(spacing: 0) { terms; privacy }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func legalLink(_ title: LocalizedStringResource, hint: LocalizedStringResource, identifier: String, open: @escaping () -> Void) -> some View {
        Button {
            focused = nil
            open()
        } label: {
            Text(memina: title).underline().fixedSize(horizontal: false, vertical: true)
                .meminaText(.navigation)
                .foregroundStyle(muted)
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
        .accessibilityHint(Text(memina: hint))
        .accessibilityIdentifier(identifier)
    }

    /// The shared account field surrounds our stable secure input.
    private func signInField<Content: View>(_ title: LocalizedStringResource, field: Field, error: String?,
                                           @ViewBuilder content: () -> Content) -> some View {
        T3LoginField(label: title, focused: focused == field, error: error,
                           messages: field == .email
                               ? [MeminaSignInDraft.requiredEmailMessage, MeminaSignInDraft.invalidEmailMessage]
                               : [MeminaSignInDraft.requiredPasswordMessage],
                           messageIdentifier: field == .email ? "signin-email-error" : "signin-password-error",
                           messageMotion: slide,
                           focus: { focused = field }) {
            // The eye sits over the input, so the password field is exactly as tall as the email field.
            content()
                .padding(.trailing, field == .password ? 32 : 0)
                .overlay(alignment: .trailing) {
                    if field == .password {
                        T3LoginIconButton(icon: revealsPassword ? "eye-off" : "eye",
                                      label: revealsPassword ? "Hide password" : "Show password") { revealsPassword.toggle() }
                        .accessibilityIdentifier("signin-password-visibility")
                        .padding(.trailing, -11)
                    }
                }
        }
    }

    /// Measure the actual messages at the current width and Dynamic Type size
    /// even before validation. Showing or clearing an error cannot move the form.
    private func reservedMessage(_ message: String?, candidates: [String], identifier: String,
                                 alignment: HorizontalAlignment = .leading) -> some View {
        ZStack(alignment: Alignment(horizontal: alignment, vertical: .top)) {
            ForEach(candidates, id: \.self) { candidate in
                Text(candidate).hidden().accessibilityHidden(true)
            }
            if let message {
                Text(message).accessibilityIdentifier(identifier)
            }
        }
        .meminaText(.caption)
        .foregroundStyle(T3LoginTheme.error)
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
    }

    private func openEmail() {
        notice = nil
        withAnimation(slide) { emailMode = true }
    }

    private func closeEmail() {
        focused = nil
        notice = nil
        submitted = false
        draft.password = ""
        revealsPassword = false
        withAnimation(slide) { emailMode = false; keyboardInset = 0 }
    }

    private func submitEmail() {
        submitted = true
        notice = nil
        if draft.emailError != nil { focused = .email }
        else if draft.passwordError != nil { focused = .password }
        else { focused = nil; showUnavailableSignIn() }
    }

    private func showUnavailableSignIn() {
        // AccountStore is a local profile, not an authentication session. Never
        // dismiss this screen or write an account on an unverified sign-in attempt.
        notice = unavailableMessage
    }
}

private struct MeminaEmailSubmitLabel: View {
    let signUp: String
    let signIn: String
    let isSigningIn: Bool
    let motion: Animation?

    var body: some View {
        let currentTitle = Text(verbatim: isSigningIn ? signIn : signUp)
        if let motion {
            let signUpPrefix = prefix(of: signUp)
            let signInPrefix = prefix(of: signIn)
            let sharedPrefix = !signUpPrefix.isEmpty && signUpPrefix == signInPrefix
            ViewThatFits(in: .horizontal) {
                ZStack(alignment: sharedPrefix ? .leading : .center) {
                    title(signUp, prefix: signUpPrefix, sharedPrefix: sharedPrefix, entering: false)
                    title(signIn, prefix: signInPrefix, sharedPrefix: sharedPrefix, entering: true)
                }
                .fixedSize()
                .clipped()
                .animation(motion, value: isSigningIn)
                currentTitle
            }
        } else {
            currentTitle
        }
    }

    private func prefix(of title: String) -> Substring {
        guard let space = title.lastIndex(where: \.isWhitespace) else { return title.prefix(0) }
        return title[...space]
    }

    private func title(_ title: String, prefix: Substring, sharedPrefix: Bool, entering: Bool) -> some View {
        let leading = Text(verbatim: String(prefix))
        let lastWord = Text(verbatim: String(title.dropFirst(prefix.count))).customAttribute(MeminaGlyphChangedWord())
        return Text("\(leading)\(lastWord)")
            .textRenderer(LastWordRoll(progress: isSigningIn ? 1 : 0, entering: entering, sharedPrefix: sharedPrefix))
    }

    private struct LastWordRoll: TextRenderer {
        var progress: Double
        let entering: Bool
        let sharedPrefix: Bool

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            for line in layout {
                for run in line {
                    guard run[MeminaGlyphChangedWord.self] != nil else {
                        var prefix = context
                        prefix.opacity = sharedPrefix ? (entering ? 0 : 1) : visibility(at: progress)
                        prefix.draw(run)
                        continue
                    }
                    for (index, letter) in run.enumerated() {
                        // Both titles use the same stagger, so a second tap reverses the roll in place.
                        let delay = 0.18 * Double(index) / Double(max(1, run.count - 1))
                        let fraction = min(1, max(0, (progress - delay) / 0.82))
                        let visible = visibility(at: fraction)
                        var glyph = context
                        glyph.opacity = visible
                        let travel = letter.typographicBounds.rect.height * (1 - visible)
                        glyph.translateBy(x: 0, y: entering ? travel : -travel)
                        glyph.draw(letter)
                    }
                }
            }
        }

        private func visibility(at progress: Double) -> Double {
            entering ? progress : 1 - progress
        }
    }
}

/// The same privacy guide that More opens, so sign-up never sends people to an unpublished site.
/// The legal pages live on the website.
nonisolated enum MeminaLegalPage: String, Identifiable {
    case terms, privacy
    var id: String { rawValue }
    var url: URL {
        switch self {
        case .terms: URL(string: "https://memina.tech/terms")!
        case .privacy: URL(string: "https://memina.tech/privacy")!
        }
    }
}

/// A website page in the system's in-app browser; its own Done button closes it.
struct MeminaWebPage: UIViewControllerRepresentable {
    let url: URL
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(close: close) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.preferredControlTintColor = UIColor(T3LoginTheme.primary)
        browser.preferredBarTintColor = UIColor(T3LoginTheme.background)
        browser.dismissButtonStyle = .done
        browser.delegate = context.coordinator
        return browser
    }

    func updateUIViewController(_ browser: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { close() }
    }
}
