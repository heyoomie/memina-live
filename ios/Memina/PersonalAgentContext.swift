import CryptoKit
import Foundation

nonisolated struct PersonalAgentPerson: Encodable, Sendable {
    let id: UUID
    let displayName: String
    /// What the user saved on the card. Never the phone, email or website.
    var relationship = ""
    var role = ""
    var company = ""
    var projects = ""

    enum CodingKeys: String, CodingKey {
        case id, relationship, role, company, projects
        case displayName = "display_name"
    }
}

nonisolated struct PersonalAgentPlan: Encodable, Sendable {
    let id: UUID
    let version: String
    let kind: String
    let title: String
    let notes: String
    let notesTruncated: Bool
    let date: String?
    let personIDs: [UUID]
    let confirmed: Bool
    let isDone: Bool

    enum CodingKeys: String, CodingKey {
        case id, version, kind, title, date, confirmed
        case notes
        case notesTruncated = "notes_truncated"
        case personIDs = "person_ids"
        case isDone = "is_done"
    }
}

nonisolated struct PersonalAgentSource: Encodable, Sendable {
    let talkID: UUID
    let talkTitle: String
    let talkStartedAt: String
    let lineID: UUID
    let text: String
    let speakerName: String?
    let identityStatus: String

    enum CodingKeys: String, CodingKey {
        case text
        case talkID = "talk_id"
        case talkTitle = "talk_title"
        case talkStartedAt = "talk_started_at"
        case lineID = "line_id"
        case speakerName = "speaker_name"
        case identityStatus = "identity_status"
    }
}

nonisolated struct PersonalAgentMetric: Encodable, Sendable {
    let key: String
    let label: String
    let value: Double
    let unit: String
    let period: String
}

/// One thing a talk's analysis proposed. A draft: nobody confirmed it.
nonisolated struct PersonalAgentTalkResult: Encodable, Sendable, Equatable {
    let kind: String
    let text: String
    /// How the talk left it, such as promised, agreed or unclear.
    var status = ""
    /// Who and when, in the talk's own words.
    var details = ""
}

/// A recent recording for questions about time, days and people, and for the charts of a reply.
nonisolated struct PersonalAgentTalk: Encodable, Sendable {
    let id: UUID
    let title: String
    let startedAt: String
    let minutes: Double
    /// Names of the people confirmed in it.
    let people: [String]
    /// Filled only for the talks selected for the question.
    var summary = ""
    var results: [PersonalAgentTalkResult] = []

    enum CodingKeys: String, CodingKey {
        case id, title, minutes, people, summary, results
        case startedAt = "started_at"
    }
}

/// An earlier question and answer of the same chat, so a follow-up such as "and what about her?" makes sense.
nonisolated struct PersonalAgentTurn: Encodable, Sendable, Equatable {
    let question: String
    let answer: String
}

nonisolated struct PersonalAgentRequest: Encodable, Sendable {
    let clientRequestID: UUID
    let question: String
    let timeZone: String
    /// The app language; the reply and the text the server writes follow it.
    let language: String
    let isDemo: Bool
    let contextIncomplete: Bool
    var people: [PersonalAgentPerson]
    let plans: [PersonalAgentPlan]
    let sources: [PersonalAgentSource]
    let metrics: [PersonalAgentMetric]
    /// The last 14 days of talks and the selected older ones, newest first.
    var talks: [PersonalAgentTalk] = []
    /// Up to three earlier turns of this chat, oldest first.
    var history: [PersonalAgentTurn] = []
    /// Claude thinks with more effort: slower and a little more expensive.
    var thinkLonger = false
    /// Claude may ask for a search of all the talks instead of answering. Never on a second pass.
    var canSearch = false
    /// What the phone already searched for on this question.
    var searchedFor = ""

    enum CodingKeys: String, CodingKey {
        case question, people, plans, sources, metrics, language, history, talks
        case thinkLonger = "think_longer"
        case canSearch = "can_search"
        case searchedFor = "searched_for"
        case clientRequestID = "client_request_id"
        case timeZone = "time_zone"
        case isDemo = "is_demo"
        case contextIncomplete = "context_incomplete"
    }

    /// Keeps the body inside the server's 64 KiB. Summaries and cards yield first, oldest talk
    /// first; the lines and plans a reply cites stay.
    func fitted(limit: Int = 60 * 1024) -> PersonalAgentRequest {
        var fitted = self
        func fits() -> Bool { ((try? JSONEncoder().encode(fitted))?.count ?? 0) <= limit }
        for index in fitted.talks.indices.reversed() where !fitted.talks[index].summary.isEmpty ||
            !fitted.talks[index].results.isEmpty {
            if fits() { return fitted }
            fitted.talks[index].summary = ""
            fitted.talks[index].results = []
        }
        if !fits() {
            fitted.people = fitted.people.map { PersonalAgentPerson(id: $0.id, displayName: $0.displayName) }
        }
        return fitted
    }
}

