import Foundation
import Observation

/// Everything the talk detail derives from one saved talk version. It is rebuilt only when
/// the talk, people, owner or recording duration change, never by the playback clock.
struct MeminaTalkDetailContent {
    /// Inputs that change what the detail shows. Saved arrays share storage until they
    /// change, so comparing an unchanged key is cheap.
    struct Key: Equatable {
        let talk: ProfileTalk
        let people: [PersonProfile]
        let owner: AccountProfile
        let newVoices: [UnassignedVoice]
        let duration: Double
        /// The text inside is written in the app language, so a switch rebuilds it.
        var language = MeminaLanguage.shared.current
    }

    let talk: ProfileTalk
    let voices: TalkVoicesContent
    let timeline: MeminaTalkTimeline
    let overview: MeminaTalkOverviewContent
    let sections: [MeminaConversationSection]
    let stats: [String: MeminaTalkParticipantStats]
    private let voiceByLine: [UUID: Int]
    private let lineIndex: [UUID: Int]
    private let sectionIndex: [UUID: Int]
    /// Source clusters, so a passage's correction scope is a lookup rather than a scan.
    private let correctionGroups: [String: Set<UUID>]

    init(_ key: Key) {
        talk = key.talk
        let voices = TalkVoicesContent(talk: key.talk, people: key.people, owner: key.owner,
                                       newVoices: key.newVoices, includePortraits: false)
        self.voices = voices
        timeline = MeminaTalkTimeline(voices: voices, duration: key.duration)
        overview = MeminaTalkOverviewContent(talk: key.talk,
                                             names: TalkSpeakerNames(talk: key.talk, people: key.people, owner: key.owner))
        let sections = MeminaConversationSection.sections(for: key.talk, lines: voices.lines)
        self.sections = sections
        sectionIndex = Dictionary(sections.enumerated().flatMap { index, section in
            section.lines.map { ($0.id, index) }
        }, uniquingKeysWith: { first, _ in first })
        var byLine: [UUID: Int] = [:]
        for (index, voice) in voices.voices.enumerated() {
            for id in voice.lineIDs { byLine[id] = index }
        }
        voiceByLine = byLine
        lineIndex = Dictionary(voices.lines.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        correctionGroups = Dictionary(grouping: key.talk.transcript.filter { !TalkVoicesContent.isUnresolvedOverlap($0) },
                                      by: TalkSpeakerCorrection.key).mapValues { Set($0.map(\.id)) }
        stats = Dictionary(voices.voices.map { voice in
            (voice.id, MeminaTalkParticipantStats(voice: voice, lines: voices.lines, duration: key.talk.duration))
        }, uniquingKeysWith: { first, _ in first })
    }

    func voice(for line: ProfileTranscriptLine) -> TalkVoicesContent.Voice? {
        voiceByLine[line.id].map { voices.voices[$0] }
    }

    /// The palette slot shared by the waveform rails, speaker filters, Live bar and playback dot.
    func colorIndex(for line: ProfileTranscriptLine) -> Int? { voiceByLine[line.id] }

    func colorIndex(forVoice id: String) -> Int? { voices.voices.firstIndex { $0.id == id } }

    /// Position in the reading order, used to reveal the page that holds a source line.
    func index(of lineID: UUID) -> Int? { lineIndex[lineID] }

    func sectionIndex(containing lineID: UUID) -> Int? { sectionIndex[lineID] }

    /// The passages one transcript correction changes: the line's source cluster, never an overlap.
    func correctionSelection(for line: ProfileTranscriptLine) -> MeminaTalkParticipantSelection? {
        guard !TalkVoicesContent.isUnresolvedOverlap(line),
              let ids = correctionGroups[TalkSpeakerCorrection.key(for: line)] else { return nil }
        let voice = voice(for: line)
        return MeminaTalkParticipantSelection(id: voice?.id ?? "owner", name: voice?.name ?? String(memina: "Unknown speaker"), lineIDs: ids)
    }
}

/// What the Live list and playback pill need from the clock. Equal states do not redraw.
struct MeminaTalkLiveState: Equatable {
    var revealed: Range<Int> = 0..<0
    var active: Set<UUID> = []
    var anchor: UUID?
    var activeVoice: Int?
}

/// Holds the derived Live state so only its readers redraw while audio plays.
@Observable final class MeminaTalkLiveModel {
    private(set) var state = MeminaTalkLiveState()
    func update(_ next: MeminaTalkLiveState) {
        if next != state { state = next }
    }
}
