import SwiftUI

/// The model supplies the newest chats first. Expiration changes the lock, not the order.
struct MeminaChatHistoryEntry: Identifiable {
    let chat: MeminaChatModel.Conversation
    var id: UUID { chat.id }
    let closed: Bool
    let section: String?
    let timestampFormat: String

    var timestamp: String {
        chat.isLegacy ? "" : ProfileCopy.date(chat.updatedAt, format: timestampFormat)
    }

    static func rows(_ conversations: [MeminaChatModel.Conversation], now: Date, calendar: Calendar = .current) -> [Self] {
        // A continuation is visible in history once there is something to resume.
        let filtered = conversations.filter { !$0.exchanges.isEmpty || !$0.draft.isEmpty }
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let week = calendar.date(byAdding: .day, value: -7, to: today) ?? yesterday
        let showDates = filtered.contains { $0.isLegacy || $0.updatedAt < today }
        let todayLabel = String(memina: "Today")
        let yesterdayLabel = String(memina: "Yesterday")
        let weekLabel = String(memina: .init("Previous 7 days", table: "Assistant"))
        let earlierLabel = String(memina: .init("Earlier", table: "Assistant"))
        var previous: String?
        return filtered.map { chat in
            let section: String, format: String
            if chat.isLegacy || chat.updatedAt < week {
                section = earlierLabel
                format = calendar.isDate(chat.updatedAt, equalTo: now, toGranularity: .year) ? "MMM d" : "MMM d, yyyy"
            } else if chat.updatedAt < yesterday {
                section = weekLabel
                format = "MMM d"
            } else {
                section = chat.updatedAt < today ? yesterdayLabel : todayLabel
                format = "HH:mm"
            }
            defer { previous = section }
            return Self(chat: chat, closed: chat.isReadOnly(at: now),
                        section: showDates && section != previous ? section : nil, timestampFormat: format)
        }
    }

    var pendingDraft: MeminaChatModel.Exchange? {
        guard !closed else { return nil }
        return chat.exchanges.last { turn in
            turn.confirmation == .pending && turn.response?.mode == "draft" &&
                turn.response?.confirmationRequired == true && turn.response?.draft != nil
        }
    }

    /// Keep a stable topic from the opening exchange, even when later replies change the excerpt.
    var title: String {
        guard !chat.isLegacy, let turn = chat.exchanges.first(where: { $0.response != nil || $0.dayReview != nil })
            ?? chat.exchanges.first else { return chat.title }
        let question = Self.clean(turn.question)
        guard let response = turn.response else { return question }
        let recap = Self.recapPrompts.contains(question)
        let shortLabel = question.count <= 40 && !question.contains("?") && !Self.starters.contains(question)
        if shortLabel && !recap { return question }
        if let title = response.draft?.title.map(Self.clean), !title.isEmpty { return title }

        let sourceIDs = Set(response.sources.map(\.talkID) + (response.claims ?? []).flatMap { $0.talkIDs ?? [] })
        let source = sourceIDs.count == 1 ? response.sources.lazy.map { Self.clean($0.talkTitle) }.first { !$0.isEmpty } : nil
        if let source, recap || response.message.localizedCaseInsensitiveContains(source) { return source }
        if let plans = response.plans, plans.count == 1, !Self.clean(plans[0].title).isEmpty { return Self.clean(plans[0].title) }
        if let topic = Self.sharedPhrase(in: response) { return topic }
        if let source { return source }
        if let emphasis = response.message.firstMatch(of: /\*\*([^\n*]{3,48})\*\*/) {
            let topic = Self.clean(String(emphasis.1))
            if !topic.isEmpty { return topic.prefix(1).uppercased() + topic.dropFirst() }
        }
        return question
    }

    private static let recapPrompts = Set(MeminaAppLanguage.allCases.flatMap { language in
        [String(memina: "Summarize my latest talk", in: language),
         String(memina: .init("Summarize this talk", table: "Assistant"), in: language)]
    })
    private static let starters = Set(MeminaAppLanguage.allCases.flatMap { language in
        [String(memina: "Draft my next task", in: language), String(memina: "What needs my attention?", in: language)]
    })

