import Foundation

enum MeminaMilestoneFamily: String, CaseIterable, Identifiable, Codable {
    case talks, tasks, meetings
    var id: String { rawValue }
    /// Four tiers each, one colour for each tier: orange, blue, violet, silver.
    var targets: [Int] {
        switch self {
        case .talks: [1, 10, 100, 1000]
        case .tasks: [1, 20, 100, 500]
        case .meetings: [1, 15, 50, 150]
        }
    }
    var milestones: [MeminaMilestone] { targets.map { .init(family: self, target: $0) } }
}

struct MeminaMilestone: Identifiable, Hashable {
    let family: MeminaMilestoneFamily
    let target: Int
    var id: String { "\(family.rawValue)-\(target)" }
    var artwork: String { "Milestone-Illustration-\(id)" }
    var thumbnailArtwork: String { artwork + "-thumb" }
    static let all = MeminaMilestoneFamily.allCases.flatMap(\.milestones)

    /// The short name under a medal, such as "First talk" or "20 tasks".
    var title: String {
        switch family {
        case .talks: target == 1 ? String(memina: "First talk") : String(memina: "\(target) talks")
        case .tasks: target == 1 ? String(memina: "First task") : String(memina: "\(target) tasks")
        case .meetings: target == 1 ? String(memina: "First meeting") : String(memina: "\(target) meetings")
        }
    }
    /// What became of the count, "100 talks saved".
    var headline: String {
        switch family {
        case .talks: target == 1 ? String(memina: "First talk saved") : String(memina: "\(target) talks saved")
        case .tasks: target == 1 ? String(memina: "First task completed") : String(memina: "\(target) tasks completed")
        case .meetings: target == 1 ? String(memina: "First meeting confirmed") : String(memina: "\(target) meetings confirmed")
        }
    }
}

/// Where one milestone stands: reached, the next one to reach in its family, or further off.
struct MeminaMilestoneStanding: Identifiable, Equatable {
    enum State: Equatable {
        /// `date` is nil for a milestone reached before dates were kept.
        case earned(date: Date?)
        case next
        case locked
    }
    let milestone: MeminaMilestone
    let count: Int
    let state: State
    var id: String { milestone.id }
    var isEarned: Bool { if case .earned = state { true } else { false } }
    var date: Date? { if case .earned(let date) = state { date } else { nil } }
    var fraction: Double { min(1, Double(count) / Double(milestone.target)) }
    /// Rounded down, so nearly there never reads as done.
    var percent: Int { Int(fraction * 100) }
}

/// Lifetime credit uses stable IDs, not a mutable tally or the current number of records.
/// The optional snapshot field keeps older libraries readable. No text, audio or names are copied.
struct MeminaMilestoneHistory: nonisolated Codable, Equatable {
    private(set) var talks: Set<UUID> = []
    private(set) var tasks: Set<UUID> = []
    private(set) var meetings: Set<UUID> = []
    /// Every day the band was connected, as a day number.
    private(set) var bandDays: Set<Int> = []
    /// When each milestone was reached, set once. Older ones hold `.distantPast`: reached, date unknown.
    private(set) var earned: [String: Date] = [:]
    /// Milestones the person has already watched light up.
    private(set) var seen: Set<String> = []

    nonisolated init() {}

