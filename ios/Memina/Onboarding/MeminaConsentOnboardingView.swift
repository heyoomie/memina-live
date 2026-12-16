import SwiftUI

/// Draft consent copy. Bump `version` when the text changes.
nonisolated enum MeminaConsentText {
    static let version = "draft-2026-12-11"
    static var title: String { String(memina: "Before we start") }
    static var lead: String { String(memina: "Memina listens to your day, so here is what it does with what it hears") }

    static var recordingTitle: String { String(memina: "Recording and processing") }
    static var recordingBody: String { String(memina: "Recording captures speech around you. Memina turns it into text on its servers to make your meetings, tasks, decisions and day summaries") }

    static var othersTitle: String { String(memina: "People around you") }
    static var othersBody: String { String(memina: "A recording may also capture people near you. Tell them that you record and ask for their consent where the law requires it. You are responsible for recording other people") }

    // A voice that identifies a person is biometric data for Roskomnadzor, so it has its own consent.
    static var voiceTitle: String { String(memina: "Voice profiles") }
    static var voiceBody: String { String(memina: "Memina keeps a profile of your voice to tell you apart from others. A voice that identifies a person is biometric data, so it needs your separate consent. Add someone else's voice only with their consent") }

    static var trainingTitle: String { String(memina: "Help improve Memina") }
    static var trainingBody: String { String(memina: "Let the Memina team use your recordings to improve its models. Without this, your recordings are never used for training") }

    static var dataTitle: String { String(memina: "Your data") }
    static var storedTitle: String { String(memina: "Stored in Russia") }
    static var storedBody: String { String(memina: "Your recordings and their text are kept on Memina servers in Russia") }
    static var listensTitle: String { String(memina: "Who listens") }
    static var listensBody: String { String(memina: "Only you play your recordings. The Memina team listens to one only when you send it to support") }
    static var deleteTitle: String { String(memina: "Delete any time") }
    static var deleteBody: String { String(memina: "Delete a recording, or your account with all its data, in Settings, Privacy & data") }

    static var required: String { String(memina: "Required") }
    static var optional: String { String(memina: "Optional") }
    static var agree: String { String(memina: "Agree and continue") }
}

/// What the person agreed to and when. Kept with the onboarding draft; the rehearsal stores nothing.
nonisolated struct MeminaConsents: Equatable {
    var recording = false
    var others = false
    var voiceProfiles = false
    var training = false
    var version = MeminaConsentText.version
    var agreedAt: Date?

    /// Voice profiles have their own agreement. Training remains optional.
    var requiredGiven: Bool { recording && others && voiceProfiles }
}

