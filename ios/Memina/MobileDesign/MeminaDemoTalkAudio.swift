import CryptoKit
import Foundation

/// Fictional spoken examples bundled with the app, separate from user recordings.
/// The local generator measures each spoken line and writes this manifest alongside the audio.
@MainActor
enum MeminaDemoTalkAudio {
    struct Recording: Decodable {
        struct Line: Decodable {
            let speaker: String
            let text: String
            let start: Double
            let end: Double
        }
        let key: String
        let title: String
        let filename: String
        let duration: Double
        let lines: [Line]

        func applying(to original: ProfileTalk, voices: [String: UUID]) -> ProfileTalk {
            var talk = original
            talk.title = title
            talk.duration = duration
            talk.audioFilename = filename
            talk.languages = [.english]
            talk.isTranscriptExcerpt = false
            talk.transcript = lines.enumerated().map { index, line in
                ProfileTranscriptLine(id: lineID(talkID: original.id, index: index), offset: line.start,
                    voiceID: voices[line.speaker], text: line.text, endOffset: line.end,
                    identityStatus: "matched")
            }
            var seen = Set<UUID>()
            talk.voiceIDs = talk.transcript.compactMap(\.voiceID).filter { seen.insert($0).inserted }
            talk.participantCount = talk.voiceIDs.count + 1
            let sections = summaryParagraphs
            talk.summary = sections.map(\.body)
                .joined(separator: "\n\n")
            // Replacing a generated example must not retain evidence for its previous story.
            talk.summaryDetails = .init(topics: sections.map { section in
                .init(text: section.title, source: section.sources, anchors: section.sources.compactMap { index in
                    guard talk.transcript.indices.contains(index) else { return nil }
                    let line = talk.transcript[index]
                    return .init(turn: index, startMS: line.offset * 1000,
                        label: TalkVoicesContent.timestamp(line.offset), segmentID: line.id)
                })
            }, recap: talk.summary,
                recapSources: sections.map(\.sources), complete: true, omittedUncertainSpeech: false)
            talk.summaryStatus = "completed"
            talk.analysis = nil
            talk.analysisIsCurrent = false
            talk.analysisStatus = nil
            talk.serverJobID = nil
            return talk
        }

        /// Results each spoken example would yield, pointing at its own lines.
        var results: [MeminaDemoResults.Item] {
            switch key {
            case "release": [
                .task(line: 2, title: "Prepare the release checklist", baseImportance: 4),
                .meeting(line: 4, title: "Release review on Thursday", when: "Thursday"),
                .meeting(line: 5, title: "Design review on Friday", when: "Friday"),
                .meeting(line: 6, title: "Follow-up call next Monday", when: "next Monday"),
                .decision(line: 7, title: "Keep the first release focused")
            ]
            case "research": [
                .meeting(line: 3, title: "Team review of the research questions")
            ]
            case "river": [
                .meeting(line: 2, title: "Walk by the river after work", when: "after work", location: "by the river")
            ]
            default: [
                .meeting(line: 2, title: "Coffee across from the library", status: "agreed", location: "across from the library")
            ]
            }
        }

        private var summaryParagraphs: [(title: String, body: String, sources: [Int])] {
            switch key {
            case "release": [
                ("Preparation",
                 "You committed to preparing the release checklist at \(time(2)). Alex said he would bring the research notes at \(time(1)) and share them at \(time(3)).", [1, 2, 3]),
                ("Review timing",
                 "You proposed Thursday for the release review at \(time(4)). Alex suggested meeting on Friday for a design review at \(time(5)). You proposed a follow-up call the following Monday at \(time(6)). The release review date remained open when Alex asked which day worked at \(time(9)).", [4, 5, 6, 9]),
                ("Release focus",
                 "Alex proposed focusing the first release on the core conversation flow at \(time(7)). You agreed with that scope at \(time(8)).", [7, 8])
            ]
            case "research": [
                ("Research questions",
                 "Alex suggested asking people to recall the last agreement they forgot after a conversation at \(time(1)). Maya volunteered to collect the research questions before the team review at \(time(2)).", [1, 2]),
                ("Prototype scope",
                 "You opened by suggesting that the team compare the questions first at \(time(0)). Alex explained at \(time(4)) that the comparison should come before committing to another prototype.", [0, 4]),
                ("Team review",
                 "You proposed reviewing the questions together at \(time(3)). Maya asked about timing at \(time(5)); you offered two in the afternoon at \(time(6)) and said the rest of the team still needed to confirm.", [3, 5, 6])
            ]
            case "river": [
                ("A walk after work",
                 "You suggested meeting by the river after work at \(time(2)). Maya confirmed that the time was still undecided at \(time(3)).", [2, 3]),
                ("When Maya leaves",
                 "At \(time(5)), Maya said she would finish around six and message you when she leaves.", [5])
            ]
            default: [
                ("Coffee before class",
                 "You asked about coffee before the lecture at \(time(0)), and Maya said there was half an hour. At \(time(2)), you suggested the café across from the library; Maya agreed and mentioned its quiet window table.", [0, 2]),
                ("Notes at the café",
                 "You suggested reviewing yesterday's notes at \(time(4)); Maya said at \(time(5)) that she had them on her phone and would bring up the diagrams.", [4, 5])
            ]
            }
        }

        private func time(_ index: Int) -> String {
            TalkVoicesContent.timestamp(lines[index].start)
        }

        private func lineID(talkID: UUID, index: Int) -> UUID {
            var bytes = Array(SHA256.hash(data: Data("demo-talk-v1:\(talkID):\(index)".utf8)).prefix(16))
            bytes[6] = (bytes[6] & 0x0f) | 0x50
            bytes[8] = (bytes[8] & 0x3f) | 0x80
            return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                               bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
        }
    }

    private struct Manifest: Decodable { let recordings: [Recording] }
    static let recordings: [Recording] = {
        guard let url = Bundle.main.url(forResource: "memina-demo-talks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return [] }
        return manifest.recordings
    }()

    /// Only an exact filename from the bundled manifest can resolve outside Recordings.
    static func bundledURL(filename: String) -> URL? {
        guard filename.hasPrefix("memina-demo-talk-"),
              recordings.contains(where: { $0.filename == filename }) else { return nil }
        return Bundle.main.url(forResource: (filename as NSString).deletingPathExtension, withExtension: "m4a")
    }

    /// Keep the selected library size and historical examples, with four playable recent cards.
    static func addRecentRecordings(to talks: inout [ProfileTalk], people: [PersonProfile]) -> Set<UUID> {
        let voices = Dictionary(uniqueKeysWithValues: ["Alex", "Maya"].compactMap { name -> (String, UUID)? in
            guard let voice = people.first(where: { $0.firstName == name })?.voiceProfileIDs.first else { return nil }
            return (name, voice)
        })
        guard voices.count == 2 else { return [] }
        var replaced = Set<UUID>()
        for (index, recording) in recordings.prefix(talks.count).enumerated() {
            guard bundledURL(filename: recording.filename) != nil else { continue }
            talks[index] = recording.applying(to: talks[index], voices: voices)
            replaced.insert(talks[index].id)
        }
        return replaced
    }
}
