import Foundation

/// Optional server annotations. Segment references are checked again against the current
/// library because speaker corrections, deleted talks and priorities can change offline.
nonisolated struct TalkImportanceFacts: Codable, Equatable, Sendable {
    struct Rating: Codable, Equatable, Sendable {
        let plan: UUID
        let base: Int
        let line: UUID
        let quote: String
        let activity: String
        let topic: String
    }

    struct Signal: Codable, Equatable, Sendable {
        let kind: String
        let activity: String
        let topic: String
        let action: String
        let line: UUID
        let quote: String
        var plan: UUID?
        var period: String?
        var expires: Double?
    }

    let version: Int
    let plans: [Rating]
    let signals: [Signal]
}

extension TalkImportanceFacts {
    // A newer server can change the optional annotation without invalidating the
    // conversation, its plans, or a previously saved library on this phone.
    nonisolated init(from decoder: Decoder) throws {
        let fields = try? decoder.container(keyedBy: CodingKeys.self)
        version = (try? fields?.decode(Int.self, forKey: .version)) ?? 0
        plans = version == 1 ? (try? fields?.decode([Rating].self, forKey: .plans)) ?? [] : []
        signals = version == 1 ? (try? fields?.decode([Signal].self, forKey: .signals)) ?? [] : []
    }
}

struct PlanImportanceScore: Equatable {
    let base: Int
    var factor: Double {
        prioritySource == nil ? max(0.5, 2 * Double(preferred + 2) / Double(preferred + alternative + 4)) : 2
    }
    let preferred: Int
    let alternative: Int
    let source: ProfilePlanEvidence
    var prioritySource: ProfilePlanEvidence?
    var priorityExpires: Date?

    var tenths: Int { min(100, max(10, Int((Double(base) * factor * 10).rounded()))) }
}

struct PlanImportanceIndex {
    private struct Context: Hashable {
        let origin: String?
        let kind: String
        let activity: String
        let topic: String
    }
    private struct Goal: Hashable {
        let origin: String?
        let topic: String
    }
    private struct Observation {
        let job: UUID
        let moment: Date
        let fact: TalkImportanceFacts.Signal
        let source: ProfilePlanEvidence
    }
    private struct Target {
        let job: UUID
        let fact: TalkImportanceFacts.Rating
        let context: Context
        let source: ProfilePlanEvidence
    }

    private static let activities: Set<String> = ["status", "coordinate", "decide", "approve",
        "present", "prepare", "deliver", "support", "attend", "other"]
    private var scores: [UUID: [UUID: PlanImportanceScore]] = [:]
    private(set) var validUntil = Date.distantFuture

