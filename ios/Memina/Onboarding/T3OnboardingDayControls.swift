import SwiftUI

// Summary settings rendered with T3 controls for onboarding.
struct T3OnboardingSettingLine<Value: View>: View {
    private let valueInset: CGFloat = 10
    let icon: String
    let title: LocalizedStringResource
    @ViewBuilder var value: Value

    // When the title and value do not fit side by side, the value stays on one line below the title.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                symbol
                label.lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                pill
            }
            HStack(alignment: .top, spacing: 12) {
                symbol.frame(minHeight: 24)
                VStack(alignment: .leading, spacing: 8) {
                    label.fixedSize(horizontal: false, vertical: true)
                    pill
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 14).padding(.trailing, valueInset).padding(.vertical, valueInset)
        .frame(minHeight: 52).contentShape(.rect)
    }

    private var symbol: some View {
        T3LoginIcon(name: icon, size: 20).foregroundStyle(T3LoginTheme.muted).frame(width: 24)
    }

    private var label: some View {
        Text(memina: title).meminaText(.navigation)
    }

    private var pill: some View {
        value
            .meminaText(.rowTitle).monospacedDigit()
            .lineLimit(1).fixedSize()
            .foregroundStyle(T3LoginTheme.text)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(T3LoginTheme.control, in: .rect(cornerRadius: MeminaMobileCorners.innerRadius(
                outerRadius: MeminaMobileCorners.container, inset: valueInset)))
    }
}

/// A time setting that opens its 24-hour picker in place. One row is edited at a time; the owner keeps which.
struct T3OnboardingTimeRow: View {
    let icon: String
    let title: LocalizedStringResource
    @Binding var minutes: Int
    let expanded: Bool
    let toggle: () -> Void
    var identifier: String
    @Environment(\.meminaPieceReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                T3OnboardingSettingLine(icon: icon, title: title) {
                    Text(MeminaClock.text(minutes)).contentTransition(.numericText())
                }
            }
            .buttonStyle(T3OnboardingRowStyle(radius: MeminaMobileCorners.container))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(memina: title))
            .accessibilityValue(MeminaClock.text(minutes))
            .accessibilityHint(expanded ? "Closes the time picker" : "Opens the time picker")
            .accessibilityIdentifier(identifier)
            if expanded {
                T3OnboardingTimePicker(hour: Binding(get: { minutes / 60 }, set: { minutes = $0 * 60 + minutes % 60 }),
                              minute: Binding(get: { minutes % 60 }, set: { minutes = minutes / 60 * 60 + $0 }))
                    .padding(.horizontal, 14).padding(.bottom, 12)
                    .transition(.opacity)
                    .accessibilityIdentifier("\(identifier)-picker")
            }
        }
        .t3OnboardingCard(open: expanded)
        .animation(reduced ? nil : T3LoginTheme.transition, value: expanded)
    }
}