/// The page right after sign-up, before the steps start.
/// Not counted as a step, as sign-in isn't.
struct MeminaConsentOnboardingView: View {
    @Binding var consents: MeminaConsents
    let back: () -> Void
    let agree: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var still
    @State private var legalPage: MeminaLegalPage?
    @State private var moreBelow = false
    /// The agreements whose full text is open; each shows its first line until opened.
    @State private var expanded: Set<String> = []
    @State private var lineHeight: CGFloat = 20
    /// From a title's first baseline up to the middle of its capitals, so the box sits level with it.
    @ScaledMetric(relativeTo: .headline) private var titleMiddle: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: back) {
                    HStack(spacing: 8) {
                        MeminaNavigationArrow.back.frame(width: 18, height: 18)
                        Text("Back")
                    }
                }
                .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
                .accessibilityLabel("Back to account entry")
                    .accessibilityIdentifier("consent-back")
                Spacer(minLength: 0)
            }
            .padding(.leading, 14).padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(MeminaConsentText.title)
                        .meminaText(.screenTitle)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("consent-heading")
                    Text(MeminaConsentText.lead)
                        .meminaText(.body)
                        .foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 14) {
                        choice(MeminaConsentText.recordingTitle, MeminaConsentText.recordingBody, required: true,
                               isOn: $consents.recording, id: "consent-recording")
                        // The notice card for people nearby is gone with its link.
                        choice(MeminaConsentText.othersTitle, MeminaConsentText.othersBody, required: true,
                               isOn: $consents.others, id: "consent-others")
                        choice(MeminaConsentText.voiceTitle, MeminaConsentText.voiceBody, required: true,
                               isOn: $consents.voiceProfiles, id: "consent-voice")
                        choice(MeminaConsentText.trainingTitle, MeminaConsentText.trainingBody, required: false,
                               isOn: $consents.training, id: "consent-training")
                    }
                    .padding(.top, 28)

                    Text(MeminaConsentText.dataTitle)
                        .meminaText(.rowTitle)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 34)
                    VStack(alignment: .leading, spacing: 16) {
                        fact("database", MeminaConsentText.storedTitle, MeminaConsentText.storedBody)
                        fact("eye", MeminaConsentText.listensTitle, MeminaConsentText.listensBody)
                        fact("trash", MeminaConsentText.deleteTitle, MeminaConsentText.deleteBody)
                    }
                    .padding(.top, 14)

                    HStack(spacing: 24) {
                        legalLink("Privacy Policy", id: "consent-privacy") { legalPage = .privacy }
                        legalLink("Terms of Use", id: "consent-terms") { legalPage = .terms }
                    }
                    .padding(.top, 22)
                }
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            // The cut edge above the action fades while more is below.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height < geometry.contentSize.height - 1
            } action: { _, value in moreBelow = value }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(moreBelow ? 0 : 1)],
                                   startPoint: .top, endPoint: .bottom).frame(height: 36)
                }
            }

            Button {
                consents.agreedAt = .now
                consents.version = MeminaConsentText.version
                agree()
            } label: {
                Text(MeminaConsentText.agree)
            }
            .buttonStyle(T3LoginButtonStyle(variant: .primary))
            .disabled(!consents.requiredGiven)
            .animation(still ? nil : T3LoginTheme.transition, value: consents.requiredGiven)
            .accessibilityHint(consents.requiredGiven ? "" : "Agree to the three required items")
            .accessibilityIdentifier("consent-continue")
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("consent-page")
        .fullScreenCover(item: $legalPage) { page in
            MeminaWebPage(url: page.url) { legalPage = nil }
                .ignoresSafeArea()
                .accessibilityIdentifier("consent-legal-page")
        }
    }

    /// One agreement: the box and its title with Required or Optional toggle it; under them the
    /// first line of what it means, and the arrow opens the rest. A collapsed
    /// line fades out at its end instead of an ellipsis.
    private func choice(_ title: String, _ body: String, required: Bool,
                        isOn: Binding<Bool>, id: String) -> some View {
        let open = expanded.contains(id)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                isOn.wrappedValue.toggle()
            } label: {
                // The box and the tag sit level with the title's first line, however long it runs
                //; the title keeps one line beside them at the default size.
                HStack(alignment: .firstLineMiddle, spacing: 0) {
                    MeminaConsentBox(on: isOn.wrappedValue)
                    Text(title)
                        .meminaText(.rowTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .alignmentGuide(.firstLineMiddle) { $0[.firstTextBaseline] - titleMiddle }
                        .padding(.leading, 12)
                    Spacer(minLength: 8)
                    Text(required ? MeminaConsentText.required : MeminaConsentText.optional)
                        .meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The row keeps a 44 point target without pushing the words under it away.
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .contentShape(.rect)
                .padding(.vertical, -12)
            }
            .buttonStyle(T3OnboardingRowStyle())
            .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(isOn.wrappedValue ? "Agreed" : "Not agreed")
            .accessibilityHint("\(required ? "Required" : "Optional"). \(body)")
            .accessibilityAddTraits(isOn.wrappedValue ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier(id)

            Button {
                withAnimation(still ? nil : T3LoginTheme.transition) {
                    if open { expanded.remove(id) } else { expanded.insert(id) }
                }
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Text(body)
                        .meminaText(.secondary)
                        .foregroundStyle(T3LoginTheme.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .frame(height: open ? nil : lineHeight, alignment: .top)
                        .clipped()
                        .mask {
                            HStack(spacing: 0) {
                                Color.black
                                LinearGradient(colors: [.black, .black.opacity(open ? 1 : 0)],
                                               startPoint: .leading, endPoint: .trailing)
                                    .frame(width: 48)
                            }
                        }
                    T3LoginIcon(name: "chevron-down", size: 18)
                        .foregroundStyle(T3LoginTheme.muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .frame(height: lineHeight)
                }
                .padding(.leading, 30)
                .frame(minHeight: 44, alignment: .top)
                .contentShape(.rect)
            }
            .buttonStyle(T3OnboardingRowStyle())
            .accessibilityLabel(open ? "Less about \(title)" : "More about \(title)")
            .accessibilityValue(open ? body : "")
            .accessibilityIdentifier("\(id)-more")
        }
        // One line of the body's font, read from the font itself so Dynamic Type keeps it right.
        .background(alignment: .topLeading) {
            Text("Ag").meminaText(.secondary).hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { lineHeight = $0 }
                .accessibilityHidden(true)
        }
    }

    /// A plain fact about the data: a bare icon, a title and a line.
    private func fact(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            T3LoginIcon(name: icon, size: 20)
                .foregroundStyle(T3LoginTheme.muted)
                .frame(width: 24)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).meminaText(.item)
                Text(body)
                    .meminaText(.secondary)
                    .foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func legalLink(_ title: String, id: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            Text(title).underline().fixedSize()
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3OnboardingRowStyle())
        .meminaText(.caption)
        .foregroundStyle(T3LoginTheme.muted)
        .accessibilityHint("Opens it on the Memina website")
        .accessibilityIdentifier(id)
    }
}

private extension VerticalAlignment {
    /// The middle of a title's first line.
    struct FirstLineMiddle: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat { dimensions[VerticalAlignment.center] }
    }
    static let firstLineMiddle = VerticalAlignment(FirstLineMiddle.self)
}

/// T3 checkbox; its parent row retains the accessible 44 point target.
private struct MeminaConsentBox: View {
    let on: Bool
    var body: some View { T3OnboardingCheck(selected: on) }
}
