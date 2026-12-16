#if DEBUG
import SwiftUI

/// Developer galleries that a DEBUG launch flag opens instead of the product shell.
enum MeminaDebugGallery {
    case cards(MeminaCardSamples)
    case motionStudio
    case designSystem
    case selectedComponents(initial: Int?)
    case agentComponents
    case timeTogether
    case componentLab(initial: MeminaPiecesLibrary.Piece?)
    case navigation(largeText: Bool, compact: Bool, reducedMotion: Bool, orbDetail: Bool)

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .cards(let samples): MeminaCardGallery(samples: samples)
        case .motionStudio: MeminaMotionStudio()
        case .designSystem: MDSGallery()
        case .selectedComponents(let initial): MeminaSelectedComponentLibrary(initial: initial)
        case .agentComponents: MeminaAgentComponentStudies()
        case .timeTogether: MeminaTimeTogetherGallery()
        case .componentLab(let initial): MeminaPiecesLibrary(initial: initial)
        case .navigation(let largeText, let compact, let reducedMotion, let orbDetail):
            MeminaBottomBarCanvas(largeText: largeText, compact: compact, reducedMotion: reducedMotion,
                                  orbDetail: orbDetail)
        }
    }
}

/// DEBUG side of the launch factory. A gallery flag opens that gallery; any other memina flag opens the
/// product shell on an in-memory canvas session seeded by MeminaUITestSeeder, so UI tests never read or
/// write the Simulator's own app data. A launch with no memina flag opens the product (nil here).
@MainActor enum MeminaDebugLaunch {
    static func make(options: MeminaLaunchOptions) -> MeminaLaunch? {
        if let gallery = gallery(options) {
            return MeminaLaunch(content: .gallery(gallery), followsSystemAppearance: options.contains(.designSystem))
        }
        guard options.isIsolated else { return nil }
        var stage = MeminaCanvasStage()
        stage.initialTab = options.contains(.talkCards) ? .conversations : .home
        if options.contains(.talkCards) || options.contains(.floatingNavigation) {
            stage.largeText = options.contains(.navigationLarge)
            stage.compact = options.contains(.navigationCompact)
            stage.reducedMotion = options.contains(.navigationReducedMotion)
        }
        stage.largerText = options.contains(.navigationLarger)
        if let width = options.number(after: .navigationWidth), (320...430).contains(width) { stage.width = width }
        stage.onboardingEnabled = MeminaOnboardingLaunch.forced
        stage.miThinking = options.contains(.miThinkingPreview)
        stage.miKeyboardFixture = options.contains(.miKeyboardFixture)
        let session = AppSession.canvas(options: options)
        MeminaUITestSeeder.seed(session, stage: &stage, options: options)
        return MeminaLaunch(content: .shell(session, stage))
    }

    private static func gallery(_ options: MeminaLaunchOptions) -> MeminaDebugGallery? {
        if options.contains(.cardGallery) { return .cards(MeminaCardSamples()) }
        let largeText = options.contains(.navigationLarge), compact = options.contains(.navigationCompact)
        let reducedMotion = options.contains(.navigationReducedMotion)
        if options.contains(.motionStudio) { return .motionStudio }
        if options.contains(.designSystem) { return .designSystem }
        if options.contains(.selectedComponents) { return .selectedComponents(initial: options.integer(after: .selectedPiece)) }
        if options.contains(.agentComponentsPreview) { return .agentComponents }
        if options.contains(.timeGallery) { return .timeTogether }
        if options.contains(.talkCards) || options.contains(.floatingNavigation) { return nil }
        if options.contains(.componentLab) {
            return .componentLab(initial: options.value(after: .piece).flatMap(MeminaPiecesLibrary.Piece.init(rawValue:)))
        }
        if options.contains(.navigationPreview) {
            return .navigation(largeText: largeText, compact: compact, reducedMotion: reducedMotion,
                               orbDetail: options.contains(.orbDetail))
        }
        return nil
    }
}

extension AppSession {
    /// An in-memory session with the four sample talks, for previews and UI-test stages.
    static func canvas(emptyTalks: Bool = false, options: MeminaLaunchOptions = .none) -> AppSession {
        let calendar: (any MeminaCalendarAccess)? = options.contains(.calendarFixture)
            ? MeminaCalendarFixtureAccess(denied: options.contains(.calendarDenied)) : nil
        let session = AppSession(kind: .canvas, calendarAccess: calendar, developerRoot: options.developerLiveRoot)
        if !emptyTalks { MeminaTalkCardFixtures.populate(session.livePeople) }
        return session
    }
}

