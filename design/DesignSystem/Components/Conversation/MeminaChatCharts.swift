import SwiftUI

/// A chart under Mi's reply, drawn from numbers the phone counted when the reply
/// arrived. It grows in the first time half of it is on screen, and a tap on a mark reads its value.
/// The look is the one approved in the charts lab: solid chart colors with Home's grain, both blue and
/// orange, hairline guides and a text-color outline on the tapped mark.
struct MeminaChatChartView: View {
    let chart: MeminaChatChart
    /// For photos of the people in a people chart.
    var people: [PersonProfile] = []

    var body: some View {
        Group {
            switch chart.kind {
            case .week: MeminaChartWeekColumns(chart: chart)
            case .compare: MeminaChartTrendLines(chart: chart)
            case .people: MeminaChartPeopleBars(chart: chart, people: people)
            case .day: MeminaChartDayTimeline(chart: chart)
            case .topics: MeminaChartTopicsRing(chart: chart)
            case .tasks: MeminaChartTaskProgress(chart: chart)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-chart-\(chart.kind.rawValue)")
    }
}

enum MeminaChartFormat {
    static func duration(_ minutes: Double) -> String { MeminaDurationFormat.standard(minutes * 60) }

    /// Short weekday names of the chart's days in the app language. Today reads Today where a column
    /// gives the word room; on a line the points sit too close and today keeps its weekday.
    static func weekdays(_ chart: MeminaChatChart, today: Bool = true) -> [String] {
        let formatter = DateFormatter()
        formatter.locale = MeminaLanguage.shared.locale
        formatter.timeZone = chart.calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return chart.days.map { day in
            today && chart.calendar.isDate(day.start, inSameDayAs: chart.now) ? String(memina: "Today") : formatter.string(from: day.start)
        }
    }

    static func clock(_ date: Date, _ chart: MeminaChatChart) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = chart.calendar.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// The top of a plot: room above the highest value for its label.
    static func top(_ value: Double) -> Double { max(30, value * 1.2) }
}

/// A data mark in Home's material: a solid chart color with the shared ink grain.
struct MeminaChartMark: View {
    let color: Color
    var radius: CGFloat = 4
    /// Columns stand on the baseline: only their top corners are rounded.
    var topOnly = false

    var body: some View {
        let shape = topOnly
            ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
            : AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        shape.fill(color)
            .clipShape(shape)
            .accessibilityHidden(true)
    }
}

/// Grows a chart in once, the first time half of it is on screen.
private struct MeminaChartGrowIn: ViewModifier {
    @Binding var grown: Bool
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }

    func body(content: Content) -> some View {
        content.onScrollVisibilityChange(threshold: 0.5) { visible in
            guard visible, !grown else { return }
            if reduceMotion { grown = true } else { withAnimation(T3LoginTheme.transition) { grown = true } }
        }
    }
}

private extension View {
    func chartGrowIn(_ grown: Binding<Bool>) -> some View { modifier(MeminaChartGrowIn(grown: grown)) }
}

/// Axis labels centred under their marks, kept inside the plot at the ends.
private struct MeminaChartAxis: View {
    let labels: [String]
    let positions: [CGFloat]
    var highlighted: Int?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(labels.indices, id: \.self) { index in
                    Text(verbatim: labels[index]).meminaText(.caption)
                        .foregroundStyle(index == highlighted ? T3LoginTheme.text : T3LoginTheme.muted)
                        .fixedSize()
                        .alignmentGuide(.leading) { size in
                            -min(max(0, proxy.size.width * positions[index] - size.width / 2), proxy.size.width - size.width)
                        }
                }
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

/// The tapped mark keeps its color and gains an outline in the text color.
private struct MeminaChartSelection: View {
    let on: Bool
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
            .strokeBorder(T3LoginTheme.text, lineWidth: 2)
            .padding(-3)
            .opacity(on ? 1 : 0)
            .accessibilityHidden(true)
    }
}

/// Hairlines: baselines and gridlines.
private enum MeminaChartLine {
    static var color: Color { MeminaDesignAppearance.color(\.line) }
}

// MARK: Week columns

private struct MeminaChartWeekColumns: View {
    let chart: MeminaChatChart
    private let plotHeight: CGFloat = 150
    @State private var grown = false
    @State private var selected: Int?
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }

