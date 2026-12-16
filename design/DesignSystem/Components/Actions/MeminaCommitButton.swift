// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Commit Button
// description: "An async action button driven by one idle/loading/success/error/disabled phase: a signal capsule collapses to a spinning ring, closes it and blooms into a sage success block with a drawn check, or re-expands as a butter error block that shakes and doubles as retry."
// category: controls
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: swipe-to-confirm
// tags: [button, loading, success, error, async, haptics]

import SwiftUI

/// Async action button whose whole lifecycle is one bound `phase`.
/// - Parameters:
///   - title: Idle label.
///   - phase: Bound `.idle`, `.loading`, `.success`, `.error(message)` or `.disabled`. The button returns itself to `.idle` after a success hold.
///   - tint: Overrides the style's fill while idle and loading, with white ink. `nil` uses `style.fill`.
///   - errorTint: Overrides the style's error fill, with white ink. `nil` uses `style.errorFill`.
///   - successHold: How long the success state stays before the label expands back.
///   - successTitle: Text shown beside the check on success, such as "Saved". `nil` keeps the success state a closed circle.
///   - style: Fills, ink, height and type. `.standard` is the house palette: signal, green for success, red for errors.
///   - action: Tap handler. Set `phase` to `.loading` inside it and to `.success` or `.error` when the work finishes.
struct MeminaCommitButton: View {
    enum Phase: Equatable {
        case idle, loading, success, error(String), disabled

        var isError: Bool { if case .error = self { return true } else { return false } }
    }

    /// Colors and metrics for every phase. Colors adapt to light and dark.
    struct Style: Sendable {
        /// Idle and loading fill: the primary action color.
        var fill: Color
        /// Ink on `fill`, `successFill` and `errorFill`.
        var ink: Color
        /// Fill once the work succeeds.
        var successFill: Color
        /// Fill while showing an error.
        var errorFill: Color
        /// Fill and label color while `.disabled`.
        var disabledFill: Color
        var disabledInk: Color
        /// Height of the capsule; the loading circle uses the same diameter. Never below 44.
        var height: CGFloat
        /// Label font.
        var font: Font

        init(fill: Color = MeminaAppearance.accent, ink: Color = MDSTheme.adaptive(\.onAccent), successFill: Color = MeminaPieceTheme.success, errorFill: Color = MeminaPieceTheme.error, disabledFill: Color = MDSTheme.adaptive(\.surface2), disabledInk: Color = MDSTheme.adaptive(\.muted), height: CGFloat = 56, font: Font = MeminaPieceFont.body.weight(.semibold)) {
            self.fill = fill
            self.ink = ink
            self.successFill = successFill
            self.errorFill = errorFill
            self.disabledFill = disabledFill
            self.disabledInk = disabledInk
            self.height = Swift.max(height, 44)
            self.font = font
        }

        /// The Free house palette: Ice primary, green success, red error, dark ink.
        static let standard = Style()
    }

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Binding private var phase: Phase
    @State private var shownTitle: String
    @State private var ringClosed = false
    @State private var checkDrawn = false
    @State private var bloomed = false
    @State private var shakes = 0
    @State private var pressTicks = 0
    @State private var successTicks = 0
    @State private var errorTicks = 0
    @State private var flow: Task<Void, Never>?

    private let title: String
    private let tint: Color?
    private let errorTint: Color?
    private let successHold: Duration
    private let successTitle: String?
    private let style: Style
    private let action: () -> Void

    init(_ title: String, phase: Binding<Phase>, tint: Color? = nil, errorTint: Color? = nil, successHold: Duration = .milliseconds(900), successTitle: String? = nil, style: Style = .standard, action: @escaping () -> Void) {
        self.title = title
        self._phase = phase
        self.tint = tint
        self.errorTint = errorTint
        self.successHold = successHold
        self.successTitle = successTitle
        self.style = style
        self.action = action
        self._shownTitle = State(initialValue: title)
    }

    /// Loading, and success until the check has drawn (or for good when there is no success title).
    private var collapsed: Bool {
        phase == .loading || (phase == .success && !(bloomed && successTitle != nil))
    }

    private var fill: Color {
        switch phase {
        case .error: errorTint ?? style.errorFill
        case .success where ringClosed: style.successFill
        case .disabled: style.disabledFill
        default: tint ?? style.fill
        }
    }

    private var ink: Color {
        switch phase {
        case .disabled: style.disabledInk
        case .error: errorTint == nil ? style.ink : .white
        case .success where ringClosed: style.ink
        default: tint == nil ? style.ink : .white
        }
    }