nonisolated struct PersonalAgentResponse: Codable, Sendable {
    let clientRequestID: UUID
    let mode: String
    let message: String
    let claims: [Claim]?
    let sources: [Source]
    let plans: [Plan]?
    let metrics: [Metric]
    let draft: Draft?
    let confirmationRequired: Bool
    let usage: Usage?
    /// Short questions Claude suggests next. Older replies and drafts have none.
    var followUps: [String]? = nil
    /// The chart Claude chose for an answer, if any.
    var chart: Chart? = nil
    /// What that chart shows, counted on the phone when the reply arrived and kept with it.
    var chartData: MeminaChatChart? = nil
    /// With mode "search": no answer yet, Claude wants this looked up in all the talks.
    var search: Search? = nil

    nonisolated struct Search: Codable, Sendable {
        let query: String
        /// YYYY-MM-DD, when the question names a period.
        let from: String?
        let to: String?
    }

    nonisolated struct Chart: Codable, Sendable {
        let kind: String
        /// YYYY-MM-DD for a day chart.
        let day: String?
        let groups: [Group]

        nonisolated struct Group: Codable, Sendable {
            let name: String
            let talkIDs: [UUID]

            enum CodingKeys: String, CodingKey {
                case name
                case talkIDs = "talk_ids"
            }
        }
    }

    nonisolated struct Claim: Codable, Sendable {
        let text: String
        let sourceRefs: [SourceRef]
        let planIDs: [UUID]
        /// Talks the claim is about, from the recent talks list.
        var talkIDs: [UUID]? = nil

        nonisolated struct SourceRef: Codable, Sendable {
            let talkID: UUID
            let lineID: UUID

            enum CodingKeys: String, CodingKey {
                case talkID = "talk_id"
                case lineID = "line_id"
            }
        }

        enum CodingKeys: String, CodingKey {
            case text
            case sourceRefs = "source_refs"
            case planIDs = "plan_ids"
            case talkIDs = "talk_ids"
        }
    }

    nonisolated struct Plan: Codable, Sendable {
        let id: UUID
        let kind: String
        let title: String
        let notes: String?
        let notesTruncated: Bool?
        let date: String?
        let confirmed: Bool
        let isDone: Bool?

        enum CodingKeys: String, CodingKey {
            case id, kind, title, notes, date, confirmed
            case notesTruncated = "notes_truncated"
            case isDone = "is_done"
        }
    }

    nonisolated struct Source: Codable, Sendable {
        let talkID: UUID
        let talkTitle: String
        let talkStartedAt: String
        let lineID: UUID
        let quote: String
        let speakerName: String?
        let identityStatus: String

        enum CodingKeys: String, CodingKey {
            case quote
            case talkID = "talk_id"
            case talkTitle = "talk_title"
            case talkStartedAt = "talk_started_at"
            case lineID = "line_id"
            case speakerName = "speaker_name"
            case identityStatus = "identity_status"
        }
    }

    nonisolated struct Metric: Codable, Sendable {
        let key: String
        let label: String
        let value: Double
        let unit: String
        let period: String
    }

    nonisolated struct Draft: Codable, Sendable {
        let operation: String
        let planID: UUID?
        let expectedVersion: String?
        let title: String?
        let date: String?
        let personIDs: [UUID]
        let notes: String?

        enum CodingKeys: String, CodingKey {
            case operation, title, date, notes
            case planID = "plan_id"
            case expectedVersion = "expected_version"
            case personIDs = "person_ids"
        }
    }

    nonisolated struct Usage: Codable, Sendable {
        let inputTokens: Int
        let outputTokens: Int
        let estimatedUSD: String

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case estimatedUSD = "estimated_usd"
        }
    }

    enum CodingKeys: String, CodingKey {
        case mode, message, claims, sources, plans, metrics, draft, usage, chart
        case clientRequestID = "client_request_id"
        case confirmationRequired = "confirmation_required"
        case followUps = "follow_ups"
        case chartData = "chart_data"
        case search
    }
}

/// This month's assistant spend on the server, against the budget set there.
nonisolated struct PersonalAgentUsage: Decodable, Sendable, Equatable {
    let usedUSD: Decimal
    let budgetUSD: Decimal
    let configured: Bool

    enum CodingKeys: String, CodingKey {
        case configured
        case usedUSD = "estimated_used_usd"
        case budgetUSD = "budget_usd"
    }

    init(usedUSD: Decimal, budgetUSD: Decimal, configured: Bool = true) {
        self.usedUSD = usedUSD; self.budgetUSD = budgetUSD; self.configured = configured
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let posix = Locale(identifier: "en_US_POSIX")
        // The server writes money as decimal strings, never as binary floats.
        guard let used = Decimal(string: try container.decode(String.self, forKey: .usedUSD), locale: posix),
              let budget = Decimal(string: try container.decode(String.self, forKey: .budgetUSD), locale: posix) else {
            throw DecodingError.dataCorruptedError(forKey: .budgetUSD, in: container, debugDescription: "Not a decimal amount")
        }
        usedUSD = used; budgetUSD = budget
        configured = try container.decodeIfPresent(Bool.self, forKey: .configured) ?? true
    }

    /// The share of the budget spent, 0...1.
    var fraction: Double {
        guard budgetUSD > 0 else { return 1 }
        return min(1, max(0, NSDecimalNumber(decimal: usedUSD / budgetUSD).doubleValue))
    }
}

