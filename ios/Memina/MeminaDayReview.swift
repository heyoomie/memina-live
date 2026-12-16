import Foundation
import CryptoKit

nonisolated struct MeminaReviewSections: OptionSet, Codable, Sendable {
    let rawValue: Int
    static let totals = Self(rawValue: 1)
    static let findings = Self(rawValue: 2)
    static let conversations = Self(rawValue: 4)
    static let agenda = Self(rawValue: 8)
    static let all: Self = [.totals, .findings, .conversations, .agenda]
    // Confirmed plans may be empty, so at least one other section must stay on.
    var hasContent: Bool { !intersection([.totals, .findings, .conversations]).isEmpty }
}

/// A prepared reading of current, validated conversation results. No inference or plan mutation.
nonisolated struct MeminaDayReview: Codable, Identifiable, Equatable, Sendable {
    struct Talk: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        let title: String
        let summary: String
        let startedAt: Date
        let excerpt: Bool
    }
    struct Plan: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        let title: String
        let date: Date
        let kind: String
    }
    let date: Date
    let seconds: Double
    let people: Int
    let talks: [Talk]
    let tasks: Int
    let meetings: Int
    let decisions: Int
    let plans: [Plan]
    var analysisNotice: String? = nil

    // A missing value keeps the original layout and identity of older saved readings.
    var selectedSections: MeminaReviewSections? = nil
    var sections: MeminaReviewSections { selectedSections ?? .all }

    func including(_ selection: MeminaReviewSections) -> Self {
        var review = self
        review.selectedSections = selection == .all || !selection.hasContent ? nil : selection
        return review
    }

    // Content, not the refresh clock, identifies a prepared snapshot.
    var id: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        guard let bytes = try? encoder.encode(self) else { return date.ISO8601Format() }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor var copyText: String {
        let notice = analysisNotice.map { "\n" + $0 } ?? ""
        let findings = String(memina: "\(tasks) new tasks, \(meetings) new meetings, \(decisions) decisions\nProposals need confirmation") + notice
        let summaries = talks.map { "\($0.excerpt ? String(memina: "\($0.title) (excerpt)") : $0.title)\n\($0.summary)" }.joined(separator: "\n\n")
        let agenda = plans.map { "\(ProfileCopy.date($0.date, format: "HH:mm")) \($0.title)" }.joined(separator: "\n")
        let day = String(memina: "Your day on \(ProfileCopy.date(date, format: "MMM d, yyyy"))")
        let totals = String(memina: "\(MeminaDurationFormat.standard(seconds)) recorded, \(talks.count) talks, \(people) people")
        var blocks = [sections.contains(.totals) ? "\(day)\n\(totals)" : day]
        if sections.contains(.findings) { blocks.append(findings) }
        if sections.contains(.conversations) { blocks.append(summaries) }
        if sections.contains(.agenda), !agenda.isEmpty {
            blocks.append(String(memina: "Confirmed plans") + "\n\(agenda)")
        }
        return blocks.joined(separator: "\n\n")
    }

    @MainActor static func summary(_ talk: ProfileTalk) -> String? {
        guard talk.summaryStatus == "completed" else { return nil }
        let text = talk.summaryDetails?.recap.isEmpty == false ? talk.summaryDetails!.recap : talk.summary
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    @MainActor static func duePlans(_ plans: [ProfilePlan], in interval: DateInterval) -> [Plan] {
        plans.compactMap { plan in
            guard plan.isConfirmed, !plan.isDone, plan.dismissedAt == nil,
                  plan.kind.isActive, let date = plan.date,
                  date >= interval.start, date < interval.end else { return nil }
            return Plan(id: plan.id, title: plan.title, date: date, kind: plan.kind.rawValue)
        }.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }

    @MainActor static func prepare(_ data: MeminaHomeDashboardSnapshot, plans: [ProfilePlan]) -> Self? {
        prepare(data, analysis: data.analysis, plans: plans)
    }

    /// The day's analysis is validated once by the caller and reused for status and note counts.
    @MainActor private static func prepare(_ data: MeminaHomeDashboardSnapshot, analysis: MeminaHomeDashboardSnapshot.Analysis,
                                plans: [ProfilePlan]) -> Self? {
        guard data.singleDay, !data.records.isEmpty, MeminaHomeDashboardSnapshot.status(analysis) == nil else { return nil }
        var talks: [Talk] = []
        for record in data.records {
            guard record.end <= data.now, let talk = record.talk, let summary = summary(talk) else { return nil }
            talks.append(Talk(id: talk.id, title: record.title, summary: summary, startedAt: talk.startedAt,
                              excerpt: talk.isTranscriptExcerpt || talk.summaryDetails?.complete == false))
        }
        let newResults = data.records.compactMap(\.talk).flatMap { talk in
            MeminaTalkContent(talk: talk).results.filter { result in
                result.planKind != nil && !plans.contains {
                    $0.id == result.id && $0.sourceTalkID == talk.id && ($0.isConfirmed || $0.dismissedAt != nil)
                }
            }
        }
        return Self(date: data.interval.start, seconds: data.seconds, people: data.participants.count,
                    talks: talks.sorted { $0.startedAt < $1.startedAt },
                    tasks: newResults.filter { $0.kind == .task }.count,
                    meetings: newResults.filter { $0.kind == .meeting }.count,
                    decisions: analysis.findings.filter { $0.kind == .decision }.count,
                    plans: duePlans(plans, in: data.interval))
    }

    /// A demo may include pending talks, but a day without any recordings has no review.
    @MainActor static func demoReading(_ data: MeminaHomeDashboardSnapshot, plans: [ProfilePlan]) -> Self? {
        guard !data.records.isEmpty else { return nil }
        let analysis = data.analysis
        if let ready = prepare(data, analysis: analysis, plans: plans) { return ready }
        let talks = data.records.map { record in
            Talk(id: record.id, title: record.title,
                 summary: record.talk.flatMap(summary) ?? (record.pending?.failedOnServer == true
                    ? String(memina: "Processing failed") : String(memina: "This conversation is still being prepared")),
                 startedAt: record.start, excerpt: record.talk?.isTranscriptExcerpt == true)
        }
        let results = data.records.compactMap(\.talk).flatMap { talk in
            MeminaTalkContent(talk: talk).results.filter { result in
                result.planKind != nil && !plans.contains { $0.id == result.id && $0.sourceTalkID == talk.id && ($0.isConfirmed || $0.dismissedAt != nil) }
            }
        }
        return Self(date: data.interval.start, seconds: data.seconds, people: data.participants.count, talks: talks,
                    tasks: results.filter { $0.kind == .task }.count, meetings: results.filter { $0.kind == .meeting }.count,
                    decisions: analysis.findings.filter { $0.kind == .decision }.count,
                    plans: duePlans(plans, in: data.interval),
                    analysisNotice: MeminaHomeDashboardSnapshot.status(analysis) == nil ? nil : String(memina: "Some conversation results are not ready yet"))
    }
}
