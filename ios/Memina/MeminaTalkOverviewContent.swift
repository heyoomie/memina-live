import Foundation

/// Organizes the saved narrative and links only timestamps backed by exact source anchors.
/// Opening Overview never generates a summary or changes the saved conversation.
struct MeminaTalkOverviewContent {
    struct Source: Identifiable, Equatable {
        let id: UUID
        let time: Double
        let excerpt: String
    }
    struct Token: Identifiable {
        let id: Int
        let text: String
        let hasSpace: Bool
        let source: Source?
    }
    struct Paragraph: Identifiable {
        let id: Int
        let text: String
        let tokens: [Token]
    }
    struct Section: Identifiable {
        let id: Int
        let title: String?
        let points: [Paragraph]
        let sources: [Source]
    }
    let paragraphs: [Paragraph]
    let sections: [Section]
    let emptyMessage: String

    /// Hours have one or more digits ("1:02:03"), minutes always two ("00:04").
    /// Only labels produced for a validated source become links, so other numbers stay plain.
    private static let timestamps = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}:])\d+:\d{2}(?::\d{2})?(?![\p{L}\p{N}:])"#)
    private static let words = try! NSRegularExpression(pattern: #"\S+"#)

    static func narrative(for talk: ProfileTalk) -> String {
        let recap = talk.summaryDetails?.recap.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return recap.isEmpty ? talk.summary.trimmingCharacters(in: .whitespacesAndNewlines) : recap
    }

    /// Pending or failed rewrites still have a status in the list. Older saved recaps can lack a status.
    static func hasReadySummary(_ talk: ProfileTalk) -> Bool {
        (talk.summaryStatus == nil || talk.summaryStatus == "completed") && !narrative(for: talk).isEmpty
    }

    /// `names` resolves model voice aliases ("Voice 2") for display only; the saved recap is unchanged.
    init(talk: ProfileTalk, names: TalkSpeakerNames? = nil) {
        let saved = Self.narrative(for: talk)
        let text = names?.display(saved) ?? saved
        let details = talk.summaryDetails
        let lines = Dictionary(talk.transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let topics = (details?.topics ?? []).map { topic in
            var seen = Set<UUID>()
            let anchors = details?.validAnchors(for: topic, in: talk) ?? []
            let sources = anchors.compactMap { anchor -> Source? in
                guard let line = lines[anchor.segmentID], line.offset.isFinite,
                      line.offset >= 0, line.offset < talk.duration,
                      !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      seen.insert(line.id).inserted else { return nil }
                return Source(id: line.id, time: line.offset,
                              excerpt: line.text.split(whereSeparator: \.isWhitespace).prefix(3).joined(separator: " "))
            }
            return (title: names?.display(topic.text) ?? topic.text, turns: Set(topic.source), sources: sources)
        }
        var seen = Set<UUID>()
        let sources = topics.flatMap(\.sources).filter { seen.insert($0.id).inserted }
        let byTime = Dictionary(grouping: sources) { TalkVoicesContent.timestamp($0.time) }
        let reply = MeminaChatRichReply(text: text, resources: [])
        let paragraphs = reply.blocks.map { block in
            let body = block.tokens.map { ($0.hasSpace ? " " : "") + $0.text }.joined()
            return Self.paragraph(body, id: block.id, sourcesByTime: byTime)
        }
        self.paragraphs = paragraphs
        let recapTurns = details?.recapSources ?? []
        let canMatchTopics = details?.recap.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && recapTurns.count == paragraphs.count
        var nextPoint = 0
        sections = paragraphs.enumerated().compactMap { index, paragraph in
            let body = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            let turns = canMatchTopics ? Set(recapTurns[index]) : []
            let matches = turns.isEmpty ? [] : topics.filter { $0.turns == turns }
            let topic = matches.count == 1 ? matches.first : nil
            let heading = topic?.title.trimmingCharacters(in: .whitespacesAndNewlines)
            var points: [Paragraph] = []
            body.enumerateSubstrings(in: body.startIndex..., options: .bySentences) { sentence, _, _, _ in
                if let sentence { points.append(Self.paragraph(sentence, id: nextPoint + points.count, sourcesByTime: byTime)) }
            }
            if points.isEmpty { points = [Self.paragraph(body, id: nextPoint, sourcesByTime: byTime)] }
            nextPoint += points.count
            let inlineIDs = Set(points.flatMap(\.tokens).compactMap { $0.source?.id })
            let links = (topic?.sources ?? []).filter {
                !inlineIDs.contains($0.id) && byTime[TalkVoicesContent.timestamp($0.time)]?.count == 1
            }
            return Section(id: paragraph.id, title: heading, points: points, sources: links)
        }
        emptyMessage = switch talk.summaryStatus {
        case "queued", "pending", "processing": String(memina: "Preparing summary")
        case "failed": String(memina: "Couldn’t prepare summary")
        default: String(memina: "No summary yet")
        }
    }

    private static func paragraph(_ body: String, id: Int, sourcesByTime: [String: [Source]]) -> Paragraph {
        let timestamps = Self.timestamps, words = Self.words
        let string = body as NSString
        var runs: [(NSRange, Source?)] = []
        var offset = 0
        for match in timestamps.matches(in: body, range: NSRange(location: 0, length: string.length)) {
            let label = string.substring(with: match.range)
            // A rounded timestamp shared by several turns is ambiguous, so stays plain text.
            guard let matches = sourcesByTime[label], matches.count == 1 else { continue }
            runs += words.matches(in: body, range: NSRange(location: offset, length: match.range.location - offset))
                .map { ($0.range, nil) }
            runs.append((match.range, matches[0]))
            offset = NSMaxRange(match.range)
        }
        runs += words.matches(in: body, range: NSRange(location: offset, length: string.length - offset))
            .map { ($0.range, nil) }
        let tokens = runs.enumerated().map { index, run in
            Token(id: index, text: string.substring(with: run.0),
                  hasSpace: run.0.location > (index == 0 ? 0 : NSMaxRange(runs[index - 1].0)), source: run.1)
        }
        return Paragraph(id: id, text: body, tokens: tokens)
    }
}