nonisolated enum PersonalAgentContextError: Error {
    case demoData
    case emptyQuestion
    case tooManyPeople
    case tooManyPlans
    case serverNotPaired
    case talkUnavailable
    case meetingUnavailable
    case personUnavailable
    case mismatchedResponse
}

@MainActor
extension AppSession {
    var usesTalkChatExamples: Bool {
        #if DEBUG
        if MeminaLaunchOptions.current.contains(.homeFixture) || MeminaLaunchOptions.current.contains(.homeTasksFixture) {
            return true
        }
        #endif
        return demoEnabled
    }

    func askAgentAboutTalk(_ question: String, talkID: UUID, meetingID: UUID? = nil,
                           thinkLonger: Bool = false) async throws -> PersonalAgentResponse {
        guard let talk = people.profileTalks.first(where: { $0.id == talkID }) else {
            throw PersonalAgentContextError.talkUnavailable
        }
        let chat = assistantChat
        let pending = chat.pendingID
        let meeting = meetingID.flatMap { id in
            people.activeProfilePlans.first { $0.id == id && $0.kind == .meeting && $0.dismissedAt == nil }
        }
        if meetingID != nil, meeting == nil { throw PersonalAgentContextError.meetingUnavailable }
        if usesTalkChatExamples {
            try await Task.sleep(for: .milliseconds(850))
            if let meeting {
                let details = [meeting.notes, meeting.location,
                               meeting.date.map { ProfileCopy.date($0, format: "MMM d, h:mm a") } ?? "",
                               meeting.personIDs.compactMap { people.person($0)?.fullName }.formatted(.list(type: .and))]
                let message = ([meeting.title] + details.filter { !$0.isEmpty }).joined(separator: "\n\n")
                let sources = (meeting.evidence ?? []).compactMap { evidence -> PersonalAgentResponse.Source? in
                    guard evidence.talkID == talk.id,
                          talk.transcript.contains(where: { $0.id == evidence.lineID && $0.text.contains(evidence.quote) }) else { return nil }
                    return .init(talkID: talk.id, talkTitle: talk.title, talkStartedAt: talk.startedAt.ISO8601Format(),
                        lineID: evidence.lineID, quote: evidence.quote, speakerName: nil, identityStatus: "unknown")
                }
                return .init(clientRequestID: UUID(), mode: "answer", message: message, claims: nil, sources: sources,
                    plans: nil, metrics: [], draft: nil, confirmationRequired: false, usage: nil)
            }
            return try MeminaChatSample.response(to: question, talk: talk)
        }
        let plans = meeting.map { [$0.id] } ?? people.activeProfilePlans.filter { $0.sourceTalkID == talkID }.map(\.id)
        return try await askPersonalAgent(question, talkIDs: [talkID], planIDs: Array(plans.prefix(30)),
            history: chat.history(before: pending), thinkLonger: thinkLonger, restrictToSelection: true) { text in
                chat.showPartial(text, for: pending)
            }
    }

    func askAgentAboutPerson(_ question: String, personID: UUID,
                             thinkLonger: Bool = false) async throws -> PersonalAgentResponse {
        guard let person = people.visiblePeople.first(where: { $0.id == personID }) else {
            throw PersonalAgentContextError.personUnavailable
        }
        let talks = people.talks(for: person)
        let plans = PersonPlanIndex(people.activeProfilePlans, includesDrafts: true).plans(for: personID, talks: talks)
        if usesTalkChatExamples {
            try await Task.sleep(for: .milliseconds(850))
            if let talk = talks.first {
                return try MeminaChatSample.response(to: question, talk: talk, plans: plans, people: [person])
            }
            return .init(clientRequestID: UUID(), mode: "answer",
                message: String(memina: "No talks with \(person.fullName) yet"),
                claims: nil, sources: [], plans: nil, metrics: [], draft: nil, confirmationRequired: false, usage: nil)
        }
        let keys = PersonalAgentContext.searchKeys(question)
        let scored: [(id: UUID, date: Date, score: Int)] = talks.map { talk in
            let talkKeys = PersonalAgentContext.searchKeys(talk.title + " " + talk.summary)
            return (talk.id, talk.startedAt, keys.intersection(talkKeys).count)
        }
        let ranked = scored.sorted { first, second in
            if first.score == second.score { return first.date > second.date }
            return first.score > second.score
        }
        let chat = assistantChat
        let pending = chat.pendingID
        return try await askPersonalAgent(question, talkIDs: ranked.prefix(6).map(\.id),
            planIDs: plans.prefix(12).map(\.id), history: chat.history(before: pending),
            thinkLonger: thinkLonger, restrictToSelection: true, focusedPersonID: personID) { text in
                chat.showPartial(text, for: pending)
            }
    }

