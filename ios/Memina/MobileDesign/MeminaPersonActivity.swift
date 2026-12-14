import SwiftUI

/// Talks with one person per week over the last twelve weeks, oldest first. Earlier weeks are
/// blue and brighten towards now, the current week is coral, empty weeks are
/// dots on the baseline in the People card's statistics panel.
struct MeminaPersonActivity: View {
    let weeks: [Int]

    static func weeks(_ dates: [Date], now: Date, count: Int = 12, calendar: Calendar = .current) -> [Int] {
        var result = [Int](repeating: 0, count: count)
        guard count > 0, let current = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return result }
        for date in dates where date <= now {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
                  let back = calendar.dateComponents([.weekOfYear], from: start, to: current).weekOfYear,
                  (0..<count).contains(back) else { continue }
            result[count - 1 - back] += 1
        }
        return result
    }

    /// Cards share week boundaries, including across redraws within the same calendar week.
    @MainActor final class WeekCache {
        private var window: Window?
        private let count = 12

        func weeks(for talks: [ProfileTalk], now: Date, calendar: Calendar = .current) -> [Int] {
            var result = [Int](repeating: 0, count: count)
            guard !talks.isEmpty else { return result }
            if window?.calendar != calendar || window?.current.contains(now) != true {
                // Small histories are cheaper to count directly before the window exists.
                window = talks.count < count ? nil : Window(now: now, calendar: calendar, count: count)
            }
            guard let window, let earliest = window.weeks.last?.start else {
                return MeminaPersonActivity.weeks(talks.map(\.startedAt), now: now, count: count, calendar: calendar)
            }
            for index in talks.indices {
                let date = talks[index].startedAt
                guard date <= now, date >= earliest else { continue }
                if let week = window.weeks.first(where: { date >= $0.start }) {
                    result[week.index] += 1
                }
            }
            return result
        }

        private struct Window {
            let calendar: Calendar
            let current: Range<Date>
            let weeks: [(start: Date, index: Int)]

            init?(now: Date, calendar: Calendar, count: Int) {
                guard let current = calendar.dateInterval(of: .weekOfYear, for: now),
                      current.start <= now, now < current.end else { return nil }
                var week = current
                var entries: [(start: Date, index: Int)] = []
                // A shifted midnight can change the number of whole calendar weeks between starts.
                // Use the same component calculation as the per-date path.
                for _ in 0...count + 1 {
                    guard let back = calendar.dateComponents([.weekOfYear], from: week.start, to: current.start).weekOfYear,
                          back >= 0 else { return nil }
                    if back >= count {
                        self.calendar = calendar
                        self.current = current.start..<current.end
                        weeks = entries
                        return
                    }
                    entries.append((start: week.start, index: count - 1 - back))
                    guard let previous = calendar.dateInterval(of: .weekOfYear, for: week.start - 1),
                          previous.start < week.start, previous.end == week.start else { return nil }
                    week = previous
                }
                return nil
            }
        }
    }

    var body: some View {
        Color.clear
            .overlay {
                MeminaPersonActivityCanvas(weeks: weeks, inset: 6)
                    .padding(-6)
                    .allowsHitTesting(false)
            }
            .accessibilityElement()
            .accessibilityLabel("Talks by week")
            .accessibilityValue(spoken)
    }

    private var spoken: String {
        let total = weeks.reduce(0, +)
        return String(memina: "\(total) in the last \(weeks.count) weeks, \(weeks.last ?? 0) this week")
    }
}

private struct MeminaPersonActivityCanvas: View {
    let weeks: [Int]
    let inset: CGFloat

    var body: some View {
        Canvas { context, size in
            guard !weeks.isEmpty else { return }
            let area = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
            let peak = CGFloat(max(weeks.max() ?? 0, 1))
            let slot = area.width / CGFloat(weeks.count)
            let width = min(10, slot * 0.58)
            let dot = min(3, width)
            var bars: [(Path, CGRect, Color, Bool)] = []
            for (index, count) in weeks.enumerated() {
                let x = area.minX + CGFloat(index) * slot + (slot - width) / 2
                if count == 0 {
                    context.fill(Path(ellipseIn: CGRect(x: x + (width - dot) / 2, y: area.maxY - dot, width: dot, height: dot)),
                                 with: .color(MeminaPieceTheme.quiet.opacity(0.4)))
                    continue
                }
                let height = max(width, area.height * CGFloat(count) / peak)
                let rect = CGRect(x: x, y: area.maxY - height, width: width, height: height)
                let current = index == weeks.count - 1
                // Older weeks fade back; the latest weeks read first.
                let recency = 0.45 + 0.55 * Double(index) / Double(max(1, weeks.count - 1))
                let color = current ? MDSTheme.chartOrange : MDSTheme.chartBlue.opacity(recency)
                bars.append((Path(roundedRect: rect, cornerRadius: width / 2), rect, color, current))
            }
            for (path, rect, color, _) in bars {
                let gradient = Gradient(colors: [color.mix(with: .white, by: 0.35), color])
                context.fill(path, with: .linearGradient(gradient, startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                         endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            }
        }
    }
}
