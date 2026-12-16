import CryptoKit
import Foundation

/// Library size changes the length of the isolated history, never the density of one day.
enum MeminaDemoData {
    static let counts = [0, 4, 36, 240, 1200]
    static let titles = ["Empty", "Light", "Everyday", "Busy", "Full"]

    /// With the UI test clock (`-memina-fixed-now`) the history is generated as of the fixed instant
    /// and moved onto the day of `now`, so quiet days and times stay the same on every run date.
    static func make(level: Int, now: Date = .now, calendar: Calendar = .current,
                     fixed: Date? = MeminaTestClock.fixedNow) -> ProfileDemo.Content {
        guard let fixed else { return generate(level: level, now: now, calendar: calendar) }
        let days = MeminaTestClock.dayOffset(from: fixed, to: now, calendar: calendar)
        return shifted(generate(level: level, now: fixed, calendar: calendar), days: days, calendar: calendar)
    }

    /// Moves every date of a generated history by whole days.
    static func shifted(_ content: ProfileDemo.Content, days: Int, calendar: Calendar) -> ProfileDemo.Content {
        guard days != 0 else { return content }
        func move(_ date: Date) -> Date { MeminaTestClock.shift(date, days: days, calendar: calendar) }
        var content = content
        for index in content.talks.indices { content.talks[index].startedAt = move(content.talks[index].startedAt) }
        for index in content.plans.indices {
            content.plans[index].date = content.plans[index].date.map(move)
            content.plans[index].dismissedAt = content.plans[index].dismissedAt.map(move)
        }
        for index in content.people.indices {
            content.people[index].lastConversationAt = content.people[index].lastConversationAt.map(move)
        }
        for index in content.voices.indices {
            content.voices[index].lastConversationAt = move(content.voices[index].lastConversationAt)
        }
        return content
    }

    private static func generate(level: Int, now: Date, calendar: Calendar) -> ProfileDemo.Content {
        let target = counts[min(4, max(0, level - 1))]
        guard target > 0 else { return .init(people: [], voices: [], talks: [], plans: []) }
        var historyDays = max(14, target / 3 + 35)
        var history = ProfileDemo.make(now: now, calendar: calendar, historyDays: historyDays)
        // Extend history for calendars with more quiet days, retaining the selected library size.
        while history.talks.count < target {
            historyDays *= 2
            history = ProfileDemo.make(now: now, calendar: calendar, historyDays: historyDays)
        }
        var talks = Array(history.talks.prefix(target))
        let recordings = MeminaDemoTalkAudio.addRecentRecordings(to: &talks, people: history.people)
        // Use a historical sample for the debrief so all four spoken examples keep their audio.
        let debriefIndex = talks.indices.dropFirst(4).first
        // A sample library reads like an analysed one: each talk carries draft results drawn
        // from its own transcript.
        let plans = Dictionary(history.plans.compactMap { plan in plan.sourceTalkID.map { ($0, plan) } },
                               uniquingKeysWith: { first, _ in first })
        for index in talks.indices {
            let talk = talks[index]
            if recordings.contains(talk.id) {
                guard let recording = MeminaDemoTalkAudio.recordings.first(where: { $0.filename == talk.audioFilename })
                else { continue }
                MeminaDemoResults.apply(recording.results, to: &talks[index])
            } else if index == debriefIndex {
                MeminaDemoResults.applyPrototypeDebrief(to: &talks[index])
            } else {
                MeminaDemoResults.apply(MeminaDemoResults.history(plan: plans[talk.id]), to: &talks[index])
            }
        }
        var replaced = recordings
        if let debriefIndex { replaced.insert(talks[debriefIndex].id) }
        let talkIDs = Set(talks.map(\.id))
        let voiceIDs = Set(talks.flatMap(\.voiceIDs))
        let people = history.people.filter { !Set($0.voiceProfileIDs).isDisjoint(with: voiceIDs) }.map { original in
            var person = original
            let conversations = talks.filter { $0.includes(person) }
            let languages = Set(conversations.flatMap(\.languages))
            person.languages = ConversationLanguage.allCases.filter { languages.contains($0) }
            person.lastConversationAt = conversations.first?.startedAt
            return person
        }
        return .init(people: people, voices: history.voices.filter { voiceIDs.contains($0.id) }, talks: talks,
                     plans: history.plans.filter {
                         $0.sourceTalkID.map { talkIDs.contains($0) && !replaced.contains($0) } == true
                     })
    }
}

/// Draft results for sample talks. Every item quotes a line already in the talk's transcript,
/// so the library passes the same source check as results from the server.
enum MeminaDemoResults {
    nonisolated static let revision = "sample-v1"

    enum Item {
        case task(line: Int, title: String, status: String = "promised", baseImportance: Int? = nil)
        case meeting(line: Int, title: String, status: String = "proposed", when: String? = nil, location: String? = nil)
        case decision(line: Int, title: String, status: String = "decided")
    }