    /// With `onText`, the reply streams in and `onText` receives the text written so far.
    func askPersonalAgent(_ question: String, history: [PersonalAgentTurn] = [], thinkLonger: Bool = false,
                          now: Date = .now,
                          onText: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> PersonalAgentResponse {
        guard !demoEnabled else { throw PersonalAgentContextError.demoData }
        let selection = PersonalAgentContext.select(question: question, store: people, now: now)
        return try await askPersonalAgent(question, talkIDs: selection.talkIDs, planIDs: selection.planIDs,
            history: history, thinkLonger: thinkLonger, canSearch: true, now: now, onText: onText)
    }

    func askPersonalAgent(_ question: String, talkIDs: [UUID], planIDs: [UUID],
                          history: [PersonalAgentTurn] = [], thinkLonger: Bool = false, canSearch: Bool = false,
                          restrictToSelection: Bool = false, focusedPersonID: UUID? = nil,
                          now: Date = .now,
                          onText: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> PersonalAgentResponse {
        guard !demoEnabled else { throw PersonalAgentContextError.demoData }
        guard let client = serverPairing.client else { throw PersonalAgentContextError.serverNotPaired }
        let selection = PersonalAgentContext.Selection(talkIDs: talkIDs, planIDs: planIDs, focusedPersonID: focusedPersonID)
        let response = try await PersonalAgentContext.ask(question, store: people, selection: selection, history: history,
                                                          thinkLonger: thinkLonger, canSearch: canSearch,
                                                          restrictToSelection: restrictToSelection, now: now) { snapshot in
            if let onText {
                try await client.personalAgentStream(snapshot) { text in await onText(text) }
            } else {
                try await client.personalAgentRespond(snapshot)
            }
        }
        return restrictToSelection ? response : response.countingChart(store: people, now: now)
    }

    /// Nil in examples, before pairing or when the server cannot say.
    func personalAgentUsage() async -> PersonalAgentUsage? {
        guard !demoEnabled, let client = serverPairing.client else { return nil }
        return try? await client.personalAgentUsage()
    }
}

extension PersonalAgentResponse {
    /// The reply with its chart's numbers counted from the user's data as it is now.
    @MainActor func countingChart(store: PeopleStore, now: Date) -> PersonalAgentResponse {
        guard let chart, chartData == nil else { return self }
        var counted = self
        counted.chartData = MeminaChatChart.make(chart, store: store, now: now)
        return counted
    }
}

@MainActor enum PersonalAgentPlanVersion {
    static func value(for plan: ProfilePlan) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(plan)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Select an explicit group of talks and plans before sending a bounded snapshot.
/// The caller can use search or a visible selection to choose the talk IDs.
@MainActor
enum PersonalAgentContext {
    struct Selection {
        let talkIDs: [UUID]
        let planIDs: [UUID]
        var focusedPersonID: UUID? = nil
    }

    /// Small local candidate search. It is deliberately incomplete and never labels a voice.
    static func select(question: String, store: PeopleStore, now: Date = .now, timeZone: TimeZone = .current,
                       language: MeminaAppLanguage = MeminaLanguage.shared.current,
                       period named: PersonalAgentPeriod? = nil) -> Selection {
        let keys = searchKeys(question)
        let foldedQuestion = question.folding(options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "ru_RU"))
        let namedPeople = store.people.filter { person in
            let first = person.firstName.folding(options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "ru_RU"))
            return (first.count >= 3 && foldedQuestion.localizedCaseInsensitiveContains(String(first.prefix(3)))) ||
                cardMatches(person, keys: keys)
        }
        let namedIDs = Set(namedPeople.map(\.id))
        let namedVoiceIDs = Set(namedPeople.flatMap(\.voiceProfileIDs))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let period = named ?? PersonalAgentDates.period(in: question, now: now, calendar: calendar, language: language.code)
        let wantsMove = moveStems.contains { foldedQuestion.contains($0) }
        let wantsMeeting = !keys.isDisjoint(with: meetingKeys)
        let wantsTask = !keys.isDisjoint(with: taskKeys)
        var rankedPlans: [(plan: ProfilePlan, score: Int)] = []
        for plan in store.activeProfilePlans where plan.dismissedAt == nil {
            if wantsMove && plan.isDone { continue }
            let matchesDay = plan.date.map { period?.contains($0) == true } ?? false
            if period != nil && !wantsMove && !matchesDay { continue }
            let words = searchKeys(plan.title + " " + plan.notes)
            let kindMatches = (wantsMeeting && plan.kind == .meeting) ||
                (wantsTask && plan.kind == .task)
            let score = keys.intersection(words).count * 2 +
                (namedIDs.isDisjoint(with: plan.personIDs) ? 0 : 5) +
                (kindMatches ? 3 : 0) + (matchesDay ? 6 : 0)
            if score > 0 || kindMatches {
                rankedPlans.append((plan, score))
            }
        }
        rankedPlans.sort { left, right in
            if left.score != right.score { return left.score > right.score }
            return (left.plan.date ?? .distantFuture) < (right.plan.date ?? .distantFuture)
        }
        var rankedTalks: [(talk: ProfileTalk, score: Int)] = []
        let talkKeys = talkSearchKeys(store.profileTalks)
        for talk in store.profileTalks {
            let cached = talkKeys[talk.id]
            let titleScore = keys.intersection(cached?.title ?? []).count * 3
            let textScore = min(5, keys.intersection(cached?.text ?? []).count)
            let personScore = namedVoiceIDs.isDisjoint(with: talk.voiceIDs) ? 0 : 5
            let dayScore = period?.contains(talk.startedAt) == true ? 6 : 0
            rankedTalks.append((talk, titleScore + textScore + personScore + dayScore))
        }
        rankedTalks.sort { left, right in
            if left.score != right.score { return left.score > right.score }
            return left.talk.startedAt > right.talk.startedAt
        }
        let matchingTalks = rankedTalks.filter { $0.score > 0 }
        let selectedTalks = matchingTalks.isEmpty ? rankedTalks : matchingTalks
        let talks = Array(selectedTalks.prefix(6).map { $0.talk.id })
        var plans = Array(rankedPlans.prefix(8).map { $0.plan.id })
        if plans.isEmpty {
            // A general question ("what needs my attention?") names no plan, yet the open work is
            // what it is about: the nearest upcoming meetings and open tasks, soonest first.
            plans = store.activeProfilePlans
                .filter { $0.dismissedAt == nil && $0.isConfirmed && !$0.isDone &&
                    ($0.kind == .task || ($0.date ?? .distantPast) >= now) }
                .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
                .prefix(8).map(\.id)
        }
        return Selection(talkIDs: talks, planIDs: plans)
    }

    /// Sends the snapshot. When Claude asks for a search, looks through all the talks once and
    /// asks again, so a question never takes more than two calls.
    static func ask(_ question: String, store: PeopleStore, selection: Selection, history: [PersonalAgentTurn] = [],
                    thinkLonger: Bool = false, canSearch: Bool, restrictToSelection: Bool = false,
                    now: Date = .now, timeZone: TimeZone = .current,
                    language: MeminaAppLanguage = MeminaLanguage.shared.current,
                    send: (PersonalAgentRequest) async throws -> PersonalAgentResponse) async throws -> PersonalAgentResponse {
        func reply(_ selection: Selection, searched: PersonalAgentResponse.Search?) async throws -> PersonalAgentResponse {
            var snapshot = try make(question: question, store: store, talkIDs: selection.talkIDs, planIDs: selection.planIDs,
                                    now: now, timeZone: timeZone, language: language,
                                    searchText: searched?.query ?? "", restrictToSelection: restrictToSelection,
                                    focusedPersonID: selection.focusedPersonID)
            snapshot.history = Array(history.suffix(3))
            snapshot.thinkLonger = thinkLonger
            snapshot.canSearch = !restrictToSelection && canSearch && searched == nil
            snapshot = snapshot.fitted()
            try Task.checkCancellation()
            let response = try await send(snapshot)
            guard response.clientRequestID == snapshot.clientRequestID else {
                throw PersonalAgentContextError.mismatchedResponse
            }
            return response
        }
        let first = try await reply(selection, searched: nil)
        guard !restrictToSelection || first.mode != "search" else { throw PersonalAgentContextError.mismatchedResponse }
        guard first.mode == "search", let search = first.search else { return first }
        let wider = widened(selection, search: search, store: store, now: now, timeZone: timeZone, language: language)
        return try await reply(wider, searched: search)
    }

    /// What the search found goes first, then what was selected before.
    static func widened(_ selection: Selection, search: PersonalAgentResponse.Search, store: PeopleStore, now: Date,
                        timeZone: TimeZone, language: MeminaAppLanguage) -> Selection {
        let found = select(question: search.query, store: store, now: now, timeZone: timeZone, language: language,
                           period: period(of: search, now: now, timeZone: timeZone))
        func merged(_ first: [UUID], _ second: [UUID], limit: Int) -> [UUID] {
            var seen = Set<UUID>()
            return Array((first + second).filter { seen.insert($0).inserted }.prefix(limit))
        }
        return Selection(talkIDs: merged(found.talkIDs, selection.talkIDs, limit: 9),
                         planIDs: merged(found.planIDs, selection.planIDs, limit: 12))
    }

    private static func period(of search: PersonalAgentResponse.Search, now: Date, timeZone: TimeZone) -> PersonalAgentPeriod? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let from = search.from.flatMap(formatter.date(from:))
        let to = search.to.flatMap(formatter.date(from:))
        guard from != nil || to != nil else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = from ?? .distantPast
        let end = calendar.date(byAdding: .day, value: 1, to: to ?? now) ?? now
        return start < end ? PersonalAgentPeriod(intervals: [DateInterval(start: start, end: end)]) : nil
    }

