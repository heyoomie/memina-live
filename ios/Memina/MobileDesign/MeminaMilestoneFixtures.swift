#if DEBUG
import Foundation

/// Explicit, fileless gallery fixtures. Never reads or changes the user's library.
enum MeminaMilestoneFixtures {
    private struct Counts { var talks: Int, days: Int, tasks: Int, meetings: Int }

    static func apply(to store: PeopleStore, options: MeminaLaunchOptions) {
        guard options.contains(.milestoneGalleryFixture) else { return }
        let mode = options.value(after: .milestoneGalleryFixture) ?? "growing"
        let counts: Counts = switch mode {
        case "empty": .init(talks: 0, days: 0, tasks: 0, meetings: 0)
        case "complete": .init(talks: 1200, days: 400, tasks: 600, meetings: 180)
        case "unlocking": .init(talks: 99, days: 64, tasks: 27, meetings: 18)
        default: .init(talks: 100, days: 64, tasks: 27, meetings: 18)
        }
        fill(store, counts)
        // Unlocking: the hundredth talk arrives a moment after launch, so the medal can be watched lighting up
        if mode == "unlocking" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                var next = counts
                next.talks += 1
                fill(store, next)
            }
        }
    }

    private static func fill(_ store: PeopleStore, _ counts: Counts) {
        let now = Date.now
        // The talks spread over the days, which are what the band's milestones count.
        var talks = (0..<counts.talks).map { index in
            ProfileTalk(id: UUID(uuidString: String(format: "A0000000-0000-0000-0000-%012d", index)) ?? UUID(),
                        title: "Gallery conversation", startedAt: now.addingTimeInterval(-600 - 86_400 * Double(index % counts.days)),
                        duration: 120, voiceIDs: [])
        }
        var tasks = (0..<counts.tasks).map { index in
            ProfilePlan(id: UUID(uuidString: String(format: "B0000000-0000-0000-0000-%012d", index)) ?? UUID(),
                        kind: .task, personIDs: [], title: "Gallery task", date: now.addingTimeInterval(-86_400 * Double(index + 2)),
                        isDone: true, isConfirmed: true)
        }
        var meetings = (0..<counts.meetings).map { index in
            ProfilePlan(id: UUID(uuidString: String(format: "C0000000-0000-0000-0000-%012d", index)) ?? UUID(),
                        kind: .meeting, personIDs: [], title: "Gallery meeting", date: now.addingTimeInterval(-86_400 * Double(index + 3)),
                        isConfirmed: true)
        }
        if counts.talks >= 1000 {
            // Complete the seven single events with an explicit recorded midnight in UTC.
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = .gmt
            talks[0].startedAt = utc.startOfDay(for: now).addingTimeInterval(-86_400 + 3600)
            talks[0].recordingTimeZoneID = utc.timeZone.identifier
            talks[0].duration = 3700
            talks[0].participantCount = 5
            talks[0].languages = [.english, .russian]
            talks[0].isBookmarked = true
            for index in 0..<3 { tasks[index].sourceTalkID = talks[0].id }
            meetings[0].sourceTalkID = talks[0].id
        }
        store.replaceExamples(with: .init(people: [], voices: [], talks: talks, plans: tasks + meetings))
    }
}
#endif
