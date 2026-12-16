// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Outcome Screen
// description: A success, failure or empty outcome view sharing one choreography, where a ring draws, floods into a solid color block, the mark strokes in dark ink, one pulse lands with a haptic, and a heavy headline and a single signal action rise, with async retry and a details block for failures.
// category: feedback
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: glass-paywall-screen
// tags: [success, error, empty, retry, completion, haptic]

import SwiftUI

/// Success, failure or empty outcome view with one shared choreography: a ring, a solid block, an ink mark and one signal action.
/// - Parameters:
///   - outcome: `.success`, `.failure` or `.empty`. Sets the block, mark, and haptic.
///   - title: Headline, set heavy and tight.
///   - message: Supporting copy.
///   - primaryTitle: Primary button title when `retry` is not used.
///   - primaryAction: Primary button handler when `retry` is not used.
///   - retry: Optional async handler for failures; the primary button becomes "Try again" and shows a spinner until it returns.
///   - secondary: Optional quiet second action.
///   - details: Optional technical text behind a "Details" disclosure on failures.
///   - accent: Overrides the block color behind the mark. Defaults to the outcome's color in `style`.
///   - eyebrow: Optional small uppercase line above the title, such as "Synced 10:42".
///   - style: Block, signal and text colors. `.standard` is green for success, red for failure and Ice for empty, with a signal primary button.
struct MeminaOutcomeScreen: View {
    enum Outcome: Sendable { case success, failure, empty }

    /// A secondary button.
    struct Action {
        let title: String
        let handler: () -> Void

        init(_ title: String, handler: @escaping () -> Void) {
            self.title = title
            self.handler = handler
        }
    }

    /// Colors for the outcome. Defaults follow the Swift Pieces house palette and adapt to light and dark.
    struct Style: Sendable {
        /// Block behind the check.
        var success: Color
        /// Block behind the cross.
        var failure: Color
        /// Block behind the empty tray.
        var empty: Color
        /// Mark color on the blocks.
        var ink: Color
        /// Primary button fill: the one action color.
        var signal: Color
        /// Primary button text.
        var signalInk: Color
        /// Headline and drawing ring color.
        var text: Color
        /// Message, eyebrow and secondary action color.
        var muted: Color
        /// Details block background.
        var raised: Color

        init(
            success: Color = MeminaPieceTheme.success,
            failure: Color = MeminaPieceTheme.error,
            empty: Color = MeminaPieceTheme.ice,
            ink: Color = Style.blockInk,
            signal: Color = MeminaPieceTheme.ice,
            signalInk: Color = Style.blockInk,
            text: Color = MDSTheme.adaptive(\.text),
            muted: Color = MDSTheme.adaptive(\.secondary),
            raised: Color = MDSTheme.adaptive(\.surface2)
        ) {
            self.success = success
            self.failure = failure
            self.empty = empty
            self.ink = ink
            self.signal = signal
            self.signalInk = signalInk
            self.text = text
            self.muted = muted
            self.raised = raised
        }

        static let standard = Style()

        static var blockInk: Color { MeminaPieceTheme.ink }
    }

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var markSize: CGFloat = 112
    @State private var ringTrim: CGFloat = 0
    @State private var flood: CGFloat = 0
    @State private var markTrim: CGFloat = 0
    @State private var landed = false
    @State private var pulse = false
    @State private var copyVisible = false
    @State private var actionsVisible = false
    @State private var retryTask: Task<Void, Never>?
    @State private var isRetrying = false
    @State private var showsDetails = false

    private let outcome: Outcome
    private let title: String
    private let message: String?
    private let primaryTitle: String
    private let primaryAction: () -> Void
    private let retry: (() async -> Void)?
    private let secondary: Action?
    private let details: String?
    private let accentOverride: Color?
    private let eyebrow: String?
    private let style: Style

