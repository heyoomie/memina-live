import SwiftUI

/// Existing single-day selection and talk markers, rendered from T3 calendar.tsx and popover.tsx.
struct T3HomeCalendar: View {
    @Binding var filter: MeminaTalkDateFilter
    let firstDate: Date?
    let talkDays: Set<Date>
    var selectionBounds: ClosedRange<Date>? = nil
    var referenceDate: Date? = nil
    var embedded = false
    let close: () -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.layoutDirection) private var layoutDirection
    private let panelInset: CGFloat = 8
    private let panelRadius = MeminaMobileCorners.container
    private var cellRadius: CGFloat {
        MeminaMobileCorners.innerRadius(outerRadius: panelRadius, inset: panelInset)
    }
    @State private var month: Date?
    private var math: MeminaPieceDayMath { .init(calendar: calendar, locale: locale, timeZone: timeZone) }
    private var today: Date { math.day(referenceDate ?? .now) }
    private var bounds: ClosedRange<Date> {
        if let allowed = math.normalized(selectionBounds) { return allowed }
        let start = math.day(firstDate ?? today)
        return min(start, calendar.date(byAdding: .year, value: -1, to: today) ?? start)...today
    }
    private var current: Date { month ?? math.initialMonth(selection: filter.range, bounds: bounds, today: today) }
    private struct Cell: Identifiable { let id: String; let day: Date? }
    private var cells: [Cell] {
        let days = math.cells(for: current)
        let lastWeekIsEmpty = days.suffix(math.columns).allSatisfy { $0 == nil }
        let count = embedded && lastWeekIsEmpty ? days.count - math.columns : days.count
        return days.prefix(count).enumerated().map { slot, day in
            Cell(id: day.map { "day-\($0.timeIntervalSinceReferenceDate)" } ?? "empty-\(current.timeIntervalSinceReferenceDate)-\(slot)", day: day)
        }
    }

    var body: some View {
        let weekdays = math.weekdaySymbols()
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                monthButton(-1, icon: "chevron-left", label: "Previous month")
                T3HomeDateCaption(title: math.monthTitle(current), range: current...current)
                    .meminaText(.rowTitle).monospacedDigit()
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(math.monthTitle(current))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home-calendar-month-title")
                monthButton(1, icon: "chevron-right", label: "Next month")
            }
            .meminaHomeArrival(.label, on: .mount)
            HStack(spacing: 0) {
                ForEach(0..<math.columns, id: \.self) { weekday in
                    Text(weekdays[weekday]).meminaText(.counter)
                        .foregroundStyle(T3LoginTheme.muted.opacity(0.72)).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            .meminaHomeArrival(.label, order: 1, on: .mount)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: math.columns), spacing: 0) {
                ForEach(cells) { cell in
                    if let day = cell.day { dayButton(day) }
                    else { Color.clear.frame(minHeight: 44).accessibilityHidden(true) }
                }
            }
            .meminaHomeArrival(.row, order: 2, on: .mount)
            .id(current).transition(.opacity)
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                guard abs(drag.translation.width) > 44,
                      abs(drag.translation.width) > abs(drag.translation.height) else { return }
                let direction = drag.translation.width < 0 ? 1 : -1
                shiftMonth(layoutDirection == .rightToLeft ? -direction : direction)
            })
        }
        .padding(panelInset)
        .frame(maxWidth: CGFloat(math.columns * 44) + 2 * panelInset)
        .animation(appReduced ? nil : T3HomeMotion.transition, value: current)
        .foregroundStyle(T3LoginTheme.text)
        .background(embedded ? .clear : Self.popoverColor, in: .rect(cornerRadius: panelRadius))
        .overlay {
            if !embedded { RoundedRectangle(cornerRadius: panelRadius).strokeBorder(T3LoginTheme.border, lineWidth: 1) }
        }
        .background {
            // Source dark shadow: 0 18px 44px -18px black/80%; CSS blur maps to half-radius Gaussian blur.
            if !embedded {
                RoundedRectangle(cornerRadius: panelRadius).fill(.black.opacity(0.8)).padding(18).blur(radius: 22).offset(y: 18)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-calendar-grid")
    }

    static var popoverColor: Color {
        // default dark CSS: neutral-950 (#0a0a0a) 97% + white 3%, preserving the actual mixing formula.
        Color(red: (10 * 0.97 + 255 * 0.03) / 255,
              green: (10 * 0.97 + 255 * 0.03) / 255,
              blue: (10 * 0.97 + 255 * 0.03) / 255)
    }

    private func monthButton(_ direction: Int, icon: String, label: LocalizedStringResource) -> some View {
        Button { shiftMonth(direction) } label: {
            T3LoginIcon(name: icon).frame(width: 44, height: 44)
        }
        .buttonStyle(T3HomeControlStyle(radius: cellRadius))
        .disabled(direction < 0 ? current <= math.monthStart(bounds.lowerBound) : current >= math.monthStart(bounds.upperBound))
        .accessibilityLabel(Text(memina: label))
        .accessibilityIdentifier(direction < 0 ? "home-calendar-previous-month" : "home-calendar-next-month")
    }

    private func shiftMonth(_ direction: Int) {
        let target = math.addingMonths(direction, to: current)
        guard target >= math.monthStart(bounds.lowerBound), target <= math.monthStart(bounds.upperBound) else { return }
        month = target
    }

    private func dayButton(_ day: Date) -> some View {
        let selected = filter.range.map { calendar.isDate(day, inSameDayAs: $0.lowerBound) } ?? false
        let marked = talkDays.contains(math.day(day))
        let enabled = bounds.contains(day)
        return Button {
            filter.range = day...day
            close()
        } label: {
            Text(String(calendar.component(.day, from: day))).meminaText(.rowTitle).monospacedDigit()
                .foregroundStyle(selected ? .white : T3LoginTheme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? T3LoginTheme.primary : .clear, in: .rect(cornerRadius: cellRadius))
                .overlay(alignment: .bottom) {
                    HStack(spacing: 2) {
                        if marked { Circle().fill(selected ? Color.white : T3LoginTheme.muted).frame(width: 3, height: 3) }
                        if calendar.isDate(day, inSameDayAs: today) {
                            Circle().fill(selected ? T3LoginTheme.background : T3LoginTheme.primary).frame(width: 3, height: 3)
                        }
                    }.padding(.bottom, 4)
                }
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: cellRadius, hoverFeedback: !selected))
        .disabled(!enabled)
        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar)) + (marked ? ", " + String(memina: "has talks") : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("home-calendar-day-\(calendar.component(.year, from: day))-\(calendar.component(.month, from: day))-\(calendar.component(.day, from: day))")
    }
}

