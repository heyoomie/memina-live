import SwiftUI

/// Shared visual compression; layout and native touch targets remain stationary.
nonisolated enum MeminaButtonPressMotion {
    static let scale = MeminaMotion.pressScale
}

/// Three studies inside the established memina palette. A caller chooses the
/// material; the role, result and native Button continue to own the meaning.
nonisolated enum MeminaButtonMaterial: String, CaseIterable, Identifiable, Sendable {
    case soft, edge, inset
    var id: String { rawValue }
    var title: String {
        switch self { case .soft: "Soft"; case .edge: "Edge"; case .inset: "Inset" }
    }
    var detail: String {
        switch self {
        case .soft: "Rounded corners"
        case .edge: "Clean and direct"
        case .inset: "A quiet outline"
        }
    }
    var radius: CGFloat {
        switch self { case .soft: 20; case .edge: 10; case .inset: MeminaMobileCorners.control }
    }
}

/// Working default chosen for the current button-system task. Hosts may switch
/// material without changing labels, geometry or operation ownership.
private struct MeminaButtonMaterialKey: EnvironmentKey {
    static let defaultValue: MeminaButtonMaterial = .inset
}
extension EnvironmentValues {
    var meminaButtonMaterial: MeminaButtonMaterial {
        get { self[MeminaButtonMaterialKey.self] }
        set { self[MeminaButtonMaterialKey.self] = newValue }
    }
}

/// The default uses the same T3 action palette as the product.
/// The other palettes remain comparison studies from the three reference colors.
nonisolated enum MeminaButtonAccent: String, CaseIterable, Identifiable, Sendable {
    case memina, blue, coral, slate
    var id: String { rawValue }
    var title: String { self == .memina ? "Memina" : rawValue.capitalized }
    @MainActor var fill: Color {
        switch self {
        case .memina: MeminaDesignAppearance.color(\.accent)
        case .blue: Color(hex: 0x365DAA)
        case .coral: Color(hex: MeminaReferenceColors.coral)
        case .slate: Color(hex: MeminaReferenceColors.slate)
        }
    }
    @MainActor var ink: Color { self == .memina || self == .coral ? MeminaPieceTheme.ink : MeminaPieceTheme.text }
    @MainActor var tint: Color {
        switch self {
        case .memina: MeminaDesignAppearance.color(\.accentText)
        case .blue: Color(hex: 0x809CE3)
        case .coral: Color(hex: MeminaReferenceColors.coral)
        case .slate: Color(hex: 0xB6B7C0)
        }
    }
}
private struct MeminaButtonAccentKey: EnvironmentKey {
    static let defaultValue: MeminaButtonAccent = .memina
}
extension EnvironmentValues {
    var meminaButtonAccent: MeminaButtonAccent {
        get { self[MeminaButtonAccentKey.self] }
        set { self[MeminaButtonAccentKey.self] = newValue }
    }
}

/// Native tracking gives face-owning preview controls the same visible press.
struct MeminaButtonFeedbackStyle: PrimitiveButtonStyle {
    var material: MeminaButtonMaterial? = nil
    var reduceMotion: Bool = false
    var pressShade: Double = 0
    @Environment(\.meminaButtonMaterial) private var inherited
    func makeBody(configuration: Configuration) -> some View {
        MeminaButtonPressBody(configuration: configuration, material: material ?? inherited,
            role: .quiet, size: .compact, fillsWidth: false, busy: false,
            drawsFace: false, reduceOverride: reduceMotion, pressShade: pressShade)
    }
}

/// Caller-owned operation state shown by action buttons. Loading never fabricates completion.
nonisolated enum MeminaControlOperationPhase: Equatable, Sendable {
    case idle, running, succeeded, failed(String)
    var isRunning: Bool { self == .running }
    var error: String? { if case .failed(let text) = self { text } else { nil } }
}

nonisolated enum MeminaButtonRole: Sendable { case primary, secondary, quiet, destructive, success, pending }
nonisolated enum MeminaButtonSize: Sendable {
    case regular, compact, icon
    var minimumHeight: CGFloat { self == .regular ? 56 : 44 }
    var horizontalInset: CGFloat { self == .icon ? 12 : self == .compact ? 16 : 20 }
}

struct MeminaButtonStyle: PrimitiveButtonStyle {
    var material: MeminaButtonMaterial = .inset
    var role: MeminaButtonRole = .primary
    var size: MeminaButtonSize = .regular
    var fillsWidth = true
    var busy = false
    var stateScale: CGFloat = 1
    var onPressChanged: ((Bool) -> Void)? = nil

