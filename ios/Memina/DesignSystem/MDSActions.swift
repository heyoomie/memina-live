import SwiftUI

enum MDSButtonRole { case primary, secondary, quiet, destructive, text }

/// Keeps short taps legible without delaying Button's action or taking over scrolling.
private struct MDSPressFeedback<Content: View>: View {
    var isPressed: Bool
    var activation: Int
    var enabled = true
    @ViewBuilder var content: (Bool) -> Content
    @Environment(\.mdsMotion) private var motion
    @State private var visiblePressed = false
    @State private var startedAt: TimeInterval?
    @State private var releasedAt = -Double.infinity
    @State private var releaseTask: Task<Void, Never>?

    var body: some View {
        content(motion.reduced ? isPressed && enabled : visiblePressed)
            .onChange(of: activation) {
                guard enabled, !motion.reduced else { return }
                // A ScrollView may coalesce isPressed changes on a very fast tap.
                // Native Button activation supplies feedback without adding a gesture.
                if !visiblePressed && ProcessInfo.processInfo.systemUptime - releasedAt > 0.05 {
                    press()
                }
                if !isPressed { release() }
            }
            .onChange(of: isPressed) { _, pressed in
                guard enabled, !motion.reduced else { return }
                if pressed { press() } else { release() }
            }
            .onChange(of: enabled) { _, value in if !value { reset() } }
            .onChange(of: motion.reduced) { _, value in if value { reset() } }
            .onDisappear { reset() }
    }

    private func press() {
        releaseTask?.cancel()
        startedAt = ProcessInfo.processInfo.systemUptime
        withAnimation(motion.press) { visiblePressed = true }
    }

    private func release() {
        guard let startedAt else { return }
        releasedAt = ProcessInfo.processInfo.systemUptime
        releaseTask?.cancel()
        let remaining = max(0, MDSMotion.pressDuration * (motion.slow ? 4 : 1) - (releasedAt - startedAt))
        releaseTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(motion.animation()) { visiblePressed = false }
            self.startedAt = nil
            releaseTask = nil
        }
    }

    private func reset() {
        releaseTask?.cancel()
        releaseTask = nil
        startedAt = nil
        visiblePressed = false
    }
}

struct MDSActionStyle: ButtonStyle {
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.isEnabled) private var enabled
    @ScaledMetric(relativeTo: .body) private var height = 40.0
    @Environment(\.dynamicTypeSize) private var typeSize
    // At accessibility sizes a wrapped label keeps clear of the button's edges instead of filling it
    // edge to edge. Standard sizes keep the measured 40 pt face.
    @ScaledMetric(relativeTo: .body) private var inset = 8.0
    var role: MDSButtonRole = .primary
    var expands = false
    var activation = 0
    func makeBody(configuration: Configuration) -> some View {
        MDSPressFeedback(isPressed: configuration.isPressed, activation: activation, enabled: enabled) { pressed in
            configuration.label
            .meminaText(.button)
            .padding(.horizontal, role == .text ? 0 : 18)
            .padding(.vertical, typeSize.isAccessibilitySize ? inset : 0)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: max(40, height))
            .foregroundStyle(!enabled ? theme.muted : role == .primary ? theme.onAccent : role == .destructive ? theme.danger : role == .text ? theme.accentText : theme.text)
            .background {
                if enabled && role == .primary { MDSGlow(pressed: pressed) }
                else if role == .secondary || !enabled {
                    let outline = RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)
                    outline.fill(pressed && enabled ? theme.raised : theme.surface)
                        .overlay { outline.strokeBorder(theme.control) }
                }
            }
            .scaleEffect(!motion.reduced && pressed && enabled ? 0.97 : 1)
            .frame(minHeight: 44).contentShape(.rect)
        }
    }
}

struct MDSButton: View {
    let title: String
    var icon: String? = nil
    var role: MDSButtonRole = .primary
    var busy = false
    var expands = false
    let action: () -> Void
    @State private var activation = 0
    var body: some View {
        Button(action: { if !busy { activation &+= 1; action() } }) {
            ZStack {
                HStack(spacing: 8) { if let icon { MDSIcon(icon, size: 20) }; Text(title).fixedSize(horizontal: false, vertical: true) }
                    .opacity(busy ? 0 : 1)
                if busy { MDSLoader(size: 18).accessibilityHidden(true) }
            }
        }.buttonStyle(MDSActionStyle(role: role, expands: expands, activation: activation))
            .accessibilityLabel(title).accessibilityValue(busy ? "In progress" : "")
    }
}

struct MDSIconPressStyle: ButtonStyle {
    @Environment(\.mdsMotion) private var motion
    @Environment(\.isEnabled) private var enabled
    var fillToggle = false
    var activation = 0
    func makeBody(configuration: Configuration) -> some View {
        MDSPressFeedback(isPressed: configuration.isPressed, activation: activation, enabled: enabled && !fillToggle) { pressed in
            configuration.label.scaleEffect(!motion.reduced && pressed ? 0.92 : 1)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
    }
}

struct MDSFillMask: Shape {
    var fraction: CGFloat
    var animatableData: CGFloat { get { fraction } set { fraction = newValue } }
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.maxY - rect.height * fraction, width: rect.width, height: rect.height * fraction))
    }
}

struct MDSIconButton: View {
    let icon: String
    let label: LocalizedStringResource
    var selected: Bool? = nil
    let action: () -> Void
    @State private var activation = 0
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.isEnabled) private var enabled
    private var fills: Bool { ["bookmark", "heart", "star"].contains(icon) && selected != nil }
    var body: some View {
        Button(action: { activation &+= 1; action() }) {
            ZStack {
                if fills {
                    MDSIcon(icon + "-filled")
                        .mask(MDSFillMask(fraction: selected == true ? 1 : 0))
                        .animation(motion.reduced ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: motion.slow ? 1.12 : 0.28), value: selected)
                }
                MDSIcon(icon)
            }.foregroundStyle(!enabled ? theme.muted : selected == true ? theme.accentText : theme.text)
        }.buttonStyle(MDSIconPressStyle(fillToggle: fills, activation: activation))
            .accessibilityLabel(Text(memina: label)).accessibilityValue(selected.map { $0 ? String(memina: "On") : String(memina: "Off") } ?? "")
            .accessibilityAddTraits(selected == true ? .isSelected : [])
    }
}

/// Wrapping is determined by available width and text size, never by a smaller hit target.
struct MDSButtonGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

struct MDSTextAction: View {
    var title: LocalizedStringResource
    var underlined = false
    var action: () -> Void
    @State private var activation = 0
    var body: some View {
        Button(action: { activation &+= 1; action() }) { Text(memina: title).underline(underlined) }
            .buttonStyle(MDSActionStyle(role: .text, activation: activation))
    }
}
