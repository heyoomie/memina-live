import SwiftUI

/// Edit one date component at a time, keeping the whole date visible beside the wheel.
struct MeminaBirthdayPicker: View {
    let initial: DateComponents?
    let back: () -> Void
    let finish: (DateComponents) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var date: Date
    @State private var edit: Edit
    @State private var edited = false
    @State private var language = MeminaLanguage.shared

    private enum Field: String, CaseIterable {
        case month, day, year

        var component: Calendar.Component {
            switch self {
            case .month: .month
            case .day: .day
            case .year: .year
            }
        }

        var title: LocalizedStringResource {
            switch self {
            case .month: "Month"
            case .day: "Day"
            case .year: "Year"
            }
        }
    }

    private struct Edit {
        let id = UUID()
        let field: Field
        let start: DateComponents
    }

    private static let firstYear = 1900
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = language.locale
        return calendar
    }
    private var today: Date { calendar.startOfDay(for: .now) }
    private var earliest: Date {
        calendar.date(from: DateComponents(year: Self.firstYear, month: 1, day: 1)) ?? today
    }
    private var selection: DateComponents { calendar.dateComponents([.year, .month, .day], from: date) }
    private var usesNativePicker: Bool { voiceOver || typeSize.isAccessibilitySize }
    private var canContinue: Bool { usesNativePicker || initial != nil || edited }
    private var wheelChange: AnyTransition {
        guard !reduced else { return .identity }
        return .asymmetric(
            insertion: .offset(y: 8).combined(with: .opacity)
                .animation(.smooth(duration: 0.42).delay(0.06)),
            removal: .offset(y: -5).combined(with: .opacity)
                .animation(.easeOut(duration: 0.2)))
    }

    init(initial: DateComponents?, back: @escaping () -> Void, finish: @escaping (DateComponents) -> Void) {
        self.initial = initial
        self.back = back
        self.finish = finish
        let calendar = Calendar(identifier: .gregorian)
        let defaultYear = calendar.component(.year, from: .now) - 25
        let components = initial ?? DateComponents(year: defaultYear, month: 1, day: 1)
        let startingDate = calendar.date(from: components) ?? .now
        _date = State(initialValue: startingDate)
        let start = calendar.dateComponents([.year, .month, .day], from: startingDate)
        _edit = State(initialValue: Edit(field: .month, start: start))
    }

    var body: some View {
        VStack(spacing: 0) {
            MeminaOnboardingHeader(backLabel: "Back", backIdentifier: "birthday-back", back: back, step: 2)
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: language.current == .english ? "ur birthday" : String(memina: "Birthday"))
                    .meminaText(.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                if usesNativePicker {
                    DatePicker(selection: $date, in: earliest...today, displayedComponents: .date) {
                        Text("Birthday")
                    }
                    .environment(\.calendar, calendar)
                    .environment(\.locale, language.locale)
                    .datePickerStyle(.compact)
                    Spacer(minLength: 0)
                } else {
                    editor
                }
            }
            .padding(.horizontal, 24).padding(.top, 20)
            Button("Continue") { finish(selection) }
                .buttonStyle(T3LoginButtonStyle(variant: .primary))
                .disabled(!canContinue)
                .animation(reduced ? nil : T3LoginTheme.transition, value: canContinue)
                .accessibilityIdentifier("birthday-continue")
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .foregroundStyle(T3LoginTheme.text)
        .tint(T3LoginTheme.primary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("birthday-onboarding")
    }

    private var editor: some View {
        let display = selection
        let monthNames = calendar.shortStandaloneMonthSymbols
        let activeEdit = edit
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Field.allCases, id: \.self) { field in
                    componentButton(field, value: display.value(for: field.component) ?? 1, monthNames: monthNames)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                let field = activeEdit.field
                let range = values(for: activeEdit)
                MeminaBirthdayWheel(values: range, initial: activeEdit.start.value(for: field.component) ?? range.lowerBound,
                    title: { Self.title($0, for: field, monthNames: monthNames) },
                    choose: { update(activeEdit, to: $0) })
                    .id(activeEdit.id)
                    .transition(wheelChange)
            }
            .animation(reduced ? nil : .smooth(duration: 0.42), value: activeEdit.id)
        }
    }

    private func componentButton(_ field: Field, value: Int, monthNames: [String]) -> some View {
        let title = Self.title(value, for: field, monthNames: monthNames)
        let active = edit.field == field
        return Button {
            guard !active else { return }
            edit = Edit(field: field, start: selection)
        } label: {
            Text(verbatim: title)
                .meminaText(.screenTitle)
                .monospacedDigit()
                .contentTransition(field == .month ? .opacity : .numericText(value: Double(value)))
                .animation(reduced ? nil : .smooth(duration: 0.26), value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .foregroundStyle(active ? T3LoginTheme.primary : T3LoginTheme.muted)
                .animation(reduced ? nil : .smooth(duration: 0.3), value: active)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .clipped()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(memina: field.title))
        .accessibilityValue(Text(verbatim: title))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("birthday-\(field.rawValue)")
    }

    private static func title(_ value: Int, for field: Field, monthNames: [String]) -> String {
        if field == .month { return monthNames[value - 1] }
        return field == .day ? String(format: "%02d", value) : String(value)
    }

    private func values(for edit: Edit) -> ClosedRange<Int> {
        let current = calendar.dateComponents([.year, .month, .day], from: today)
        switch edit.field {
        case .year:
            return Self.firstYear...(current.year ?? Self.firstYear)
        case .month:
            return 1...(edit.start.year == current.year ? current.month ?? 12 : 12)
        case .day:
            if edit.start.year == current.year, edit.start.month == current.month { return 1...(current.day ?? 1) }
            let start = calendar.date(from: edit.start) ?? date
            return 1...(calendar.range(of: .day, in: .month, for: start)?.count ?? 31)
        }
    }

    private func update(_ editing: Edit, to value: Int) {
        guard edit.id == editing.id else { return }
        var parts = editing.start
        parts.setValue(value, for: editing.field.component)
        let day = parts.day ?? 1
        parts.day = 1
        guard let first = calendar.date(from: parts), let days = calendar.range(of: .day, in: .month, for: first),
              let candidate = calendar.date(byAdding: .day, value: min(day, days.count) - 1, to: first) else { return }
        date = min(candidate, today)
        edited = true
    }
}

