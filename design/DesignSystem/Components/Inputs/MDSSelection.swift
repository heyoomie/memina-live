import SwiftUI

struct MDSChoiceStyle: ButtonStyle {
    @Environment(\.mdsMotion) private var motion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.mdsChoicePressed, configuration.isPressed && !motion.reduced)
            .frame(minHeight: 44).contentShape(.rect)
    }
}
private extension EnvironmentValues { @Entry var mdsChoicePressed = false }

struct MDSChoiceGlyph: View {
    var selected: Bool
    var mixed = false
    var radio = false
    @Environment(\.mdsChoicePressed) private var pressed
    @Environment(\.isEnabled) private var enabled
    @Environment(\.mdsMotion) private var motion
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radio ? 11 : 6).fill(theme.surface)
            RoundedRectangle(cornerRadius: radio ? 11 : 6).strokeBorder(theme.control, lineWidth: 1.5)
            MDSGlow(radius: radio ? 11 : 6).opacity(enabled && (selected || mixed) ? 1 : 0)
            if !enabled { RoundedRectangle(cornerRadius: radio ? 11 : 6).fill(theme.control).opacity(selected || mixed ? 0.5 : 0) }
            Group {
                if radio { Circle().frame(width: 7, height: 7) }
                else if mixed { RoundedRectangle(cornerRadius: 1).frame(width: 10, height: 2) }
                else { MDSIcon("check", size: 14).mask(MDSHorizontalMask(fraction: selected ? 1 : 0)) }
            }.foregroundStyle(theme.onAccent).opacity(selected || mixed ? 1 : 0)
        }.frame(width: 21, height: 21)
            .animation(motion.animation(), value: selected).animation(motion.animation(), value: mixed)
            .scaleEffect(pressed ? 0.94 : 1).animation(pressed ? motion.press : motion.animation(), value: pressed)
            .opacity(enabled ? 1 : 0.5).accessibilityHidden(true)
    }
}
struct MDSHorizontalMask: Shape {
    var fraction: CGFloat
    var animatableData: CGFloat { get { fraction } set { fraction = newValue } }
    func path(in rect: CGRect) -> Path { Path(CGRect(x: 0, y: 0, width: rect.width * fraction, height: rect.height)) }
}

struct MDSCheckbox: View {
    var title: String
    @Binding var isOn: Bool
    var mixed = false
    var body: some View {
        Button { isOn = mixed || !isOn } label: {
            HStack(spacing: 12) { MDSChoiceGlyph(selected: isOn, mixed: mixed); Text(title).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
        }.buttonStyle(MDSChoiceStyle()).accessibilityLabel(title)
            .accessibilityValue(mixed ? "Partially selected" : isOn ? "Selected" : "Not selected")
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct MDSRadioGroup: View {
    var title: String
    var options: [String]
    @Binding var selection: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).meminaText(.item).padding(.bottom, 4)
            ForEach(options.indices, id: \.self) { index in
                Button { selection = index } label: {
                    HStack(spacing: 12) { MDSChoiceGlyph(selected: selection == index, radio: true); Text(options[index]); Spacer(minLength: 0) }
                }.buttonStyle(MDSChoiceStyle()).accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }.onKeyPress(.downArrow) { change(1); return .handled }
            .onKeyPress(.upArrow) { change(-1); return .handled }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
    private func change(_ step: Int) {
        guard !options.isEmpty else { return }
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { selection = (selection + step + options.count) % options.count }
    }
}

/// Rows retain the switch label and hit target; the track displays its value even when disabled.
struct MDSSwitchTrack: View {
    var isOn: Bool
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(isOn ? theme.accent : theme.surface2)
                .overlay { Capsule().strokeBorder(theme.control) }
            Circle().fill(.white).frame(width: 22, height: 22).shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                .offset(x: isOn ? 27 : 3)
        }.frame(width: 52, height: 28).animation(motion.animation(), value: isOn).accessibilityHidden(true)
    }
}

struct MDSSwitch: View {
    var title: LocalizedStringResource
    var detail: LocalizedStringResource? = nil
    @Binding var isOn: Bool
    @Environment(\.mdsTheme) private var theme
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(memina: title)
                    if let detail { Text(memina: detail).font(MDSFont.caption()).foregroundStyle(theme.secondary) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                MDSSwitchTrack(isOn: isOn)
            }.frame(minHeight: 44).contentShape(.rect).opacity(enabled ? 1 : 0.45)
        }.buttonStyle(.plain).accessibilityLabel(Text(memina: title)).accessibilityValue(isOn ? String(memina: "On") : String(memina: "Off"))
            .accessibilityAddTraits(.isToggle)
    }
}

/// Draws any SwiftUI Toggle as the MDS switch row, with the toggle trait for VoiceOver.
struct MDSToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        MDSToggleRow(configuration: configuration)
    }
}

private struct MDSToggleRow: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.mdsTheme) private var theme
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(alignment: .center, spacing: 12) {
                configuration.label.foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MDSSwitchTrack(isOn: configuration.isOn)
            }.frame(minHeight: 44).contentShape(.rect).opacity(enabled ? 1 : 0.45)
        }.buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? String(memina: "On") : String(memina: "Off"))
            .accessibilityAddTraits(.isToggle)
    }
}

struct MDSSegmented: View {
    var options: [LocalizedStringResource]
    @Binding var selection: Int
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var indicator
    private let inset: CGFloat = 6
    private var selected: some View {
        RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: inset), style: .continuous)
            .fill(theme.raised)
    }
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(options.indices, id: \.self) { index in
                Button { selection = index } label: {
                    Text(memina: options[index]).meminaText(.segment(selected: selection == index)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selection == index ? theme.text : theme.secondary)
                        .background {
                            if index == selection { selected.matchedGeometryEffect(id: "selection", in: indicator) }
                        }
                        .frame(minHeight: typeSize.isAccessibilitySize ? 44 : 36).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(index == selection ? .isSelected : [])
            }
        }.padding(inset).meminaPanel(fill: theme.surface)
            .frame(minHeight: 44).animation(motion.animation(), value: selection)
            .onKeyPress(.rightArrow) { move(1); return .handled }.onKeyPress(.leftArrow) { move(-1); return .handled }
    }
    private func move(_ delta: Int) {
        guard !options.isEmpty else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { selection = (selection + delta + options.count) % options.count }
    }
}

struct MDSTabs<Content: View>: View {
    var options: [LocalizedStringResource]
    @Binding var selection: Int
    @ViewBuilder var content: (Int) -> Content
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MDSSegmented(options: options, selection: $selection)
            content(selection).id(selection).transition(motion.reduced ? .identity : .opacity)
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                .animation(motion.animation(0.16), value: selection)
        }
    }
}