    private var minutes: [Double] { chart.days.map(\.minutes) }
    private var today: Int { chart.days.count - 1 }
    private var scale: Double { MeminaChartFormat.top(minutes.max() ?? 0) }
    private var average: Double { minutes.reduce(0, +) / Double(max(1, minutes.count)) }
    /// The value read above the columns: the tapped day, otherwise today.
    private var labelled: Int { selected ?? today }

    private func height(_ index: Int) -> CGFloat { grown ? max(3, plotHeight * minutes[index] / scale) : 3 }

    var body: some View {
        let days = MeminaChartFormat.weekdays(chart)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let slot = width / CGFloat(max(1, minutes.count))
                let barWidth = min(26, slot * 0.56)
                let averageY = plotHeight * (1 - average / scale)
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: averageY)); path.addLine(to: CGPoint(x: width, y: averageY))
                    }
                    .stroke(T3LoginTheme.muted, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .opacity(grown ? 1 : 0)
                    ForEach(minutes.indices, id: \.self) { index in
                        MeminaChartMark(color: index == today ? T3ChatChartColors.warning : T3LoginTheme.primary, radius: 6, topOnly: true)
                            .frame(width: barWidth, height: height(index))
                            .overlay { MeminaChartSelection(on: selected == index, radius: 6) }
                            .position(x: slot * (CGFloat(index) + 0.5), y: plotHeight - height(index) / 2)
                            .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8).delay(Double(index) * 0.05), value: grown)
                    }
                    Text(verbatim: MeminaChartFormat.duration(minutes[labelled]))
                        .meminaText(.counter).foregroundStyle(T3LoginTheme.text).monospacedDigit()
                        .fixedSize()
                        .position(x: min(max(slot * (CGFloat(labelled) + 0.5), 32), width - 32),
                                  y: plotHeight - height(labelled) - 13)
                        .opacity(grown ? 1 : 0)
                        .animation(reduceMotion ? nil : T3LoginTheme.transition, value: selected)
                        .accessibilityHidden(true)
                    Rectangle().fill(MeminaChartLine.color).frame(width: width, height: 1)
                        .position(x: width / 2, y: plotHeight - 0.5)
                    HStack(spacing: 0) {
                        ForEach(minutes.indices, id: \.self) { index in
                            Color.clear.contentShape(.rect)
                                .onTapGesture { withAnimation(T3LoginTheme.transition) { selected = selected == index ? nil : index } }
                                .accessibilityElement()
                                .accessibilityLabel(Text(verbatim: "\(days[index]), \(MeminaChartFormat.duration(minutes[index]))"))
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .frame(width: width, height: plotHeight)
                }
            }
            .frame(height: plotHeight)
            HStack(spacing: 0) {
                ForEach(days.indices, id: \.self) { index in
                    Text(verbatim: days[index]).meminaText(.caption)
                        .foregroundStyle(index == labelled ? T3LoginTheme.text : T3LoginTheme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                Path { path in path.move(to: CGPoint(x: 0, y: 1)); path.addLine(to: CGPoint(x: 16, y: 1)) }
                    .stroke(T3LoginTheme.muted, style: StrokeStyle(lineWidth: 1, dash: [2, 3])).frame(width: 16, height: 2)
                    .accessibilityHidden(true)
                Text("Daily average \(MeminaChartFormat.duration(average))")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            }
            .padding(.top, 4)
        }
        .chartGrowIn($grown)
    }
}

// MARK: People bars

private struct MeminaChartPeopleBars: View {
    let chart: MeminaChatChart
    let people: [PersonProfile]
    @State private var grown = false
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }

    var body: some View {
        let most = max(1, chart.people.first?.minutes ?? 1)
        VStack(spacing: 16) {
            ForEach(chart.people.indices, id: \.self) { index in
                let person = chart.people[index]
                HStack(spacing: 12) {
                    PersonAvatar(recipe: person.avatar, photoData: people.first { $0.id == person.id }?.photoData, size: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: person.name).meminaText(.secondary).foregroundStyle(T3LoginTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(verbatim: MeminaChartFormat.duration(person.minutes))
                                .meminaText(.caption).foregroundStyle(T3LoginTheme.muted).monospacedDigit()
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(T3LoginTheme.control)
                                MeminaChartMark(color: index == 0 ? T3ChatChartColors.warning : T3LoginTheme.primary, radius: 3)
                                    .frame(width: grown ? max(6, proxy.size.width * person.minutes / most) : 0)
                                    .animation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.85).delay(Double(index) * 0.07), value: grown)
                            }
                        }
                        .frame(height: 6)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(person.name), \(MeminaChartFormat.duration(person.minutes))"))
            }
        }
        .chartGrowIn($grown)
    }
}

