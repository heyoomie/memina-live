import SwiftUI

/// Local navigation targets. A name is linked only when it uniquely identifies an
/// existing record; a talk retains the server's exact two-part evidence reference.
struct MeminaChatResource: Identifiable {
    enum ID: Hashable { case talk(UUID), person(UUID) }
    /// A recording is a talk a claim names from the recent talks list, opened at its start.
    enum Target { case talk(PersonalAgentResponse.Source), recording(UUID, String), person(PersonProfile) }
    let target: Target
    var tintIndex = 0
    var id: ID {
        switch target {
        case .talk(let source): .talk(source.talkID)
        case .recording(let id, _): .talk(id)
        case .person(let person): .person(person.id)
        }
    }
    var title: String {
        switch target {
        case .talk(let source): source.talkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(memina: "Source talk") : source.talkTitle
        case .recording(_, let title): title
        case .person(let person): person.fullName
        }
    }
    var key: String {
        switch id { case .talk(let id): "talk-\(id)"; case .person(let id): "person-\(id)" }
    }
    var color: Color {
        T3LoginTheme.primary
    }

    /// A profile matched by name is a navigation link, not evidence for the answer.
    var isSource: Bool {
        switch target {
        case .talk, .recording: true
        case .person: false
        }
    }

    static func catalog(response: PersonalAgentResponse, people: [PersonProfile], talks: [ProfileTalk] = []) -> [Self] {
        catalog(sources: response.sources, recordings: recordings(in: response, talks: talks),
                mentioned: mentionedPeople(in: response.message, people: people))
    }

    /// Talks the claims cite from the recent talks list, still saved and named in the reply, in the order
    /// cited. A claim may rest on many talks; only those the text names become links.
    static func recordings(in response: PersonalAgentResponse, talks: [ProfileTalk]) -> [(UUID, String)] {
        let cited = (response.claims ?? []).flatMap { $0.talkIDs ?? [] }
        guard !cited.isEmpty else { return [] }
        let titles = Dictionary(talks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        return cited.compactMap { id in
            guard seen.insert(id).inserted, let title = titles[id],
                  !ranges(of: title, in: response.message).isEmpty else { return nil }
            return (id, title)
        }
    }

    /// Source talks first, then recordings, then mentioned people, each tinted by position.
    static func catalog(sources: [PersonalAgentResponse.Source], recordings: [(UUID, String)] = [],
                        mentioned: [PersonProfile]) -> [Self] {
        var seen = Set<UUID>()
        var result = sources.compactMap { source -> Self? in
            guard seen.insert(source.talkID).inserted else { return nil }
            return Self(target: .talk(source))
        }
        result += recordings.compactMap { id, title in seen.insert(id).inserted ? Self(target: .recording(id, title)) : nil }
        result += mentioned.map { Self(target: .person($0)) }
        for index in result.indices { result[index].tintIndex = index }
        return result
    }

    /// People whose unique full name appears in the text as a whole word. One regex per person.
    static func mentionedPeople(in text: String, people: [PersonProfile]) -> [PersonProfile] {
        let names = Dictionary(grouping: people, by: { $0.fullName.lowercased() })
        return people.filter { person in
            !person.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && names[person.fullName.lowercased()]?.count == 1
                && !ranges(of: person.fullName, in: text).isEmpty
        }
    }

    static func ranges(of name: String, in text: String) -> [NSRange] {
        guard !name.isEmpty else { return [] }
        let pattern = "(?<![\\p{L}\\p{N}_])" + NSRegularExpression.escapedPattern(for: name) + "(?![\\p{L}\\p{N}_])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }
}

/// Runs the name search once per reply and per set of names, not on every render.
/// The current profiles are looked up each time, so a new photo or avatar still shows.
@MainActor final class MeminaChatCatalogCache {
    private var mentions: [UUID: (names: Int, people: [UUID])] = [:]
    private(set) var searches = 0

    func catalog(response: PersonalAgentResponse, people: [PersonProfile], talks: [ProfileTalk] = []) -> [MeminaChatResource] {
        var hasher = Hasher()
        for person in people { hasher.combine(person.id); hasher.combine(person.fullName) }
        let names = hasher.finalize()
        let ids: [UUID]
        if let cached = mentions[response.clientRequestID], cached.names == names {
            ids = cached.people
        } else {
            searches += 1
            ids = MeminaChatResource.mentionedPeople(in: response.message, people: people).map(\.id)
            mentions[response.clientRequestID] = (names, ids)
        }
        let byID = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return MeminaChatResource.catalog(sources: response.sources,
            recordings: MeminaChatResource.recordings(in: response, talks: talks), mentioned: ids.compactMap { byID[$0] })
    }
}

struct MeminaChatResourceLabel: View {
    let resource: MeminaChatResource
    @ScaledMetric(relativeTo: .subheadline) private var glyphSize: CGFloat = 16

    var body: some View {
        HStack(spacing: 5) {
            switch resource.target {
            case .talk, .recording:
                MeminaInlineIcon("file-text", beside: .navigation)
            case .person(let person):
                PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: glyphSize)
            }
            Text(resource.title).meminaText(.navigation).meminaBalancedLines()
                .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(MeminaChatPillStyle(color: resource.color))
    }
}

/// The same visible pill is used in the reply and in its sources.
struct MeminaChatPillStyle: ViewModifier {
    let color: Color
    var emphasized = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)
        content
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(T3LoginTheme.control, in: shape)
            .overlay {
                shape.strokeBorder(emphasized ? T3LoginTheme.primary : T3LoginTheme.border)
            }
    }
}

