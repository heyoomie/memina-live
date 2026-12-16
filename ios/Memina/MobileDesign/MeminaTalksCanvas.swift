import SwiftUI

/// Four sample talks with two example people, for the canvas session of previews and UI tests.
enum MeminaTalkCardFixtures {
    static let firstID = UUID(uuidString: "A4000000-0000-0000-0000-000000000001")!

    /// `now` follows the UI test clock (`-memina-fixed-now`) when it is set, so the first card
    /// never crosses midnight into yesterday.
    static func populate(_ store: PeopleStore, now: Date = MeminaTestClock.fixtureNow()) {
        let voice = UUID(uuidString: "A4000000-0000-0000-0000-000000000010")!
        let secondVoice = UUID(uuidString: "A4000000-0000-0000-0000-000000000011")!
        var exampleIDs: [UUID] = []
        if let alex = store.createEnrollmentPerson(firstName: "Alex", lastName: "Morgan") {
            store.attachEnrolledVoice(voice, to: alex.id)
            exampleIDs.append(alex.id)
        }
        if let maya = store.createEnrollmentPerson(firstName: "Maya", lastName: "Chen") {
            store.attachEnrolledVoice(secondVoice, to: maya.id)
            exampleIDs.append(maya.id)
        }
        store.markExamplePeople(exampleIDs)
        let start = now.addingTimeInterval(-1800)
        store.saveProfileTalk(ProfileTalk(id: firstID, title: "Planning the next release", startedAt: start,
            duration: 1440, voiceIDs: [voice], participantCount: 2,
            transcript: [.init(offset: 0, text: "We can review the new version on Thursday"),
                         .init(offset: 30, voiceID: voice, text: "I will bring the research notes",
                               identityStatus: "candidate", matchedVoiceProfileID: voice)],
            isTranscriptExcerpt: true))
        store.saveProfileTalk(ProfileTalk(id: UUID(uuidString: "A4000000-0000-0000-0000-000000000002")!,
            title: "Research questions for the next prototype and the upcoming team review",
            startedAt: start.addingTimeInterval(-3600), duration: 3780,
            voiceIDs: [voice, secondVoice], participantCount: 3,
            transcript: [.init(offset: 0, text: "Let's compare the questions first")], isTranscriptExcerpt: true))
        store.saveProfileTalk(ProfileTalk(id: UUID(uuidString: "A4000000-0000-0000-0000-000000000003")!,
            title: "A walk after work", startedAt: start.addingTimeInterval(-7200), duration: 480,
            voiceIDs: [secondVoice], participantCount: 2,
            transcript: [.init(offset: 0, text: "We can meet by the river")], isTranscriptExcerpt: true))
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: start) ?? start
        store.saveProfileTalk(ProfileTalk(id: UUID(uuidString: "A4000000-0000-0000-0000-000000000004")!,
            title: "Talk on \(ProfileCopy.date(yesterday, format: "MMM d"))", startedAt: yesterday, duration: 720,
            voiceIDs: [UUID(uuidString: "A4000000-0000-0000-0000-000000000012")!], participantCount: 2))
        for (index, original) in store.profileTalks.sorted(by: { $0.startedAt > $1.startedAt }).prefix(4).enumerated() {
            var talk = original
            var spoken = false
            if !MeminaLaunchOptions.current.contains(.talkMissingAudio),
               MeminaDemoTalkAudio.recordings.indices.contains(index) {
                let recording = MeminaDemoTalkAudio.recordings[index]
                if MeminaDemoTalkAudio.bundledURL(filename: recording.filename) != nil {
                    talk = recording.applying(to: original, voices: ["Alex": voice, "Maya": secondVoice])
                    spoken = true
                }
            }
            if index < 3 {
                if spoken {
                    MeminaDemoResults.apply(MeminaDemoTalkAudio.recordings[index].results, to: &talk)
                } else {
                    talk = withSampleAnalysis(talk, tasks: index == 0 ? 1 : 0, meetings: index == 0 ? 3 : 1)
                }
            }
            #if DEBUG
            if index == 0, MeminaLaunchOptions.current.contains(.talkUnknownSpeaker) {
                let unknown = UUID(uuidString: "A4000000-0000-0000-0000-000000000099")!
                talk.voiceIDs = [unknown]
                for line in talk.transcript.indices where talk.transcript[line].voiceID != nil {
                    talk.transcript[line].voiceID = unknown
                    talk.transcript[line].matchedVoiceProfileID = nil
                    talk.transcript[line].confirmedPersonID = nil
                    talk.transcript[line].identityStatus = "unknown"
                }
                // Like the server's recovered speech: the first unknown passage asks for a check.
                if let first = talk.transcript.firstIndex(where: { $0.voiceID == unknown }) {
                    talk.transcript[first].needsReview = true
                }
            }
            if index == 0, MeminaLaunchOptions.current.contains(.talkLongTranscript) {
                talk = longTranscript(talk, voice: voice)
            }
            #endif
            store.saveProfileTalk(talk)
        }
    }

    #if DEBUG
    /// Forty-five turns, so Full text needs a second page, and a summary that links the last one.
    static func longTranscript(_ original: ProfileTalk, voice: UUID) -> ProfileTalk {
        var talk = original
        talk.audioFilename = nil
        talk.duration = max(talk.duration, 1440)
        talk.transcript = (0..<45).map { (index: Int) -> ProfileTranscriptLine in
            let start = Double(index * 30)
            let text = index == 44 ? "Let's hold the release review on Thursday" : "Release planning turn \(index + 1)"
            var line = ProfileTranscriptLine(offset: start, text: text)
            line.endOffset = start + 20
            if !index.isMultiple(of: 2) {
                line.voiceID = voice
                line.identityStatus = "matched"
                line.matchedVoiceProfileID = voice
            }
            return line
        }
        let last = talk.transcript[44]
        let summary = "The release review was settled at the very end at 22:00"
        talk.summary = summary
        talk.summaryStatus = "completed"
        talk.summaryDetails = .init(topics: [.init(text: "Release review", source: [44],
            anchors: [.init(turn: 44, startMS: last.offset * 1000, label: "22:00", segmentID: last.id)])],
            recap: summary, recapSources: [], complete: true, omittedUncertainSpeech: false)
        // The sample results quoted the replaced turns, so they would no longer match their sources.
        talk.analysis = nil
        talk.analysisIsCurrent = false
        talk.isTranscriptExcerpt = false
        return talk
    }
    #endif

    /// Synthetic, source-linked data for the isolated canvas, never imported into the user's store.
    static func withSampleAnalysis(_ original: ProfileTalk, tasks: Int, meetings: Int,
                                   decision: (topic: String, title: String, quote: String, status: String)? = nil,
                                   copy: (task: String, meeting: String, summary: String)? = nil) -> ProfileTalk {
        var talk = original
        let job = UUID(), revision = "canvas-v1"
        let taskText = copy.map { [$0.task] } ?? (original.id == firstID
            ? ["I will prepare the release checklist", "I will share the research notes"]
            : ["I will collect the research questions before our team review"])
        let meetingText = copy.map { [$0.meeting] } ?? (original.id == firstID
            ? ["We could review the release on Thursday", "We could meet for a design review on Friday", "We could have a follow-up call next Monday"]
            : tasks > 0 ? ["We could meet with the team to review the research questions"]
            : ["We could meet by the river after work, but we still need to choose a time"])
        func evidence(_ text: String, voiceID: UUID? = nil) -> [TalkEvidence] {
            let offset = Double(talk.transcript.count * 30)
            let line = ProfileTranscriptLine(offset: offset, voiceID: voiceID, text: text,
                                             identityStatus: voiceID == nil ? nil : "confirmed")
            talk.transcript.append(line)
            return [.init(segmentID: line.id, start: offset, end: offset + 10, quote: text)]
        }
        let taskItems = (0..<tasks).map { index in
            let text = taskText[index % taskText.count], source = evidence(text)
            return TalkAnalysisTask(id: UUID(), sourceJobID: job, analysisRevision: revision,
                conversationStatus: "promised", title: text.replacingOccurrences(of: "I will ", with: "").prefix(1).uppercased() + text.replacingOccurrences(of: "I will ", with: "").dropFirst(), reviewState: "draft", actionText: text,
                actionEvidence: source, evidence: source, currentText: text, currentEvidence: source)
        }
        var meetingItems = (0..<meetings).map { index in
            let text = meetingText[index % meetingText.count], source = evidence(text)
            return TalkAnalysisEvent(id: UUID(), sourceJobID: job, analysisRevision: revision,
                kind: "meeting", conversationStatus: "proposed", title: text, reviewState: "draft", evidence: source)
        }
        let firstTalk = talk.id == firstID
        let summary: String
        var decisionTopic: (String, TalkEvidence)?
        if firstTalk {
            summary = "Focus the next release on a smaller, clearer experience\n\nPrepare the checklist and research notes before the review, then use the three proposed sessions to settle the remaining details"
            let quote = "Let's keep the first release focused on the core conversation flow"
            let source = evidence(quote, voiceID: original.transcript.first?.voiceID)
            if let passage = source.first { decisionTopic = ("Release scope", passage) }
            meetingItems.append(.init(id: UUID(), sourceJobID: job, analysisRevision: revision,
                kind: "decision", conversationStatus: "decided", title: "Keep the first release focused",
                reviewState: "draft", evidence: source))
        } else if let copy {
            summary = copy.summary
        } else if tasks > 0 {
            summary = "Compare the research questions before the team review\n\nBring the notes together and agree which prototype questions need another round of testing"
        } else {
            summary = "A short catch-up after work with a suggestion to meet by the river\n\nThe time is still open"
        }
        if let decision {
            let source = evidence(decision.quote, voiceID: original.transcript.first?.voiceID)
            if let passage = source.first { decisionTopic = (decision.topic, passage) }
            meetingItems.append(.init(id: UUID(), sourceJobID: job, analysisRevision: revision,
                kind: "decision", conversationStatus: decision.status, title: decision.title,
                reviewState: "draft", evidence: source))
        }
        talk.summary = summary
        talk.summaryStatus = "completed"
        var topics: [TalkSummaryDetails.Topic] = []
        if let firstLine = talk.transcript.first {
            topics.append(.init(text: "Next steps", source: [0],
                anchors: [.init(turn: 0, startMS: firstLine.offset * 1000, label: "00:00", segmentID: firstLine.id)]))
        }
        if let (name, source) = decisionTopic, let index = talk.transcript.firstIndex(where: { $0.id == source.segmentID }) {
            topics.append(.init(text: name, source: [index],
                anchors: [.init(turn: index, startMS: source.start * 1000, label: TalkVoicesContent.timestamp(source.start),
                                segmentID: source.segmentID)]))
        }
        talk.summaryDetails = .init(topics: topics, recap: summary, recapSources: [], complete: true, omittedUncertainSpeech: false)
        talk.serverJobID = job
        talk.analysis = TalkAnalysis(revision: revision, sourceJobID: job, reviewState: "draft", experimental: true,
            omittedUncertainSpeech: false, points: [],
            events: meetingItems, tasks: taskItems)
        talk.analysisStatus = "completed"
        talk.analysisIsCurrent = true
        return talk
    }
}

#if DEBUG
#Preview("Talks cards") { MeminaNavigationCanvas(initialTab: .conversations).id("talks-cards") }
#Preview("Compact cards") { MeminaNavigationCanvas(initialTab: .conversations, compact: true).id("talks-compact") }
#Preview("Large cards") { MeminaNavigationCanvas(initialTab: .conversations, largeText: true).id("talks-large") }
#Preview("Still cards") { MeminaNavigationCanvas(initialTab: .conversations, reducedMotion: true).id("talks-still") }
#Preview("Empty Talks") { MeminaNavigationCanvas(initialTab: .conversations, emptyTalks: true).id("talks-empty") }
#endif