// MARK: Day timeline

private struct MeminaChartDayTimeline: View {
    let chart: MeminaChatChart
    private let lane: CGFloat = 32, top: CGFloat = 18
    @State private var grown = false
    @State private var selected: Int?

    private var dayStart: Date { chart.days.first?.start ?? chart.calendar.startOfDay(for: chart.now) }
    private func hours(_ date: Date) -> Double { date.timeIntervalSince(dayStart) / 3600 }
    private func end(_ talk: MeminaChatChart.Talk) -> Double { min(24, hours(talk.start) + talk.minutes / 60) }
    private var nowHour: Double? {
        chart.calendar.isDate(chart.now, inSameDayAs: dayStart) ? hours(chart.now) : nil
    }

    /// Whole hours around the day's talks, and now on today: at least six, a multiple of three.
    private var span: (first: Double, last: Double) {
        let first = floor(chart.talks.map { hours($0.start) }.min() ?? 8)
        let latest = ceil((chart.talks.map(end) + [nowHour].compactMap { $0 }).max() ?? first + 6)
        let length = min(24, (max(6, latest - first) / 3).rounded(.up) * 3)
        let start = min(first, 24 - length)
        return (start, start + length)
    }

    private func color(_ talk: MeminaChatChart.Talk) -> Color {
        guard let group = talk.group else { return chart.groups.isEmpty ? T3LoginTheme.primary : T3ChatChartColors.series[3] }
        return T3ChatChartColors.series[min(group, 2)]
    }

    private func reading(_ talk: MeminaChatChart.Talk) -> String {
        let end = talk.start.addingTimeInterval(talk.minutes * 60)
        return String(memina: "\(talk.title), \(MeminaChartFormat.clock(talk.start, chart)) to \(MeminaChartFormat.clock(end, chart))")
    }

    var body: some View {
        let span = span
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = { (hour: Double) in width * (hour - span.first) / (span.last - span.first) }
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T3LoginTheme.control)
                        .frame(width: width, height: lane).offset(y: top)
                    ForEach(chart.talks.indices, id: \.self) { index in
                        let talk = chart.talks[index]
                        MeminaChartMark(color: color(talk), radius: 6)
                            .frame(width: max(8, x(end(talk)) - x(hours(talk.start))), height: lane - 8)
                            .overlay { MeminaChartSelection(on: selected == index, radius: 6) }
                            .offset(x: min(x(hours(talk.start)), width - 8), y: top + 4)
                            .onTapGesture { withAnimation(T3LoginTheme.transition) { selected = selected == index ? nil : index } }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: reading(talk)))
                            .accessibilityAddTraits(.isButton)
                    }
                    if let nowHour, nowHour <= span.last {
                        Rectangle().fill(T3LoginTheme.text).frame(width: 2, height: lane + 6)
                            .offset(x: x(nowHour) - 1, y: top - 3)
                        Text("Now").meminaText(.counter).foregroundStyle(T3LoginTheme.text)
                            .fixedSize()
                            .position(x: min(max(x(nowHour), 14), width - 14), y: 6)
                            .accessibilityHidden(true)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().frame(width: grown ? width : 0).frame(maxHeight: .infinity)
                }
            }
            .frame(height: top + lane)
            .accessibilityElement(children: .contain)
            let length = Int(span.last - span.first)
            Canvas { context, size in
                for hour in 0...length {
                    let x = min(max(size.width * CGFloat(hour) / CGFloat(length), 0.5), size.width - 0.5)
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 0)); tick.addLine(to: CGPoint(x: x, y: hour % (length / 3) == 0 ? 6 : 3))
                    context.stroke(tick, with: .color(T3LoginTheme.muted), lineWidth: 1)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            MeminaChartAxis(labels: (0...3).map { step in
                MeminaChartFormat.clock(dayStart.addingTimeInterval((span.first + Double(step * length / 3)) * 3600), chart)
            }, positions: [0, 1.0 / 3, 2.0 / 3, 1])
            Group {
                if let selected, chart.talks.indices.contains(selected) {
                    Text(verbatim: reading(chart.talks[selected]))
                } else {
                    Text("Tap a talk to see it")
                }
            }
            .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            .lineLimit(2)
            .padding(.top, 6)
            if !chart.groups.isEmpty {
                MeminaChartLegend(items: chart.groups.indices.map { index in
                    (T3ChatChartColors.series[min(index, 2)], chart.groups[index].name, chart.groups[index].minutes)
                })
                .padding(.top, 2)
            }
        }
        .chartGrowIn($grown)
    }
}