struct MeminaChatResourceButton: View {
    enum Placement {
        case inline, firstSource, additionalSource

        var alignment: Alignment {
            switch self {
            case .inline: .center
            case .firstSource: .bottom
            case .additionalSource: .top
            }
        }
    }

    let resource: MeminaChatResource
    var prefix = "chat-resource"
    var placement: Placement = .inline
    let open: (MeminaChatResource) -> Void
    var body: some View {
        Button { open(resource) } label: {
            // Adjust only the empty space inside the hit target, never the pill.
            MeminaChatResourceLabel(resource: resource)
                .padding(.bottom, placement == .inline ? 0 : 6)
                .frame(minHeight: 44, alignment: placement.alignment)
                .contentShape(.rect)
        }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel(resource.title)
            .accessibilityHint(resource.isSource ? String(memina: "Open conversation") : String(memina: "Open person"))
            .accessibilityIdentifier("\(prefix)-\(resource.key)")
    }
}

/// Formatting leaves durable storage intact. Copy and speech use the complete
/// readable text. Explicit emphasis is supported without interpreting arbitrary URLs.
struct MeminaChatRichReply {
    struct Token: Identifiable {
        let id: Int
        let text: String
        let strong: Bool
        let hasSpace: Bool
        let resource: MeminaChatResource?
        let timecode: String?
        let end: Int
    }
    struct Block: Identifiable {
        let id: Int
        let heading: Bool
        let tokens: [Token]
    }
    let plainText: String
    let blocks: [Block]

