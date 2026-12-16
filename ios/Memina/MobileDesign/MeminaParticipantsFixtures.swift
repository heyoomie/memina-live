#if DEBUG
import Foundation

/// Isolated canvas fixtures; a normal app launch never selects these states.
enum MeminaParticipantsFixtures {
    static func apply(to store: PeopleStore, options: MeminaLaunchOptions) {
        guard options.contains(.participantsFixture), var talk = store.profileTalks.first,
              var person = store.people.first, let known = person.voiceProfileIDs.first else { return }
        talk.startedAt = .now
        person.firstName = "Alexandria Catherine"
        person.lastName = "Montgomery-Wellington"
        let unknown = UUID(), mixture = UUID()
        talk.voiceIDs = [known, unknown, mixture]
        talk.participantCount = 5
        talk.transcript = [
            .init(offset: 0, text: "Let us discuss the prototype"),
            .init(offset: 4, voiceID: known, text: "We can review the next step", identityStatus: "candidate"),
            .init(offset: 8, voiceID: unknown, text: "I will bring the notes"),
            .init(offset: 12, voiceID: mixture, text: "Two people speaking", overlap: true)
        ]
        if options.contains(.participantsEmpty) {
            talk.voiceIDs = []; talk.participantCount = 0; talk.transcript = []
        } else if options.contains(.participantsPaged) {
            talk.voiceIDs = (0..<24).map { _ in UUID() }
            talk.participantCount = 25
            talk.transcript = [.init(offset: 0, text: "Welcome everyone")]
                + talk.voiceIDs.enumerated().map { .init(offset: Double($0.offset + 1) * 5, voiceID: $0.element, text: "My contribution") }
        }
        store.replaceExamples(with: .init(people: [person], voices: [], talks: [talk], plans: []))
    }
}
#endif