    /// Fictional transcript with distinct review states and source links for the Decisions cards.
    static func applyPrototypeDebrief(to talk: inout ProfileTalk) {
        let topics = [
            (name: "First test", title: "Run the first test without onboarding",
             quote: "Agreed, we'll skip onboarding in the first test so we can focus on how people find a saved conversation.",
             summary: "The first test will focus on finding a saved conversation, with onboarding left out.",
             status: "decided"),
            (name: "Feedback", title: "Capture where participants get stuck",
             quote: "Agreed. We'll note where each participant gets stuck and ask what they expected to happen.",
             summary: "The team agreed to record where participants get stuck and ask what they expected.",
             status: "decided"),
            (name: "Pilot group", title: "Start with the support team",
             quote: "Did we agree to start with the support team, or were we still waiting to hear who's free?",
             summary: "The support team came up as a possible pilot group. Their availability still needs checking.",
             status: "unclear")
        ]
        let spacing = min(20, talk.duration / 8)
        let voice = talk.voiceIDs.first
        let talkID = talk.id
        let transcript = topics.enumerated().map { index, topic in
            let start = spacing * Double(index + 1)
            let speaker = index == 1 ? nil : voice
            return ProfileTranscriptLine(id: stableID(talkID, -2 - index), offset: start, voiceID: speaker,
                text: topic.quote, endOffset: start + spacing * 0.8, identityStatus: speaker == nil ? nil : "matched")
        }
        talk.title = "Prototype test debrief"
        talk.transcript = transcript
        talk.languages = [.english]
        talk.summary = topics.map(\.summary).joined(separator: "\n\n")
        talk.summaryStatus = "completed"
        talk.summaryDetails = .init(topics: topics.enumerated().map { index, topic in
            let line = transcript[index]
            return .init(text: topic.name, source: [index],
                anchors: [.init(turn: index, startMS: line.offset * 1000,
                                label: TalkVoicesContent.timestamp(line.offset), segmentID: line.id)])
        }, recap: talk.summary, recapSources: topics.indices.map { [$0] },
           complete: true, omittedUncertainSpeech: false)
        apply(topics.enumerated().map { index, topic in
            .decision(line: index, title: topic.title, status: topic.status)
        }, to: &talk)
    }

    /// The plan a sample talk produced.
    static func history(plan: ProfilePlan?) -> [Item] {
        guard let plan else { return [] }
        switch plan.kind {
        case .task: return [.task(line: 1, title: plan.title)]
        case .meeting: return [.meeting(line: 1, title: plan.title, status: plan.isConfirmed ? "agreed" : "proposed")]
        case .legacyNote: return []
        }
    }

    static func apply(_ items: [Item], to talk: inout ProfileTalk) {
        let job = stableID(talk.id, -1)
        let transcript = talk.transcript, duration = talk.duration
        /// Lines with an unresolved overlap or no measured end cannot be a source.
        func source(_ index: Int) -> (text: String, evidence: [TalkEvidence])? {
            guard transcript.indices.contains(index) else { return nil }
            let line = transcript[index]
            guard let end = line.endOffset, end > line.offset, end <= duration,
                  line.overlap != true || line.overlapResolved == true else { return nil }
            return (line.text, [.init(segmentID: line.id, start: line.offset, end: end, quote: line.text)])
        }
        var tasks: [TalkAnalysisTask] = [], events: [TalkAnalysisEvent] = []
        var ratings: [TalkImportanceFacts.Rating] = []
        for (number, item) in items.enumerated() {
            let id = stableID(talk.id, number)
            switch item {
            case let .task(line, title, status, baseImportance):
                guard let found = source(line) else { continue }
                let (text, evidence) = found
                tasks.append(.init(id: id, sourceJobID: job, analysisRevision: revision, conversationStatus: status,
                    title: title, reviewState: "draft", actionText: text, actionEvidence: evidence,
                    evidence: evidence, currentText: text, currentEvidence: evidence))
                if let baseImportance, let quote = evidence.first {
                    ratings.append(.init(plan: id, base: baseImportance, line: quote.segmentID,
                                         quote: quote.quote, activity: "prepare", topic: title))
                }
            case let .meeting(line, title, status, when, location):
                guard let (quote, evidence) = source(line) else { continue }
                let spokenTime = when.flatMap { quote.contains($0) ? $0 : nil }
                let spokenPlace = location.flatMap { quote.contains($0) ? $0 : nil }
                var fields: [String: [TalkEvidence]] = [:]
                if spokenTime != nil { fields["when"] = evidence }
                if spokenPlace != nil { fields["location"] = evidence }
                events.append(.init(id: id, sourceJobID: job, analysisRevision: revision, kind: "meeting",
                    conversationStatus: status, title: title, reviewState: "draft", evidence: evidence,
                    fieldEvidence: fields.isEmpty ? nil : fields, whenText: spokenTime, locationText: spokenPlace))
            case let .decision(line, title, status):
                guard let evidence = source(line)?.evidence else { continue }
                events.append(.init(id: id, sourceJobID: job, analysisRevision: revision, kind: "decision",
                    conversationStatus: status, title: title, reviewState: "draft", evidence: evidence))
            }
        }
        talk.serverJobID = job
        talk.analysis = TalkAnalysis(revision: revision, sourceJobID: job, reviewState: "draft", experimental: true,
            omittedUncertainSpeech: false, points: [], events: events, tasks: tasks)
        if !ratings.isEmpty { talk.analysis?.importance = .init(version: 1, plans: ratings, signals: []) }
        talk.analysisStatus = "completed"
        talk.analysisIsCurrent = true
    }

    private static func stableID(_ talkID: UUID, _ number: Int) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("demo-result-v1:\(talkID):\(number)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x50
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