/// Color keys with their totals, wrapping when the names are long.
private struct MeminaChartLegend: View {
    let items: [(color: Color, name: String, minutes: Double)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { keys }
            VStack(alignment: .leading, spacing: 6) { keys }
        }
    }

    private var keys: some View {
        ForEach(items.indices, id: \.self) { index in
            HStack(spacing: 7) {
                MeminaChartMark(color: items[index].color, radius: 3).frame(width: 12, height: 12)
                Text(verbatim: "\(items[index].name) \(MeminaChartFormat.duration(items[index].minutes))")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    .fixedSize()
            }
        }
    }
}

// MARK: Topics ring

private struct MeminaChartTopicsRing: View {
    let chart: MeminaChatChart
    /// The same gap between every pair of segments, so they read as parts of one whole.
    private let gap = 0.012
    @State private var grown = false
    @State private var selected: Int?

    private var total: Double { max(1, chart.groups.reduce(0) { $0 + $1.minutes }) }
    private func share(_ index: Int) -> Double { chart.groups[index].minutes / total }
    private func percent(_ index: Int) -> Int { Int((share(index) * 100).rounded()) }

    var body: some View {
        let colors = T3ChatChartColors.series
        HStack(spacing: 22) {
            ZStack {
                ForEach(chart.groups.indices, id: \.self) { index in
                    let start = (0..<index).reduce(0) { $0 + share($1) }
                    let end = start + share(index)
                    MeminaChartMark(color: colors[index % colors.count], radius: 0)
                        .mask {
                            Circle()
                                .trim(from: grown ? start + gap / 2 : 0, to: grown ? end - gap / 2 : 0)
                                .stroke(style: StrokeStyle(lineWidth: selected == index ? 26 : 18, lineCap: .butt))
                                .rotationEffect(.degrees(-90))
                                .padding(14)
                        }
                }
                VStack(spacing: 2) {
                    Text(verbatim: MeminaChartFormat.duration(selected.map { chart.groups[$0].minutes } ?? total))
                        .meminaText(.navigation).foregroundStyle(T3LoginTheme.text)
                        .monospacedDigit().contentTransition(.numericText())
                    Group {
                        if let selected { Text(verbatim: chart.groups[selected].name) } else { Text("talked") }
                    }
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    .lineLimit(1).frame(maxWidth: 96)
                }
            }
            .frame(width: 150, height: 150)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(chart.groups.indices, id: \.self) { index in
                    Button {
                        withAnimation(T3LoginTheme.transition) { selected = selected == index ? nil : index }
                    } label: {
                        HStack(spacing: 9) {
                            MeminaChartMark(color: colors[index % colors.count], radius: 3).frame(width: 12, height: 12)
                            Text(verbatim: chart.groups[index].name).meminaText(.secondary)
                                .foregroundStyle(T3LoginTheme.text)
                                .fontWeight(selected == index ? .semibold : .regular)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Text(verbatim: "\(percent(index))%")
                                .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted).monospacedDigit()
                        }
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(T3HomeControlStyle())
                    .accessibilityLabel(Text(verbatim: "\(chart.groups[index].name), \(percent(index))%, \(MeminaChartFormat.duration(chart.groups[index].minutes))"))
                }
            }
        }
        .chartGrowIn($grown)
    }
}

// MARK: Two weeks

