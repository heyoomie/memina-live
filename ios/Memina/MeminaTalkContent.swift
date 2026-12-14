import Foundation

/// Optional server additions keep older saved talks and older servers compatible.
nonisolated struct TalkSummaryDetails: Codable, Equatable, Sendable {
    struct Anchor: Codable, Equatable, Sendable {
        let turn: Int
        let startMS: Double
        let label: String
        let segmentID: UUID
        enum CodingKeys: String, CodingKey {
            case turn, label
            case startMS = "start_ms", segmentID = "segment_id"
        }
    }
    struct Topic: Codable, Equatable, Sendable {
        let text: String
        let source: [Int]
        let anchors: [Anchor]
    }
    let topics: [Topic]
    let recap: String
    let recapSources: [[Int]]
    let complete: Bool
    let omittedUncertainSpeech: Bool
    enum CodingKeys: String, CodingKey {
        case topics, recap, complete
        case recapSources = "recap_sources", omittedUncertainSpeech = "omitted_uncertain_speech"
    }

    /// A topic link is usable only when its saved segment and timing still agree.
    @MainActor func validAnchors(for topic: Topic, in talk: ProfileTalk) -> [Anchor] {
        topic.anchors.filter { anchor in
            anchor.startMS.isFinite && anchor.startMS >= 0 && talk.transcript.contains {
                $0.id == anchor.segmentID && abs($0.offset - anchor.startMS / 1000) < 0.02
                    && !TalkVoicesContent.isUnresolvedOverlap($0)
            }
        }
    }
}

nonisolated struct TalkAnalysisQuestion: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let text: String
    let evidence: [TalkEvidence]
    let reviewState: String
    enum CodingKeys: String, CodingKey {
        case id, text, evidence
        case reviewState = "review_state"
    }
}

/// A reading model: status language and source checks are shared by every entry point.
struct MeminaTalkContent {
    struct Result: Identifiable {
        let id: UUID
        let kind: MeminaSymbolKind
        let title: String
        let status: String
        let detail: String
        let schedule: String
        let evidence: [TalkEvidence]
        let planKind: ProfilePlanKind?
        let date: Date?
        let dateOnly: String?
        let location: String

        var savedPlanNotes: String {
            [detail, schedule].filter { !$0.isEmpty }.joined(separator: "\n")
        }

