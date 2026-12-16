import SwiftUI

struct MeminaDayReviewMessage: View {
    let review: MeminaDayReview
    /// A review that has just been prepared settles out of the glyph field block by block, as the
    /// finale of the day. One opened again later shows as is.
    var reveals = false
    @State private var revealed = 0
    private static let step = 0.38
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text(ProfileCopy.date(review.date, format: "MMMM d")).meminaText(.title)
                if review.sections.contains(.totals) {
                    Text("\(review.talks.count) conversations with \(review.people) identified people\n\(MeminaPersonalStats.duration(review.seconds)) recorded")
                        .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.meminaGlyphDecode(trigger: revealed, duration: 0.8)
            if review.sections.contains(.findings) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(review.analysisNotice == nil ? "New to review" : "Available findings").meminaText(.label)
                    findingsChart
                    if let notice = review.analysisNotice {
                        Text(notice).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("These are findings from your talks\nMeetings and tasks still need your confirmation")
                        .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                }.meminaGlyphDecode(trigger: revealed, duration: 0.8, delay: Self.step)
            }
            if review.sections.contains(.conversations) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("What you talked about").meminaText(.section)
                    MeminaPagedRows(review.talks, identifier: "day-review-load-more") { talk in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(talk.title).meminaText(.label)
                            Text(talk.summary).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                            if talk.excerpt { Text("From the available excerpt").meminaText(.caption).foregroundStyle(T3LoginTheme.muted) }
                        }.fixedSize(horizontal: false, vertical: true).meminaSelectableWhenSettled()
                    }
                }.meminaGlyphDecode(trigger: revealed, duration: 1.1, delay: Self.step * 2)
            }
            if review.sections.contains(.agenda), !review.plans.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Still on your agenda").meminaText(.section)
                    MeminaPagedRows(review.plans, identifier: "day-review-plans-more") { plan in
                        Text("\(ProfileCopy.date(plan.date, format: "HH:mm"))  \(plan.title)")
                            .meminaText(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.meminaGlyphDecode(trigger: revealed, duration: 0.8, delay: Self.step * 3)
            }
        }.foregroundStyle(T3LoginTheme.text)
            // The first frame waits for the decode, so the finished text never flashes before it.
            .opacity(reveals && revealed == 0 ? 0 : 1)
            .task {
                guard reveals, revealed == 0 else { return }
                revealed += 1
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("chat-day-review")
    }
    private var findingsChart: some View {
        let rows = [(String(memina: "Tasks"), review.tasks), (String(memina: "Meetings"), review.meetings), (String(memina: "Decisions"), review.decisions)]
        let maximum = max(1, review.tasks, review.meetings, review.decisions)
        return VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(row.0).meminaText(.caption)
                        Spacer(minLength: 8)
                        Text("\(row.1)").meminaText(.counter).monospacedDigit()
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T3LoginTheme.control)
                            Capsule().fill(T3ChatChartColors.series[index])
                                .frame(width: geometry.size.width * Double(row.1) / Double(maximum))
                        }
                    }.frame(height: 5).accessibilityHidden(true)
                }.accessibilityElement(children: .combine)
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("chat-day-findings-chart")
    }
}