private struct MeminaChartTrendLines: View {
    let chart: MeminaChatChart
    private let plotHeight: CGFloat = 150
    /// Room on the right for the labels of the gridlines.
    private let gutter: CGFloat = 36
    @State private var grown = false
    @State private var selected: Int?
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }

    private var recent: [Double] { chart.days.map(\.minutes) }
    private var before: [Double] { chart.days.map { $0.before ?? 0 } }
    private var scale: Double { MeminaChartFormat.top(max(recent.max() ?? 0, before.max() ?? 0)) }
    /// Gridlines every half hour, hour or more, no more than three of them.
    private var grid: [Double] {
        let step = [30.0, 60, 120, 180, 240, 360, 480].first { scale / $0 <= 3 } ?? 720
        return stride(from: 0, to: scale, by: step).map { $0 }
    }
    /// Against less than an hour the share would read as a leap, so it is left out.
    private var change: Int? {
        let earlier = before.reduce(0, +)
        guard earlier >= 60 else { return nil }
        return Int(((recent.reduce(0, +) - earlier) / earlier * 100).rounded())
    }

    var body: some View {
        let days = MeminaChartFormat.weekdays(chart, today: false)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                key(T3ChatChartColors.warning, "Last 7 days", dashed: false)
                key(T3LoginTheme.primary, "Week before", dashed: true)
                Spacer(minLength: 0)
                if let change {
                    Text(verbatim: change > 0 ? "+\(change)%" : "\(change)%")
                        .meminaText(.counter).foregroundStyle(T3LoginTheme.text).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(T3LoginTheme.control))
                }
            }
            GeometryReader { proxy in
                let plot = CGSize(width: proxy.size.width - gutter, height: proxy.size.height)
                ZStack(alignment: .topLeading) {
                    ForEach(grid, id: \.self) { value in
                        let y = plot.height * (1 - value / scale)
                        Path { path in path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: plot.width, y: y)) }
                            .stroke(MeminaChartLine.color, lineWidth: 1)
                        Text(verbatim: value == 0 ? "0" : MeminaChartFormat.duration(value)).meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted).fixedSize()
                            .position(x: plot.width + gutter / 2 + 2, y: y)
                    }
                    if let selected {
                        Path { path in
                            let x = point(selected, recent, plot).x
                            path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: plot.height))
                        }
                        .stroke(T3LoginTheme.muted, lineWidth: 1)
                    }
                    line(before, in: plot).trim(from: 0, to: grown ? 1 : 0)
                        .stroke(T3LoginTheme.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 5]))
                    line(recent, in: plot).trim(from: 0, to: grown ? 1 : 0)
                        .stroke(T3ChatChartColors.warning, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(recent.indices, id: \.self) { index in
                        Circle().fill(T3ChatChartColors.warning).frame(width: selected == index ? 11 : 7, height: selected == index ? 11 : 7)
                            .position(point(index, recent, plot))
                            .scaleEffect(grown ? 1 : 0.01)
                            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7)
                                .delay(0.9 * Double(index) / Double(max(1, recent.count - 1))), value: grown)
                    }
                    if let selected {
                        Circle().fill(T3LoginTheme.primary).frame(width: 9, height: 9).position(point(selected, before, plot))
                        tooltip(selected, day: days[selected])
                            .position(x: tooltipX(selected, plot), y: 34)
                            .transition(.opacity)
                    }
                }
                .contentShape(.rect)
                .onTapGesture { location in
                    let index = Int((max(0, min(location.x, plot.width)) / plot.width * CGFloat(recent.count - 1)).rounded())
                    withAnimation(T3LoginTheme.transition) { selected = selected == index ? nil : index }
                }
            }
            .frame(height: plotHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Last 7 days \(MeminaChartFormat.duration(recent.reduce(0, +))), week before \(MeminaChartFormat.duration(before.reduce(0, +)))"))
            MeminaChartAxis(labels: days, positions: days.indices.map { CGFloat($0) / CGFloat(max(1, days.count - 1)) },
                            highlighted: selected ?? days.count - 1)
                .padding(.trailing, gutter)
        }
        .chartGrowIn($grown)
    }

    private func point(_ index: Int, _ values: [Double], _ size: CGSize) -> CGPoint {
        CGPoint(x: 4 + (size.width - 8) * CGFloat(index) / CGFloat(max(1, values.count - 1)),
                y: size.height * (1 - values[index] / scale))
    }

    private func line(_ values: [Double], in size: CGSize) -> Path {
        Path { path in
            guard !values.isEmpty else { return }
            path.move(to: point(0, values, size))
            for index in values.indices.dropFirst() { path.addLine(to: point(index, values, size)) }
        }
    }

    /// The card sits beside the guide, on the side with more room.
    private func tooltipX(_ index: Int, _ plot: CGSize) -> CGFloat {
        let x = point(index, recent, plot).x
        return x < plot.width / 2 ? x + 62 : x - 62
    }

    private func tooltip(_ index: Int, day: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: day).meminaText(.counter).foregroundStyle(T3LoginTheme.text)
            HStack(spacing: 6) {
                Circle().fill(T3ChatChartColors.warning).frame(width: 6, height: 6)
                Text(verbatim: MeminaChartFormat.duration(recent[index]))
            }
            HStack(spacing: 6) {
                Circle().fill(T3LoginTheme.primary).frame(width: 6, height: 6)
                Text(verbatim: MeminaChartFormat.duration(before[index]))
            }
        }
        .meminaText(.caption).foregroundStyle(T3LoginTheme.muted).monospacedDigit()
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: 100, alignment: .leading)
        .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
        .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(T3LoginTheme.border) }
        .accessibilityHidden(true)
    }

    private func key(_ color: Color, _ name: LocalizedStringKey, dashed: Bool) -> some View {
        HStack(spacing: 7) {
            Path { path in path.move(to: CGPoint(x: 0, y: 1.5)); path.addLine(to: CGPoint(x: 18, y: 1.5)) }
                .stroke(color, style: StrokeStyle(lineWidth: dashed ? 2 : 3, lineCap: .round, dash: dashed ? [4, 4] : []))
                .frame(width: 18, height: 3)
            Text(name).meminaText(.caption).foregroundStyle(T3LoginTheme.muted).lineLimit(1)
        }
    }
}