    func makeBody(configuration: Configuration) -> some View {
        MeminaButtonPressBody(configuration: configuration, material: material,
            role: role, size: size, fillsWidth: fillsWidth, busy: busy, stateScale: stateScale, onPressChanged: onPressChanged)
    }
}

private struct MeminaButtonPressBody: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let material: MeminaButtonMaterial
    let role: MeminaButtonRole
    let size: MeminaButtonSize
    let fillsWidth: Bool
    let busy: Bool
    var drawsFace = true
    var reduceOverride = false
    var pressShade: Double = 0
    var stateScale: CGFloat = 1
    var onPressChanged: ((Bool) -> Void)? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scene
    @State private var pressed = false
    @State private var tracking = false
    @State private var started = ContinuousClock.now
    @State private var releaseTask: Task<Void, Never>?

    private var lessMotion: Bool { reduced || reduceOverride }
    private var scale: CGFloat { pressed && !lessMotion ? MeminaButtonPressMotion.scale : 1 }

    var body: some View {
        face
        .scaleEffect(lessMotion ? 1 : scale * stateScale)
        .animation(lessMotion ? nil : .spring(duration: 0.25, bounce: 0.15), value: stateScale)
        // Input stays on the full stationary frame while the face compresses.
        .overlay {
            MeminaPressSurface(enabled: enabled, maximumTravel: 44, onEvent: handle)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { configuration.trigger() } }
        .onChange(of: enabled) { _, value in if !value { cancel() } }
        .onChange(of: scene) { _, value in if value != .active { cancel() } }
        .onDisappear { cancel() }
        .transaction { if lessMotion { $0.animation = nil; $0.disablesAnimations = true } }
    }

    @ViewBuilder private var face: some View {
        if drawsFace {
            MeminaButtonFace(material: material, role: role, size: size,
                pressed: pressed, enabled: enabled || busy, reduced: lessMotion,
                highContrast: contrast == .increased) {
                    configuration.label
                        .meminaText(.button)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, size.horizontalInset)
                        .padding(.vertical, size == .regular ? 14 : 10)
                        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: size.minimumHeight)
                        .frame(minWidth: 44)
            }
        } else {
            configuration.label.frame(minWidth: 44, minHeight: 44)
                .overlay { Capsule().fill(.black.opacity(pressed ? pressShade : 0)).allowsHitTesting(false) }
        }
    }

    private func handle(_ event: MeminaPressSurface.Event) {
        switch event {
        case .began:
            guard enabled else { return }
            releaseTask?.cancel()
            started = .now
            tracking = true
            onPressChanged?(true)
            withAnimation(lessMotion ? nil : MeminaMotion.press) { pressed = true }
        case .moved:
            break
        case .released:
            guard tracking, enabled else { cancel(); return }
            tracking = false
            // Preserve the visual press for a quick tap that arrives between
            // render frames. The action runs immediately and is never delayed.
            let earliestReturn = started.advanced(by: .milliseconds(140))
            releaseTask = Task {
                do { try await ContinuousClock().sleep(until: earliestReturn) } catch { return }
                guard !Task.isCancelled, !tracking else { return }
                returnToRest()
            }
            configuration.trigger()
            onPressChanged?(false)
        case .cancelled:
            cancel()
        }
    }

    private func cancel() {
        releaseTask?.cancel()
        if tracking { onPressChanged?(false) }
        tracking = false
        returnToRest()
    }

    private func returnToRest() {
        withAnimation(lessMotion ? nil : MeminaMotion.press) {
            pressed = false
        }
    }
}

struct MeminaButtonFace<Content: View>: View {
    let material: MeminaButtonMaterial
    let role: MeminaButtonRole
    let size: MeminaButtonSize
    let pressed: Bool
    let enabled: Bool
    let reduced: Bool
    let highContrast: Bool
    var cornerRadius: CGFloat? = nil
    @ViewBuilder var content: Content

