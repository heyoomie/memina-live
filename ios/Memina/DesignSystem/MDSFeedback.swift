import SwiftUI

struct MDSLoader: View {
    var size: CGFloat = 20
    var label = String(memina: "Loading")
    @Environment(\.scenePhase) private var scene
    @Environment(\.mdsMotion) private var motion
    @State private var visible = false
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !visible || scene != .active || motion.reduced)) { context in
            let cycle = motion.slow ? 3.6 : 0.9
            Circle().trim(from: 0.12, to: 0.92).stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(motion.reduced ? -90 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) / cycle * 360))
                .frame(width: size, height: size)
        }.accessibilityLabel(label).onAppear { visible = true }.onDisappear { visible = false }
    }
}

struct MDSProgress: View {
    var value: Double
    var label: String
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(label); Spacer(); Text(value.clamped01, format: .percent.precision(.fractionLength(0))).monospacedDigit() }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.surface2)
                    MDSGlow(radius: 3).frame(width: geometry.size.width * value.clamped01)
                        .animation(motion.reduced ? nil : .linear(duration: motion.slow ? 0.72 : 0.18), value: value)
                }
            }.frame(height: 6).accessibilityHidden(true)
        }.accessibilityElement(children: .ignore).accessibilityLabel(label)
            .accessibilityValue(value.clamped01.formatted(.percent.precision(.fractionLength(0))))
    }
}
extension Double { var clamped01: Double { min(1, max(0, self)) } }

struct MDSSkeleton: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @State private var visible = false
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !visible || scene != .active || motion.reduced)) { context in
            VStack(alignment: .leading, spacing: 12) {
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 180).frame(height: 20)
                RoundedRectangle(cornerRadius: 4).frame(height: 14)
                RoundedRectangle(cornerRadius: 4).frame(maxWidth: 230).frame(height: 14)
            }.foregroundStyle(theme.surface2)
                .opacity(motion.reduced ? 0.7 : 0.7 + 0.3 * sin(context.date.timeIntervalSinceReferenceDate * .pi * 2 / (motion.slow ? 6.4 : 1.6)))
        }.accessibilityElement(children: .ignore).accessibilityLabel("Loading content")
            .onAppear { visible = true }.onDisappear { visible = false }
    }
}

/// One clock drives both visible seconds and expiry. Uses a monotonic injected time for tests.
struct MDSCountdown {
    private(set) var remaining: TimeInterval
    private var anchor: TimeInterval?
    init(seconds: TimeInterval, now: TimeInterval) { remaining = max(0, seconds); anchor = now }
    mutating func tick(now: TimeInterval) {
        guard let anchor else { return }
        remaining = max(0, remaining - max(0, now - anchor)); self.anchor = now
    }
    mutating func setPaused(_ paused: Bool, now: TimeInterval) {
        tick(now: now); anchor = paused ? nil : now
    }
    var seconds: Int { Int(ceil(remaining)) }
    var expired: Bool { remaining <= 0 }
}

@Observable @MainActor final class MDSToastStore {
    enum Kind { case success, error, pending }
    struct Notice: Identifiable {
        var id = UUID()
        var title: String
        var detail: String?
        var kind: Kind
        var actionTitle: String?
        var action: (() -> Void)?
        var clock: MDSCountdown?
    }
    var notice: Notice?
    func show(_ title: String, detail: String? = nil, kind: Kind = .success, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        let seconds: Double? = actionTitle == "Undo" ? 10 : kind == .success ? 6 : nil
        notice = Notice(title: title, detail: detail, kind: kind, actionTitle: actionTitle, action: action,
                        clock: seconds.map { MDSCountdown(seconds: $0, now: ProcessInfo.processInfo.systemUptime) })
    }
    func tick(now: TimeInterval) { notice?.clock?.tick(now: now); if notice?.clock?.expired == true { notice = nil } }
    func pause(_ value: Bool) { notice?.clock?.setPaused(value, now: ProcessInfo.processInfo.systemUptime) }
    func performAction(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // Recheck the deadline at activation, not just on the display's last tick.
        tick(now: now)
        guard let current = notice else { return }
        notice = nil; current.action?()
        if current.actionTitle == "Undo" { show(String(memina: "Restored")) }
    }
}

struct MDSToast: View {
    @Bindable var store: MDSToastStore
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var accessibilityFocus: Bool
    @FocusState private var keyboardFocus: Bool
    @State private var hover = false
    @State private var drag: CGFloat = 0
    var body: some View {
        Group {
            if let notice = store.notice {
                HStack(spacing: 10) {
                    if notice.kind == .pending { MDSLoader(size: 18).foregroundStyle(theme.accentText) }
                    else { MDSIcon(notice.kind == .error ? "alert-triangle" : "check", size: 20).foregroundStyle(notice.kind == .error ? theme.danger : theme.accentText) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(notice.title).meminaText(.item)
                        if let detail = notice.detail { Text(detail).meminaText(.secondary).foregroundStyle(theme.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    if let title = notice.actionTitle {
                        Button { store.performAction() } label: {
                            VStack(spacing: 0) {
                                Text(title).meminaText(.button)
                                if title == "Undo", let seconds = notice.clock?.seconds {
                                    Text("\(seconds)s").meminaText(.counter).monospacedDigit().accessibilityHidden(true)
                                }
                            }.frame(minWidth: 44, minHeight: 44).foregroundStyle(theme.accentText)
                        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityFocused($accessibilityFocus).focused($keyboardFocus)
                    }
                    MDSIconButton(icon: "x", label: "Dismiss notification") { store.notice = nil }.frame(width: 44).focused($keyboardFocus)
                }.padding(.leading, 12).padding(.trailing, 4)
                    .frame(maxWidth: 340, minHeight: 44)
                    .background(theme.raised, in: .rect(cornerRadius: 12))
                    .offset(x: motion.reduced ? 0 : drag).opacity(1 - min(0.7, abs(drag) / 250))
                    .transition(motion.reduced ? .identity : .asymmetric(insertion: .offset(y: 12).combined(with: .scale(scale: 0.97)).combined(with: .opacity), removal: .offset(y: 12).combined(with: .opacity)))
                    .gesture(DragGesture(minimumDistance: 12).onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }; drag = value.translation.width
                    }.onEnded { value in
                        if abs(value.translation.width) > 72 { store.notice = nil }
                        withAnimation(motion.animation()) { drag = 0 }
                    })
                    .onHover { hover = $0; pauseClock() }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("mds-toast")
            }
        }.animation(store.notice == nil ? motion.exit : motion.settle, value: store.notice?.id)
            .task(id: store.notice?.id) {
                pauseClock()
                while !Task.isCancelled && store.notice != nil {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    if scene == .active && !accessibilityFocus && !keyboardFocus && !hover { store.tick(now: ProcessInfo.processInfo.systemUptime) }
                }
            }
            .onChange(of: accessibilityFocus) { pauseClock() }.onChange(of: scene) { pauseClock() }
            .onChange(of: keyboardFocus) { pauseClock() }
            .onAppear { pauseClock() }.onDisappear { store.pause(true) }
            .onKeyPress(.escape) { guard store.notice != nil else { return .ignored }; store.notice = nil; return .handled }
    }
    private func pauseClock() { store.pause(scene != .active || accessibilityFocus || keyboardFocus || hover) }
}
