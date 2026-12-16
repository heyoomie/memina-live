// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: MeminaToast
// description: A single toast card with a solid color tile for its kind, a bold message with an optional detail line, a signal-colored action such as Undo, and a thin timer that pauses while touched; placed inside the safe area so it clears the camera cutout and rides above the keyboard.
// category: sheets
// pro: toast-stack
// minIOSVersion: "17.0"
// version: "2.0.0"
// tags: [toast, notification, undo, feedback, haptic]

import SwiftUI

/// Presents one transient toast on the top or bottom edge.
/// - Parameters:
///   - isPresented: Shows the toast while `true`; the timer, swipe, and action set it back to `false`.
///   - message: Text to show, in bold. Keep it to one line.
///   - detail: Optional quieter second line, such as where the item went.
///   - systemImage: Optional Tabler icon; defaults to a symbol that matches `style`.
///   - style: The kind of toast, which picks the tile color and default symbol: `.info`, `.success`, `.warning`, or `.error`.
///   - duration: Seconds before it dismisses on its own. The countdown pauses while the toast is touched.
///   - position: `.top` or `.bottom` edge to slide in from.
///   - action: Optional trailing button (for example Undo). Tapping it flashes a check, runs the handler, then dismisses.
///   - appearance: Colors and corner radius. Defaults to memina's dark Ice / Clay palette.
extension View {
    func meminaToast(isPresented: Binding<Bool>, message: String, detail: String? = nil, systemImage: String? = nil, style: MeminaToast.Style = .info, duration: Double = 3, position: MeminaToast.Position = .top, action: MeminaToast.Action? = nil, appearance: MeminaToast.Appearance = .standard) -> some View {
        modifier(MeminaToast(isPresented: isPresented, message: message, detail: detail, systemImage: systemImage, style: style, duration: duration, position: position, action: action, appearance: appearance))
    }
}

/// MeminaToast modifier. Single instance: presenting again while visible restarts the countdown.
struct MeminaToast: ViewModifier {
    enum Style {
        case info, success, warning, error

        var symbol: String {
            switch self {
            case .info: "info"
            case .success: "checkmark"
            case .warning: "exclamationmark"
            case .error: "xmark"
            }
        }
    }

    enum Position { case top, bottom }

    /// A trailing action such as Undo.
    struct Action {
        let title: String
        let handler: () -> Void

        init(_ title: String, handler: @escaping () -> Void) {
            self.title = title
            self.handler = handler
        }
    }

    /// Colors and shape. `.standard` is the house palette: an ink card in light mode, a raised card in dark mode, color tiles per kind and a signal action.
    struct Appearance: Sendable {
        /// The toast card.
        var surface: Color
        /// Message text and timer.
        var label: Color
        /// Detail text.
        var secondaryLabel: Color
        /// Glyphs and text on tiles and the action.
        var ink: Color
        /// Tile for `.info`.
        var info: Color
        /// Tile for `.success`.
        var success: Color
        /// Tile for `.warning`.
        var warning: Color
        /// Tile for `.error`.
        var error: Color
        /// The action button fill.
        var action: Color
        /// Card corner radius.
        var cornerRadius: CGFloat

        /// Pass only what you want to change; `nil` keeps the house palette value.
        init(surface: Color? = nil, label: Color? = nil, secondaryLabel: Color? = nil, ink: Color? = nil, info: Color? = nil, success: Color? = nil, warning: Color? = nil, error: Color? = nil, action: Color? = nil, cornerRadius: CGFloat = MeminaMobileCorners.largeContainer) {
            self.surface = surface ?? MDSTheme.adaptive(\.surface)
            self.label = label ?? MDSTheme.adaptive(\.text)
            self.secondaryLabel = secondaryLabel ?? MDSTheme.adaptive(\.secondary)
            self.ink = ink ?? MDSTheme.adaptive(\.onAccent)
            self.info = info ?? MeminaAppearance.accent
            self.success = success ?? MeminaPieceTheme.success
            self.warning = warning ?? MeminaPieceTheme.warning
            self.error = error ?? MeminaPieceTheme.error
            self.action = action ?? MeminaAppearance.accent
            self.cornerRadius = cornerRadius
        }

