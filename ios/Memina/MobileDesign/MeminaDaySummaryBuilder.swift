import SwiftUI

struct MeminaDaySummaryBuilder: View {
    @Bindable var preferences: MeminaAppPreferences
    let timeExpanded: Bool
    let toggleTime: () -> Void
    @State private var tab = Tab.time

    private enum Tab: CaseIterable {
        case time, content, preview
        var title: LocalizedStringResource {
            switch self {
            case .time: "Time"
            case .content: "Content"
            case .preview: "Preview"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MeminaSettingsHeading("Day summary")
            MeminaGlassSegments(options: Tab.allCases, selection: $tab, label: { String(memina: $0.title) })
                .onChange(of: tab) { if timeExpanded { toggleTime() } }
            switch tab {
            case .time:
                MeminaTimeRow(title: "Send my summary at", minutes: $preferences.summaryMinutes,
                              expanded: timeExpanded, toggle: toggleTime, identifier: "settings-summary-time")
            case .content:
                VStack(spacing: 0) {
                    row(.totals, "Day in numbers")
                    MeminaSettingsDivider()
                    row(.findings, "Tasks, meetings and decisions")
                    MeminaSettingsDivider()
                    row(.conversations, "Conversation summaries")
                    MeminaSettingsDivider()
                    row(.agenda, "Confirmed plans")
                }
                .meminaText(.navigation)
            case .preview:
                Text("Sample day").meminaText(.caption).foregroundStyle(MeminaT3.muted)
                MeminaSummaryExample(sections: preferences.reviewSections)
                    .id(MeminaLanguage.shared.current)
                    .padding(16).meminaPanel()
            }
        }
    }

    private func row(_ section: MeminaReviewSections, _ title: LocalizedStringResource) -> some View {
        let sections = preferences.reviewSections
        let isLast = sections.contains(section) && !sections.subtracting(section).hasContent
        return MDSSwitch(title: title, detail: isLast ? "Keep at least one daily section" : nil,
                         isOn: Binding(get: { preferences.reviewSections.contains(section) }, set: { enabled in
            var next = preferences.reviewSections
            if enabled { next.insert(section) } else { next.remove(section) }
            if next.hasContent { preferences.reviewSections = next }
        }))
        .padding(.vertical, 4)
        .disabled(isLast)
        .accessibilityIdentifier("summary-section-\(section.rawValue)")
    }
}

private struct MeminaSummaryExample: View {
    let sections: MeminaReviewSections
    @State private var sample = MeminaDayReview.sampleDay()

    var body: some View {
        MeminaDayReviewMessage(review: sample.including(sections))
    }
}

private extension MeminaDayReview {
    @MainActor static func sampleDay() -> Self {
        let date = Calendar.current.startOfDay(for: .now)
        return Self(date: date, seconds: 1_500, people: 2,
                    talks: [.init(id: UUID(), title: String(memina: "Weekend plans"),
                                  summary: String(memina: "You chose a hiking route and agreed to meet at the station."),
                                  startedAt: date.addingTimeInterval(36_000), excerpt: false)],
                    tasks: 2, meetings: 1, decisions: 1,
                    plans: [.init(id: UUID(), title: String(memina: "Buy train tickets"),
                                  date: date.addingTimeInterval(64_800), kind: "task")])
    }
}