    @Environment(\.meminaButtonAccent) private var accent
    private var isBare: Bool { role == .quiet }
    private var isSignal: Bool { role == .primary || role == .destructive || role == .success || role == .pending }
    private var signal: Color {
        if role == .destructive { return MeminaPieceTheme.error }
        if role == .success { return MeminaPieceTheme.success }
        if role == .pending { return MeminaPieceTheme.warning }
        return material == .inset ? accent.tint : accent.fill
    }
    private var ink: Color {
        if !enabled { return MeminaPieceTheme.muted }
        if role == .quiet { return MeminaPieceTheme.text }
        if role == .primary { return accent.ink }
        if material == .inset { return isSignal ? signal : MeminaPieceTheme.text }
        if isSignal { return MeminaT3.background }
        return MeminaPieceTheme.text
    }
    private var fill: Color {
        if !enabled { return material == .inset ? MeminaPieceTheme.surface.opacity(0.6) : MeminaPieceTheme.raised }
        if role == .primary { return accent.fill }
        if material == .inset { return MeminaPieceTheme.surface }
        if isSignal { return signal }
        return MeminaPieceTheme.raised
    }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius ?? (size == .icon ? min(15, material.radius) : material.radius), style: .continuous)
    }

    private var outline: Color {
        if enabled && role == .primary { return accent.fill }
        return highContrast ? MeminaPieceTheme.muted : MeminaDesignAppearance.color(\.control)
    }

    var body: some View {
        content
            .foregroundStyle(ink)
            .background {
                if !isBare {
                    shape.fill(fill)
                    if material != .soft {
                        shape.strokeBorder(outline, lineWidth: 1)
                    }
                    shape.fill(.black.opacity(pressed ? 0.08 : 0))
                }
            }
            .brightness(isBare && pressed ? 0.08 : 0)
    }
}

/// Phase is caller-owned. Loading never fabricates completion or a backend stage.
struct MeminaActionButton: View {
    let title: String
    var icon: String? = nil
    var role: MeminaButtonRole = .primary
    var material: MeminaButtonMaterial = .inset
    var size: MeminaButtonSize = .regular
    var fillsWidth = true
    var inline = false
    var phase: MeminaControlOperationPhase = .idle
    var loadingTitle = "Saving"
    var successTitle = "Saved"
    var retryTitle = "Try again"
    var onPressChanged: ((Bool) -> Void)? = nil
    let action: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @Environment(\.isEnabled) private var enabled
    @Environment(\.meminaButtonAccent) private var accent
    @State private var visible = true

    private var label: String {
        switch phase {
        case .idle: title
        case .running: loadingTitle
        case .succeeded: successTitle
        case .failed: retryTitle
        }
    }
    private var state: String {
        if !enabled && phase == .idle { return "Unavailable" }
        return switch phase {
        case .idle: "Ready"
        case .running: loadingTitle
        case .succeeded: successTitle
        case .failed(let error): error
        }
    }
    private var phaseRole: MeminaButtonRole {
        phase == .succeeded ? .success : phase.isRunning ? .pending : phase.error != nil ? .destructive : role
    }
    private var inlineInk: Color {
        if !enabled && !phase.isRunning { return MeminaPieceTheme.muted }
        switch phaseRole {
        case .primary: return accent.tint
        case .success: return MeminaPieceTheme.success
        case .pending: return MeminaPieceTheme.warning
        case .destructive: return MeminaPieceTheme.error
        case .secondary, .quiet: return MeminaPieceTheme.text
        }
    }
    private var labelContent: some View {
        HStack(spacing: 10) {
            if phase == .running {
                MeminaButtonActivity(active: visible && scene == .active)
            } else if phase == .succeeded {
                MeminaPieceIcon("checkmark", size: 20)
            } else if phase.error != nil {
                MeminaPieceIcon("refresh", size: 20)
            } else if let icon {
                MeminaPieceIcon(icon, size: 20)
            }
            Text(label).contentTransition(.opacity)
        }
        .frame(maxWidth: fillsWidth ? .infinity : nil)
    }
    var body: some View {
        Button(action: action) {
            if inline { labelContent.foregroundStyle(inlineInk) }
            else { labelContent }
        }
        .buttonStyle(MeminaButtonStyle(material: material, role: inline ? .quiet : phaseRole, size: size,
                                      fillsWidth: fillsWidth, busy: phase.isRunning,
                                      stateScale: phase == .succeeded ? 1.025 : phase.isRunning ? 1.01 : 1, onPressChanged: onPressChanged))
        .disabled(phase.isRunning)
        .accessibilityLabel(label)
        .accessibilityValue(state)
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: phase)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }
}