    init(
        outcome: Outcome,
        title: String,
        message: String? = nil,
        primaryTitle: String = String(memina: "Continue"),
        primaryAction: @escaping () -> Void = {},
        retry: (() async -> Void)? = nil,
        secondary: Action? = nil,
        details: String? = nil,
        accent: Color? = nil,
        eyebrow: String? = nil,
        style: Style = .standard
    ) {
        self.outcome = outcome
        self.title = title
        self.message = message
        self.primaryTitle = primaryTitle
        self.primaryAction = primaryAction
        self.retry = retry
        self.secondary = secondary
        self.details = details
        self.accentOverride = accent
        self.eyebrow = eyebrow
        self.style = style
    }

    private var block: Color {
        if let accentOverride { return accentOverride }
        switch outcome {
        case .success: return style.success
        case .failure: return style.failure
        case .empty: return style.empty
        }
    }

    private var usesRetry: Bool { outcome == .failure && retry != nil }

    var body: some View {
        VStack(spacing: 0) {
            mark
                .padding(.bottom, 28)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .meminaText(.counter)
                        .tracking(1)
                        .foregroundStyle(style.muted)
                }
                Text(title)
                    .meminaText(.screenTitle)
                    .tracking(-1.2)
                    .foregroundStyle(style.text)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message)
                        .font(MeminaPieceFont.body)
                        .foregroundStyle(style.muted)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(copyVisible ? 1 : 0)
            .offset(y: copyVisible ? 0 : 14)

            VStack(spacing: 6) {
                Button {
                    if usesRetry { retryTask = Task { await performRetry() } } else { primaryAction() }
                } label: {
                    ZStack {
                        Text(usesRetry ? String(memina: "Try again") : primaryTitle).opacity(isRetrying ? 0 : 1)
                        ProgressView().tint(style.signalInk).opacity(isRetrying ? 1 : 0)
                    }
                    .meminaText(.button)
                    .foregroundStyle(style.signalInk)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(style.signal, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(Press())
                .disabled(isRetrying)
                .animation(.smooth(duration: 0.2), value: isRetrying)
                .accessibilityLabel(isRetrying ? String(memina: "Retrying") : (usesRetry ? String(memina: "Try again") : primaryTitle))

                if let secondary {
                    Button(secondary.title, action: secondary.handler)
                        .meminaText(.button)
                        .foregroundStyle(style.muted)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(.rect)
                        .disabled(isRetrying)
                }

                if outcome == .failure, let details {
                    detailsBlock(details)
                        .padding(.top, secondary == nil ? 10 : 2)
                }
            }
            .padding(.top, 32)
            .opacity(actionsVisible ? 1 : 0)
            .offset(y: actionsVisible ? 0 : 10)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: landed) { _, new in new && outcome == .success }
        .sensoryFeedback(.error, trigger: landed) { _, new in new && outcome == .failure }
        .sensoryFeedback(.impact(weight: .light), trigger: landed) { _, new in new && outcome == .empty }
        .task { await play() }
        .onDisappear { retryTask?.cancel() }
    }