/// Every UI-test fixture of the canvas session, applied once at launch from the launch options.
/// The product session never passes through here.
@MainActor enum MeminaUITestSeeder {
    static func seed(_ session: AppSession, stage: inout MeminaCanvasStage, options: MeminaLaunchOptions) {
        // A walkthrough of the live assistant pairs this in-memory session with an isolated test server
        // on the Mac; the pairing is never saved.
        if let address = options.environment["MEMINA_TEST_SERVER_URL"],
           let token = options.environment["MEMINA_TEST_SERVER_TOKEN"] {
            try? session.serverPairing.save(baseURLText: address, token: token)
        }
        if let fixture = MeminaAgentAccessFixture(options: options) {
            fixture.seed(session)
            stage.initialTab = .more
        }
        session.calendarShowsExamplePlans = options.contains(.calendarPlansFixture)
        session.ownVoice.prepareUITestFixture(options: options)
        if options.contains(.talkCards), options.contains(.bandBatteryFixture) {
            let microphone: MeminaBandMicrophoneState = switch options.value(after: .bandBatteryFixture) {
            case "mic-on": .on
            case "mic-off": .off
            default: .unavailable
            }
            session.bandStatus = MeminaBandStatus(batteryPercent: 84, connected: true, microphone: microphone)
        }
        seedFirstTalk(session, options: options)
        if let level = options.integer(after: .demoLevel) { session.setDemoLevel(level) }
        MeminaParticipantsFixtures.apply(to: session.livePeople, options: options)
        MeminaHomeDashboardFixtures.apply(to: session, options: options)
        if options.contains(.milestonesFixture) {
            session.livePeople.replaceExamples(with: ProfileDemo.make(now: .now))
        }
        MeminaMilestoneFixtures.apply(to: session.livePeople, options: options)
        if options.contains(.voiceRecorderFixture) {
            session.usesOwnLibrary = true
            session.developer.enrollment.prepareReadingUITestFixture()
            stage.initialTab = .people
        }
        if options.contains(.devFixture) {
            session.developer.prepareUITestFixture(options: options)
            session.usesOwnLibrary = true
            stage.initialTab = .conversations
        }
        if options.developerLiveRoot != nil {
            session.libraryDateFilter = MeminaTalkDateFilter()
            session.usesOwnLibrary = true
            stage.initialTab = .conversations
        }
        if options.contains(.ownLibrary) {
            // An empty own library with no server paired, as on a first install.
            session.usesOwnLibrary = true
        }
        seedPeople(session, stage: &stage, options: options)
        seedMerge(session, stage: &stage, options: options)
        seedTranscripts(session, options: options)
        if options.contains(.chatReplyFixture),
           let talk = session.livePeople.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
            session.assistantChat.prepareReplyFixture(talk: talk, people: session.livePeople.visiblePeople,
                                                      waiting: options.contains(.agentHeldRequest))
        } else if options.contains(.chatWelcomeFixture) {
            var profile = session.account.profile
            profile.firstName = "Sam"
            _ = session.account.save(profile)
            session.assistantChat.prepareReviewFixture(people: session.livePeople.visiblePeople, welcome: true)
        } else if options.contains(.chatReviewFixture) {
            session.assistantChat.prepareReviewFixture(people: session.livePeople.visiblePeople)
        } else if options.contains(.chatHistoryFixture) {
            let directory = URL.applicationSupportDirectory.appendingPathComponent("MeminaChatUITests")
            if options.contains(.resetChatHistoryFixture) { try? FileManager.default.removeItem(at: directory) }
            session.assistantChat.configureStorage(directory: directory, demo: true)
            if options.contains(.chatThreadsFixture),
               let talk = session.livePeople.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) {
                session.assistantChat.prepareConversationFixture(talk: talk, expiring: options.contains(.chatExpiringFixture))
            }
            if options.contains(.dayReviewFixture) {
                // Today's prepared review, as Home's former entry inserted it; it decodes when the Assistant opens.
                let today = Calendar.current.startOfDay(for: .now)
                let data = MeminaHomeDashboardSnapshot(talks: session.people.profileTalks, people: session.people.visiblePeople,
                    plans: session.people.profilePlans, filter: .init(range: today...today))
                if let review = MeminaDayReview.demoReading(data, plans: session.people.profilePlans) {
                    session.assistantChat.insertDayReview(review, preview: true)
                }
            }
        }
        if options.contains(.devSettings) {
            session.developer.errorMessage = "The server did not respond in time"
            session.usesOwnLibrary = false
            stage.initialTab = .more
        }
        if options.contains(.bandTakeFixture) { MeminaBandTakeFixture.shared.run(session) }
        if options.contains(.allDates) { session.libraryDateFilter = MeminaTalkDateFilter() }
        if let tab = options.value(after: .previewTab).flatMap(AppTab.init(rawValue:)) { stage.initialTab = tab }
    }

    /// Variants of the first sample talk for the Talks detail checks.
    private static func seedFirstTalk(_ session: AppSession, options: MeminaLaunchOptions) {
        guard var talk = session.livePeople.profileTalks.first(where: { $0.id == MeminaTalkCardFixtures.firstID }) else { return }
        if options.contains(.talkGrouping), let voice = talk.voiceIDs.first {
            talk.transcript = [
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000001")!, offset: 0,
                      text: "Let's keep the release focused"),
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000002")!, offset: 185,
                      text: "The checklist can wait until tomorrow\nKeep the original wording"),
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000003")!, offset: 205, voiceID: voice,
                      text: "I will bring the research notes"),
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000004")!, offset: 485, voiceID: voice,
                      text: "We can review them after lunch"),
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000005")!, offset: 510,
                      text: "That works for me"),
                .init(id: UUID(uuidString: "B5000000-0000-0000-0000-000000000006")!, offset: 540, voiceID: voice,
                      text: "I will send the agenda")
            ]
            talk.analysis = nil; talk.analysisIsCurrent = false
            talk.summary = ""; talk.summaryDetails = nil
            session.livePeople.saveProfileTalk(talk)
        }
        if options.contains(.talkPending) {
            talk.summary = ""; talk.summaryDetails = nil
            talk.summaryStatus = "pending"
            talk.analysisStatus = talk.summaryStatus; talk.analysisIsCurrent = false
            session.livePeople.saveProfileTalk(talk)
        }
        if options.contains(.summaryRewrite) {
            // The sample talk's summary is written again while it is open (placement 35): one sentence
            // is reworded and one added, after 8 seconds or the number of seconds after the flag.
            let delay = options.value(after: .summaryRewrite).flatMap(Double.init) ?? 8
            let id = talk.id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                guard var current = session.livePeople.profileTalks.first(where: { $0.id == id }) else { return }
                let recap = current.summaryDetails?.recap.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                var text = recap.isEmpty ? current.summary : recap
                if let word = text.range(of: #"\b[A-Za-z]{7,}\b"#, options: .regularExpression) { text.replaceSubrange(word, with: "quickly") }
                current.summary = text + " The review moved to Monday."
                current.summaryDetails = nil
                session.livePeople.saveProfileTalk(current)
            }
        }
        if options.contains(.analysisArrives) {
            // The analysed sample talk first shows up waiting for its analysis at the top of today,
            // after the example library has settled, and its analysis arrives three seconds later
            // (or after the number of seconds that follows the flag).
            let analysed = talk
            let delay = options.value(after: .analysisArrives).flatMap(Double.init) ?? 3
            var waiting = talk
            waiting.summary = ""; waiting.summaryDetails = nil
            waiting.summaryStatus = "pending"
            waiting.analysisStatus = waiting.summaryStatus; waiting.analysisIsCurrent = false
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                let start = Date.now.addingTimeInterval(-60)
                waiting.startedAt = start
                session.livePeople.saveProfileTalk(waiting)
                // Halfway, the summary is done and only the details remain, as the server reports them.
                try? await Task.sleep(for: .seconds(delay / 2))
                waiting.summaryStatus = "completed"; waiting.summary = analysed.summary
                waiting.summaryDetails = analysed.summaryDetails
                session.livePeople.saveProfileTalk(waiting)
                try? await Task.sleep(for: .seconds(delay / 2))
                var arrived = analysed
                arrived.startedAt = start
                session.livePeople.saveProfileTalk(arrived)
            }
        }
        if options.contains(.talkAudio), let source = Bundle.main.url(forResource: "voices-narrator", withExtension: "m4a") {
            let name = "memina-detail-preview-audio.m4a"
            let url = AudioService.recordingURL(filename: name)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.copyItem(at: source, to: url) }
            talk.audioFilename = name
            session.livePeople.saveProfileTalk(talk)
        }
    }

    private static func seedPeople(_ session: AppSession, stage: inout MeminaCanvasStage, options: MeminaLaunchOptions) {
        if options.contains(.personMetricsStress), let person = session.livePeople.people.first,
           let sample = session.livePeople.talks(for: person).first {
            let now = Date.now
            let talks = (0..<9_999).map { index in
                var talk = sample
                talk.id = UUID()
                talk.startedAt = now.addingTimeInterval(-Double(index + 1) * 60)
                talk.duration = 23 * 3600 + 59 * 60
                talk.transcript = []; talk.analysis = nil; talk.analysisIsCurrent = false
                return talk
            }
            session.livePeople.replaceExamples(with: .init(people: [person], voices: [], talks: talks, plans: []))
            stage.initialTab = .people
        }
        if options.contains(.personWorkspaceFixture), let person = session.livePeople.people.first,
           let talk = session.livePeople.talks(for: person).first {
            let now = MeminaTestClock.fixtureNow()
            let plans = ["Prototype review", "Plan the next release", "Coffee and research notes", "Review next week"].enumerated().map { index, title in
                ProfilePlan(kind: .meeting, personIDs: [person.id], title: title,
                            date: now.addingTimeInterval(index == 3 ? 8 * 86400 : Double(index + 1) * 3600),
                            isConfirmed: true, sourceTalkID: talk.id)
            }
            let otherPlans: [ProfilePlan] = [
                .init(kind: .task, personIDs: [], title: "Send the prototype notes", date: now.addingTimeInterval(-3600),
                      isConfirmed: true, sourceTalkID: talk.id, requestedByPersonID: person.id),
                .init(kind: .task, personIDs: [], title: "Prepare the review checklist", isConfirmed: true, sourceTalkID: talk.id),
                .init(kind: .meeting, personIDs: [person.id], title: "Yesterday's prototype review",
                      date: now.addingTimeInterval(-86400), isConfirmed: true, sourceTalkID: talk.id),
                .init(kind: .meeting, personIDs: [person.id], title: "Unscheduled catch-up", isConfirmed: true, sourceTalkID: talk.id),
                .init(kind: .task, personIDs: [person.id], title: "Finished notes", isDone: true, isConfirmed: true, sourceTalkID: talk.id),
                .init(kind: .task, personIDs: [person.id], title: "Unconfirmed follow-up", sourceTalkID: talk.id)
            ]
            let store = session.livePeople
            store.replaceExamples(with: .init(people: store.people, voices: store.newVoices, talks: store.profileTalks,
                                              plans: plans + otherPlans))
        }
        // A long list for Load more: `MEMINA_PEOPLE_COUNT` named people, none with talks.
        if let count = options.environment["MEMINA_PEOPLE_COUNT"].flatMap({ Int($0) }), count > 0 {
            let people = (1...min(count, 200)).map { number in
                let voice = UUID()
                return PersonProfile(voiceProfileIDs: [voice], firstName: "Person", lastName: String(format: "%03d", number),
                                     avatar: AvatarRecipe(voiceID: voice))
            }
            session.livePeople.replaceExamples(with: .init(people: people, voices: [], talks: [], plans: []))
            stage.initialTab = .people
        }
        if options.contains(.personDeletionFixture) {
            // One person whose saved voice lives on a server: removing them needs the paired server.
            let store = session.livePeople
            store.replaceExamples(with: .init(people: [], voices: [], talks: [], plans: []))
            if let person = store.createEnrollmentPerson(firstName: "Alex", lastName: "Morgan") {
                store.attachEnrolledVoice(UUID(), to: person.id)
            }
            stage.initialTab = .people
        }
    }

    private static func seedMerge(_ session: AppSession, stage: inout MeminaCanvasStage, options: MeminaLaunchOptions) {
        if options.contains(.mergeUnknownVoice) {
            let id = UUID(uuidString: "D5000000-0000-0000-0000-000000000001")!
            let voice = UnassignedVoice(id: id, number: 1, languages: [], lastConversationAt: .now,
                                        avatar: AvatarRecipe(voiceID: id))
            session.livePeople.replaceExamples(with: .init(people: [], voices: [voice], talks: [], plans: []))
            stage.initialTab = .people
        }
        if options.contains(.mergeSavedDate), var talk = session.livePeople.profileTalks.first {
            let today = Calendar.current.startOfDay(for: .now)
            talk.startedAt = today.addingTimeInterval(-3_600)
            talk.isBookmarked = true
            session.livePeople.replaceExamples(with: .init(people: session.livePeople.people,
                voices: [], talks: [talk], plans: []))
            session.libraryDateFilter = MeminaTalkDateFilter(range: today...today)
            stage.initialTab = .conversations
            stage.savedTalksOnly = true
        }
    }

    private static func seedTranscripts(_ session: AppSession, options: MeminaLaunchOptions) {
        guard options.contains(.overlapFixture) else { return }
        // Two speakers talking at the same moment: the owner's line and another voice's line both start at 00:08.
        let other = UUID()
        let talk = ProfileTalk(title: "Simultaneous speech test", startedAt: .now,
            duration: 20, voiceIDs: [other], participantCount: 2,
            transcript: [
                ProfileTranscriptLine(offset: 8, voiceID: nil, text: "Let us check both voices",
                    endOffset: 10, overlap: true, overlapResolved: true),
                ProfileTranscriptLine(offset: 8, voiceID: other, text: "I am speaking at the same time",
                    endOffset: 10, speakerLabel: "Unknown 1", overlap: true, overlapResolved: true)
            ])
        session.livePeople.replaceExamples(with: .init(people: [], voices: [], talks: [talk], plans: []))
    }
}
/// A server answer for UI tests of the chat's failure states, written as `429` or `502 agent_refused`.
/// `MEMINA_TEST_AGENT_REPLY=stream` writes a scripted reply in steps, as a live one streams in;
/// `MEMINA_TEST_AGENT_USAGE="0.42 10"` stands for this month's spend and budget.
enum MeminaDebugAgentReply {
    private static var value: String? { ProcessInfo.processInfo.environment["MEMINA_TEST_AGENT_REPLY"] }
    static var streams: Bool { value == "stream" || chartKind != nil }
    /// `MEMINA_TEST_AGENT_REPLY=chart:week` streams the scripted reply with that chart, counted from the fixture.
    static var chartKind: MeminaChatChart.Kind? {
        guard let value, value.hasPrefix("chart:") else { return nil }
        return MeminaChatChart.Kind(rawValue: String(value.dropFirst(6)))
    }