struct T3OnboardingDropdownField: View {
    let title: LocalizedStringResource
    let options: [LocalizedStringResource]
    @Binding var selection: Int?
    let expanded: Bool
    let toggle: () -> Void
    var identifier: String
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var value: String? { selection.flatMap { options.indices.contains($0) ? String(memina: options[$0]) : nil } }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(memina: title)
                            .meminaText(value == nil ? .navigation : .caption)
                            .foregroundStyle(value == nil ? T3LoginTheme.muted : T3LoginTheme.muted.opacity(0.72))
                        if let value {
                            Text(value).meminaText(.rowTitle)
                                .transition(.opacity)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    T3LoginIcon(name: "chevron-down", size: 16).foregroundStyle(T3LoginTheme.muted)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 14).frame(minHeight: 56).contentShape(.rect)
            }
            .buttonStyle(T3OnboardingRowStyle(radius: MeminaMobileCorners.container))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(memina: title))
            .accessibilityValue(value ?? String(memina: "Not chosen"))
            .accessibilityHint(expanded ? Text(memina: "Closes the choices") : Text(memina: "Opens the choices"))
            .accessibilityIdentifier(identifier)
            // The list is always laid out and unfolds by height, so opening and closing glide instead of jumping.
            VStack(spacing: 2) {
                ForEach(options.indices, id: \.self) { index in
                    let chosen = selection == index
                    Button {
                        selection = index
                        toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Text(memina: options[index]).lineLimit(1).minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            T3LoginIcon(name: "check", size: 16).foregroundStyle(T3LoginTheme.primary).opacity(chosen ? 1 : 0)
                        }
                        .meminaText(.label)
                        .padding(.horizontal, 8).frame(minHeight: 44)
                        .background {
                            if chosen { RoundedRectangle(cornerRadius: T3OnboardingGeometry.insetRadius).fill(T3LoginTheme.control) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(T3OnboardingRowStyle(radius: T3OnboardingGeometry.insetRadius))
                    .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("\(identifier)-\(index)")
                }
            }
            .padding(.horizontal, T3OnboardingGeometry.cardInset).padding(.bottom, T3OnboardingGeometry.cardInset)
            .frame(height: expanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(expanded ? 1 : 0)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
        }
        .t3OnboardingCard(open: expanded)
        .animation(reduced ? nil : T3LoginTheme.transition, value: expanded)
        .animation(reduced ? nil : T3LoginTheme.transition, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct T3OnboardingTimePicker: View {
    @Binding var hour: Int
    @Binding var minute: Int
    @State private var hourRises = true
    @State private var minuteRises = true
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 12) {
            timeColumn("Hours", increase: "Increase hours", decrease: "Decrease hours", value: $hour, maximum: 23, rises: $hourRises)
            Text(verbatim: ":").meminaText(.screenTitle)
            timeColumn("Minutes", increase: "Increase minutes", decrease: "Decrease minutes", value: $minute, maximum: 59, rises: $minuteRises)
        }.accessibilityElement(children: .contain).accessibilityLabel("24-hour time")
    }
    private func timeColumn(_ title: LocalizedStringResource, increase: LocalizedStringResource, decrease: LocalizedStringResource,
                            value: Binding<Int>, maximum: Int, rises: Binding<Bool>) -> some View {
        VStack(spacing: 4) {
            T3LoginIconButton(icon: "chevron-up", label: increase) { step(value, by: 1, maximum: maximum, rises: rises) }
            T3OnboardingTimeInput(title: title, value: value, maximum: maximum, rises: rises.wrappedValue)
            T3LoginIconButton(icon: "chevron-down", label: decrease) { step(value, by: -1, maximum: maximum, rises: rises) }
        }.frame(maxWidth: .infinity)
    }
    private func step(_ value: Binding<Int>, by amount: Int, maximum: Int, rises: Binding<Bool>) {
        rises.wrappedValue = amount > 0
        withAnimation(reduceMotion ? nil : T3LoginTheme.transition) {
            value.wrappedValue = (value.wrappedValue + amount + maximum + 1) % (maximum + 1)
        }
    }
}
private struct T3OnboardingTimeInput: View {
    var title: LocalizedStringResource
    @Binding var value: Int
    var maximum: Int
    var rises = true
    @State private var draft = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 4) {
            // Typing edits the field; otherwise the shown digits roll to the new value like a counter.
            TextField(String(memina: title), text: $draft).meminaText(.screenTitle).monospacedDigit().multilineTextAlignment(.center)
                .foregroundStyle(focused ? T3LoginTheme.text : .clear)
                .keyboardType(.numberPad).focused($focused).frame(minHeight: 44)
                .overlay {
                    if !focused {
                        Text(verbatim: String(format: "%02d", value)).meminaText(.screenTitle).monospacedDigit()
                            .contentTransition(.numericText(countsDown: !rises))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .modifier(T3OnboardingInputSurface(focused: focused, invalid: error != nil))
                .accessibilityLabel(Text(memina: title)).accessibilityHint(error ?? String(memina: "From 0 to \(maximum)"))
                .onAppear { sync() }.onChange(of: value) { if !focused { sync() } }
                .onSubmit(commit).onChange(of: focused) { _, now in if !now { commit() } }
            if let error {
                Text(error).meminaText(.caption).foregroundStyle(T3LoginTheme.error).fixedSize(horizontal: false, vertical: true)
                    .transaction { $0.animation = nil }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
    private func sync() { draft = String(format: "%02d", value); error = nil }
    private func commit() {
        guard let parsed = Int(draft), (0...maximum).contains(parsed) else { error = String(memina: "Enter 0 to \(maximum)"); return }
        value = parsed; sync()
    }
}
