import Foundation

/// Resolves model voice aliases for presentation without changing the saved model output.
/// Numbering mirrors server_bridge's first-seen source clusters, including overlaps.
struct TalkSpeakerNames {
    private struct Name {
        let value: String
        let suggested: Bool
    }
    private var names: [Int: Name] = [:]

    init(talk: ProfileTalk, people: [PersonProfile], owner: AccountProfile? = nil) {
        let content = TalkVoicesContent(talk: talk, people: people, owner: owner, includePortraits: false)
        var order: [String] = []
        var groups: [String: [ProfileTranscriptLine]] = [:]
        for line in content.lines {
            let key = line.sourceSpeakerID.map { "cluster:\($0)" } ?? "segment:\(line.id)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(line)
        }
        for (index, key) in order.enumerated() {
            guard let lines = groups[key], !lines.isEmpty,
                  lines.allSatisfy({ !TalkVoicesContent.isUnresolvedOverlap($0)
                      && ["candidate", "confirmed"].contains($0.identityStatus ?? "") }) else { continue }
            let voices = lines.compactMap { content.voice(for: $0) }
            guard voices.count == lines.count, Set(voices.map(\.id)).count == 1,
                  let voice = voices.first, voice.kind != .unknown else { continue }
            let name = voice.kind == .owner ? owner?.fullName ?? "" : voice.name
            guard !name.isEmpty else { continue }
            names[index + 1] = Name(value: name, suggested: voices.contains { $0.suggested })
        }
    }

    func display(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])(Голос|голос|Voice|voice)\s+([1-9][0-9]*)(?![\p{L}\p{N}_])"#) else { return text }
        let original = text as NSString
        let result = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: original.length)).reversed() {
            guard let number = Int(original.substring(with: match.range(at: 2))), let name = names[number] else { continue }
            let russian = original.substring(with: match.range(at: 1)).lowercased() == "голос"
            let qualifier = name.suggested ? (russian ? " (возможное совпадение)" : " (possible match)") : ""
            result.replaceCharacters(in: match.range, with: name.value + qualifier)
        }
        return result as String
    }
}
