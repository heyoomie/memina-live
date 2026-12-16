#if DEBUG
import SwiftUI

/// Explicit fileless fixtures; never allowed to replace a persistent or developer store.
@MainActor enum PersonProfileFixtures {
    static func apply(person original: PersonProfile, store: PeopleStore, session: AppSession,
                      now: Date = MeminaTestClock.fixtureNow()) {
        let options = MeminaLaunchOptions.current
        guard options.contains(.personProfileFixture), session.isDesignCanvas,
              session.demoEnabled, !session.usesOwnLibrary, store === session.livePeople else { return }
        var person = original
        person.firstName = "Emma"; person.lastName = "Wilson"
        person.relationship = "Friend from university"
        person.details.company = "Studio North"
        person.details.role = "Product designer"
        person.isFavorite = false
        if options.contains(.personProfileEmpty) {
            person.lastConversationAt = nil
            store.replaceExamples(with: .init(people: [person], voices: [], talks: [], plans: []))
            return
        }
        var talks: [ProfileTalk] = []
        for index in 0..<18 {
            let title = index == 0 ? "A weekend in Lisbon" : "Catching up after work"
            let date = now.addingTimeInterval(-Double(index + 1) * 86_400)
            let quote = index == 1 ? "I’d like to make more time to sketch after work" : "I would love to find a few small galleries in Lisbon"
            let line = ProfileTranscriptLine(offset: 0, voiceID: person.voiceProfileIDs.first, text: quote)
            let summary = index == 1 ? "Emma wants to make more time to sketch after work."
                : "Emma is planning a long weekend in Lisbon and looking for small galleries to visit\n\nYou agreed to share a few recommendations"
            var talk = ProfileTalk(title: title, startedAt: date, duration: Double(720 + index * 30),
                                   voiceIDs: person.voiceProfileIDs, summary: summary, transcript: [line],
                                   isTranscriptExcerpt: true, summaryStatus: "completed")
            if index < 2 {
                let topic = index == 0 ? "long weekend in Lisbon" : "sketch after work"
                talk.summaryDetails = .init(topics: [.init(text: topic, source: [0], anchors: [])],
                    recap: summary, recapSources: [], complete: true, omittedUncertainSpeech: false)
            }
            if index == 0 {
                let job = UUID()
                let evidence = TalkEvidence(segmentID: line.id, start: line.offset, end: 5, quote: line.text)
                talk.serverJobID = job
                talk.analysis = TalkAnalysis(revision: MeminaDemoResults.revision, sourceJobID: job,
                    reviewState: "draft", experimental: true, omittedUncertainSpeech: false, points: [], events: [],
                    uncertainties: [.init(id: UUID(), text: "Which Lisbon galleries are you most excited to visit?",
                                          evidence: [evidence], reviewState: "draft")])
                talk.analysisStatus = "completed"
                talk.analysisIsCurrent = true
            }
            talks.append(talk)
        }
        let facts = MeminaPersonMemory.samples(person: person.id.uuidString)
        for day in [25, 40] {
            let lines = facts.enumerated().map { index, fact in
                let quote: String
                switch fact.key {
                case "birthday": quote = "My birthday is on " + fact.value
                case "favorite_flowers": quote = "My favorite flowers are " + fact.value
                default: quote = "I grew up in " + fact.value
                }
                return ProfileTranscriptLine(offset: Double(24 + index * 35), voiceID: person.voiceProfileIDs.first, text: quote)
            }
            talks.append(ProfileTalk(title: day == 25 ? "Planning a birthday dinner" : "A catch-up over coffee",
                startedAt: now.addingTimeInterval(-Double(day) * 86400), duration: 360,
                voiceIDs: person.voiceProfileIDs, summary: "Birthdays, favorite flowers and home",
                transcript: lines, isTranscriptExcerpt: true, summaryStatus: "completed"))
        }
        person.lastConversationAt = talks.first?.startedAt
        let plans = [
            ProfilePlan(kind: .task, personIDs: [person.id], title: "Share your Lisbon recommendations",
                        date: now.addingTimeInterval(86400), location: "Studio North", isConfirmed: true, sourceTalkID: talks.first?.id),
            ProfilePlan(kind: .meeting, personIDs: [person.id], title: "Coffee before the trip",
                        date: now.addingTimeInterval(172800), location: "Near the studio", isConfirmed: true, sourceTalkID: talks.first?.id),
            ProfilePlan(kind: .task, personIDs: [person.id], title: "Find the gallery address", isConfirmed: true, sourceTalkID: talks.first?.id),
            ProfilePlan(kind: .task, personIDs: [person.id], title: "Send the reading list", isConfirmed: true, sourceTalkID: talks.first?.id),
            ProfilePlan(kind: .meeting, personIDs: [person.id], title: "Review the Lisbon itinerary",
                        date: now.addingTimeInterval(24 * 60), location: "https://meet.google.com/abc-defg-hij", sourceTalkID: talks.first?.id),
            ProfilePlan(kind: .task, personIDs: [person.id], title: "Check gallery opening hours", sourceTalkID: talks.first?.id)
        ]
        store.replaceExamples(with: .init(people: [person], voices: [], talks: talks, plans: plans))
    }
    static func memorySources(person: PersonProfile, store: PeopleStore) -> [String: [MeminaMemorySource]] {
        guard MeminaLaunchOptions.current.contains(.personProfileFixture) else { return [:] }
        var result: [String: [MeminaMemorySource]] = [:]
        for fact in MeminaPersonMemory.samples(person: person.id.uuidString) {
            result[fact.key] = store.talks(for: person).flatMap { talk in
                talk.transcript.compactMap { line in
                    guard line.text.contains(fact.value) else { return nil }
                    return MeminaMemorySource(id: line.id.uuidString, talkId: talk.id.uuidString,
                        utteranceId: line.id.uuidString, occurredAt: ISO8601DateFormatter().string(from: talk.startedAt),
                        startSeconds: line.offset, endSeconds: line.offset + 7, quote: line.text)
                }
            }
        }
        return result
    }

}
/// Direct entry for isolated native previews; the regular People route is unchanged.
struct PersonProfilePreviewRoute: ViewModifier {
    let store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.meminaLaunchOptions) private var launchOptions
    @State private var personID: UUID?
    @State private var opened = false

    func body(content: Content) -> some View {
        content.navigationDestination(item: $personID) { id in
            if launchOptions.contains(.openProfilePlan), let plan = store.profilePlans.first {
                ProfilePlanDetailView(store: store, planID: plan.id)
            } else if launchOptions.contains(.openPersonDetails), let person = store.person(id) {
                MeminaPersonMemoryPage(person: person, store: store)
            } else {
                PersonProfileView(personID: id, store: store)
            }
        }.task {
            guard !opened, launchOptions.contains(.openPersonProfile),
                  launchOptions.contains(.personProfileFixture), session.isDesignCanvas,
                  session.demoEnabled, !session.usesOwnLibrary, store === session.livePeople else { return }
            opened = true
            if launchOptions.contains(.openProfilePlan) || launchOptions.contains(.openPersonDetails), let person = store.visiblePeople.first {
                PersonProfileFixtures.apply(person: person, store: store, session: session)
            }
            personID = store.visiblePeople.first?.id
        }
    }
}
#endif