/// Home and the library share the same inline popover and the same date-button origin.
struct T3CalendarPopover<Panel: View>: View {
    let isOpen: Bool
    let trigger: CGRect
    let space: Namespace.ID
    let headerHeight: CGFloat
    let bottomInset: CGFloat
    let horizontalInset: CGFloat
    let close: () -> Void
    @ViewBuilder let panel: () -> Panel
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    private var reduced: Bool { reduceMotion }
    private var reveal: AnyTransition {
        guard !reduced, !trigger.isEmpty else { return .opacity }
        return .modifier(active: T3CalendarExpansion(progress: 0, trigger: trigger, space: space),
                         identity: T3CalendarExpansion(progress: 1, trigger: trigger, space: space))
    }

    var body: some View {
        ZStack(alignment: .top) {
            if isOpen {
                Button(action: close) { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Close calendar")
                    .accessibilityIdentifier("talk-calendar-dismiss")
                    .padding(.top, headerHeight)
                    .transition(.identity)

                ViewThatFits(in: .vertical) {
                    panel().fixedSize(horizontal: false, vertical: true)
                    ScrollView { panel() }.scrollBounceBehavior(.basedOnSize)
                }
                .transition(reveal)
                .padding(.horizontal, horizontalInset)
                .padding(.top, headerHeight + 4)
                .padding(.bottom, bottomInset + 8)
            }
        }
        .animation(reduced ? .easeOut(duration: 0.15) : .smooth(duration: 0.36), value: isOpen)
    }
}

private struct T3CalendarExpansion: ViewModifier, Animatable {
    var progress: CGFloat
    let trigger: CGRect
    let space: Namespace.ID

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let phase = min(1, max(0, progress))
        let remaining = 1 - phase
        return content.visualEffect { view, geometry in
            let panel = geometry.frame(in: .named(space))
            let xScale = phase + remaining * min(1, trigger.width / max(1, panel.width))
            let yScale = phase + remaining * min(1, trigger.height / max(1, panel.height))
            return view
                .scaleEffect(x: xScale, y: yScale)
                .offset(x: (trigger.midX - panel.midX) * remaining,
                        y: (trigger.midY - panel.midY) * remaining)
                .opacity(Double(min(1, phase * 1.35)))
        }
    }
}