        /// Preserve the source time zone and the original evidence in savedPlanNotes.
        var cardSchedule: String {
            let firstLine = schedule.split(separator: "\n").first.map(String.init) ?? ""
            guard planKind == .task else { return firstLine }
            if date != nil {
                return String(memina: LocalizedStringResource("Due \(firstLine)", table: "HomeTasks"))
            }
            guard let dateOnly else { return firstLine }
            let style = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
            guard let day = try? style.parse(dateOnly), style.format(day) == dateOnly else {
                return String(memina: "Date and time need clarification")
            }
            return MeminaTaskDeadline(date: day, dateOnly: true).text
        }
    }
    let talk: ProfileTalk
    /// Validated once per talk revision; repeated reads during a render reuse that answer.
    var analysis: TalkAnalysis? { TalkAnalysisValidation.current(for: talk) }
    var personalTasks: [TalkAnalysisTask] {
        (analysis?.tasks ?? []).filter { task in
            // A whole-reply assignee is the person who accepted or made the promise.
            // An unverified identity or a name span needs review rather than an inferred owner.
            guard let assignee = task.assigneeEvidence, assignee.text == nil,
                  let line = talk.transcript.first(where: { $0.id == assignee.segmentID }),
                  line.identityStatus == "confirmed" else { return true }
            if line.confirmedPersonID != nil { return false }
            return line.voiceID == nil || talk.ownerVoiceProfileID.map { $0 == line.voiceID } == true
        }
    }
    var results: [Result] {
        guard let analysis else { return [] }
        let tasks = personalTasks.map { task in
            Result(id: task.id, kind: .task, title: task.title, status: Self.status(task.conversationStatus),
                   detail: [task.assigneeText, task.dueText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"),
                   schedule: Self.schedule(task.dueResolution, missing: String(memina: "Due date not set")),
                   evidence: task.currentEvidence.isEmpty ? task.evidence : task.currentEvidence,
                   planKind: ["requested", "promised", "conditional"].contains(task.conversationStatus) ? .task : nil,
                   date: Self.date(task.dueResolution), dateOnly: Self.dateOnly(task.dueResolution), location: "")
        }
        let events = analysis.events.filter { $0.kind != "decision" || $0.conversationStatus == "decided" }.map { event in
            Result(id: event.id, kind: event.kind == "decision" ? .decision : .meeting,
                   title: event.title, status: Self.status(event.conversationStatus),
                   detail: [event.whenText, event.locationText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"),
                   schedule: event.kind == "decision" ? "" : Self.schedule(event.timeResolution, missing: String(memina: "Meeting time not set")),
                   evidence: event.currentEvidence?.isEmpty == false ? event.currentEvidence! : event.evidence,
                   planKind: event.kind == "meeting" && ["proposed", "agreed", "conditional"].contains(event.conversationStatus) ? .meeting : nil,
                   date: Self.date(event.timeResolution), dateOnly: Self.dateOnly(event.timeResolution),
                   location: event.locationText ?? "")
        }
        return tasks + events
    }

    func notesForPlanCard(_ plan: ProfilePlan) -> String {
        guard let result = results.first(where: { $0.id == plan.id && $0.planKind == plan.kind }),
              result.savedPlanNotes == plan.notes else { return plan.notes }
        // The card already shows the stored schedule and meeting location as separate fields.
        return plan.kind == .meeting ? "" : result.detail
    }

    func summaryForPlanCard(_ plan: ProfilePlan) -> String {
        let citations = (plan.evidence ?? []).filter { citation in
            citation.talkID == talk.id && !citation.quote.isEmpty && talk.transcript.contains { line in
                line.id == citation.lineID && line.text.contains(citation.quote)
                    && line.needsReview != true && !TalkVoicesContent.isUnresolvedOverlap(line)
            }
        }
        if !citations.isEmpty, MeminaTalkOverviewContent.hasReadySummary(talk) {
            let lineIDs = Set(citations.map(\.lineID))
            let recap = MeminaTalkOverviewContent(talk: talk)
            for section in recap.sections {
                if let point = section.points.first(where: { point in
                    point.tokens.contains { $0.source.map { lineIDs.contains($0.id) } == true }
                }) {
                    return point.text
                }
            }
        }
        let notes = notesForPlanCard(plan).trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.isEmpty ? citations.first?.quote.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : notes
    }
    static func status(_ raw: String) -> String {
        switch raw {
        case "promised": String(memina: "Promised")
        case "requested": String(memina: "Requested")
        case "conditional": String(memina: "Conditional")
        case "agreed": String(memina: "Agreed in conversation")
        case "decided": String(memina: "Decision in conversation")
        case "declined", "rejected": String(memina: "Declined")
        case "cancelled": String(memina: "Cancelled")
        case "done": String(memina: "Reported done")
        case "unclear": String(memina: "Needs clarification")
        default: String(memina: "Proposed")
        }
    }
    static func schedule(_ resolution: TalkTimeResolution?, missing: String) -> String {
        guard let resolution else { return missing }
        let zone = resolution.timeZone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(secondsFromGMT: 0)!
        let zoneLabel = resolution.timeZone ?? "UTC"
        if let date = date(resolution) {
            // The month follows the app language; English keeps "MMM d, yyyy" with the US locale as written.
            let language = MeminaLanguage.shared.current
            let day = DateFormatter()
            day.locale = language == .english ? Locale(identifier: "en_US_POSIX") : language.locale
            day.timeZone = zone
            if language == .english { day.dateFormat = "MMM d, yyyy" } else { day.setLocalizedDateFormatFromTemplate("MMM d, yyyy") }
            let time = DateFormatter()
            time.locale = Locale(identifier: "en_US_POSIX")
            time.timeZone = zone
            time.dateFormat = "HH:mm"
            return String(memina: "\(day.string(from: date)) at \(time.string(from: date))") + "\n\(zoneLabel)"
        }
        if let day = dateOnly(resolution) {
            // Keep date-only as text; never silently invent a midnight deadline.
            return "\(day)\n" + String(memina: "Time not set") + "\n\(zoneLabel)"
        }
        return String(memina: "Date and time need clarification")
    }

    private static func date(_ resolution: TalkTimeResolution?) -> Date? {
        guard resolution?.status == "resolved", let value = resolution?.isoDatetime else { return nil }
        return ISO8601DateFormatter().date(from: value)
    }

    private static func dateOnly(_ resolution: TalkTimeResolution?) -> String? {
        guard resolution?.status == "date_only" else { return nil }
        return resolution?.localDate
    }
}

/// The same results power the library preview and the full conversation sections.
struct MeminaTalkResultGroup: Identifiable {
    struct Item: Identifiable {
        let id: UUID
        let title: String
        var schedule: String? = nil
        var location: String? = nil
        var status: String? = nil
        var needsConfirmation = false
        var storedPlan: ProfilePlan? = nil
    }

    let kind: MeminaSymbolKind
    let items: [Item]
    var id: MeminaSymbolKind { kind }

    var countLabel: String {
        let count = items.count
        return switch kind {
        case .task: String(memina: "\(count) tasks")
        case .meeting: String(memina: "\(count) meetings")
        case .decision: String(memina: LocalizedStringResource("\(count) decisions", table: "Talks"))
        default: kind.title
        }
    }

    static func requiresConfirmation(_ talk: ProfileTalk, plans: [ProfilePlan]) -> Bool {
        let linked = plans.filter { $0.sourceTalkID == talk.id && ($0.kind == .task || $0.kind == .meeting) }
        if linked.contains(where: { $0.dismissedAt == nil && !$0.isConfirmed && !$0.isDone }) { return true }
        let storedIDs = Set(linked.map(\.id))
        return MeminaTalkContent(talk: talk).results.contains { $0.planKind != nil && !storedIDs.contains($0.id) }
            || MeminaDecisions.items(in: talk).contains(where: \.needsReview)
    }

    static func groups(for talk: ProfileTalk, plans: [ProfilePlan]) -> [Self] {
        let plans = planGroups(for: talk, plans: plans)
        let decisions = MeminaDecisions.items(in: talk).map { Item(id: $0.id.eventID, title: $0.title) }
        return decisions.isEmpty ? plans : plans + [.init(kind: .decision, items: decisions)]
    }

    static func planGroups(for talk: ProfileTalk, plans: [ProfilePlan]) -> [Self] {
        let linkedPlans = plans.filter { $0.sourceTalkID == talk.id && ($0.kind == .task || $0.kind == .meeting) }
        let storedIDs = Set(linkedPlans.map(\.id))
        let needsConfirmation = String(memina: LocalizedStringResource("Needs confirmation", table: "Talks"))

        var groups: [MeminaSymbolKind: [Item]] = [:]
        for plan in linkedPlans where plan.dismissedAt == nil {
            let kind: MeminaSymbolKind = plan.kind == .task ? .task : .meeting
            let schedule = plan.kind == .task ? MeminaTaskDeadline(plan).text
                : plan.date.map { ProfileCopy.date($0, format: "MMM d, HH:mm") } ?? String(memina: "Meeting time not set")
            let status = plan.isDone ? String(memina: "Completed") : plan.isConfirmed ? nil : needsConfirmation
            groups[kind, default: []].append(.init(id: plan.id, title: plan.title,
                schedule: schedule, location: plan.location, status: status,
                needsConfirmation: !plan.isConfirmed && !plan.isDone, storedPlan: plan))
        }
        for result in MeminaTalkContent(talk: talk).results where result.planKind != nil && !storedIDs.contains(result.id) {
            groups[result.kind, default: []].append(.init(id: result.id, title: result.title,
                schedule: result.cardSchedule, location: result.location, status: needsConfirmation, needsConfirmation: true))
        }
        return [MeminaSymbolKind.task, .meeting].compactMap { kind in
            guard let items = groups[kind], !items.isEmpty else { return nil }
            return Self(kind: kind, items: items)
        }
    }
}

extension PeopleStore {
    /// Explicit local save. Re-read the validated extraction at the point of mutation.
    /// No guessed identity, calendar writes, or inferred completion.
    @discardableResult
    func saveTalkResult(talkID: UUID, resultID: UUID) -> Bool {
        reviewTalkResult(talkID: talkID, resultID: resultID, confirmed: true)
    }

    @discardableResult
    func reviewTalkResult(talkID: UUID, resultID: UUID, confirmed: Bool) -> Bool {
        guard let talk = profileTalks.first(where: { $0.id == talkID }),
              let result = MeminaTalkContent(talk: talk).results.first(where: { $0.id == resultID }),
              let kind = result.planKind, !result.evidence.isEmpty else {
            errorMessage = String(memina: "This result changed or its sources are unavailable")
            return false
        }
        if let existing = profilePlans.first(where: { $0.id == resultID }) {
            guard existing.sourceTalkID == talkID else {
                errorMessage = String(memina: "This result cannot replace another plan")
                return false
            }
            return confirmed ? existing.isConfirmed && existing.dismissedAt == nil
                : !existing.isConfirmed && existing.dismissedAt != nil
        }
        let plan = ProfilePlan(id: resultID, kind: kind, personIDs: [], title: result.title,
                               date: result.date, location: result.location, notes: result.savedPlanNotes,
                               isConfirmed: confirmed, sourceTalkID: talkID, dismissedAt: confirmed ? nil : .now,
                               evidence: result.evidence.map { .init(talkID: talkID, lineID: $0.segmentID, quote: $0.quote) })
        return saveReviewedTalkPlan(plan)
    }
}