    nonisolated init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        talks = try values.decodeIfPresent(Set<UUID>.self, forKey: .talks) ?? []
        tasks = try values.decodeIfPresent(Set<UUID>.self, forKey: .tasks) ?? []
        meetings = try values.decodeIfPresent(Set<UUID>.self, forKey: .meetings) ?? []
        bandDays = try values.decodeIfPresent(Set<Int>.self, forKey: .bandDays) ?? []
        earned = try values.decodeIfPresent([String: Date].self, forKey: .earned) ?? [:]
        seen = try values.decodeIfPresent(Set<String>.self, forKey: .seen) ?? []
    }

    mutating func include(talks records: [ProfileTalk], plans: [ProfilePlan], now: Date = .now) {
        let counted = records.filter {
            $0.startedAt < now && $0.startedAt.timeIntervalSince1970.isFinite
                && $0.duration.isFinite && $0.duration > 0
        }
        let before = Dictionary(uniqueKeysWithValues: MeminaMilestoneFamily.allCases.map { ($0, lifetime($0)) })
        talks.formUnion(counted.map(\.id))
        for plan in plans where plan.isConfirmed && plan.dismissedAt == nil {
            if plan.kind == .task && plan.isDone { tasks.insert(plan.id) }
            if plan.kind == .meeting { meetings.insert(plan.id) }
        }
        for milestone in MeminaMilestone.all
        where earned[milestone.id] == nil && lifetime(milestone.family) >= milestone.target {
            let held = before[milestone.family] ?? 0
            earned[milestone.id] = reachedDate(milestone, before: held, talks: counted, plans: plans, now: now)
            // Credit from before this milestone existed is not news: nothing lights up for it.
            if held >= milestone.target { seen.insert(milestone.id) }
        }
    }

    /// Keeps one entry per day for the band streak.
    mutating func addBandDay(_ date: Date = .now) {
        bandDays.insert(Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0)
    }

    /// A series stays current through today until a full calendar day has been missed.
    func consecutiveBandDays(asOf date: Date) -> Int {
        guard let today = Calendar.current.ordinality(of: .day, in: .era, for: date) else { return 0 }
        var day = bandDays.contains(today) ? today : today - 1
        var count = 0
        while day > 0, bandDays.contains(day) {
            count += 1
            day -= 1
        }
        return count
    }

    mutating func markSeen(_ ids: some Sequence<String>) { seen.formUnion(ids) }

    /// The count a family's milestones are earned against.
    func lifetime(_ family: MeminaMilestoneFamily) -> Int {
        switch family {
        case .talks: talks.count
        case .tasks: tasks.count
        case .meetings: meetings.count
        }
    }

    var earnedCount: Int { MeminaMilestone.all.count { earned[$0.id] != nil } }
    /// Older libraries may still hold milestones that no longer exist.
    var unseen: Set<String> { Set(MeminaMilestone.all.map(\.id)).intersection(earned.keys).subtracting(seen) }

    /// Family by family, each climbing its tiers: the collection reads as rows of the same four colours.
    func standings() -> [MeminaMilestoneStanding] {
        MeminaMilestoneFamily.allCases.flatMap { family -> [MeminaMilestoneStanding] in
            let count = lifetime(family)
            var foundNext = false
            return family.milestones.map { milestone in
                if let date = earned[milestone.id] {
                    return .init(milestone: milestone, count: max(count, milestone.target),
                                 state: .earned(date: date == .distantPast ? nil : date))
                }
                guard !foundNext && count > 0 else { return .init(milestone: milestone, count: count, state: .locked) }
                foundNext = true
                return .init(milestone: milestone, count: count, state: .next)
            }
        }
    }

    func standing(of milestone: MeminaMilestone) -> MeminaMilestoneStanding {
        standings().first { $0.milestone == milestone } ?? .init(milestone: milestone, count: 0, state: .locked)
    }

    private func reachedDate(_ milestone: MeminaMilestone, before: Int, talks records: [ProfileTalk], plans: [ProfilePlan], now: Date) -> Date {
        let crossing = before < milestone.target
        let target = milestone.target
        let dates: [Date]
        if milestone.family == .talks {
            dates = records.map(\.startedAt).sorted()
        } else {
            // Reached just now in a library already under way, whatever date the plan itself carries.
            if crossing && before > 0 { return now }
            let kind: ProfilePlanKind = milestone.family == .tasks ? .task : .meeting
            dates = plans.filter { $0.kind == kind && $0.isConfirmed && $0.dismissedAt == nil && (kind != .task || $0.isDone) }
                .compactMap(\.date).map { min($0, now) }.sorted()
        }
        if dates.count >= target { return dates[target - 1] }
        return crossing ? now : .distantPast
    }
}