    /// Prefer a short phrase supported by both the reply and a quoted passage. Bound the work per visible row.
    private static func sharedPhrase(in response: PersonalAgentResponse) -> String? {
        guard !response.sources.isEmpty else { return nil }
        func words(_ text: String) -> [String] {
            text.prefix(700).split(whereSeparator: \.isWhitespace).prefix(80)
                .map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
        }
        let original = words(response.message)
        let answer = original.map { $0.lowercased() }
        let indexes = Dictionary(grouping: answer.indices, by: { answer[$0] })
        let articles: Set<String> = ["the", "a", "an", "el", "la", "los", "las", "le", "les", "un", "une", "der", "die", "das", "o", "os", "as"]
        var best: Range<Int>?
        for source in response.sources.prefix(4) {
            let quote = words(source.quote.lowercased())
            for i in quote.indices where !articles.contains(quote[i]) {
                for j in indexes[quote[i]] ?? [] {
                    var count = 1
                    while count < 6, i + count < quote.count, j + count < answer.count,
                          quote[i + count] == answer[j + count] { count += 1 }
                    if count > (best?.count ?? 1), !articles.contains(answer[j + count - 1]) {
                        best = j..<(j + count)
                    }
                }
            }
        }
        guard let best else { return nil }
        let topic = original[best].joined(separator: " ")
        return topic.prefix(1).uppercased() + topic.dropFirst()
    }

