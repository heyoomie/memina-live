#if DEBUG
import Foundation

/// Opt-in, isolated Simulator material. Audio and segment endpoints are created
/// together by the local fixture script, never applied to a normal library.
enum MeminaTalkTimelineFixture {
    private struct Recording: Decodable {
        struct Line: Decodable { let speaker: Int; let start: Double; let end: Double; let text: String }
        let audioPath: String
        let duration: Double
        let lines: [Line]
    }
    private static var applied = Set<UUID>()
    static func apply(to store: PeopleStore, talkID: UUID) {
        let options = MeminaLaunchOptions.current
        guard options.contains(.talkCards), options.contains(.talkTimeline),
              !applied.contains(talkID),
              let path = options.environment["MEMINA_TALK_TIMELINE_FIXTURE"],
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let fixture = try? JSONDecoder().decode(Recording.self, from: data),
              var talk = store.profileTalks.first(where: { $0.id == talkID }) else { return }
        let source = URL(fileURLWithPath: fixture.audioPath)
        let filename = "memina-timeline-ui-fixture.wav"
        let destination = AudioService.recordingURL(filename: filename)
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: source, to: destination)
        } catch { return }
        let ids = (0..<3).map { UUID(uuidString: "C6000000-0000-0000-0000-00000000010\($0)")! }
        for (index, name) in ["Alex", "Maya", "Sam"].enumerated() {
            let person = store.people.first { $0.firstName == name }
                ?? store.createEnrollmentPerson(firstName: name, lastName: "")
            if let person { _ = store.attachEnrolledVoice(ids[index], to: person.id) }
        }
        talk.transcript = fixture.lines.enumerated().map { index, line in
            .init(id: UUID(uuidString: String(format: "C6000000-0000-0000-0000-%012d", index + 1))!,
                  offset: line.start, voiceID: line.speaker == 0 ? nil : ids[line.speaker - 1],
                  text: line.text, endOffset: line.end, identityStatus: "matched")
        }
        talk.duration = fixture.duration; talk.audioFilename = filename
        talk.voiceIDs = ids; talk.participantCount = 4; talk.isTranscriptExcerpt = false
        talk.analysis = nil; talk.analysisIsCurrent = false; talk.summary = ""; talk.summaryDetails = nil
        _ = store.saveProfileTalk(talk)
        applied.insert(talkID)
    }
}
#endif
