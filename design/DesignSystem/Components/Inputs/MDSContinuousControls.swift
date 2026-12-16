import SwiftUI

enum MDSRangeMath {
    static func snap(_ value: Double, in range: ClosedRange<Double>, step: Double) -> Double {
        guard step > 0, value.isFinite else { return range.lowerBound }
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        let steps = ((clamped - range.lowerBound) / step + 0.5 + 1e-9).rounded(.down)
        return min(range.upperBound, max(range.lowerBound, range.lowerBound + steps * step))
    }
}

struct MDSSlider: View {
    var label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0.5...2
    var step = 0.1
    var suffix = "×"
    @Environment(\.isEnabled) private var enabled
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @State private var dragging = false
    @State private var committedValue = 1.0
    @GestureState private var touchActive = false
    private var fraction: Double { ((value - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound)).clamped01 }
    var body: some View {
        VStack(spacing: 12) {
            HStack { Text(label); Spacer(); Text(value.formatted(.number.precision(.fractionLength(2))) + suffix).monospacedDigit() }
            GeometryReader { geometry in
                let travel = max(1, geometry.size.width - 24)
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.control).frame(height: 5).padding(.horizontal, 12)
                    Group {
                        if enabled { MDSGlow(radius: 3) } else { Capsule().fill(theme.muted) }
                    }.frame(width: travel * fraction + 12, height: 5).padding(.leading, 12)
                    Group {
                        if enabled { MDSGlow(radius: 12) } else { Circle().fill(theme.muted) }
                    }.frame(width: 24, height: 24).offset(x: travel * fraction)
                }.frame(height: 44).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).updating($touchActive) { _, active, _ in active = true }.onChanged { gesture in
                        guard enabled else { return }
                        if !dragging { committedValue = value }; dragging = true
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { value = range.lowerBound + Double((gesture.location.x - 12) / travel).clamped01 * (range.upperBound - range.lowerBound) }
                    }.onEnded { _ in
                        guard enabled else { return }; dragging = false
                        withAnimation(motion.settle) { value = MDSRangeMath.snap(value, in: range, step: step) }
                    })
            }.frame(height: 44).accessibilityHidden(true)
            HStack { Text(range.lowerBound.formatted() + suffix); Spacer(); Text(range.upperBound.formatted() + suffix) }.font(MDSFont.caption()).foregroundStyle(theme.secondary)
        }.opacity(enabled ? 1 : 0.5).accessibilityElement(children: .ignore).accessibilityLabel(label)
            .accessibilityValue(value.formatted(.number.precision(.fractionLength(2))) + suffix)
            .accessibilityAdjustableAction { direction in adjust(direction == .increment ? step : -step) }
            .focusable(enabled)
            .onKeyPress(.rightArrow) { adjust(step); return .handled }.onKeyPress(.leftArrow) { adjust(-step); return .handled }
            .onKeyPress(.home) { adjust(range.lowerBound - value); return .handled }
            .onKeyPress(.end) { adjust(range.upperBound - value); return .handled }
            .onChange(of: touchActive) { _, active in
                if !active && dragging { dragging = false; withAnimation(motion.settle) { value = committedValue } }
            }
            .onDisappear { if dragging { value = committedValue; dragging = false } }
    }
    private func adjust(_ delta: Double) {
        guard enabled else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { value = MDSRangeMath.snap(value + delta, in: range, step: step) }
    }
}

struct MDSDatePicker: View {
    var label: String
    @Binding var date: Date
    @State private var owner = UUID()
    @State private var anchor = CGRect.zero
    @Environment(\.mdsOverlays) private var overlays
    var body: some View {
        MDSField(label: label) {
            MDSButton(title: date.formatted(.dateTime.day().month(.wide).year()), icon: "calendar-event", role: .secondary, expands: true) {
                overlays?.show(owner: owner, anchor: anchor, width: 340) {
                    MDSCalendar(date: $date) { overlays?.dismiss() }
                }
            }.mdsOverlayTrigger(owner: owner)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor = $0 }
        }
    }
}

