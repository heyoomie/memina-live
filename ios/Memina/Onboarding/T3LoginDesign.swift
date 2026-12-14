import SwiftUI

struct T3LoginButtonStyle: ButtonStyle {
    enum Variant: Equatable { case primary, outline, ghost, link, segmented }
    var variant: Variant = .primary
    var expands = true
    var selected = false
    var drawsSelectionBackground = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    @Environment(\.isFocused) private var focused
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let active = configuration.isPressed || hovered
        let radius = variant == .segmented ? T3OnboardingGeometry.insetRadius : MeminaMobileCorners.control
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .meminaText(variant == .segmented ? .segment(selected: selected) : .button)
            .foregroundStyle(variant == .primary ? .white
                             : variant == .segmented && !selected && !hovered ? T3LoginTheme.muted : T3LoginTheme.text)
            .padding(.horizontal, variant == .link ? 0 : variant == .segmented ? 10 : 15)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: 44)
            .background(fill(active), in: shape)
            .overlay { shape.strokeBorder(line, lineWidth: 1) }
            .overlay(alignment: variant == .primary ? .top : .bottom) {
                if variant == .primary || variant == .outline {
                    Rectangle()
                        .fill(variant == .primary
                              ? (configuration.isPressed ? Color.black.opacity(0.08) : .white.opacity(0.16))
                              : Color.white.opacity(0.06))
                        .frame(height: 1).padding(.horizontal, radius)
                        .opacity(enabled ? 1 : 0)
                }
            }
            .overlay {
                if focused { shape.strokeBorder(T3LoginTheme.primary, lineWidth: 2) }
            }
            .clipShape(shape)
            .shadow(color: variant == .primary && enabled && !configuration.isPressed
                    ? T3LoginTheme.primary.opacity(0.24) : .clear, radius: 1, y: 1)
            .opacity(enabled ? 1 : 0.64)
            .scaleEffect(configuration.isPressed && !reduceMotion && variant != .link && variant != .segmented ? 0.97 : 1)
            .contentShape(shape)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : T3LoginTheme.transition, value: configuration.isPressed)
            .animation(reduceMotion ? nil : T3LoginTheme.transition, value: hovered)
            .animation(reduceMotion ? nil : T3LoginTheme.transition, value: selected)
    }

    private var line: Color {
        switch variant {
        case .primary: T3LoginTheme.primary
        case .outline: T3LoginTheme.input
        case .ghost, .link, .segmented: .clear
        }
    }

    private func fill(_ active: Bool) -> Color {
        switch variant {
        case .primary: T3LoginTheme.primary.opacity(active ? 0.9 : 1)
        case .outline: T3LoginTheme.input.opacity(active ? 0.64 : 0.32)
        case .ghost: Color.white.opacity(active ? 0.04 : 0)
        case .link: .clear
        case .segmented:
            selected && !drawsSelectionBackground
                ? .clear : T3LoginTheme.input.opacity(selected ? 0.72 : active ? 0.32 : 0)
        }
    }
}

struct T3LoginIcon: View {
    let name: String
    private var assetName: String {
        ["photo": "image", "calendar-event": "calendar-days", "alert-triangle": "triangle-alert",
         "microphone": "mic", "world": "globe", "content-summary": "file-text"][name] ?? name
    }
    var size: CGFloat = 18
    var body: some View {
        Image("T3Login-" + assetName).renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct T3LoginIconButton: View {
    let icon: String
    let label: LocalizedStringResource
    let action: () -> Void
    var body: some View {
        Button(action: action) { T3LoginIcon(name: icon).frame(width: 14) }
            .buttonStyle(T3LoginButtonStyle(variant: .ghost, expands: false))
            .accessibilityLabel(Text(memina: label))
    }
}

struct T3LoginField<Content: View>: View {
    let label: LocalizedStringResource
    let focused: Bool
    let error: String?
    let messages: [String]
    let messageIdentifier: String
    var messageMotion: Animation? = nil
    var reservesMessageSpace = true
    var highlightsLabelOnFocus = false
    var labelFont = MeminaTextStyle(.navigation)
    let focus: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    private var focusMotion: Animation? {
        highlightsLabelOnFocus && !reduceMotion ? .easeOut(duration: 0.16) : nil
    }

    private var labelColor: Color {
        guard highlightsLabelOnFocus, focused else { return T3LoginTheme.text }
        let tint = error == nil ? T3LoginTheme.primary : T3LoginTheme.error
        return tint.mix(with: T3LoginTheme.text, by: 0.35)
    }

    var body: some View {
        let radius = MeminaMobileCorners.control
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let labelHighlighted = highlightsLabelOnFocus && focused
        VStack(alignment: .leading, spacing: 6) {
            Text(memina: label).modifier(labelFont)
                .foregroundStyle(labelColor)
                .animation(focusMotion, value: labelHighlighted)
                .accessibilityHidden(true)
            content
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(T3LoginTheme.input.opacity(0.32), in: shape)
                .overlay {
                    shape
                        .strokeBorder(error == nil
                                      ? (focused ? T3LoginTheme.primary : T3LoginTheme.input)
                                      : T3LoginTheme.error.opacity(focused ? 0.64 : 0.36), lineWidth: 1)
                        .animation(focusMotion, value: labelHighlighted)
                }
                .overlay {
                    if focused && !highlightsLabelOnFocus {
                        shape
                            .strokeBorder((error == nil ? T3LoginTheme.primary : T3LoginTheme.error)
                                .opacity(0.24), lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottom) {
                    if error == nil {
                        Rectangle().fill(.white.opacity(0.06)).frame(height: 1).padding(.horizontal, radius)
                            .opacity(focused ? 0 : 1)
                            .animation(focusMotion, value: labelHighlighted)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
                .onTapGesture(perform: focus)
            if reservesMessageSpace || error != nil {
                ZStack(alignment: .topLeading) {
                    ForEach(messages, id: \.self) { Text($0).hidden().accessibilityHidden(true) }
                    Text(error ?? "")
                        .contentTransition(.opacity)
                        .opacity(error == nil ? 0 : 1)
                        .offset(y: error == nil && messageMotion != nil ? 4 : 0)
                        .accessibilityHidden(error == nil)
                        .accessibilityIdentifier(messageIdentifier)
                }
                .animation(messageMotion, value: error)
                .meminaText(.caption)
                .foregroundStyle(T3LoginTheme.error)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
