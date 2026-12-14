import SwiftUI

struct PersonProfileAbout: View {
    let person: PersonProfile
    let talks: [ProfileTalk]
    let memory: MeminaPersonMemory
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var hidden = false

    var body: some View {
        let recent = Array(talks.prefix(3))
        let facts = Array(memory.facts.lazy.filter {
            $0.mainVisible && ($0.openConflictCount ?? 0) == 0 && self.isPreference($0) && !self.clean($0.value).isEmpty
        }.prefix(2))
        if !hidden && (!recent.isEmpty || !facts.isEmpty) {
            VStack(alignment: .leading, spacing: 4) {
                heading
                VStack(alignment: .leading, spacing: 14) {
                    section("Recent talks", identifier: "profile-about-recent") {
                        let recaps = recaps(for: recent)
                        if recaps.isEmpty { empty("No summary yet") }
                        ForEach(recaps) { recap in
                            line(Text(recap.text))
                        }
                    }
                    section("What they like", identifier: "profile-about-likes") {
                        if facts.isEmpty { empty("No preferences saved yet") }
                        ForEach(facts) { fact in
                            line(Text(preference(for: fact)))
                        }
                    }
                    section("What to ask", identifier: "profile-about-question") {
                        let prompt = question(for: recent)
                        line(Text(highlighted(prompt, phrase: prompt)))
                            .accessibilityIdentifier("profile-about-prompt")
                    }
                }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-about")
            .transition(.opacity)
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            MeminaChatReplyAvatar()
            Text(memina: "Mi suggests")
                .meminaText(.rowTitle)
                .foregroundStyle(MeminaT3.muted)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button {
                withAnimation(reduceMotion ? nil : T3HomeMotion.transition) { hidden = true }
            } label: {
                MeminaCloseGlyph(size: 20)
                    .foregroundStyle(MeminaT3.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(Text(memina: "Hide Mi suggestion"))
            .accessibilityIdentifier("profile-about-close")
        }
    }

    private func section<Content: View>(_ title: LocalizedStringResource, identifier: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(memina: title)
                .meminaText(.section)
                .foregroundStyle(MeminaT3.text)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func empty(_ message: LocalizedStringResource) -> some View {
        MeminaEmptyCard(title: Text(memina: message))
    }

    private struct Recap: Identifiable {
        let id: UUID
        let text: AttributedString
    }

    private func recaps(for recent: [ProfileTalk]) -> [Recap] {
        var seen = Set<String>()
        let notes = recent.compactMap { talk -> Recap? in
            guard let recap = TalkCardContent.summaryPreview(for: talk), seen.insert(recap).inserted else { return nil }
            let topics = (talk.summaryDetails?.topics.map { clean($0.text) } ?? []) + [clean(talk.title)]
            var text = (try? AttributedString(markdown: recap, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(recap)
            text.link = nil
            var highlights = text.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }.map(\.range)
            if highlights.isEmpty,
               let range = topics.lazy.filter({ !$0.isEmpty }).compactMap({ text.range(of: $0, options: .caseInsensitive) }).first {
                highlights.append(range)
            }
            for range in highlights {
                text[range].inlinePresentationIntent = nil
                text[range].foregroundColor = MeminaT3.link
            }
            return Recap(id: talk.id, text: text)
        }
        return Array(notes.prefix(2))
    }

    private func question(for recent: [ProfileTalk]) -> String {
        guard let latest = recent.first else { return String(memina: "What have you been enjoying lately?") }
        for talk in recent {
            let questions = MeminaTalkContent(talk: talk).analysis?.uncertainties ?? []
            for question in questions where question.reviewState == "draft" {
                let text = clean(question.text)
                guard text.hasSuffix("?"), question.evidence.contains(where: { source in
                    talk.transcript.contains { line in
                        line.id == source.segmentID && line.text == source.quote
                            && abs(line.offset - source.start) < 0.03 && line.needsReview != true
                            && !TalkVoicesContent.isUnresolvedOverlap(line)
                    }
                }) else { continue }
                return text
            }
        }
        let title = clean(latest.title)
        return title.isEmpty ? String(memina: "Anything to pick up from our last talk?")
            : String(memina: "Anything to follow up on from “\(title)”?")
    }

    private func isPreference(_ fact: MeminaMemoryFact) -> Bool {
        let key = fact.key.lowercased()
        return key.hasPrefix("favorite_") || ["flowers", "hobby", "hobbies", "interest", "interests", "likes"].contains(key)
    }

    private func clean(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func preference(for fact: MeminaMemoryFact) -> AttributedString {
        let value = clean(fact.value)
        let text: String
        if let title = fact.customTitle, !clean(title).isEmpty {
            text = "\(fact.title) \(value)"
        } else {
            switch fact.key {
            case "favorite_flowers", "flowers": text = String(memina: "For flowers, \(person.firstName) prefers \(value).")
            default: text = "\(fact.title) \(value)"
            }
        }
        return highlighted(text, phrase: value)
    }

    private func highlighted(_ text: String, phrase: String) -> AttributedString {
        var sentence = AttributedString(text)
        if let range = sentence.range(of: phrase, options: .backwards) {
            sentence[range].foregroundColor = MeminaT3.link
        }
        return sentence
    }

    private func line(_ text: Text) -> some View {
        text.meminaText(.body).meminaBalancedLines()
            .foregroundStyle(MeminaT3.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