struct MDSCalendar: View {
    @Binding var date: Date
    var onChoose: () -> Void = {}
    @State private var month: Date = .now
    @FocusState private var keyboardDay: Date?
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    private let calendar = Calendar.current
    private var days: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month), let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: interval.start) }.map(Optional.some)
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                MDSIconButton(icon: "chevron-left", label: "Previous month") { moveMonth(-1) }
                Text(month.formatted(.dateTime.month(.wide).year())).font(MDSFont.body(weight: .medium)).frame(maxWidth: .infinity)
                MDSIconButton(icon: "chevron-right", label: "Next month") { moveMonth(1) }
            }
            let symbols = calendar.veryShortStandaloneWeekdaySymbols
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in Text(symbols[(index + calendar.firstWeekday - 1) % 7]).font(MDSFont.caption(12)).foregroundStyle(theme.secondary).frame(maxWidth: .infinity) }
            }.accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7), spacing: 2) {
                ForEach(days.indices, id: \.self) { index in
                    if let day = days[index] {
                        let selected = calendar.isDate(day, inSameDayAs: date)
                        Button { date = day; onChoose() } label: {
                            Text(day.formatted(.dateTime.day())).font(MDSFont.body(14)).frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(selected ? theme.onAccent : theme.text)
                                .background { if selected { MDSGlow(radius: 8).padding(2) } }
                        }.buttonStyle(.plain).focused($keyboardDay, equals: day)
                            .accessibilityLabel(day.formatted(date: .complete, time: .omitted)).accessibilityAddTraits(selected ? .isSelected : [])
                    } else { Color.clear.frame(height: 44).accessibilityHidden(true) }
                }
            }.id(month.formatted(.dateTime.month().year())).transition(motion.reduced ? .identity : .opacity).animation(motion.animation(0.16), value: month)
        }.padding(8).onAppear { month = date }
            .onKeyPress(.leftArrow) { moveFocus(days: -1); return .handled }
            .onKeyPress(.rightArrow) { moveFocus(days: 1); return .handled }
            .onKeyPress(.upArrow) { moveFocus(days: -7); return .handled }
            .onKeyPress(.downArrow) { moveFocus(days: 7); return .handled }
            .onKeyPress(.pageUp) { moveFocus(months: -1); return .handled }
            .onKeyPress(.pageDown) { moveFocus(months: 1); return .handled }
    }
    private func moveMonth(_ value: Int) { month = calendar.date(byAdding: .month, value: value, to: month) ?? month }
    private func moveFocus(days: Int = 0, months: Int = 0) {
        let next = calendar.date(byAdding: months == 0 ? .day : .month, value: months == 0 ? days : months, to: keyboardDay ?? date) ?? date
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { month = next; keyboardDay = calendar.startOfDay(for: next) }
    }
}

struct MDSTimePicker: View {
    @Binding var hour: Int
    @Binding var minute: Int
    /// Which way each column last moved, so its digits roll up or down with the arrow.
    @State private var hourRises = true
    @State private var minuteRises = true
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        HStack(spacing: 12) {
            timeColumn("Hours", increase: "Increase hours", decrease: "Decrease hours", value: $hour, maximum: 23, rises: $hourRises)
            Text(verbatim: ":").font(MDSFont.title)
            timeColumn("Minutes", increase: "Increase minutes", decrease: "Decrease minutes", value: $minute, maximum: 59, rises: $minuteRises)
        }.accessibilityElement(children: .contain).accessibilityLabel("24-hour time")
    }
    private func timeColumn(_ title: LocalizedStringResource, increase: LocalizedStringResource, decrease: LocalizedStringResource,
                            value: Binding<Int>, maximum: Int, rises: Binding<Bool>) -> some View {
        VStack(spacing: 4) {
            MDSIconButton(icon: "chevron-up", label: increase) { step(value, by: 1, maximum: maximum, rises: rises) }
            MDSTimeInput(title: title, value: value, maximum: maximum, rises: rises.wrappedValue)
            MDSIconButton(icon: "chevron-down", label: decrease) { step(value, by: -1, maximum: maximum, rises: rises) }
        }.frame(maxWidth: .infinity)
    }
    private func step(_ value: Binding<Int>, by amount: Int, maximum: Int, rises: Binding<Bool>) {
        rises.wrappedValue = amount > 0
        withAnimation(motion.reduced ? nil : .snappy(duration: 0.32, extraBounce: 0.04)) {
            value.wrappedValue = (value.wrappedValue + amount + maximum + 1) % (maximum + 1)
        }
    }
}
private struct MDSTimeInput: View {
    var title: LocalizedStringResource
    @Binding var value: Int
    var maximum: Int
    var rises = true
    @State private var draft = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.mdsTheme) private var theme
    var body: some View {
        VStack(spacing: 4) {
            // Typing edits the field; otherwise the shown digits roll to the new value like a counter.
            TextField(String(memina: title), text: $draft).font(MDSFont.body(24)).monospacedDigit().multilineTextAlignment(.center)
                .foregroundStyle(focused ? theme.text : .clear)
                .keyboardType(.numberPad).focused($focused).frame(minHeight: 44)
                .overlay {
                    if !focused {
                        Text(verbatim: String(format: "%02d", value)).font(MDSFont.body(24)).monospacedDigit()
                            .contentTransition(.numericText(countsDown: !rises))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .background(theme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
                .overlay(RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(error != nil ? theme.danger : focused ? theme.accentText : .clear))
                .accessibilityLabel(Text(memina: title)).accessibilityHint(error ?? String(memina: "From 0 to \(maximum)"))
                .onAppear { sync() }.onChange(of: value) { if !focused { sync() } }
                .onSubmit(commit).onChange(of: focused) { _, now in if !now { commit() } }
            if let error {
                Text(error).font(MDSFont.caption(12)).foregroundStyle(theme.danger).fixedSize(horizontal: false, vertical: true)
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

struct MDSDateNavigation: View {
    @Binding var date: Date
    @State private var direction: CGFloat = 1
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                MDSIconButton(icon: "chevron-left", label: "Previous day") { move(-1) }
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(MDSFont.body(weight: .medium)).frame(maxWidth: .infinity).id(date)
                    .transition(motion.reduced ? .identity : .asymmetric(insertion: .offset(x: 8 * direction).combined(with: .opacity), removal: .opacity))
                MDSIconButton(icon: "chevron-right", label: "Next day") { move(1) }
            }.animation(motion.animation(0.16), value: date)
            MDSTextAction(title: "Today") { date = Calendar.current.startOfDay(for: .now) }
        }
    }
    private func move(_ amount: Int) { direction = CGFloat(amount); date = Calendar.current.date(byAdding: .day, value: amount, to: date) ?? date }
}