    private static func clean(_ text: String) -> String {
        text.drop(while: { $0 == "#" || $0.isWhitespace })
            .replacingOccurrences(of: "**", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The short introductory heading belongs to the reply. Show the following text in the list.
    var latestReply: (heading: String?, body: String) {
        guard let last = chat.exchanges.last else { return (nil, "") }
        if let error = last.error { return (nil, error) }
        let text = last.response?.message ?? last.dayReview?.copyText ?? ""
        let lines = text.split(whereSeparator: \.isNewline)
        guard let first = lines.first else { return (nil, "") }
        let intro = Self.clean(String(first))
        let hasHeading = lines.count > 1 && (first.hasPrefix("#") || intro.count <= 140)
        let paragraphs = lines.dropFirst(hasHeading ? 1 : 0).filter {
            !$0.hasPrefix("# ") && !$0.hasPrefix("## ") && !$0.hasPrefix("### ")
        }.map { Self.clean(String($0)) }.filter { !$0.isEmpty }
        return (hasHeading ? intro : nil, paragraphs.joined(separator: "\n\n"))
    }

    func preview(people: [PersonProfile]) -> (String, String?, Color) {
        if !closed, !chat.draft.isEmpty { return (chat.draft, "pencil", MeminaT3.link) }
        if let draft = pendingDraft?.response?.draft {
            let linked = draft.personIDs.compactMap { id in people.first { $0.id == id } }
            guard !linked.isEmpty, linked.count == draft.personIDs.count else {
                return (String(memina: "Draft to review"), "pencil", MeminaT3.link)
            }
            let names = linked.map { person in
                linked.filter { $0.firstName == person.firstName }.count == 1 && !person.firstName.isEmpty
                    ? person.firstName : person.fullName
            }.formatted(.list(type: .and))
            return (String(memina: .init("Review draft for \(names)", table: "Assistant")), "pencil", MeminaT3.link)
        }
        guard let last = chat.exchanges.last else {
            return (String(memina: .init("Continue from this chat", table: "Assistant")), nil, T3LoginTheme.muted)
        }
        if let error = last.error { return (error, nil, T3LoginTheme.muted) }
        if last.confirmation == .saved { return (String(memina: "Saved"), "check", MeminaT3.success) }
        let reply = latestReply
        let text = reply.body.split(whereSeparator: \.isNewline).first.map(String.init) ?? reply.heading ?? last.question
        return (text, nil, T3LoginTheme.muted.opacity(0.88))
    }
}

struct MeminaChatHistoryView: View {
    var chat: MeminaChatModel
    let people: [PersonProfile]
    var onBack: () -> Void
    var onSelect: (UUID, UUID?) -> Void
    var onNew: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let rows = MeminaChatHistoryEntry.rows(chat.orderedConversations, now: .now)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                MeminaChatIconButton("chevron.left", bold: true, label: "Back to chat", identifier: "chat-history-back", action: onBack)
                Text("Chats").meminaText(.section).foregroundStyle(T3LoginTheme.text)
                Spacer(minLength: 0)
                MeminaChatIconButton("plus", bold: true, label: "New chat", identifier: "chat-history-new", action: onNew)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if rows.isEmpty {
                GeometryReader { viewport in
                    ScrollView {
                        MeminaMiEmptyState(title: String(memina: "No chats yet"),
                            message: String(memina: "Start a chat with Mi. You can return to it here."),
                            titleIdentifier: "chat-history-empty", actionTitle: String(memina: "Start a chat"),
                            action: onNew, artwork: .chat, artworkWidth: 132)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        MeminaPagedRows(rows, identifier: "chat-history-load-more") { entry in
                            VStack(alignment: .leading, spacing: 0) {
                                if let section = entry.section {
                                    Text(verbatim: section).meminaText(.caption)
                                        .foregroundStyle(T3LoginTheme.muted)
                                        .padding(.top, entry.id == rows.first?.id ? 8 : 18)
                                        .accessibilityAddTraits(.isHeader)
                                } else if entry.id != rows.first?.id {
                                    Rectangle().fill(T3LoginTheme.border).frame(height: 0.5).accessibilityHidden(true)
                                }
                                row(entry)
                            }
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 24)
                    .frame(maxWidth: 620).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("chat-history-list")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T3LoginTheme.background.ignoresSafeArea())
    }

    private func row(_ entry: MeminaChatHistoryEntry) -> some View {
        let conversation = entry.chat
        let timestamp = entry.timestamp
        let title = entry.title
        let replying = chat.isReplying(in: conversation.id)
        let (preview, icon, color) = entry.preview(people: people)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                 : AnyLayout(HStackLayout(spacing: 12))
        let reviewID = replying || !conversation.draft.isEmpty ? nil : entry.pendingDraft?.id
        let open = { onSelect(conversation.id, reviewID) }
        return Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                layout {
                    MeminaChatTitle(title: title, replying: replying).meminaText(.label)
                        .foregroundStyle(T3LoginTheme.text)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 5) {
                        if entry.closed { T3ChatIcon("lock", size: 13) }
                        if !timestamp.isEmpty { Text(verbatim: timestamp).meminaText(.caption).monospacedDigit() }
                    }
                    .foregroundStyle(T3LoginTheme.muted).fixedSize()
                }
                if replying {
                    HStack(spacing: 6) {
                        Circle().fill(T3LoginTheme.primary).frame(width: 6, height: 6)
                        Text("Replying").meminaText(.caption)
                    }
                    .foregroundStyle(MeminaT3.link).accessibilityIdentifier("chat-history-replying")
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        if let icon { MeminaInlineIcon(icon, beside: .caption) }
                        Text(verbatim: preview).meminaText(.caption)
                            .lineLimit(2).truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(color)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(replying ? "Mi is replying" : entry.closed ? "Read-only" : "Open for messages")
        .accessibilityHint([timestamp, preview].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("chat-history-row-\(conversation.id)")
        .contextMenu {
            Button(action: open) {
                Label {
                    Text(memina: .init("Open chat", table: "Assistant"))
                } icon: {
                    Image(systemName: "bubble.left")
                }
            }
            .accessibilityIdentifier("chat-preview-open")
        } preview: {
            MeminaChatHistoryPreview(entry: entry, replying: replying)
        }
    }
}

/// A read-only native context preview. Opening it never selects the chat or resumes a request.
private struct MeminaChatHistoryPreview: View {
    let entry: MeminaChatHistoryEntry
    let replying: Bool

    var body: some View {
        let reply = entry.latestReply
        VStack(alignment: .leading, spacing: 16) {
            if let last = entry.chat.exchanges.last {
                Text(verbatim: last.question)
                    .meminaText(.secondary).lineLimit(3)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(MeminaT3.raised, in: .rect(cornerRadius: MeminaMobileCorners.container))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 24)
                if replying || reply.heading != nil || !reply.body.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            MeminaChatReplyAvatar(width: 26)
                            Text(verbatim: replying ? String(memina: "Replying") : reply.heading ?? "Mi")
                                .meminaText(.label).lineLimit(2)
                        }
                        if !reply.body.isEmpty {
                            Text(verbatim: reply.body).meminaText(.secondary).lineLimit(6)
                        }
                    }
                }
            }
            if !entry.closed && !entry.chat.draft.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    MeminaInlineIcon("pencil", beside: .secondary)
                    Text(verbatim: entry.chat.draft).meminaText(.secondary).lineLimit(3)
                }
                .foregroundStyle(MeminaT3.link)
            }
        }
        .foregroundStyle(MeminaT3.text)
        .multilineTextAlignment(.leading)
        .padding(18)
        .frame(width: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(MeminaT3.surface)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat-history-preview")
    }
}
