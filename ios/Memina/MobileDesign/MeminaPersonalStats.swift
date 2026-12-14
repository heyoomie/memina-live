import Foundation

/// Read-only statistics for saved recordings in the current library.
struct MeminaPersonalStats {
    struct Day: Identifiable {
        let date: Date
        var seconds: TimeInterval = 0
        var talks = 0
        let isFuture: Bool
        let isBeforeWindow: Bool
        var id: Date { date }
    }
    struct Companion {
        let person: PersonProfile
        let talks: Int
        let tiedPeople: Int
    }
    struct Longest {
        let talk: ProfileTalk
        let seconds: TimeInterval
    }

    let talkCount: Int
    let recordedSeconds: TimeInterval
    let savedTaskCount: Int
    let savedMeetingCount: Int
    let days: [Day]
    let heatmapStart: Date
    let mostFrequent: Companion?
    let longest: Longest?
    var activeDays: Int { days.filter { $0.seconds > 0 }.count }

    init(talks: [ProfileTalk], people: [PersonProfile], plans: [ProfilePlan] = [],
         now: Date = .now, calendar: Calendar = .current) {
        let records = HomeOverview(talks: talks, now: now, calendar: calendar).records.filter { $0.start < now }
        talkCount = records.count
        recordedSeconds = records.reduce(0) { $0 + min($1.duration, now.timeIntervalSince($1.start)) }
        // Saved plans retain their source reference or evidence after a recording is removed.
        var savedTasks = Set<UUID>()
        var savedMeetings = Set<UUID>()
        for plan in plans where plan.isConfirmed && plan.dismissedAt == nil {
            guard plan.sourceTalkID != nil || plan.evidence?.isEmpty == false else { continue }
            switch plan.kind {
            case .task: savedTasks.insert(plan.id)
            case .meeting: savedMeetings.insert(plan.id)
            case .legacyNote: break
            }
        }
        savedTaskCount = savedTasks.count
        savedMeetingCount = savedMeetings.count
        longest = records.max {
            let lhs = min($0.duration, now.timeIntervalSince($0.start))
            let rhs = min($1.duration, now.timeIntervalSince($1.start))
            return lhs == rhs ? $0.start < $1.start : lhs < rhs
        }.flatMap { record in
            record.talk.map { Longest(talk: $0, seconds: min(record.duration, now.timeIntervalSince(record.start))) }
        }

        let today = calendar.startOfDay(for: now)
        // Six calendar months through today, with blank cells padding the outer weeks.
        let start = calendar.date(byAdding: .month, value: -6, to: today) ?? today
        heatmapStart = start
        let weekday = (calendar.component(.weekday, from: start) + 5) % 7
        let gridStart = calendar.date(byAdding: .day, value: -weekday, to: start) ?? start
        let elapsedDays = calendar.dateComponents([.day], from: gridStart, to: today).day ?? 0
        let cellCount = ((elapsedDays / 7) + 1) * 7
        var heatmap = (0..<cellCount).compactMap { index -> Day? in
            guard let date = calendar.date(byAdding: .day, value: index, to: gridStart) else { return nil }
            return Day(date: date, isFuture: date > today, isBeforeWindow: date < start)
        }
        let indices = Dictionary(uniqueKeysWithValues: heatmap.enumerated().map { ($0.element.date, $0.offset) })
        var peopleByVoice: [UUID: [UUID]] = [:]
        for person in people {
            for voice in Set(person.voiceProfileIDs) { peopleByVoice[voice, default: []].append(person.id) }
        }
        var counts: [UUID: Int] = [:]
        for record in records {
            let end = min(record.end, now)
            var day = calendar.startOfDay(for: max(record.start, start))
            while day < end, let index = indices[day],
                  let next = calendar.date(byAdding: .day, value: 1, to: day), next > day {
                let seconds = max(0, min(end, next).timeIntervalSince(max(record.start, day)))
                heatmap[index].seconds += seconds
                if seconds > 0 { heatmap[index].talks += 1 }
                day = next
            }
            guard let talk = record.talk else { continue }
            var voiceIDs = Set<UUID>()
            for line in talk.transcript {
                guard let id = line.voiceID, id != talk.ownerVoiceProfileID,
                      !TalkVoicesContent.isUnresolvedOverlap(line),
                      !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                // Legacy local links use nil or matched. Server identities must be explicitly confirmed.
                let localLink = !talk.voicesNamedByServer && (line.identityStatus == nil || line.identityStatus == "matched")
                if line.identityStatus == "confirmed" || localLink {
                    voiceIDs.insert(id)
                }
            }
            if talk.transcript.isEmpty && talk.serverJobID == nil {
                voiceIDs.formUnion(talk.voiceIDs.filter { $0 != talk.ownerVoiceProfileID })
            }
            let personIDs = Set(voiceIDs.compactMap { id -> UUID? in
                guard let matches = peopleByVoice[id], matches.count == 1 else { return nil }
                return matches[0]
            })
            for id in personIDs { counts[id, default: 0] += 1 }
        }
        days = heatmap
        let ranked = people.filter { counts[$0.id, default: 0] > 0 }.sorted {
            let lhs = counts[$0.id, default: 0], rhs = counts[$1.id, default: 0]
            if lhs != rhs { return lhs > rhs }
            return $0.id.uuidString < $1.id.uuidString
        }
        mostFrequent = ranked.first.map { person in
            let count = counts[person.id, default: 0]
            return Companion(person: person, talks: count,
                             tiedPeople: ranked.filter { counts[$0.id] == count }.count)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String { MeminaDurationFormat.standard(seconds) }
}