/// The selected row snaps to the center. Neighboring rows fade toward the edges.
private struct MeminaBirthdayWheel: View {
    let values: ClosedRange<Int>
    let title: (Int) -> String
    let choose: (Int) -> Void
    private let middleCycle: Int
    private let initialRow: Int
    @State private var position: ScrollPosition
    @State private var centeredRow: Int
    @State private var tracksCenter = false
    @State private var movingToTap = false
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .title) private var rowHeight: CGFloat = 48
    nonisolated private enum Space: Hashable, Sendable { case wheel }
    private var rowCount: Int { values.count * (middleCycle * 2 + 1) }

    init(values: ClosedRange<Int>, initial: Int, title: @escaping (Int) -> String, choose: @escaping (Int) -> Void) {
        self.values = values
        self.title = title
        self.choose = choose
        // Keep enough rows for momentum in both directions. A year cycle contains far more rows than a month cycle.
        middleCycle = values.count > 1 ? max(3, 384 / values.count) : 0
        let row = middleCycle * values.count + min(max(initial, values.lowerBound), values.upperBound) - values.lowerBound
        initialRow = row
        _position = State(initialValue: ScrollPosition(id: row, anchor: .center))
        _centeredRow = State(initialValue: row)
    }

    var body: some View {
        GeometryReader { available in
            let height = min(available.size.height, rowHeight * 7)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<rowCount, id: \.self) { index in row(index, height: height) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.vertical, max(0, (height - rowHeight) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never, anchor: .center))
            .scrollPosition($position, anchor: .center)
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.top, for: .alignment)
            .frame(height: height)
            .coordinateSpace(.named(Space.wheel))
            .onScrollGeometryChange(for: Int.self) { nearestRow(in: $0) } action: { _, index in
                updateCenter(index)
            }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting {
                    tracksCenter = true
                    // A drag may interrupt a tap before its requested row reaches the center.
                    if movingToTap { choose(value(at: nearestRow(in: context.geometry))) }
                    movingToTap = false
                }
                if phase == .idle {
                    updateCenter(nearestRow(in: context.geometry))
                    tracksCenter = false
                    movingToTap = false
                    recenterIfNeeded()
                }
            }
            .onAppear { position.scrollTo(id: initialRow, anchor: .center) }
            .accessibilityIdentifier("birthday-wheel")
            .frame(maxHeight: .infinity)
        }
    }

    private func nearestRow(in geometry: ScrollGeometry) -> Int {
        let offset = geometry.contentOffset.y + geometry.contentInsets.top
        return min(max(0, Int((offset / rowHeight).rounded())), rowCount - 1)
    }

    private func value(at index: Int) -> Int { values.lowerBound + index % values.count }

    private func middleRow(for value: Int) -> Int {
        middleCycle * values.count + value - values.lowerBound
    }

    private func updateCenter(_ index: Int) {
        guard index != centeredRow else { return }
        let previous = centeredRow
        centeredRow = index
        if tracksCenter, value(at: index) != value(at: previous) { choose(value(at: index)) }
    }

    private func recenterIfNeeded() {
        let cycle = centeredRow / values.count
        guard rowCount > 1, abs(cycle - middleCycle) > 1 else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            centeredRow = middleRow(for: value(at: centeredRow))
            position.scrollTo(id: centeredRow, anchor: .center)
        }
    }

    private func row(_ index: Int, height: CGFloat) -> some View {
        let rowHeight = rowHeight
        let value = value(at: index)
        let accessibleStart = min(max(centeredRow - values.count / 2, 0), rowCount - values.count)
        return Button {
            tracksCenter = false
            movingToTap = !reduced && index != centeredRow
            choose(value)
            if reduced {
                centeredRow = middleRow(for: value)
                position.scrollTo(id: centeredRow, anchor: .center)
            } else {
                withAnimation(.smooth(duration: 0.52)) { position.scrollTo(id: index, anchor: .center) }
            }
        } label: {
            Text(verbatim: title(value))
                .meminaText(.screenTitle)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 14)
                .visualEffect { content, proxy in
                    let distance = max(-4, min(4, (proxy.frame(in: .named(Space.wheel)).midY - height / 2) / rowHeight))
                    let depth = distance * distance
                    let visibility = max(0, 1 - abs(distance) / max(1, height / (2 * rowHeight)))
                    return content
                        .opacity(reduced ? 1 : visibility * visibility * (3 - 2 * visibility))
                        .scaleEffect(reduced ? 1 : 1 - 0.023 * depth)
                }
                .frame(maxWidth: .infinity)
                .frame(height: rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == centeredRow ? .isSelected : [])
        .accessibilityHidden(!(accessibleStart..<(accessibleStart + values.count)).contains(index))
        .accessibilityIdentifier("birthday-value-\(value)")
    }
}
