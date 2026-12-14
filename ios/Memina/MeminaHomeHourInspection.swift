import Foundation

/// A read-only inspection of the same allocated encounter time drawn in the bars.
struct MeminaHomeHourInspection {
    struct Row: Identifiable {
        let id: String
        let name: String
        let seconds: TimeInterval
        let colorIndex: Int
        var duration: String { MeminaHomeHourInspection.duration(seconds) }
    }
    let hour: String
    let seconds: TimeInterval
    let rows: [Row]
    var duration: String { Self.duration(seconds) }
    var accessibilityValue: String {
        let detail = rows.isEmpty ? String(memina: "No conversations") : rows.map { "\($0.name), \($0.duration)" }.joined(separator: "; ")
        return String(memina: "\(hour), \(duration) in conversation; \(detail)")
    }

    init(hour: MeminaHomePeopleDay.Hour, series: [MeminaHomePeopleDay.Series]) {
        self.hour = hour.label
        rows = zip(series.indices, hour.seconds).compactMap { index, seconds in
            guard seconds.isFinite, seconds > 0 else { return nil }
            let item = series[index]
            return Row(id: item.id, name: item.name, seconds: seconds,
                       colorIndex: item.id == "others" ? 3 : index % 3)
        }
        seconds = rows.reduce(0) { $0 + $1.seconds }
    }

    static func slot(x: Double, width: Double, count: Int) -> Int? {
        guard x.isFinite, width.isFinite, width > 0, count > 0 else { return nil }
        let fraction = max(0, min(1, x / width))
        return min(count - 1, Int(fraction * Double(count)))
    }

    static func duration(_ seconds: TimeInterval) -> String { MeminaDurationFormat.precise(seconds) }
}