    init(talks: [ProfileTalk], savedPlans: [ProfilePlan] = [], now: Date) {
        var targets: [Target] = []
        var choices: [Context: [Observation]] = [:]
        var priorities: [Goal: Observation] = [:]
        var local: [UUID: [UUID: Observation]] = [:]
        var ended: [Goal: Date] = [:]
        for talk in talks {
            guard talk.analysis?.importance?.version == 1,
                  let analysis = TalkAnalysisValidation.current(for: talk),
                  let facts = analysis.importance else { continue }
            let lines = Dictionary(talk.transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let origin = talk.serverCredentialIdentity ?? talk.serverAddress
            let job = analysis.sourceJobID
            var items: [UUID: (String, Set<UUID>)] = [:]
            for item in analysis.events where item.kind == "meeting" && ["agreed", "conditional", "proposed"].contains(item.conversationStatus) {
                items[item.id] = ("meeting", Set(item.evidence.map(\.segmentID)))
            }
            for item in analysis.events where item.kind == "decision" && item.conversationStatus == "decided" {
                let evidence = item.currentEvidence.flatMap { $0.isEmpty ? nil : $0 } ?? item.evidence
                items[item.id] = ("decision", Set(evidence.map(\.segmentID)))
            }
            for item in analysis.tasks ?? [] where ["requested", "promised", "conditional"].contains(item.conversationStatus) {
                items[item.id] = ("task", Set(item.evidence.map(\.segmentID)))
            }
            func source(_ id: UUID, _ quote: String) -> ProfilePlanEvidence? {
                guard !quote.isEmpty, quote.count <= 600, let line = lines[id],
                      line.needsReview != true, !TalkVoicesContent.isUnresolvedOverlap(line),
                      line.text.contains(quote) else { return nil }
                return .init(talkID: talk.id, lineID: id, quote: quote)
            }
            for fact in facts.plans {
                guard (1...5).contains(fact.base), Self.activities.contains(fact.activity),
                      let (kind, allowed) = items[fact.plan], allowed.contains(fact.line),
                      let ref = source(fact.line, fact.quote) else { continue }
                let context = Context(origin: origin, kind: kind, activity: fact.activity, topic: fact.topic)
                targets.append(.init(job: job, fact: fact, context: context, source: ref))
            }
            for fact in facts.signals {
                guard ["task", "meeting"].contains(fact.kind), Self.activities.contains(fact.activity),
                      let line = lines[fact.line], line.identityStatus == "confirmed",
                      line.confirmedPersonID == nil, line.voiceID == nil || line.voiceID == talk.ownerVoiceProfileID,
                      let ref = source(fact.line, fact.quote) else { continue }
                let moment = talk.startedAt.addingTimeInterval(line.offset)
                if moment > now { validUntil = min(validUntil, moment); continue }
                let context = Context(origin: origin, kind: fact.kind, activity: fact.activity, topic: fact.topic)
                let goal = Goal(origin: origin, topic: fact.topic)
                let observation = Observation(job: job, moment: moment, fact: fact, source: ref)
                switch fact.action {
                case "prefer", "other":
                    guard fact.activity != "other" || !fact.topic.isEmpty else { continue }
                    choices[context, default: []].append(observation)
                case "end" where !fact.topic.isEmpty:
                    ended[goal] = max(ended[goal] ?? .distantPast, moment)
                case "priority" where fact.period == "plan":
                    if let plan = fact.plan, let item = items[plan], item.0 == fact.kind, item.1.contains(fact.line) {
                        if local[talk.id]?[plan].map({ $0.moment >= moment }) != true {
                            local[talk.id, default: [:]][plan] = observation
                        }
                    }
                case "priority" where !fact.topic.isEmpty && (fact.period == "date" || fact.period == "milestone"):
                    if fact.period == "date", fact.expires?.isFinite != true { continue }
                    if priorities[goal].map({ $0.moment >= moment }) != true { priorities[goal] = observation }
                default: continue
                }
            }
        }
        // End of a named goal also closes its preference history. Aggregate each
        // context once, even when a library has many pending plans of the same kind.
        for (goal, priority) in priorities {
            if let expiry = priority.fact.expires {
                let end = Date(timeIntervalSince1970: expiry)
                if end <= now { ended[goal] = max(ended[goal] ?? .distantPast, end) }
            }
        }
        var histories: [Context: (positive: Set<UUID>, other: Set<UUID>)] = [:]
        for (context, observations) in choices {
            let stop = ended[Goal(origin: context.origin, topic: context.topic)] ?? .distantPast
            var positive = Set<UUID>(), other = Set<UUID>()
            for observation in observations where observation.moment > stop {
                if observation.fact.action == "prefer" { positive.insert(observation.job) }
                else { other.insert(observation.job) }
            }
            histories[context] = (positive.subtracting(other), other.subtracting(positive))
        }
        for target in targets {
            let goal = Goal(origin: target.context.origin, topic: target.context.topic)
            let fact = target.fact
            let history = histories[target.context]
            // One independent choice per source conversation and context. Repeated or
            // contradictory quotes do not add votes. The target is not its own history.
            let positive = (history?.positive.count ?? 0) - (history?.positive.contains(target.job) == true ? 1 : 0)
            let other = (history?.other.count ?? 0) - (history?.other.contains(target.job) == true ? 1 : 0)
            let candidates = [local[target.source.talkID]?[fact.plan], priorities[goal]].compactMap { $0 }
            let priority = candidates.filter { item in
                if let stop = ended[goal], stop >= item.moment { return false }
                if let expires = item.fact.expires {
                    let end = Date(timeIntervalSince1970: expires)
                    guard end > now else { return false }
                    validUntil = min(validUntil, end)
                }
                return true
            }.max { $0.moment < $1.moment }
            scores[target.source.talkID, default: [:]][fact.plan] = .init(base: fact.base,
                preferred: positive, alternative: other, source: target.source, prioritySource: priority?.source,
                priorityExpires: priority?.fact.expires.map(Date.init(timeIntervalSince1970:)))
        }
        // A revised extraction can assign new result IDs. Relink only an unambiguous
        // result with the same kind, title and exact saved passages in the same talk.
        let unmatched = savedPlans.filter { plan in
            guard let talkID = plan.sourceTalkID, let available = scores[talkID] else { return false }
            return available[plan.id] == nil && !(plan.evidence ?? []).isEmpty
        }
        let byTalk = Dictionary(grouping: unmatched, by: \.sourceTalkID)
        for talk in talks {
            guard let pending = byTalk[talk.id] else { continue }
            let results = MeminaTalkContent(talk: talk).results
            for plan in pending {
                let matches = results.filter { result in
                    guard result.planKind == plan.kind, result.title == plan.title else { return false }
                    let evidence = result.evidence.map { ProfilePlanEvidence(talkID: talk.id, lineID: $0.segmentID, quote: $0.quote) }
                    return Set(evidence) == Set(plan.evidence ?? [])
                }
                if matches.count == 1, let result = matches.first, let score = scores[talk.id]?[result.id] {
                    scores[talk.id]?[plan.id] = score
                }
            }
        }
    }

    func score(talkID: UUID?, resultID: UUID, scheduledAt: Date? = nil) -> PlanImportanceScore? {
        guard let talkID, var score = scores[talkID]?[resultID] else { return nil }
        if let scheduledAt, let end = score.priorityExpires, scheduledAt >= end {
            score.prioritySource = nil
        }
        return score
    }
}