    /// `continues` is true while the reply still streams in: a short first paragraph is already its heading,
    /// so it does not turn bold when the second one arrives.
    init(text: String, resources: [MeminaChatResource], continues: Bool = false) {
        var blocks: [Block] = []
        var plain = ""
        let paragraphs = text.components(separatedBy: "\n").filter { !$0.isEmpty }
        let emphasis = try! NSRegularExpression(pattern: "\\*\\*(.+?)\\*\\*")
        let words = try! NSRegularExpression(pattern: "\\S+")
        let timecodes = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}:])([0-9]{1,3}:[0-5][0-9](?::[0-5][0-9])?)(?![\p{L}\p{N}:])[.,;!?]?"#)
        let resourceNames = Dictionary(grouping: resources, by: { $0.title.lowercased() })
        for (index, paragraph) in paragraphs.enumerated() {
            let explicitHeading = paragraph.hasPrefix("# ") || paragraph.hasPrefix("## ") || paragraph.hasPrefix("### ")
            let raw = explicitHeading ? String(paragraph.drop(while: { $0 == "#" || $0 == " " })) : paragraph
            let matches = emphasis.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
            let string = NSMutableString(string: raw)
            var bold: [NSRange] = []
            var removed = 0
            for match in matches {
                bold.append(NSRange(location: match.range.location - removed, length: match.range(at: 1).length))
                removed += 4
            }
            for match in matches.reversed() { string.replaceCharacters(in: match.range, with: (raw as NSString).substring(with: match.range(at: 1))) }
            let content = string as String
            if !plain.isEmpty { plain += "\n\n" }
            let base = plain.count
            plain += content
            var mentions: [(NSRange, MeminaChatResource)] = []
            for resource in resources where resourceNames[resource.title.lowercased()]?.count == 1 {
                for range in MeminaChatResource.ranges(of: resource.title, in: content) { mentions.append((range, resource)) }
            }
            mentions.sort { $0.0.location == $1.0.location ? $0.0.length > $1.0.length : $0.0.location < $1.0.location }
            var accepted: [(NSRange, MeminaChatResource)] = []
            for mention in mentions where mention.0.location >= (accepted.last.map({ NSMaxRange($0.0) }) ?? 0) { accepted.append(mention) }
            var runs: [(range: NSRange, resource: MeminaChatResource?, timecode: String?)] = []
            func appendWords(in range: NSRange) {
                var cursor = range.location
                for match in timecodes.matches(in: content, range: range) {
                    let preceding = NSRange(location: cursor, length: match.range.location - cursor)
                    runs += words.matches(in: content, range: preceding).map { ($0.range, nil, nil) }
                    runs.append((match.range, nil, (content as NSString).substring(with: match.range(at: 1))))
                    cursor = NSMaxRange(match.range)
                }
                let trailing = NSRange(location: cursor, length: NSMaxRange(range) - cursor)
                runs += words.matches(in: content, range: trailing).map { ($0.range, nil, nil) }
            }
            var offset = 0
            for (range, resource) in accepted {
                appendWords(in: NSRange(location: offset, length: range.location - offset))
                runs.append((range, resource, nil)); offset = NSMaxRange(range)
            }
            appendWords(in: NSRange(location: offset, length: string.length - offset))
            let tokens = runs.enumerated().map { tokenIndex, run in
                let range = Range(run.0, in: content)!
                let previousEnd = tokenIndex == 0 ? 0 : NSMaxRange(runs[tokenIndex - 1].0)
                return Token(id: tokenIndex, text: String(content[range]),
                    strong: bold.contains { NSIntersectionRange($0, run.0).length > 0 },
                    hasSpace: run.0.location > previousEnd, resource: run.1, timecode: run.2,
                    end: base + content.distance(from: content.startIndex, to: range.upperBound))
            }
            blocks.append(Block(id: index, heading: explicitHeading || (index == 0 && (paragraphs.count > 1 || continues) && content.count <= 140), tokens: tokens))
        }
        plainText = plain; self.blocks = blocks
    }
}

private nonisolated struct MeminaChatWordGap: LayoutValueKey { static let defaultValue: CGFloat = 0 }
extension View {
    func chatWordGap(_ gap: CGFloat) -> some View { layoutValue(key: MeminaChatWordGap.self, value: gap) }
}

/// Real inline controls wrap as single units; ordinary words retain natural gaps.
/// Only a gap inside a row is applied, never at the start of a wrapped line.
struct MeminaChatTextFlow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 320, subviews: subviews).0
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (_, frames) = arrange(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (CGSize, [CGRect]) {
        let width = max(1, width)
        var frames: [CGRect] = [], row: [Int] = []
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        func finish() { for i in row { frames[i].origin.y = y + (height - frames[i].height) / 2 } }
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            let size = view.sizeThatFits(.init(width: min(width, ideal.width), height: nil))
            var gap = row.isEmpty ? 0 : view[MeminaChatWordGap.self]
            if !row.isEmpty && x + gap + size.width > width {
                finish(); y += height; x = 0; height = 0; row = []; gap = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x + gap, y: y), size: size)); row.append(frames.count - 1)
            x += gap + size.width; height = max(height, size.height)
        }
        finish()
        return (CGSize(width: width, height: y + height), frames)
    }
}