struct MeminaButtonIcon: View {
    let icon: String
    let label: String
    var selected = false
    var bare = true
    var material: MeminaButtonMaterial = .inset
    var onPressChanged: ((Bool) -> Void)? = nil
    let action: () -> Void
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            MeminaPieceIcon(icon, size: 22)
                .foregroundStyle(!enabled ? MeminaPieceTheme.muted : selected ? accent.tint : MeminaPieceTheme.text)
        }
        .buttonStyle(MeminaButtonStyle(material: material,
                                      role: bare ? .quiet : selected ? .primary : .secondary,
                                      size: .icon, fillsWidth: false, onPressChanged: onPressChanged))
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MeminaButtonActivity: View {
    let active: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active || reduced)) { context in
            Circle().trim(from: 0.08, to: 0.8)
                .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .frame(width: 18, height: 18)
                .rotationEffect(.degrees(reduced ? 0 : context.date.timeIntervalSinceReferenceDate * 300))
        }.accessibilityHidden(true)
    }
}

struct MeminaButtonMaterialSample: View {
    let material: MeminaButtonMaterial
    var body: some View {
        MeminaButtonFace(material: material, role: .primary, size: .regular,
                         pressed: false, enabled: true, reduced: true, highContrast: false) {
            Capsule().fill(.foreground).frame(width: 30, height: 4)
                .frame(width: 95, height: 53)
        }
        .scaleEffect(0.4)
        .frame(width: 38, height: 22)
        .accessibilityHidden(true)
    }
}

/// Face-owning callers retain their padding and action; styles with a face
/// share the reviewed flat material. SwiftUI keeps row/scroll gesture ownership.
struct MeminaButtonAdapterStyle: ButtonStyle {
    var material: MeminaButtonMaterial = .inset
    var role: MeminaButtonRole = .secondary
    var cornerRadius: CGFloat? = nil
    var horizontalPadding: CGFloat = 0
    var verticalPadding: CGFloat = 0
    var minimumHeight: CGFloat = 44
    var textRole: BandTextRole? = .action
    @Environment(\.isEnabled) private var enabled
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let face = MeminaButtonFace(material: material, role: role, size: .compact,
            pressed: configuration.isPressed, enabled: enabled, reduced: reduced,
            highContrast: contrast == .increased, cornerRadius: cornerRadius) {
                label(configuration.label)
                    .padding(.horizontal, horizontalPadding).padding(.vertical, verticalPadding)
                    .frame(minWidth: 44, minHeight: max(44, minimumHeight))
            }
        return MeminaButtonGestureFeedbackStyle(reduceMotion: reduced).feedback(face, pressed: configuration.isPressed)
    }
    @ViewBuilder private func label<Label: View>(_ value: Label) -> some View {
        if let textRole { value.bandFont(textRole) }
        else { value }
    }
}

/// The one shared press for app buttons that own their face: a short, held compression
/// (a brightness change under Reduce Motion). Legacy names alias this style.
struct MeminaSoftPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MeminaButtonGestureFeedbackStyle().makeBody(configuration: configuration)
    }
}

/// SwiftUI owns the tap when a row's drag recognizer shares that same surface.
/// The visible press has a minimum duration and stays compressed while held.
struct MeminaButtonGestureFeedbackStyle: ButtonStyle {
    var reduceMotion = false
    func makeBody(configuration: Configuration) -> some View {
        feedback(configuration.label, pressed: configuration.isPressed)
    }
    func feedback<Label: View>(_ label: Label, pressed: Bool) -> some View {
        MeminaButtonGestureFace(label: label, down: pressed, reduceOverride: reduceMotion)
    }
}
private struct MeminaButtonGestureFace<Label: View>: View {
    let label: Label
    let down: Bool
    var reduceOverride = false
    @State private var active = false
    @State private var started = ContinuousClock.now
    @State private var release: Task<Void, Never>?
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @Environment(\.scenePhase) private var scene
    private var lessMotion: Bool { reduced || reduceOverride }
    var body: some View {
        label.frame(minWidth: 44, minHeight: 44)
            .scaleEffect(active && !lessMotion ? MeminaButtonPressMotion.scale : 1)
            .brightness(active ? 0.1 : 0).contentShape(.rect)
            .onChange(of: down) { _, value in
                release?.cancel()
                if value {
                    started = .now
                    withAnimation(lessMotion ? nil : MeminaMotion.press) { active = true }
                } else {
                    let elapsed = started.duration(to: .now)
                    let remaining = max(Duration.zero, .milliseconds(140) - elapsed)
                    release = Task {
                        do { try await Task.sleep(for: remaining) } catch { return }
                        withAnimation(lessMotion ? nil : MeminaMotion.press) { active = false }
                    }
                }
            }
            .onChange(of: enabled) { _, value in if !value { reset() } }
            .onChange(of: scene) { _, value in if value != .active { reset() } }
            .onDisappear { reset() }
    }
    private func reset() { release?.cancel(); release = nil; active = false }
}