    var body: some View {
        let shakeAllowed = !reduceMotion
        Button {
            pressTicks += 1
            action()
        } label: {
            ZStack {
                if collapsed {
                    ring.transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if phase == .success, let successTitle {
                    HStack(spacing: 10) {
                        checkDisc
                        Text(successTitle).font(style.font).lineLimit(1)
                    }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else {
                    HStack(spacing: 10) {
                        if phase.isError {
                            MeminaPieceIcon("exclamationmark", size: 12, scales: false)
                                .font(MeminaPieceFont.caption.weight(.black))
                                .foregroundStyle(errorTint ?? style.errorFill)
                                .frame(width: 22, height: 22)
                                .background(ink, in: Circle())
                                .transition(.scale.combined(with: .opacity))
                        }
                        Text(shownTitle)
                            .font(style.font)
                            .lineLimit(1)
                            .fixedSize()
                            .id(shownTitle)
                            .transition(reduceMotion ? .opacity : .push(from: .bottom).combined(with: .opacity))
                    }
                }
            }
            .foregroundStyle(ink)
            .frame(height: style.height)
            .frame(width: collapsed ? style.height : nil)
            .padding(.horizontal, collapsed ? 0 : 28)
            .background(fill, in: Capsule())
            .clipShape(Capsule())
            .contentShape(Capsule())
            .animation(reduceMotion ? .smooth(duration: 0.2) : .snappy(duration: 0.38, extraBounce: 0.08), value: collapsed)
            .animation(.snappy(duration: 0.3), value: shownTitle)
            .animation(.smooth(duration: 0.3), value: phase)
            .animation(.smooth(duration: 0.3), value: ringClosed)
        }
        .buttonStyle(Squash())
        .disabled(collapsed || phase == .success || phase == .disabled)
        .keyframeAnimator(initialValue: 0.0, trigger: shakes) { content, x in
            content.offset(x: shakeAllowed ? x : 0)
        } keyframes: { _ in
            // Three cycles, each smaller than the last.
            CubicKeyframe(-10, duration: 0.06)
            CubicKeyframe(9, duration: 0.06)
            CubicKeyframe(-6, duration: 0.06)
            CubicKeyframe(5, duration: 0.06)
            CubicKeyframe(-2, duration: 0.06)
            CubicKeyframe(0, duration: 0.06)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: pressTicks)
        .sensoryFeedback(.success, trigger: successTicks)
        .sensoryFeedback(.error, trigger: errorTicks)
        .onChange(of: phase) { _, new in respond(to: new) }
        .onAppear { respond(to: phase) }
        .onDisappear { flow?.cancel() }
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(phase.isError ? "Double tap to try again" : "")
    }

    /// Spinning arc while loading; on success the arc closes into a full ring, then the check draws.
    private var ring: some View {
        TimelineView(.animation(paused: phase != .loading || reduceMotion)) { context in
            let angle = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.0) * 360
            let side = style.height * 0.46
            ZStack {
                Circle().stroke(ink.opacity(0.22), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: ringClosed ? 1 : 0.28)
                    .stroke(ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(angle))
                    .animation(.spring(duration: 0.4, bounce: 0), value: ringClosed)
                Checkmark()
                    .trim(from: 0, to: checkDrawn ? 1 : 0)
                    .stroke(ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .padding(side * 0.26)
                    .animation(.spring(duration: 0.35, bounce: 0.1), value: checkDrawn)
            }
            .frame(width: side, height: side)
        }
    }

    /// The bloomed success mark: an ink disc with the check drawn in the success fill.
    private var checkDisc: some View {
        Checkmark()
            .trim(from: 0, to: checkDrawn ? 1 : 0)
            .stroke(style.successFill, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            .padding(7)
            .frame(width: 26, height: 26)
            .background(style.ink, in: Circle())
    }

    private func respond(to phase: Phase) {
        flow?.cancel()
        switch phase {
        case .idle, .loading:
            ringClosed = false
            checkDrawn = false
            bloomed = false
            shownTitle = title
        case .success:
            flow = Task {
                ringClosed = true
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 80 : 260))
                guard !Task.isCancelled else { return }
                checkDrawn = true
                successTicks += 1
                if successTitle != nil {
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 320))
                    guard !Task.isCancelled else { return }
                    bloomed = true
                }
                try? await Task.sleep(for: successHold)
                guard !Task.isCancelled, self.phase == .success else { return }
                self.phase = .idle
            }
        case .error(let message):
            ringClosed = false
            checkDrawn = false
            bloomed = false
            errorTicks += 1
            shownTitle = message
            flow = Task {
                // Let the capsule re-expand before it shakes.
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                shakes += 1
            }
        case .disabled:
            break
        }
    }

    private var accessibilityValue: String {
        switch phase {
        case .idle: ""
        case .loading: String(memina: "Loading")
        case .success: successTitle ?? String(memina: "Done")
        case .error(let message): message
        case .disabled: String(memina: "Disabled")
        }
    }

    /// Checkmark in unit space so it scales with the ring.
    private struct Checkmark: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.minY + rect.height * 0.55))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY + rect.height * 0.85))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.92, y: rect.minY + rect.height * 0.2))
            return path
        }
    }

    /// Elastic press with a darken, kept private so the file stands alone. Loading and success are not dimmed like a normal disabled button.
    private struct Squash: ButtonStyle {
        @Environment(\.meminaStudioActive) private var studioFeedback
        @Environment(\.meminaPieceReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .overlay(Capsule().fill(.black.opacity(pressed ? 0.1 : 0)))
                .scaleEffect(pressed && !reduceMotion ? (studioFeedback ? MeminaButtonPressMotion.scale : 0.96) : 1)
                .animation(pressed ? .spring(duration: 0.16, bounce: 0) : .snappy(duration: 0.36, extraBounce: 0.2), value: pressed)
        }
    }
}