    /// Drawing ring, the block that floods out of it, the ink mark, and the single pulse behind them.
    private var mark: some View {
        let line = max(3, markSize * 0.03)
        return ZStack {
            Circle()
                .stroke(block, lineWidth: 2)
                .scaleEffect(pulse ? 1.45 : 1)
                .opacity(pulse ? 0 : 1)
                .opacity(landed ? 1 : 0)
            Circle()
                .trim(from: 0, to: ringTrim)
                .stroke(style.text, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(line / 2)
                .opacity(flood < 1 ? 1 : 0)
            Circle()
                .fill(block)
                .scaleEffect(flood)
            Glyph(outcome: outcome)
                .trim(from: 0, to: markTrim)
                .stroke(style.ink, style: StrokeStyle(lineWidth: markSize * 0.075, lineCap: .round, lineJoin: .round))
                .padding(markSize * (outcome == .failure ? 0.34 : 0.3))
        }
        .frame(width: markSize, height: markSize)
    }

    private func detailsBlock(_ details: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy) { showsDetails.toggle() }
            } label: {
                HStack {
                    Text("Details").meminaText(.button)
                    Spacer()
                    MeminaPieceIcon("chevron.down")
                        .font(MeminaPieceFont.caption.weight(.bold))
                        .rotationEffect(.degrees(showsDetails ? 180 : 0))
                }
                .foregroundStyle(style.text)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(MeminaSoftPressStyle())
            .accessibilityValue(showsDetails ? "Expanded" : "Collapsed")

            if showsDetails {
                Text(details)
                    .font(MeminaPieceFont.footnote)
                    .foregroundStyle(style.muted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 16)
        .background(style.raised, in: .rect(cornerRadius: 18, style: .continuous))
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
    }

    private func play() async {
        guard !reduceMotion else {
            ringTrim = 1
            flood = 1
            markTrim = 1
            landed = true
            copyVisible = true
            actionsVisible = true
            return
        }
        withAnimation(.easeInOut(duration: 0.5)) { ringTrim = 1 }
        try? await Task.sleep(for: .seconds(0.4))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.3)) { flood = 1 }
        try? await Task.sleep(for: .seconds(0.16))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.32)) { markTrim = 1 }
        try? await Task.sleep(for: .seconds(0.26))
        guard !Task.isCancelled else { return }
        landed = true
        withAnimation(.easeOut(duration: 0.75)) { pulse = true }
        withAnimation(.spring(duration: 0.55, bounce: 0.2)) { copyVisible = true }
        try? await Task.sleep(for: .seconds(0.12))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.55, bounce: 0.2)) { actionsVisible = true }
    }

    private func performRetry() async {
        guard let retry, !isRetrying else { return }
        isRetrying = true
        await retry()
        isRetrying = false
    }

    private struct Press: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.9 : 1)
                .animation(configuration.isPressed ? .spring(duration: 0.12, bounce: 0) : .spring(duration: 0.4, bounce: 0.45), value: configuration.isPressed)
        }
    }

    /// Check, cross, or an open tray, each drawn as one path so `trim` strokes it in order.
    private struct Glyph: Shape {
        var outcome: Outcome

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
            switch outcome {
            case .failure:
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + w, y: y + h))
                path.move(to: CGPoint(x: x + w, y: y))
                path.addLine(to: CGPoint(x: x, y: y + h))
            case .success:
                path.move(to: CGPoint(x: x, y: y + h * 0.54))
                path.addLine(to: CGPoint(x: x + w * 0.36, y: y + h * 0.88))
                path.addLine(to: CGPoint(x: x + w, y: y + h * 0.14))
            case .empty:
                path.move(to: CGPoint(x: x, y: y + h * 0.56))
                path.addLine(to: CGPoint(x: x + w * 0.3, y: y + h * 0.56))
                path.addLine(to: CGPoint(x: x + w * 0.38, y: y + h * 0.74))
                path.addLine(to: CGPoint(x: x + w * 0.62, y: y + h * 0.74))
                path.addLine(to: CGPoint(x: x + w * 0.7, y: y + h * 0.56))
                path.addLine(to: CGPoint(x: x + w, y: y + h * 0.56))
                path.addLine(to: CGPoint(x: x + w, y: y + h))
                path.addLine(to: CGPoint(x: x, y: y + h))
                path.closeSubpath()
                path.move(to: CGPoint(x: x + w * 0.18, y: y + h * 0.3))
                path.addLine(to: CGPoint(x: x + w * 0.82, y: y + h * 0.3))
                path.move(to: CGPoint(x: x + w * 0.3, y: y + h * 0.06))
                path.addLine(to: CGPoint(x: x + w * 0.7, y: y + h * 0.06))
            }
            return path
        }
    }
}

