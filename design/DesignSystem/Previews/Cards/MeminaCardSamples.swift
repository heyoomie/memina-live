#if DEBUG
import Foundation

/// A single, fileless set of examples shared by the list and the focused previews.
struct MeminaCardSamples {
    let session = AppSession.canvas(emptyTalks: true)
    let now: Date
    let alex: PersonProfile
    let maya: PersonProfile
    let voice: UnassignedVoice
    let talk: ProfileTalk
    let saved: ProfileTalk
    let unanalyzed: ProfileTalk
    let waiting: ProfileTalk
    let failed: ProfileTalk
    let task: ProfilePlan
    let tasks: [ProfilePlan]
    let meeting: ProfilePlan
    let meetings: [ProfilePlan]
    let decisions: [MeminaDecision]
    let notices: [MeminaHomeNotice]
    let reminders = MeminaMeetingReminders()
    let taskActions = MeminaTaskActions()
    var store: PeopleStore { session.livePeople }

    init(now: Date = MeminaTestClock.fixtureNow()) {
        self.now = now
        let first = UUID(uuidString: "A4000000-0000-0000-0000-000000000010")!
        let second = UUID(uuidString: "A4000000-0000-0000-0000-000000000011")!
        let third = UUID(uuidString: "A4000000-0000-0000-0000-000000000012")!
        alex = PersonProfile(voiceProfileIDs: [first], firstName: "Alex", lastName: "Morgan",
                             isFavorite: true, avatar: AvatarRecipe(voiceID: first, palette: .ocean))
        maya = PersonProfile(voiceProfileIDs: [second], firstName: "Maya", lastName: "Chen",
                             avatar: AvatarRecipe(voiceID: second, palette: .rose))
        voice = UnassignedVoice(id: third, number: 3, languages: [.english], lastConversationAt: now.addingTimeInterval(-2400),
                                avatar: AvatarRecipe(voiceID: third, palette: .iris))

        let taskLine = ProfileTranscriptLine(offset: 24, voiceID: first,
            text: "Bring the new version to the studio for the review.", identityStatus: "confirmed")
        let meetingLine = ProfileTranscriptLine(offset: 77, voiceID: first,
            text: "Bring the prototype and the notes from the interviews.", identityStatus: "confirmed")
        let release = ProfileTalk(title: "Plans for tomorrow", startedAt: now.addingTimeInterval(-3600),
            duration: 720, voiceIDs: [first], transcript: [
                .init(offset: 0, voiceID: first, text: "Can you bring the latest prototype to the studio?", identityStatus: "confirmed"),
                taskLine, meetingLine
            ])
        var planning = MeminaTalkCardFixtures.withSampleAnalysis(release, tasks: 1, meetings: 2,
            decision: ("Review schedule", "Move the design review to Friday", "Let's move the design review to Friday.", "decided"),
            copy: ("I will bring the prototype", "We could review the design at the studio",
                   "Alex will prepare the studio. You agreed to bring the latest prototype for the review."))
        let review = planning.analysis?.events.first { $0.kind == "meeting" }
        if let review, let evidence = review.evidence.first {
            planning.analysis?.importance = .init(version: 1, plans: [
                .init(plan: review.id, base: 4, line: evidence.segmentID, quote: evidence.quote,
                      activity: "decide", topic: "prototype")
            ], signals: [])
        }
        talk = planning
        let research = ProfileTalk(title: "Research and a smaller prototype", startedAt: now.addingTimeInterval(-7200),
            duration: 1380, voiceIDs: [second, first], participantCount: 3, transcript: [
                .init(offset: 0, voiceID: second, text: "Which questions should we ask in the next interview?", identityStatus: "confirmed"),
                .init(offset: 15, voiceID: first, text: "Let's test the smaller prototype first.", identityStatus: "confirmed")
            ], isBookmarked: true)
        saved = MeminaTalkCardFixtures.withSampleAnalysis(research, tasks: 1, meetings: 0,
            decision: ("Prototype testing", "Test the smaller prototype first", "We might start with the smaller one.", "unclear"))
        unanalyzed = ProfileTalk(title: "Studio notes", startedAt: now.addingTimeInterval(-8400),
            duration: 230, voiceIDs: [first], transcript: [.init(offset: 0, text: "Let's try a quieter room.")])
        waiting = ProfileTalk(title: "Coffee with Maya", startedAt: now.addingTimeInterval(-600),
            duration: 420, voiceIDs: [second], summaryStatus: "pending", analysisStatus: "pending")
        failed = ProfileTalk(title: "Afternoon check-in", startedAt: now.addingTimeInterval(-9600),
            duration: 305, voiceIDs: [third], summaryStatus: "failed", analysisStatus: "failed")
        task = ProfilePlan(kind: .task, personIDs: [alex.id], title: "Bring the latest prototype",
            date: now.addingTimeInterval(3600), notes: taskLine.text,
            isConfirmed: true, sourceTalkID: talk.id,
            evidence: [.init(talkID: talk.id, lineID: taskLine.id, quote: taskLine.text)],
            requestedByPersonID: alex.id, taskImportanceTenths: 96)
        tasks = [task,
            .init(kind: .task, personIDs: [maya.id], title: "Send the interview questions to Maya",
                  date: now.addingTimeInterval(-7200), isConfirmed: true, requestedByPersonID: maya.id, taskImportanceTenths: 64),
            .init(kind: .task, personIDs: [], title: "Book a room for the review", date: nil,
                  isConfirmed: true, requestedByPersonID: alex.id, taskImportanceTenths: 32),
            .init(kind: .task, personIDs: [], title: "Share the release notes",
                  date: Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: now)),
                  isDone: true, isConfirmed: true, requestedByPersonID: maya.id, taskImportanceTenths: 70,
                  taskDueDateOnly: true)
        ]
        // The first event has been accepted. The second remains a proposal in Talks.
        meeting = ProfilePlan(id: review?.id ?? UUID(), kind: .meeting, personIDs: [alex.id, maya.id], title: "Design review",
            date: now.addingTimeInterval(4500), location: "Studio", notes: meetingLine.text,
            isConfirmed: true, sourceTalkID: talk.id,
            evidence: [.init(talkID: talk.id, lineID: meetingLine.id, quote: meetingLine.text)])
        meetings = [meeting, .init(kind: .meeting, personIDs: [maya.id], title: "Coffee with Maya",
                                   date: now.addingTimeInterval(9000), location: "Café", isConfirmed: true)]
        let results = MeminaDecisions(talks: [talk, saved])
        decisions = results.saved + results.pending
        notices = [
            .init(.recording, "Recording paused", "Band disconnected. Audio kept.", icon: "mic-off",
                  rim: .coral, action: .capture, label: "Open talk"),
            .init(.bandSync, "Band sync needs attention", "Band disconnected during sync", icon: "rotate-cw",
                  rim: .amber, action: .band, label: "Check band"),
            .init(.upload, "2 recordings waiting to sync", "Audio is saved on this iPhone", icon: "rotate-cw",
                  rim: .blue, action: .recordings, label: "Open Talks"),
            .init(.processing, "1 recording needs review", "Processing failed. Audio kept.", icon: "triangle-alert",
                  rim: .amber, action: .recordings, label: "Open Talks"),
            .init(.battery, "Charge your band", "12% battery remaining", icon: "battery",
                  rim: .amber, action: .band, label: "Open band"),
            .init(.settings, "Review your settings", "Set your Daily Summary time", icon: "settings",
                  rim: .green, action: .settings, label: "Open settings"),
            .init(.summary(now), "Daily Summary", "Your day in one place", icon: "file-text",
                  rim: .blue, action: .summary, label: "Read")
        ]
        store.replaceExamples(with: .init(people: [alex, maya], voices: [voice],
            talks: [waiting, talk, saved, unanalyzed, failed], plans: tasks + meetings))
    }
}
#endif
