#if DEBUG
import Foundation

/// Isolated synthetic data for native Home verification. Never applied to a persisted session.
enum MeminaHomeDashboardFixtures {
    static func apply(to session: AppSession, options: MeminaLaunchOptions) {
        guard options.contains(.homeFixture) || options.contains(.homeTasksFixture) else { return }
        if options.contains(.homeLive) { session.demoEnabled = false }
        let store = session.livePeople
        store.replaceExamples(with: .init(people: [], voices: [], talks: [], plans: []))
        if options.contains(.homeEmpty) { return }
        if options.contains(.homeGaugeExtremes) {
            let calendar = Calendar.current
            let day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: .now))!
            let history = (1...7).map { days in
                ProfileTalk(title: "Earlier conversation", startedAt: calendar.date(byAdding: .day, value: -days, to: day)!, duration: 720, voiceIDs: [])
            }
            let talks = [30.0, 30, 35].enumerated().map { index, minutes in
                ProfileTalk(title: "Test conversation", startedAt: day.addingTimeInterval(Double(index) * 2400), duration: minutes * 60, voiceIDs: [])
            }
            store.replaceExamples(with: .init(people: [], voices: [], talks: talks + history, plans: []))
            session.libraryDateFilter = .init(range: day...day)
            return
        }
        MeminaTalkCardFixtures.populate(store)
        for name in ["James Wilson", "Sofia Bennett", "Leo Park"] {
            let components = name.split(separator: " ")
            if let person = store.createEnrollmentPerson(firstName: String(components[0]), lastName: String(components[1])) {
                store.attachEnrolledVoice(UUID(), to: person.id)
            }
        }
        let people = store.visiblePeople
        let now = Date.now, today = Calendar.current.startOfDay(for: now)
        let span = now.timeIntervalSince(today)
        let scale = min(1, span / (18 * 3600))
        let specs: [(String, Double, Double)] = [
            ("Planning the next release", 8.25, 36), ("Coffee with Maya", 11, 18),
            ("Research and a smaller prototype", 13.5, 44), ("A walk after work", 16.25, 27), ("Plans for tomorrow", 17, 15)
        ]
        let count = options.contains(.homeDense) ? 65 : specs.count
        let researchAudio = MeminaDemoTalkAudio.recordings.first {
            $0.key == "research" && MeminaDemoTalkAudio.bundledURL(filename: $0.filename) != nil
        }
        var talks = (0..<count).map { index in
            let spec = specs[index % specs.count]
            let person = people[index % people.count]
            let voice = person.voiceProfileIDs[0]
            let start = count > 5 ? today.addingTimeInterval(Double(index + 1) / 67 * span)
                : today.addingTimeInterval(spec.1 * 3600 * scale)
            var talk = ProfileTalk(id: index == 0 ? MeminaTalkCardFixtures.firstID : UUID(),
                title: spec.0, startedAt: start, duration: spec.2 * 60 * scale, voiceIDs: [voice],
                transcript: [.init(offset: 0, voiceID: voice, text: "Let's make time for this today", identityStatus: "confirmed")])
            let decision: (topic: String, title: String, quote: String, status: String)? = switch index {
            case 2: ("Prototype testing", "Use the smaller prototype for testing", "Yes, let's test with the smaller prototype first.", "decided")
            case 4: ("Review schedule", "Move the design review to Friday", "Yes, let's move that to Friday.", "unclear")
            default: nil
            }
            if count == specs.count, index == 2, let researchAudio {
                let voices = Dictionary(people.compactMap { person in
                    person.voiceProfileIDs.first.map { (person.firstName, $0) }
                }, uniquingKeysWith: { first, _ in first })
                talk = researchAudio.applying(to: talk, voices: voices)
                talk.title = spec.0
                MeminaDemoResults.apply(researchAudio.results, to: &talk)
            } else {
                let copy: (task: String, meeting: String, summary: String)? = switch spec.0 {
                case "A walk after work":
                    ("I will check when the riverside café closes", "We could take the riverside path after work on Friday",
                     "Sofia suggested a Friday walk by the river. You offered to check the café hours.")
                case "Coffee with Maya":
                    ("I will send Maya the two café options", "We could meet for coffee near the studio next week",
                     "Compared two cafés near the studio. Maya will pick one after you send the options.")
                default: nil
                }
                talk = MeminaTalkCardFixtures.withSampleAnalysis(talk, tasks: index == 0 ? 2 : 1, meetings: 1,
                                                                decision: decision, copy: copy)
            }
            if options.contains(.homePending) {
                talk.analysisStatus = index == 0 ? "failed" : "pending"
                talk.analysisIsCurrent = false
            }
            if let state = options.value(after: .homeRecentState) {
                switch state {
                case "pending", "failed":
                    talk.summaryStatus = state
                    talk.analysisStatus = state
                    talk.analysisIsCurrent = false
                case "analysis-pending":
                    talk.analysisStatus = "pending"
                    talk.analysisIsCurrent = false
                case "long":
                    talk.summaryDetails = nil
                    talk.summary = String(repeating: "A long saved thought without a sentence boundary ", count: 20)
                default: break
                }
            }
            return talk
        }
        var history: [ProfileTalk] = []
        for days in 1...7 {
            let day = Calendar.current.date(byAdding: .day, value: -days, to: today)!
            for index in 0..<(days % 3 + 1) {
                let start = day.addingTimeInterval(Double(9 + index) * 3600)
                let duration = Double(15 + index * 10) * 60
                let voices = people[index % people.count].voiceProfileIDs
                history.append(ProfileTalk(title: "Earlier conversation", startedAt: start, duration: duration, voiceIDs: voices))
            }
        }
        let meetings = [("Design review", 9.5, "Alex Morgan"), ("Prototype walkthrough", 14.0, "James Wilson"),
                        ("Dinner with Maya", 19.0, "Maya Chen")]
        var plans = meetings.map { title, hour, name in
            ProfilePlan(kind: .meeting, personIDs: people.filter { $0.fullName == name }.map(\.id),
                        title: title, date: today.addingTimeInterval(hour * 3600), isConfirmed: true)
        }
        let quote = ProfileTranscriptLine(offset: 48, voiceID: people[0].voiceProfileIDs.first,
            text: "Let's meet in the studio at nine thirty. Bring the revised prototype so we can decide which changes make the release.",
            identityStatus: "confirmed")
        talks[0].transcript.append(quote)
        plans[0].location = "Studio"
        plans[1].location = "Workshop"
        plans[2].location = "Café"
        plans[0].notes = "Bring the revised prototype and decide which changes make the release."
        plans[0].sourceTalkID = talks[0].id
        plans[0].evidence = [.init(talkID: talks[0].id, lineID: quote.id, quote: quote.text)]
        if options.contains(.planImportanceFixture), var analysis = talks[0].analysis,
           let index = analysis.events.firstIndex(where: { $0.kind == "meeting" }) {
            let event = analysis.events[index]
            plans[0].id = event.id
            let ref = TalkEvidence(segmentID: quote.id, start: quote.offset, end: quote.offset + 3, quote: quote.text)
            var events = analysis.events
            events[index] = TalkAnalysisEvent(id: event.id, sourceJobID: event.sourceJobID,
                analysisRevision: event.analysisRevision, kind: "meeting", conversationStatus: "agreed",
                title: plans[0].title, reviewState: "draft", evidence: [ref])
            analysis = .init(revision: analysis.revision, sourceJobID: analysis.sourceJobID, reviewState: "draft", experimental: true,
                omittedUncertainSpeech: false, points: analysis.points, events: events, tasks: analysis.tasks)
            var ratings: [TalkImportanceFacts.Rating] = [.init(plan: event.id, base: 4, line: quote.id,
                quote: "decide which changes make the release", activity: "decide", topic: "release")]
            if let decision = events.first(where: { $0.kind == "decision" }), let passage = decision.evidence.first {
                ratings.append(.init(plan: decision.id, base: 5, line: passage.segmentID,
                    quote: passage.quote, activity: "decide", topic: "release"))
            }
            analysis.importance = .init(version: 1, plans: ratings, signals: [])
            talks[0].duration = max(talks[0].duration, 300)
            talks[0].analysis = analysis
        }
        let meetingFixture = options.environment["MEMINA_TEST_HOME_MEETINGS"]
            ?? (options.contains(.talkAudio) ? "recorded-source" : nil)
        switch meetingFixture {
        case "recorded-source":
            if let recording = MeminaDemoTalkAudio.recordings.first(where: { $0.key == "release" }) {
                let voices = Dictionary(people.compactMap { person in
                    person.voiceProfileIDs.first.map { (person.firstName, $0) }
                }, uniquingKeysWith: { first, _ in first })
                talks[0] = recording.applying(to: talks[0], voices: voices)
                if let line = talks[0].transcript.first(where: { $0.text.contains("design review") }) {
                    plans[0].evidence = [.init(talkID: talks[0].id, lineID: line.id, quote: line.text)]
                    plans[0].notes = "Bring your notes on the new version."
                }
            }
        case "single":
            plans = [plans[0]]
            plans[0].title = "Review the first wearable prototype with the industrial design team"
        case "overlap":
            plans[1].date = plans[0].date
        case "online":
            plans[0].location = "https://meet.google.com/abc-defg-hij"
        case "overflow":
            plans.append(ProfilePlan(kind: .meeting, personIDs: [], title: "Evening check-in",
                date: today.addingTimeInterval(20 * 3600), isConfirmed: true))
            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today),
               let dayAfterTomorrow = Calendar.current.date(byAdding: .day, value: 1, to: tomorrow) {
                plans.append(ProfilePlan(kind: .meeting, personIDs: [], title: "Later meeting tomorrow",
                    date: tomorrow.addingTimeInterval(16 * 3600), isConfirmed: true))
                plans.append(ProfilePlan(kind: .meeting, personIDs: [], title: "Meeting the day after tomorrow",
                    date: dayAfterTomorrow.addingTimeInterval(11 * 3600), isConfirmed: true))
            }
        default: break
        }
        plans.append(ProfilePlan(kind: .meeting, personIDs: [people[0].id], title: "Plan the week",
            date: Calendar.current.date(byAdding: .day, value: 1, to: today)!.addingTimeInterval(10 * 3600),
            location: "Studio", isConfirmed: true))
        if meetingFixture == "later-only" {
            let date = Calendar.current.date(byAdding: .day, value: 2, to: today)!.addingTimeInterval(11 * 3600)
            plans = [ProfilePlan(kind: .meeting, personIDs: [], title: "Meeting the day after tomorrow",
                                 date: date, isConfirmed: true)]
        }
        if options.contains(.homeActionsFixture) {
            plans.append(ProfilePlan(id: UUID(uuidString: "84B95ED2-F138-441E-95B5-68951391D201")!, kind: .task,
                personIDs: [], title: "Send the revised prototype to Maya before the next walkthrough",
                date: now.addingTimeInterval(-1200), isConfirmed: true, sourceTalkID: talks[0].id))
        }
        if options.contains(.homeNoticeCards) {
            plans.append(ProfilePlan(kind: .task, personIDs: [people[0].id], title: "Prepare the release checklist",
                date: now.addingTimeInterval(3600), notes: "Review the checklist before sharing the revised prototype with the team.",
                sourceTalkID: talks[0].id))
        }
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let taskExamples: [(title: String, requester: String, score: Int, due: Date?)] = [
            ("Book a room for Friday’s review", "James Wilson", 32, nil),
            ("Send the revised prototype to Maya", "Alex Morgan", 96, min(now.addingTimeInterval(3600), tomorrow.addingTimeInterval(-1))),
            ("Share the release checklist with the team", "Maya Chen", 64, calendar.date(byAdding: .day, value: -1, to: now)),
            ("Send the sign-off notes to Sofia", "Sofia Bennett", 45, tomorrow.addingTimeInterval(10 * 3600))
        ]
        plans += taskExamples.map { example in
            let sendPrototype = example.score == 96
            let peopleInTask = sendPrototype ? people.filter { $0.fullName == "Maya Chen" }.map(\.id) : []
            let notes = sendPrototype
                ? "Send Maya the revised prototype before the walkthrough. Include the changes since the last version and point out what still needs review."
                : ""
            return ProfilePlan(kind: .task, personIDs: peopleInTask, title: example.title, date: example.due,
                notes: notes, isConfirmed: true, sourceTalkID: talks[0].id,
                requestedByPersonID: people.first { $0.fullName == example.requester }?.id,
                taskImportanceTenths: example.score)
        }
        if options.contains(.homeTasksFixture), let nextWeek = calendar.date(byAdding: .weekOfYear, value: 1, to: today) {
            plans.append(ProfilePlan(kind: .task, personIDs: [], title: "Review next week’s test results",
                date: nextWeek, isConfirmed: true, sourceTalkID: talks[0].id, taskImportanceTenths: 72, taskDueDateOnly: true))
        }
        if options.contains(.planImportanceFixture), let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: today) {
            let date = lastWeek.addingTimeInterval(10 * 3600)
            let archived = ProfileTalk(title: "Prototype planning", startedAt: date, duration: 600, voiceIDs: [],
                                       transcript: [.init(offset: 0, text: "There are two prototypes to test")])
            history.append(MeminaTalkCardFixtures.withSampleAnalysis(archived, tasks: 0, meetings: 0,
                decision: ("Test plan", "Test both prototypes", "Let's test both prototypes this week.", "decided")))
            plans.append(ProfilePlan(kind: .meeting, personIDs: [], title: "Kickoff review", date: date, isConfirmed: true))
            plans.append(ProfilePlan(kind: .task, personIDs: [], title: "Prepare the first prototype",
                                     date: date, isDone: true, isConfirmed: true, taskImportanceTenths: 70))
        }
        store.replaceExamples(with: .init(people: people, voices: [], talks: talks + history, plans: plans))
        session.libraryDateFilter = .init(range: today...today)
        if options.contains(.homeTimelineUnlinked) {
            var group = talks[0]
            group.voiceIDs = people.prefix(2).flatMap(\.voiceProfileIDs)
            group.transcript = group.voiceIDs.map { .init(offset: 0, voiceID: $0, text: "Group conversation", identityStatus: "confirmed") }
            let unlinked = ProfileTalk(title: "Still getting to know this voice", startedAt: today.addingTimeInterval(span * 0.9), duration: 180,
                voiceIDs: [UUID()])
            store.replaceExamples(with: .init(people: people, voices: [], talks: [group] + Array(talks.dropFirst()) + [unlinked] + history, plans: plans))
        }
        if options.contains(.homeMidnight) {
            let calendar = Calendar.current
            let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 23, minute: 50))!
            var talk = talks[0]; talk.title = "Late-night planning"; talk.startedAt = start; talk.duration = 1200
            store.replaceExamples(with: .init(people: people, voices: [], talks: [talk], plans: []))
            let day = calendar.startOfDay(for: start.addingTimeInterval(1200))
            session.libraryDateFilter = .init(range: (options.contains(.homeRange) ? calendar.startOfDay(for: start) : day)...day)
        }
    }
}
#endif
