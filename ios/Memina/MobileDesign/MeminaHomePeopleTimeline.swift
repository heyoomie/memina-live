import SwiftUI

struct MeminaHomePeopleTimeline: View {
    let data: MeminaHomeDashboardSnapshot
    /// The latest day, computed once with the rest of Home's content
    let defaultDay: MeminaHomePeopleDay
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var inspectedDay: Date?
    private let colors = MeminaAppearance.dataColors

    var body: some View {
        // One projection per body, reused by the chart, legend and day controls
        let model = inspectedDay.map { MeminaHomePeopleDay(data: data, date: $0) } ?? defaultDay
        VStack(spacing: 0) {
            header(model)
            VStack(alignment: .leading, spacing: 12) {
                if model.hours.allSatisfy({ $0.total == 0 }) {
                    MeminaEmptyCard(title: Text(memina: "No talks recorded"))
                        .accessibilityIdentifier("home-hourly-empty")
                } else {
                    MeminaHomeHourlyChart(model: model)
                    legend(model)
                }
            }.padding(.horizontal,16).padding(.vertical,12).frame(maxWidth:.infinity)
                .background(HomeChartStyle.plot, in: HomeChartStyle.plotShape)
                .padding(HomeChartStyle.plotInset)
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: HomeChartStyle.panelRadius, style: .continuous))
        }.foregroundStyle(MeminaPieceTheme.text)
            .accessibilityElement(children:.contain).accessibilityIdentifier("home-people-timeline")
            .onChange(of:data.interval) { inspectedDay = nil }
    }

    private func legend(_ model: MeminaHomePeopleDay) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.series.indices, id: \.self) { index in
                        legendItem(model.series[index], index: index)
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
                    ForEach(Array(stride(from: 0, to: model.series.count, by: 2)), id: \.self) { row in
                        GridRow(alignment: .top) {
                            legendItem(model.series[row], index: row)
                            if row + 1 < model.series.count {
                                legendItem(model.series[row + 1], index: row + 1)
                            }
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("home-hourly-legend")
    }

    private func legendItem(_ item: MeminaHomePeopleDay.Series, index: Int) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Circle().fill(seriesColor(item, index: index)).frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(item.name).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
            .accessibilityIdentifier("home-hourly-legend-\(index)")
    }

    private func header(_ day: MeminaHomePeopleDay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MeminaHomeChartHeading(title: String(memina: "Who & when"), explanation: [
                .init(title: String(memina: "One column, one hour"), text: String(memina: "Height shows up to 60 minutes of conversation")),
                .init(title: String(memina: "Colors show who was there"), text: String(memina: "Time is divided between the people present\nIt does not show how long each person spoke")),
                .init(title: String(memina: "Overlaps count once"), text: String(memina: "Overlapping recordings don’t add extra time"))
            ], identifier: "home-hourly-info", titleIdentifier: "home-timeline-heading")
            if !data.singleDay {
                HStack(spacing: 0) {
                    Button { moveDay(-1, from: day) } label: { MeminaPieceIcon("chevron.left", size: 16).frame(width: 44, height: 44) }
                        .disabled(!day.canGoBack).opacity(day.canGoBack ? 1 : 0.4)
                        .accessibilityLabel("Previous chart day").accessibilityIdentifier("home-timeline-previous")
                    Text(ProfileCopy.date(day.date, format: "MMM d")).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("home-timeline-date")
                    Button { moveDay(1, from: day) } label: { MeminaPieceIcon("chevron.right", size: 16).frame(width: 44, height: 44) }
                        .disabled(!day.canGoForward).opacity(day.canGoForward ? 1 : 0.4)
                        .accessibilityLabel("Next chart day").accessibilityIdentifier("home-timeline-next")
                }.buttonStyle(MeminaSoftPressStyle()).padding(.horizontal, 12).padding(.bottom, 6)
            }
        }
    }
    private func seriesColor(_ series: MeminaHomePeopleDay.Series, index: Int) -> Color {
        series.id == "others" ? colors[3] : colors[index % 3]
    }
    private func moveDay(_ direction: Int, from day: MeminaHomePeopleDay) {
        inspectedDay = Calendar.current.date(byAdding: .day, value: direction, to: day.date)
    }
}
