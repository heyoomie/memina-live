import SwiftUI

enum HomeChartStyle {
    static let colors = MeminaAppearance.dataColors
    static var plot: Color { MeminaPieceTheme.raised }
    static let panelRadius = MeminaMobileCorners.largeContainer
    static let plotInset: CGFloat = 4
    static let innerRadius = MeminaMobileCorners.innerRadius(outerRadius: panelRadius, inset: plotInset)
    static var plotShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
    }
}

struct MeminaHomePeopleDonut: View {
    let data: MeminaHomeDashboardSnapshot
    /// Computed once with the rest of Home's content
    let shares: [MeminaHomePeopleShare]
    @State private var selection: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 0) {
            MeminaHomeChartHeading(title: String(memina: "Time together"), explanation: [
                .init(title: String(memina: "Time with people"), text: String(memina: "Shared conversation time in the selected period")),
                .init(title: String(memina: "Each person’s share"), text: String(memina: "The ring shows how that time is divided\nPercentages and durations appear beside each name")),
                .init(title: String(memina: "Identified people only"), text: String(memina: "Unidentified voices aren’t assigned to a person"))
            ], identifier: "home-shares-info", titleIdentifier: "home-shares-heading")
            Group {
                if shares.isEmpty {
                    MeminaEmptyCard(title: Text(memina: "No participants yet"))
                        .accessibilityIdentifier("home-shares-empty")
                } else {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
                    layout {
                        MeminaGrainDonut(shares: shares, selection: selection, people: data.participants.count)
                            .frame(maxWidth: typeSize.isAccessibilitySize ? 220 : .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .accessibilityIdentifier("home-people-donut")
                        VStack(spacing: 2) {
                            ForEach(Array(shares.enumerated()), id: \.element.id) { index, share in
                                Button {
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        selection = selection == share.id ? nil : share.id
                                    }
                                } label: { legend(share, index: index) }
                                    .buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier("home-share-\(index)")
                                    .accessibilityAddTraits(selection == share.id ? .isSelected : [])
                            }
                        }.frame(maxWidth: .infinity)
                            .accessibilityElement(children: .contain).accessibilityIdentifier("home-people-legend")
                    }
                }
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
                .background(HomeChartStyle.plot, in: HomeChartStyle.plotShape)
                .padding(HomeChartStyle.plotInset)
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: HomeChartStyle.panelRadius, style: .continuous))
        }.foregroundStyle(MeminaPieceTheme.text)
            .onChange(of: data.interval) { selection = nil }
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-people-chart")
    }
    private func legend(_ share: MeminaHomePeopleShare, index: Int) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle().fill(HomeChartStyle.colors[index]).frame(width: 6, height: 6).padding(.top, 6).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(share.name).font(MeminaPieceFont.caption).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(selection == share.id && index != 3 ? HomeChartStyle.colors[index] : MeminaPieceTheme.text)
                HStack(spacing: 5) {
                    Text(share.percent == 0 ? "<1%" : "\(share.percent)%").meminaText(.counter)
                    Text(MeminaDurationFormat.standard(share.seconds)).font(MeminaPieceFont.caption2)
                        .foregroundStyle(MeminaPieceTheme.muted)
                }.monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(minHeight: 44, alignment: .center).contentShape(.rect)
    }
}

private struct MeminaGrainDonut: View {
    let shares: [MeminaHomePeopleShare]
    let selection: String?
    let people: Int
    private var selected: MeminaHomePeopleShare? { shares.first { $0.id == selection } }
    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 1
                let total = shares.reduce(0) { $0 + $1.seconds }
                var angle = -90.0
                for (index, share) in shares.enumerated() {
                    let sweep = share.seconds / total * 360
                    let gap = shares.count == 1 ? 0.0 : min(1.8, sweep * 0.12)
                    let start = angle + gap / 2, end = angle + sweep - gap / 2
                    let color = HomeChartStyle.colors[index]
                    let opacity = selection == nil || selection == share.id ? 1.0 : 0.3
                    var layer = context; layer.opacity = opacity
                    let segment = ring(center, inner: radius * 0.62, outer: radius, start: start, end: end)
                    MeminaHomeChartGrain.fill(segment, color: color, in: &layer)
                    angle += sweep
                }
            }
            VStack(spacing: 3) {
                Text(selected.map { "\($0.percent)%" } ?? "\(people)")
                    .meminaText(.screenTitle).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(selected?.person?.firstName ?? (selected == nil ? String(memina: "people") : String(memina: "Others")))
                    .font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }.padding(34).dynamicTypeSize(...DynamicTypeSize.large)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(selected.map { "\($0.name), \($0.percent)%" } ?? "\(people) identified people")
    }
    private func ring(_ center: CGPoint, inner: CGFloat, outer: CGFloat, start: Double, end: Double) -> Path {
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: .degrees(end), endAngle: .degrees(start), clockwise: true)
        path.closeSubpath(); return path
    }

}