        static let standard = Appearance()

        func tile(for style: Style) -> Color {
            switch style {
            case .info: info
            case .success: success
            case .warning: warning
            case .error: error
            }
        }
    }

    private enum Phase { case entering, idle, touched, actioned, dismissing }

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Binding private var isPresented: Bool

    @State private var actionTask: Task<Void, Never>?
    @State private var phase: Phase = .entering
    @State private var dragOffset: CGFloat = 0
    @State private var timer = MeminaToastCountdown()
    @State private var commitTick = 0
    @State private var arriveTick = 0

    private let message: String
    private let detail: String?
    private let systemImage: String?
    private let style: Style
    private let duration: Double
    private let position: Position
    private let action: Action?
    private let appearance: Appearance

    init(isPresented: Binding<Bool>, message: String, detail: String? = nil, systemImage: String? = nil, style: Style = .info, duration: Double = 3, position: Position = .top, action: Action? = nil, appearance: Appearance = .standard) {
        self._isPresented = isPresented
        self.message = message
        self.detail = detail
        self.systemImage = systemImage
        self.style = style
        self.duration = max(duration, 0.1)
        self.position = position
        self.action = action
        self.appearance = appearance
    }

    private var edge: Edge { position == .top ? .top : .bottom }

    func body(content: Content) -> some View {
        content
            .overlay {
                // The reader sits inside the content's safe area, so its insets are whatever the
                // content did not already consume: the camera cutout at the top, the keyboard at the bottom.
                GeometryReader { proxy in
                    if isPresented {
                        toast
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: position == .top ? .top : .bottom)
                            .padding(.top, position == .top ? proxy.safeAreaInsets.top + 8 : 0)
                            .padding(.bottom, position == .bottom ? proxy.safeAreaInsets.bottom + 8 : 0)
                            .padding(.horizontal, 16)
                            .transition(reduceMotion ? .opacity : .move(edge: edge).combined(with: .scale(scale: 0.92, anchor: position == .top ? .top : .bottom)).combined(with: .opacity))
                    }
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.25), value: isPresented)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: commitTick)
            .sensoryFeedback(trigger: arriveTick) { _, _ in
                switch style {
                case .success: .success
                case .warning: .warning
                case .error: .error
                case .info: .impact(flexibility: .soft)
                }
            }
    }

    private var toast: some View {
        label
            .meminaPanel(radius: appearance.cornerRadius, fill: appearance.surface)
            .overlay(alignment: .bottom) { timerBar.padding(.horizontal, 22).padding(.bottom, 5) }
            .shadow(color: .black.opacity(0.22), radius: 24, y: 10)
            .frame(maxWidth: 520)
            .offset(y: dragOffset)
            .scaleEffect(phase == .touched && !reduceMotion ? 0.97 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: phase)
            .gesture(touchAndSwipe)
            .task(id: timer.generation) { await countdown() }
            .onAppear {
                dragOffset = 0
                phase = .entering
                timer.start(duration: duration, at: .now)
                arriveTick += 1
                AccessibilityNotification.Announcement(detail.map { "\(message). \($0)" } ?? message).post()
            }
            .onDisappear { actionTask?.cancel(); timer.cancel(); phase = .entering }
            .accessibilityElement(children: .contain)
    }

    private var label: some View {
        HStack(spacing: 12) {
            MeminaPieceIcon(systemImage ?? style.symbol)
                .font(MeminaPieceFont.body.weight(.bold))
                .foregroundStyle(style == .info ? appearance.ink : MeminaT3.background)
                .frame(width: 40, height: 40)
                .background(appearance.tile(for: style), in: .rect(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: appearance.cornerRadius, inset: 10), style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(message)
                    .meminaText(.label)
                    .foregroundStyle(appearance.label)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .meminaText(.secondary)
                        .foregroundStyle(appearance.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let action {
                Button {
                    guard phase != .actioned, phase != .dismissing else { return }
                    timer.cancel()
                    phase = .actioned
                    action.handler()
                    actionTask = Task {
                        try? await Task.sleep(for: .milliseconds(420))
                        guard !Task.isCancelled else { return }
                        dismiss()
                    }
                } label: {
                    ZStack {
                        Text(action.title).opacity(phase == .actioned ? 0 : 1)
                        MeminaPieceIcon("checkmark").fontWeight(.heavy).opacity(phase == .actioned ? 1 : 0)
                            .scaleEffect(phase == .actioned || reduceMotion ? 1 : 0.4)
                    }
                    .meminaText(.button)
                    .foregroundStyle(appearance.ink)
                    .padding(.horizontal, 16)
                    .frame(minWidth: 64, minHeight: 40)
                    .background(appearance.action, in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(.capsule)
                }
                .buttonStyle(MeminaSoftPressStyle())
                .accessibilityLabel(action.title)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, action == nil ? 16 : 10)
        .padding(.vertical, 10)
    }

    /// Two-point line that drains left to right; frozen while touched.
    private var timerBar: some View {
        TimelineView(.animation(paused: phase == .touched || phase == .actioned)) { context in
            let remaining = timer.remaining(at: context.date) / duration
            GeometryReader { proxy in
                Capsule()
                    .fill(appearance.label.opacity(0.28))
                    .frame(width: proxy.size.width * remaining)
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }

    private func countdown() async {
        guard let ticket = timer.ticket else { return }
        try? await Task.sleep(for: .seconds(max(0, ticket.deadline.timeIntervalSinceNow)))
        guard !Task.isCancelled, timer.canExpire(ticket, at: .now),
              phase != .touched, phase != .actioned, phase != .dismissing else { return }
        dismiss()
    }

    private func dismiss() {
        guard phase != .dismissing else { return }
        timer.cancel()
        phase = .dismissing
        isPresented = false
    }

    /// One gesture does the pause and the swipe: any touch pauses the countdown,
    /// movement toward the edge is free, movement away is rubber-banded.
    private var touchAndSwipe: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if phase == .idle || phase == .entering {
                    timer.pause(at: .now)
                    phase = .touched
                }
                let t = value.translation.height
                dragOffset = position == .top ? min(t, 0) + max(t, 0) * 0.15 : max(t, 0) + min(t, 0) * 0.15
            }
            .onEnded { value in
                guard phase == .touched else { return }
                let away = position == .top ? -value.predictedEndTranslation.height : value.predictedEndTranslation.height
                if away > 40 {
                    commitTick += 1
                    dismiss()
                } else {
                    withAnimation(.spring(duration: 0.35, bounce: 0.25)) { dragOffset = 0 }
                    phase = .idle
                    timer.resume(at: .now)
                }
            }
    }
}

/// The same deadline state drives both the visible progress and the timeout task.
/// Generation changes invalidate sleepers immediately, even before SwiftUI cancels them.
struct MeminaToastCountdown {
    struct Ticket {
        let generation: UInt
        let deadline: Date
    }

    private(set) var generation: UInt = 0
    private var duration: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var resumedAt: Date?
    private var isActive = false

    var ticket: Ticket? {
        guard isActive, let resumedAt else { return nil }
        return Ticket(generation: generation, deadline: resumedAt.addingTimeInterval(duration - elapsed))
    }

    mutating func start(duration: TimeInterval, at date: Date) {
        self.duration = max(0.1, duration)
        elapsed = 0
        resumedAt = date
        isActive = true
        generation &+= 1
    }

    mutating func pause(at date: Date) {
        guard isActive, let resumedAt else { return }
        elapsed = min(duration, elapsed + max(0, date.timeIntervalSince(resumedAt)))
        self.resumedAt = nil
        generation &+= 1
    }

    mutating func resume(at date: Date) {
        guard isActive, resumedAt == nil else { return }
        resumedAt = date
        generation &+= 1
    }

    mutating func cancel() {
        isActive = false
        resumedAt = nil
        generation &+= 1
    }

    func remaining(at date: Date) -> TimeInterval {
        let currentRun = resumedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
        return max(0, duration - elapsed - currentRun)
    }

    func canExpire(_ ticket: Ticket, at date: Date) -> Bool {
        isActive && resumedAt != nil && ticket.generation == generation && date >= ticket.deadline
    }
}