    // Words that ask to move something, and search keys of the plan kinds, in the six app languages.
    private static let moveStems = ["перенес", "перенос", "сдвин", "move", "resched", "postpone", "mover", "mueve",
        "reprogram", "aplaz", "pospon", "verschieb", "verleg", "deplac", "reporter", "decal", "remarc", "adiar"]
    private static let meetingKeys: Set<String> = ["встр", "meet", "reun", "cita", "tref", "term", "besp", "rend", "enco"]
    private static let taskKeys: Set<String> = ["зада", "task", "todo", "tare", "pend", "aufg", "tach"]

    /// The card names what the question asks about, such as a company or a role.
    private static func cardMatches(_ person: PersonProfile, keys: Set<String>) -> Bool {
        !keys.isDisjoint(with: searchKeys([person.relationship, person.details.role, person.details.company,
                                           person.details.projects].joined(separator: " ")))
    }

    struct TalkKeys {
        let version: Int
        let title: Set<String>
        let text: Set<String>
    }
    /// Search keys per talk, rebuilt only when that talk's title, summary or transcript changes.
    private(set) static var talkKeyCache: [UUID: TalkKeys] = [:]
    private(set) static var talkKeyBuilds = 0

    static func version(of talk: ProfileTalk) -> Int {
        var hasher = Hasher()
        hasher.combine(talk.title); hasher.combine(talk.summary); hasher.combine(talk.transcript.count)
        for line in talk.transcript { hasher.combine(line.id); hasher.combine(line.text) }
        return hasher.finalize()
    }

