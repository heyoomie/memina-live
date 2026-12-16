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

struct T3OnboardingTimePicker: View {
    @Binding var hour: Int
    @Binding var minute: Int
    /// Which way each column last moved, so its digits roll up or down with the arrow.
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