struct MeminaHomeMetrics: View {
    /// Computed once with the rest of Home's content
    let data: MeminaHomeComparison
    let date: Date
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var expandedColumnWidth = 112
    var body: some View {
        let headingDate = Calendar.current.isDateInToday(date) ? String(memina: "Today") : ProfileCopy.date(date, format: "MMM d")
        // At accessibility sizes the average legend moves under the heading instead of running off the edge
        let header = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        VStack(alignment: .leading, spacing: 18) {
            header {
                Text("\(headingDate) compared")
                    .font(MeminaPieceFont.headline).accessibilityAddTraits(.isHeader)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(typeSize.isAccessibilitySize ? 0 : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: 6) {
                    if data.days > 0 {
                        Capsule().fill(MeminaPieceTheme.text).frame(width: 2.5, height: 12)
                            .accessibilityHidden(true)
                    }
                    ViewThatFits(in: .horizontal) {
                        Text(data.days > 0 ? "Your \(data.days)-day average" : "Your first day").fixedSize()
                        Text(data.days > 0 ? "\(data.days)-day average" : "First day")
                            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    }
                }
                .font(MeminaPieceFont.caption2)
                .foregroundStyle(MeminaPieceTheme.muted)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(data.days > 0 ? "The marker on each gauge shows your \(data.days)-day average" : "Your first day")
                .accessibilityIdentifier("home-average-legend")
            }
            if typeSize >= .xxLarge {
                ScrollView(.horizontal) {
                    metricColumns(data, columnWidth: expandedColumnWidth)
                        .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            } else {
                metricColumns(data)
            }
        }.padding(.horizontal, 4).padding(.vertical, 12)
            .accessibilityElement(children: .contain).accessibilityIdentifier("home-comparisons")
    }
    private func metricColumns(_ data: MeminaHomeComparison, columnWidth: CGFloat? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(data.metrics.enumerated()), id: \.element.id) { index, metric in
                metricView(metric, color: HomeChartStyle.colors[index], hasAverage: data.days > 0)
                    .frame(width: columnWidth)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("home-compare-\(metric.id)")
            }
        }
    }
    private func metricView(_ metric: MeminaHomeComparison.Metric, color: Color, hasAverage: Bool) -> some View {
        VStack(spacing: 8) {
            Text(metric.title)
                .font(MeminaPieceFont.caption)
                .foregroundStyle(MeminaPieceTheme.muted)
            ZStack(alignment: .bottom) {
                MeminaComparisonGauge(value: metric.gaugeValue, showsAverage: hasAverage && metric.gaugeAverage != nil, color: color)
                // Narrow gauges use the compact duration style, VoiceOver hears the full one
                Text(metric.compact)
                    .meminaText(.section)
                    .monospacedDigit().foregroundStyle(color)
                    .meminaGlyphRoll(metric.compact)
                    .lineLimit(1).minimumScaleFactor(11.0 / 18.0)
                    .padding(.horizontal, 12).padding(.bottom, 2)
            }
            .aspectRatio(1.65, contentMode: .fit)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title), \(metric.formatted)")
        .accessibilityValue(hasAverage ? "Average \(metric.baseline)" : "No average yet")
    }
}

private struct MeminaComparisonGauge: View {
    let value: Double
    let showsAverage: Bool
    let color: Color
    var body: some View {
        Canvas { context, size in
            guard size.width.isFinite, size.height.isFinite, size.width > 12, size.height > 12 else { return }
            let r = min((size.width - 12) / 2, size.height - 12)
            let center = CGPoint(x: size.width / 2, y: size.height - 6)
            func arc(_ end: Double) -> Path {
                var p = Path(); p.addArc(center: center, radius: r, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * end), clockwise: false); return p
            }
            let stroke = StrokeStyle(lineWidth: 9, lineCap: .round)
            context.stroke(arc(1), with: .color(MeminaPieceTheme.control), style: stroke)
            if value > 0 {
                MeminaHomeChartGrain.fill(arc(value).strokedPath(stroke), color: color, in: &context)
            }
            if showsAverage {
                let point = CGPoint(x: center.x, y: center.y - r)
                let mark = Path(roundedRect: CGRect(x: point.x - 1.25, y: point.y - 6, width: 2.5, height: 12), cornerRadius: 1.25)
                context.fill(mark, with: .color(MeminaPieceTheme.text))
            }
        }.accessibilityHidden(true)
    }
}