// MARK: Task progress

private struct MeminaChartTaskProgress: View {
    let chart: MeminaChatChart
    @State private var grown = false
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }

    private var percent: Int { chart.total > 0 ? chart.done * 100 / chart.total : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(chart.done)").meminaText(.screenTitle).foregroundStyle(T3LoginTheme.text)
                Text("of \(chart.total) done").meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                Spacer()
                Text(verbatim: "\(percent)%").meminaText(.navigation)
                    .foregroundStyle(T3LoginTheme.text).monospacedDigit()
            }
            Group {
                if chart.total <= 20 {
                    HStack(spacing: 3) {
                        ForEach(0..<chart.total, id: \.self) { index in
                            ZStack {
                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(T3LoginTheme.control)
                                if index < chart.done {
                                    MeminaChartMark(color: T3LoginTheme.primary, radius: 3)
                                        .scaleEffect(x: grown ? 1 : 0.001, anchor: .leading)
                                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(Double(index) * 0.07), value: grown)
                                }
                            }
                            .frame(height: 10)
                        }
                    }
                } else {
                    // Many tasks read as one bar rather than slivers.
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(T3LoginTheme.control)
                            MeminaChartMark(color: T3LoginTheme.primary, radius: 3)
                                .frame(width: grown ? proxy.size.width * CGFloat(chart.done) / CGFloat(chart.total) : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.8), value: grown)
                        }
                    }
                    .frame(height: 10)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(chart.done) of \(chart.total) tasks done"))
            if !chart.open.isEmpty {
                VStack(spacing: 0) {
                    ForEach(chart.open.indices, id: \.self) { index in
                        let task = chart.open[index]
                        HStack(spacing: 12) {
                            Circle().strokeBorder(T3LoginTheme.muted, lineWidth: 1.5).frame(width: 18, height: 18)
                                .accessibilityHidden(true)
                            Text(verbatim: task.title).meminaText(.secondary).foregroundStyle(T3LoginTheme.text)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Text(verbatim: due(task.due)).meminaText(.caption)
                                .foregroundStyle(soon(task.due) ? T3ChatChartColors.warning : T3LoginTheme.muted)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                        if index < chart.open.count - 1 { Rectangle().fill(MeminaChartLine.color).frame(height: 1) }
                    }
                }
                .padding(.top, 4)
            }
        }
        .chartGrowIn($grown)
    }

    /// Due by the end of tomorrow, or already late.
    private func soon(_ date: Date?) -> Bool {
        guard let date else { return false }
        let calendar = chart.calendar
        let limit = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: chart.now)) ?? chart.now
        return date < limit
    }

    private func due(_ date: Date?) -> String {
        guard let date else { return String(memina: "No date") }
        let calendar = chart.calendar
        if calendar.isDate(date, inSameDayAs: chart.now) { return String(memina: "Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: chart.now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(memina: "Tomorrow")
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: chart.now), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(memina: "Yesterday")
        }
        let formatter = DateFormatter()
        formatter.locale = MeminaLanguage.shared.locale
        formatter.timeZone = calendar.timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: chart.now), to: calendar.startOfDay(for: date)).day ?? 0
        formatter.setLocalizedDateFormatFromTemplate((1..<7).contains(days) ? "EEEE" : "dMMM")
        return formatter.string(from: date)
    }
}