    /// The chart Claude would choose for the fixture: topics split the week's talks in two, a day is the latest one's.
    static func chart(_ kind: MeminaChatChart.Kind, talks: [ProfileTalk], now: Date) -> PersonalAgentResponse.Chart {
        let week = talks.filter { $0.startedAt <= now && $0.startedAt > now.addingTimeInterval(-6 * 86_400) }
            .sorted { $0.startedAt < $1.startedAt }
        switch kind {
        case .topics:
            let half = (week.count + 1) / 2
            return .init(kind: kind.rawValue, day: nil, groups: [
                .init(name: "Work", talkIDs: week.prefix(half).map(\.id)),
                .init(name: "Plans", talkIDs: week.dropFirst(half).map(\.id))])
        case .day:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return .init(kind: kind.rawValue, day: week.last.map { formatter.string(from: $0.startedAt) }, groups: [])
        default:
            return .init(kind: kind.rawValue, day: nil, groups: [])
        }
    }
    static var usage: PersonalAgentUsage? {
        guard let value = ProcessInfo.processInfo.environment["MEMINA_TEST_AGENT_USAGE"] else { return nil }
        let parts = value.split(separator: " ").compactMap { Decimal(string: String($0), locale: Locale(identifier: "en_US_POSIX")) }
        return parts.count == 2 ? PersonalAgentUsage(usedUSD: parts[0], budgetUSD: parts[1]) : nil
    }
}

enum MeminaDebugAgentFailure {
    static var error: LocalAudioClientError? {
        guard let value = ProcessInfo.processInfo.environment["MEMINA_TEST_AGENT_FAILURE"] else { return nil }
        let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
        guard let status = parts.first.flatMap({ Int($0) }) else { return nil }
        return .http(status: status, detail: parts.count > 1 ? parts[1] : nil)
    }
}
#endif