    static func talkSearchKeys(_ talks: [ProfileTalk]) -> [UUID: TalkKeys] {
        var current: [UUID: TalkKeys] = [:]
        current.reserveCapacity(talks.count)
        for talk in talks {
            let version = version(of: talk)
            if let cached = talkKeyCache[talk.id], cached.version == version {
                current[talk.id] = cached; continue
            }
            talkKeyBuilds += 1
            let transcriptText = talk.transcript.map(\.text).joined(separator: " ")
            current[talk.id] = TalkKeys(version: version, title: searchKeys(talk.title),
                                        text: searchKeys(talk.summary + " " + transcriptText))
        }
        // Deleted talks leave the cache with the next question.
        talkKeyCache = current
        return current
    }

    private nonisolated static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
    }

    private static let stopWords = Set(["что", "как", "где", "когда", "это", "для", "мне", "мой", "моя", "нам", "его",
        "она", "кто", "the", "and", "for", "with", "what", "when", "que", "como", "donde", "cuando", "para", "con", "por",
        "del", "los", "las", "una", "mis", "was", "wie", "wer", "wann", "und", "der", "die", "das", "mit", "für", "ein",
        "eine", "mein", "meine", "ich", "qui", "quoi", "quand", "comment", "pour", "avec", "les", "des", "une", "mes",
        "mon", "est", "onde", "quando", "com", "dos", "das", "uma", "meu", "minha"].map(folded))

    static func searchKeys(_ text: String) -> Set<String> {
        var result = Set<String>()
        for word in folded(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let text = String(word)
            guard text.count >= 3, !stopWords.contains(text) else { continue }
            result.insert(String(text.prefix(text.count >= 5 ? 4 : text.count)))
        }
        return result
    }

    static func make(question: String, store: PeopleStore, talkIDs: [UUID], planIDs: [UUID],
                     now: Date = .now, timeZone: TimeZone = .current,
                     language: MeminaAppLanguage = MeminaLanguage.shared.current,
                     requestID: UUID = UUID(), searchText: String = "",
                     restrictToSelection: Bool = false, focusedPersonID: UUID? = nil) throws -> PersonalAgentRequest {
        guard !store.isDemo else { throw PersonalAgentContextError.demoData }
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty && question.unicodeScalars.count <= 500 else {
            throw PersonalAgentContextError.emptyQuestion
        }

        let queryKeys = searchKeys(question + " " + searchText)
        let selectedTalks = store.profileTalks.filter { talkIDs.contains($0.id) }
            .sorted { $0.startedAt > $1.startedAt }
        let selectedPlans = store.activeProfilePlans.filter { planIDs.contains($0.id) && $0.dismissedAt == nil }
        guard selectedPlans.count <= 30 else { throw PersonalAgentContextError.tooManyPlans }
        let neededPeople = Set(selectedPlans.flatMap(\.personIDs))
        let matchedByName = restrictToSelection ? [] : store.people.filter {
            question.localizedCaseInsensitiveContains($0.fullName) || question.localizedCaseInsensitiveContains($0.firstName)
        }.map(\.id)
        let includedIDs = neededPeople.union(matchedByName).union(focusedPersonID.map { [$0] } ?? [])
        let requiredPeople = store.people.filter {
            includedIDs.contains($0.id) && $0.fullName.unicodeScalars.count <= 80
        }
        guard requiredPeople.count <= 30 else { throw PersonalAgentContextError.tooManyPeople }
        // Who took part in the selected talks and whose card fits the question, while there is room.
        let selectedPeople = requiredPeople + store.visiblePeople.filter { person in
            !includedIDs.contains(person.id) && (1...80).contains(person.fullName.unicodeScalars.count) &&
                (selectedTalks.contains { $0.includes(person) } || (!restrictToSelection && cardMatches(person, keys: queryKeys)))
        }.prefix(30 - requiredPeople.count)
        let knownPeople = Set(selectedPeople.map(\.id))
        let plans = selectedPlans.filter {
            Set($0.personIDs).isSubset(of: knownPeople) &&
            $0.title.unicodeScalars.count <= 240
        }.map { plan in
            let place = plan.location.trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = restrictToSelection && plan.kind == .meeting && !place.isEmpty
                ? "\(String(memina: "Where", in: language)) \(place)\n\(plan.notes)" : plan.notes
            let notesTruncated = notes.unicodeScalars.count > 2000
            return PersonalAgentPlan(id: plan.id, version: PersonalAgentPlanVersion.value(for: plan),
                kind: plan.kind.rawValue, title: plan.title, notes: String(String.UnicodeScalarView(notes.unicodeScalars.prefix(2000))),
                notesTruncated: notesTruncated,
                date: plan.date.map { timestamp($0, timeZone: timeZone) },
                personIDs: plan.personIDs, confirmed: plan.isConfirmed, isDone: plan.isDone)
        }
        let people = selectedPeople.map { person in
            PersonalAgentPerson(id: person.id, displayName: person.fullName,
                relationship: clipped(person.relationship, 80), role: clipped(person.details.role, 80),
                company: clipped(person.details.company, 80), projects: clipped(person.details.projects, 160))
        }

        var sources: [PersonalAgentSource] = []
        var sourceCharacters = 0
        var candidates: [(source: PersonalAgentSource, score: Int, startedAt: Date, offset: TimeInterval)] = []
        for talk in selectedTalks {
            for line in talk.transcript.sorted(by: { $0.offset < $1.offset }) {
                let text = line.text
                let scalarCount = text.unicodeScalars.count
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, scalarCount <= 600,
                      line.overlap != true || line.overlapResolved == true else { continue }
                let identity = identity(for: line, people: store.people)
                let source = PersonalAgentSource(talkID: talk.id,
                    talkTitle: String(talk.title.unicodeScalars.prefix(160)),
                    talkStartedAt: timestamp(talk.startedAt, timeZone: timeZone),
                    lineID: line.id, text: text, speakerName: identity.name,
                    identityStatus: identity.status)
                let score = queryKeys.intersection(searchKeys(text)).count
                candidates.append((source, score, talk.startedAt, line.offset))
            }
        }
        candidates.sort { left, right in
            if left.score != right.score { return left.score > right.score }
            if left.startedAt != right.startedAt { return left.startedAt > right.startedAt }
            return left.offset > right.offset
        }
        var selected: [(source: PersonalAgentSource, startedAt: Date, offset: TimeInterval)] = []
        var selectedLineIDs = Set<UUID>()
        func include(_ candidate: (source: PersonalAgentSource, score: Int,
                                   startedAt: Date, offset: TimeInterval)) {
            let size = candidate.source.text.unicodeScalars.count
            guard selected.count < 24, sourceCharacters + size <= 10_000,
                  selectedLineIDs.insert(candidate.source.lineID).inserted else { return }
            selected.append((candidate.source, candidate.startedAt, candidate.offset))
            sourceCharacters += size
        }
        // Give each selected conversation one relevant line and its immediate
        // context before globally filling the remaining source budget.
        for talk in selectedTalks {
            let lines = candidates.filter { $0.source.talkID == talk.id }
                .sorted { $0.offset < $1.offset }
            guard let best = lines.indices.max(by: { left, right in
                if lines[left].score != lines[right].score {
                    return lines[left].score < lines[right].score
                }
                return lines[left].offset < lines[right].offset
            }) else { continue }
            include(lines[best])
            if lines[best].score > 0 {
                if best > lines.startIndex { include(lines[best - 1]) }
                if best + 1 < lines.endIndex { include(lines[best + 1]) }
            }
        }
        for candidate in candidates {
            include(candidate)
            if selected.count == 24 { break }
        }
        sources = selected.sorted {
            if $0.startedAt != $1.startedAt { return $0.startedAt < $1.startedAt }
            return $0.offset < $1.offset
        }.map(\.source)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let recent = store.profileTalks.filter { $0.startedAt >= first && $0.startedAt <= now }
        let seconds = Int(recent.reduce(0) { $0 + $1.duration }.rounded())
        let savedPlans = store.activeProfilePlans.filter { $0.dismissedAt == nil && $0.isConfirmed }
        let openTasks = savedPlans.filter { $0.kind == .task && !$0.isDone }.count
        let upcomingMeetings = savedPlans.filter { $0.kind == .meeting && !$0.isDone &&
            ($0.date ?? .distantPast) >= now }.count
        // Kept short so that the request stays well inside the server's 64 KiB.
        let since = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let recentTalks = store.profileTalks.filter { $0.startedAt >= since && $0.startedAt <= now }
            .sorted { $0.startedAt > $1.startedAt }.prefix(40)
        let recentIDs = Set(recentTalks.map(\.id))
        // A claim can rest only on a listed talk, so a selected older talk joins the list.
        let listedTalks = restrictToSelection ? selectedTalks : (recentTalks + selectedTalks.filter { !recentIDs.contains($0.id) }.prefix(20))
            .sorted { $0.startedAt > $1.startedAt }
        let insights = insights(talkIDs: talkIDs, talks: selectedTalks)
        let talks = listedTalks.map { talk in
            // The store keeps no talk without a title.
            PersonalAgentTalk(id: talk.id, title: clipped(talk.title, 80),
                startedAt: timestamp(talk.startedAt, timeZone: timeZone),
                minutes: min(1440, max(0, talk.duration / 60)),
                people: Array(store.visiblePeople.filter {
                    (1...80).contains($0.fullName.unicodeScalars.count) && talk.includes($0)
                }.prefix(6).map(\.fullName)),
                summary: insights[talk.id]?.summary ?? "", results: insights[talk.id]?.results ?? [])
        }
        // Each label already says its period, in the app language; the server prints "label: value unit".
        let minutes = Int((Double(seconds) / 60).rounded())
        let metrics = [
            PersonalAgentMetric(key: "talks_week",
                label: String(memina: "Talks recorded in the last 7 days", in: language),
                value: Double(recent.count), unit: "", period: ""),
            PersonalAgentMetric(key: "recorded_minutes_week",
                label: String(memina: "Recording time in the last 7 days", in: language),
                value: Double(minutes), unit: String(memina: "min", in: language), period: ""),
            PersonalAgentMetric(key: "open_tasks", label: String(memina: "Open tasks", in: language),
                value: Double(openTasks), unit: "", period: ""),
            PersonalAgentMetric(key: "upcoming_meetings", label: String(memina: "Upcoming meetings", in: language),
                value: Double(upcomingMeetings), unit: "", period: "")
        ]
        // The profile is the local search scope. Keep its ID in searched_for if the
        // prefix would push the unmodified question past the server's 500-scalar limit.
        let scope = focusedPersonID.map { "Person profile \($0.uuidString)" }
        let scopedQuestion = scope.map { "\($0)\n\(question)" } ?? question
        let fits = scopedQuestion.unicodeScalars.count <= 500
        return PersonalAgentRequest(clientRequestID: requestID, question: fits ? scopedQuestion : question,
            timeZone: timeZone.identifier, language: language.code, isDemo: false, contextIncomplete: true,
            people: people, plans: plans, sources: sources, metrics: restrictToSelection ? [] : metrics, talks: Array(talks),
            searchedFor: fits ? searchText : (scope ?? searchText))
    }

    private static func clipped(_ text: String, _ limit: Int) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(String.UnicodeScalarView(clean.unicodeScalars.prefix(limit)))
    }

    private struct TalkInsight {
        let summary: String
        let results: [PersonalAgentTalkResult]
        var size: Int { summary.unicodeScalars.count + results.reduce(0) { $0 + $1.text.unicodeScalars.count + $1.details.unicodeScalars.count } }
    }

    /// Summaries and results of the selected talks, most relevant first, within one shared limit.
    private static func insights(talkIDs: [UUID], talks: [ProfileTalk]) -> [UUID: TalkInsight] {
        var result: [UUID: TalkInsight] = [:]
        var characters = 0
        for id in talkIDs {
            guard let talk = talks.first(where: { $0.id == id }) else { continue }
            let insight = TalkInsight(summary: MeminaDayReview.summary(talk).map { clipped($0, 600) } ?? "",
                                      results: results(of: talk))
            guard characters + insight.size <= 6000 else { continue }
            result[id] = insight
            characters += insight.size
        }
        return result
    }

    /// What the current analysis proposed, what matters most first: decisions, tasks and meetings.
    private static func results(of talk: ProfileTalk) -> [PersonalAgentTalkResult] {
        let content = MeminaTalkContent(talk: talk)
        guard let analysis = content.analysis else { return [] }
        func result(_ kind: String, _ text: String, _ status: String, _ details: [String?] = []) -> PersonalAgentTalkResult {
            PersonalAgentTalkResult(kind: kind, text: clipped(text, 200), status: clipped(status, 20),
                details: clipped(details.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "), 120))
        }
        func events(_ wanted: (TalkAnalysisEvent) -> Bool, _ kind: String) -> [PersonalAgentTalkResult] {
            analysis.events.filter(wanted).map {
                result(kind, $0.title, $0.conversationStatus, [$0.whenText, $0.locationText])
            }
        }
        let tasks = content.personalTasks.map { result("task", $0.title, $0.conversationStatus, [$0.assigneeText, $0.dueText]) }
        let all = events({ $0.kind == "decision" && $0.conversationStatus == "decided" }, "decision")
            + tasks + events({ $0.kind != "decision" }, "meeting")
        return Array(all.filter { !$0.text.isEmpty }.prefix(8))
    }

    private static func identity(for line: ProfileTranscriptLine,
                                 people: [PersonProfile]) -> (status: String, name: String?) {
        guard line.identityStatus == "confirmed" else {
            return (line.identityStatus == "candidate" ? "candidate" : "unknown", nil)
        }
        if line.voiceID == nil { return ("confirmed", "Я") }
        let matches = people.filter { $0.voiceProfileIDs.contains(line.voiceID!) }
        return matches.count == 1 ? ("confirmed", matches[0].fullName) : ("unknown", nil)
    }

    /// One formatter for every line of every request; only its time zone follows the request.
    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func timestamp(_ date: Date, timeZone: TimeZone) -> String {
        if isoFormatter.timeZone != timeZone { isoFormatter.timeZone = timeZone }
        return isoFormatter.string(from: date)
    }
}
