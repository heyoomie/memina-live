import SwiftUI

enum T3OnboardingGeometry {
    static let cardInset: CGFloat = 6
    static let insetRadius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: cardInset)
}

/// Touch adaptations of T3 Code's checkbox, radio, input, spinner and list item.
/// Kept local to onboarding: the other app surfaces are migrated separately.
struct T3OnboardingCheck: View {
    let selected: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        shape
            .fill(selected ? T3LoginTheme.primary : T3LoginTheme.input.opacity(0.32))
            .overlay { shape.strokeBorder(selected ? T3LoginTheme.primary : T3LoginTheme.input) }
            .overlay {
                if selected {
                    Path { path in
                        path.move(to: CGPoint(x: 3.939, y: 9.525))
                        path.addLine(to: CGPoint(x: 7.65, y: 13.973))
                        path.addLine(to: CGPoint(x: 14.061, y: 4.028))
                    }.stroke(.white, style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}

struct T3OnboardingRadio: View {
    let selected: Bool
    var body: some View {
        Circle().fill(selected ? T3LoginTheme.primary : T3LoginTheme.input.opacity(0.32))
            .overlay { Circle().strokeBorder(selected ? T3LoginTheme.primary : T3LoginTheme.input) }
            .overlay { if selected { Circle().fill(.white).frame(width: 8, height: 8) } }
            .frame(width: 18, height: 18).accessibilityHidden(true)
    }
}

struct T3OnboardingInputSurface: ViewModifier {
    var focused = false
    var invalid = false
    var radius = MeminaMobileCorners.control
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.padding(.horizontal, 11).frame(minHeight: 44)
            .background(T3LoginTheme.input.opacity(0.32), in: shape)
            .overlay {
                shape
                    .strokeBorder(invalid ? T3LoginTheme.error.opacity(focused ? 0.64 : 0.36)
                                  : focused ? T3LoginTheme.primary : T3LoginTheme.input)
            }
            .overlay {
                if focused {
                    shape
                        .strokeBorder((invalid ? T3LoginTheme.error : T3LoginTheme.primary).opacity(0.24), lineWidth: 3)
                }
            }
    }
}

struct T3OnboardingRowStyle: ButtonStyle {
    var radius = MeminaMobileCorners.control
    @Environment(\.isEnabled) private var enabled
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduced: Bool { appReduced }
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed || hovered ? 0.04 : 0), in: .rect(cornerRadius: radius))
            .opacity(enabled ? 1 : 0.64)
            .onHover { hovered = $0 }
            .animation(reduced ? nil : T3LoginTheme.transition, value: configuration.isPressed)
            .animation(reduced ? nil : T3LoginTheme.transition, value: hovered)
    }
}

struct T3OnboardingLoader: View {
    var size: CGFloat = 18
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduced: Bool { appReduced }
    @Environment(\.scenePhase) private var scene
    var body: some View {
        TimelineView(.animation(paused: reduced || scene != .active)) { time in
            T3LoginIcon(name: "loader-circle", size: size)
                .rotationEffect(.degrees(reduced ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
        }
        .accessibilityLabel("Loading")
    }
}

struct T3OnboardingCard: ViewModifier {
    var open = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous)
        content.background(T3LoginTheme.input.opacity(0.32), in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(open ? T3LoginTheme.primary : T3LoginTheme.input) }
    }
}

extension View {
    func t3OnboardingCard(open: Bool = false) -> some View { modifier(T3OnboardingCard(open: open)) }
}

struct T3OnboardingSearch: View {
    @Binding var query: String
    let radius: CGFloat
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            T3LoginIcon(name: "search").foregroundStyle(T3LoginTheme.muted)
            TextField(String(memina: "Search cities"), text: $query)
                .meminaText(.body).autocorrectionDisabled().focused($focused)
                .submitLabel(.done).onSubmit { focused = false }
            if !query.isEmpty {
                Button { query = "" } label: { T3LoginIcon(name: "x", size: 16) }
                    .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
                    .accessibilityLabel("Clear search")
            }
        }
        .modifier(T3OnboardingInputSurface(focused: focused, radius: radius))
    }
}
