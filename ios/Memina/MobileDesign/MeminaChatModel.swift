import Foundation
import Observation

@MainActor @Observable
final class MeminaChatModel {
    nonisolated static let activeInterval: TimeInterval = 3_600

    nonisolated struct Exchange: Identifiable, Codable, Sendable {
        let id: UUID
        let question: String
        let isPreview: Bool
        var createdAt: Date?
        var response: PersonalAgentResponse?
        var error: String?
        /// False when asking the same question again cannot help, such as a used up budget. Older history reads nil.
        var retryable: Bool?
        var confirmation: Confirmation = .pending
        var displayedMessage = ""
        var dayReview: MeminaDayReview?
        /// Whole seconds from asking to the full reply. Older history and examples read nil.
        var answerSeconds: Int?
        init(question: String, isPreview: Bool, createdAt: Date? = nil) {
            id = UUID(); self.question = question; self.isPreview = isPreview; self.createdAt = createdAt
        }

        private static func questionKey(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: .punctuationCharacters).lowercased()
        }

        // Saved replies can contain the old starter prompts in a previous app language.
        private static let starterKeys = Set(MeminaAppLanguage.allCases.flatMap { language in
            [String(memina: "What needs my attention?", in: language),
             String(memina: "Summarize my latest talk", in: language),
             String(memina: "Draft my next task", in: language)].map(questionKey)
        })

        @MainActor func suggestedQuestions(sources: [MeminaChatResource]) -> [String] {
            guard let response, response.mode == "answer", response.draft == nil, !response.confirmationRequired else { return [] }
            var seen = Self.starterKeys
            seen.insert(Self.questionKey(question))
            let questions = (response.followUps ?? []).compactMap { suggestion -> String? in
                let key = Self.questionKey(suggestion)
                guard !key.isEmpty, seen.insert(key).inserted else { return nil }
                return suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Respect explicit endings. For older answers, use only an unambiguous cited talk.
            guard questions.isEmpty, response.followUps?.isEmpty != true,
                  sources.count == 1, let source = sources.first, source.isSource,
                  !source.title.isEmpty, source.title != String(memina: "Source talk") else { return questions }
            let next = Self.openItemsQuestion(source.title)
            return seen.contains(Self.questionKey(next)) ? [] : [next]
        }

        static func openItemsQuestion(_ title: String) -> String {
            String(memina: .init("What’s still open from “\(title)”?", table: "Assistant"))
        }
    }
    nonisolated struct Conversation: Identifiable, Codable, Sendable {
        var id = UUID()
        var createdAt: Date
        var lastUserMessageAt: Date?
        var closedAt: Date?
        var isLegacy = false
        var draft = ""
        var exchanges: [Exchange] = []
        var focusedTalkID: UUID?
        var focusedMeetingID: UUID?
        var focusedPersonID: UUID?
        /// Set only after the user chooses to continue a closed chat.
        var continuedFromID: UUID?

        var title: String { isLegacy ? String(memina: "Earlier conversations") : exchanges.first?.question ?? String(memina: "New chat") }
        var updatedAt: Date { lastUserMessageAt ?? createdAt }
        var expiresAt: Date? { lastUserMessageAt?.addingTimeInterval(MeminaChatModel.activeInterval) }
        func isReadOnly(at date: Date) -> Bool {
            isLegacy || closedAt != nil || expiresAt.map { date >= $0 } == true
        }
    }
    nonisolated enum Confirmation: String, Codable, Sendable { case pending, saved, dismissed }
    private(set) var conversations: [Conversation] = []
    private(set) var selectedID: UUID?
    private(set) var exchanges: [Exchange] = []
    private(set) var pendingID: UUID?
    /// The conversation a pending reply belongs to. It keeps loading there while another chat is open.
    private(set) var pendingConversationID: UUID?
    private(set) var pendingStartedAt: Date?
    /// The reply so far while it streams in. Never saved: an interrupted reply says so instead.
    private(set) var partialReply = ""
    private(set) var focusedReviewID: UUID?
    private(set) var storageError: String?
    private(set) var isRestoringHistory = false
    private var newDraft = ""
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var requestTask: Task<Void, Never>?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    /// How long typing settles before a draft is written to disk.
    @ObservationIgnored var draftSaveDelay: Duration = .milliseconds(800)
    /// Same protection as the capture journal: readable while the app holds it open after unlock.
    nonisolated static let fileProtection: Data.WritingOptions = .completeFileProtectionUnlessOpen
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var preloadsHistory = false
    @ObservationIgnored private var historyLoad: Task<Void, Never>?
    @ObservationIgnored private var historyURL: URL?
    @ObservationIgnored private var protectsUnreadFile = false

    nonisolated private struct Snapshot: Codable, Sendable {
        var version = 2
        var conversations: [Conversation]
        var selectedID: UUID?
        var newDraft: String
    }
    nonisolated private struct LegacySnapshot: Codable { let version: Int; let exchanges: [Exchange] }
    nonisolated private struct Version: Decodable { let version: Int }
    nonisolated private enum OpenedHistory: Sendable {
        case legacy([Exchange], backup: Data)
        case current(Snapshot)
    }

    init(now: @escaping () -> Date = { .now }) { self.now = now }
    var selectedConversation: Conversation? { conversations.first { $0.id == selectedID } }
    var orderedConversations: [Conversation] { conversations.sorted { $0.updatedAt > $1.updatedAt } }
    var isReadOnly: Bool { selectedConversation?.isReadOnly(at: now()) == true }
    var currentDraft: String { selectedConversation?.draft ?? newDraft }
    var nextExpiration: Date? { conversations.filter { !$0.isReadOnly(at: now()) }.compactMap(\.expiresAt).min() }
    /// A paid reply is in flight somewhere. Only one runs at a time.
    var isLoading: Bool { pendingID != nil }
    /// The reply in flight belongs to the open conversation.
    var isReplyingHere: Bool { pendingID != nil && pendingConversationID == selectedID }
    var isReplyingElsewhere: Bool { pendingID != nil && pendingConversationID != selectedID }
    func isReplying(in conversationID: UUID) -> Bool { pendingID != nil && pendingConversationID == conversationID }
    var revision: String {
        "\(selectedID?.uuidString ?? "new")-\(exchanges.count)-\(pendingID?.uuidString ?? "idle")-\(exchanges.last?.response?.clientRequestID.uuidString ?? "")-\(focusedReviewID?.uuidString ?? "")"
    }

    func configureStorage(directory: URL, demo: Bool, development: Bool = false, preloadHistory: Bool = false) {
        self.directory = directory
        preloadsHistory = preloadHistory
        activateContext(demo: demo, development: development)
    }

    func activateContext(demo: Bool, development: Bool = false) {
        guard let directory else { return }
        let url = directory.appendingPathComponent(development ? "dev-history.json" : demo ? "demo-history.json" : "history.json")
        guard url != historyURL else { return }
        if pendingID != nil || storageError != nil { stop() } else { flushDraft() }
        historyLoad?.cancel()
        historyURL = url; protectsUnreadFile = false; storageError = nil
        exchanges = []; conversations = []; selectedID = nil; focusedReviewID = nil; newDraft = ""

        if preloadsHistory {
            isRestoringHistory = true
            historyLoad = Task(priority: .userInitiated) { [weak self] in
                let result = await Self.readHistoryInBackground(at: url)
                guard !Task.isCancelled else { return }
                self?.restoreHistory(result, at: url)
            }
        } else {
            restoreHistory(Result { try Self.readHistory(at: url) }, at: url)
        }
    }

    @concurrent nonisolated private static func readHistoryInBackground(at url: URL) async -> Result<OpenedHistory?, any Error> {
        Result {
            try Task.checkCancellation()
            return try readHistory(at: url)
        }
    }

    nonisolated private static func readHistory(at url: URL) throws -> OpenedHistory? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        switch try decoder.decode(Version.self, from: data).version {
        case 1:
            let old = try decoder.decode(LegacySnapshot.self, from: data)
            guard Set(old.exchanges.map(\.id)).count == old.exchanges.count else { throw CocoaError(.fileReadCorruptFile) }
            return .legacy(old.exchanges, backup: data)
        case 2:
            let snapshot = try decoder.decode(Snapshot.self, from: data)
            let ids = Set(snapshot.conversations.map(\.id))
            let exchangeIDs = snapshot.conversations.flatMap { $0.exchanges.map(\.id) }
            guard ids.count == snapshot.conversations.count, Set(exchangeIDs).count == exchangeIDs.count,
                  snapshot.selectedID.map(ids.contains) ?? true else { throw CocoaError(.fileReadCorruptFile) }
            return .current(snapshot)
        default:
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func restoreHistory(_ result: Result<OpenedHistory?, any Error>, at url: URL) {
        historyLoad = nil
        isRestoringHistory = false
        do {
            guard let history = try result.get() else { return }
            var needsSave = false
            switch history {
            case .legacy(let storedExchanges, let bytes):
                let backup = url.deletingPathExtension().appendingPathExtension("v1-backup.json")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try bytes.write(to: backup, options: [.withoutOverwriting, Self.fileProtection])
                }
                // V1 never recorded dates. Preserve it as a read-only archive rather than inventing recency.
                if !storedExchanges.isEmpty {
                    let archive = Conversation(createdAt: .distantPast, isLegacy: true, exchanges: storedExchanges)
                    conversations = [archive]; selectedID = archive.id
                }
                needsSave = true
            case .current(let snapshot):
                conversations = snapshot.conversations
                selectedID = snapshot.selectedID
                newDraft = snapshot.newDraft
            }
            for c in conversations.indices {
                for e in conversations[c].exchanges.indices where conversations[c].exchanges[e].response == nil && conversations[c].exchanges[e].dayReview == nil && conversations[c].exchanges[e].error == nil {
                    conversations[c].exchanges[e].error = String(memina: "Response interrupted")
                    needsSave = true
                }
            }
            exchanges = selectedConversation?.exchanges ?? []
            if closeExpiredConversations() { needsSave = true }
            if needsSave { persist() }
        } catch {
            // Never overwrite an unreadable/unsupported file, even after a new message.
            protectsUnreadFile = true
            conversations = []; exchanges = []; selectedID = nil
            storageError = String(memina: "Chat history could not be read\nNew messages are not saved\nYour original history is unchanged")
        }
    }
    private func persist() {
        draftSave?.cancel(); draftSave = nil
        if let index = conversations.firstIndex(where: { $0.id == selectedID }) { conversations[index].exchanges = exchanges }
        guard let historyURL, !protectsUnreadFile, !isRestoringHistory else { return }
        do {
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Snapshot(conversations: conversations, selectedID: selectedID, newDraft: newDraft))
                .write(to: historyURL, options: [.atomic, Self.fileProtection])
            storageError = nil
        } catch { storageError = String(memina: "Could not save chat history\nCheck available storage") }
    }
    /// Keeps the draft in memory on every keystroke and dictation update, and writes it
    /// once typing settles. Leaving the chat or the app writes it at once with flushDraft.
    func saveDraft(_ text: String) {
        guard !isRestoringHistory else { return }
        if let index = conversations.firstIndex(where: { $0.id == selectedID }) {
            guard conversations[index].draft != text else { return }
            conversations[index].draft = text
        } else {
            guard newDraft != text else { return }; newDraft = text
        }
        draftSave?.cancel()
        let delay = draftSaveDelay
        draftSave = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.persist()
        }
    }
    var hasUnsavedDraft: Bool { draftSave != nil }
    func flushDraft() {
        guard draftSave != nil else { return }
        persist()
    }
    func refreshExpiration() {
        if closeExpiredConversations() { persist() }
    }

    private func closeExpiredConversations() -> Bool {
        let date = now()
        var changed = false
        for index in conversations.indices {
            if conversations[index].closedAt == nil, let expiry = conversations[index].expiresAt, date >= expiry {
                conversations[index].closedAt = expiry; changed = true
            }
        }
        return changed
    }
    /// Switching chats never cancels a paid reply: it finishes into the conversation that asked for it.
    func selectConversation(_ id: UUID) {
        guard selectedID != id, conversations.contains(where: { $0.id == id }) else { return }
        storeOpenExchanges()
        selectedID = id; focusedReviewID = nil
        exchanges = selectedConversation?.exchanges ?? []
        refreshExpiration(); persist()
    }
    func newConversation() {
        storeOpenExchanges()
        selectedID = nil; exchanges = []; focusedReviewID = nil
        refreshExpiration(); persist()
    }
    var continuationSource: Conversation? {
        guard let id = selectedConversation?.continuedFromID else { return nil }
        return conversations.first { $0.id == id }
    }

    /// Keep the archive immutable. Re-entering an unfinished continuation resumes its draft.
    func continueArchive() {
        guard let source = selectedConversation, source.isReadOnly(at: now()), !source.isLegacy else { return }
        if let started = conversations.first(where: { $0.continuedFromID == source.id && !$0.isReadOnly(at: now()) }) {
            selectConversation(started.id)
            return
        }
        let conversation = Conversation(createdAt: now(), focusedTalkID: source.focusedTalkID,
            focusedMeetingID: source.focusedMeetingID, focusedPersonID: source.focusedPersonID, continuedFromID: source.id)
        conversations.append(conversation)
        selectConversation(conversation.id)
    }

    private func storeOpenExchanges() {
        if let index = conversations.firstIndex(where: { $0.id == selectedID }) { conversations[index].exchanges = exchanges }
    }
    /// Applies a change to an exchange wherever it lives: the open chat or one stored in history.
    @discardableResult
    private func update(_ id: UUID, in conversationID: UUID?, _ change: (inout Exchange) -> Void) -> Bool {
        if conversationID == selectedID, let index = exchanges.firstIndex(where: { $0.id == id }) {
            change(&exchanges[index]); return true
        }
        guard let c = conversations.firstIndex(where: { $0.id == conversationID }),
              let index = conversations[c].exchanges.firstIndex(where: { $0.id == id }) else { return false }
        change(&conversations[c].exchanges[index]); return true
    }
    private func ensureConversation(at date: Date, focusedTalkID: UUID? = nil, focusedMeetingID: UUID? = nil,
                                    focusedPersonID: UUID? = nil) {
        guard selectedID == nil else { return }
        let isFocused = focusedTalkID != nil || focusedPersonID != nil
        let conversation = Conversation(createdAt: date, draft: isFocused ? "" : newDraft,
                                        focusedTalkID: focusedTalkID, focusedMeetingID: focusedMeetingID,
                                        focusedPersonID: focusedPersonID)
        if !isFocused { newDraft = "" }
        conversations.append(conversation); selectedID = conversation.id
    }
    @discardableResult
    func insertDayReview(_ review: MeminaDayReview, preview: Bool) -> Bool {
        guard !isLoading else { return false }
        if let owner = conversations.first(where: { $0.exchanges.contains { $0.dayReview?.id == review.id } }),
           let existing = owner.exchanges.first(where: { $0.dayReview?.id == review.id }) {
            selectConversation(owner.id); focusedReviewID = existing.id; return true
        }
        if isReadOnly { newConversation() }
        ensureConversation(at: now())
        var exchange = Exchange(question: String(memina: "Review my day on \(ProfileCopy.date(review.date, format: "MMM d"))"), isPreview: preview, createdAt: now())
        exchange.dayReview = review
        exchanges.append(exchange); focusedReviewID = exchange.id
        if let index = conversations.firstIndex(where: { $0.id == selectedID }) { conversations[index].lastUserMessageAt = now() }
        persist(); return true
    }
    func focusDraft(_ id: UUID) -> Bool {
        guard !isReadOnly, let exchange = exchanges.first(where: { $0.id == id }),
              exchange.confirmation == .pending, exchange.response?.confirmationRequired == true,
              exchange.response?.draft != nil else { return false }
        focusedReviewID = id
        return true
    }
    func returnToLatest() { focusedReviewID = nil }

    @discardableResult
    func send(_ question: String, preview: Bool, focusedTalkID: UUID? = nil, focusedMeetingID: UUID? = nil,
              focusedPersonID: UUID? = nil,
              request: @escaping @MainActor (String) async throws -> PersonalAgentResponse) -> Bool {
        refreshExpiration()
        let clean = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFocused = focusedTalkID != nil || focusedPersonID != nil
        guard !isRestoringHistory, !isLoading, isFocused || !isReadOnly,
              !clean.isEmpty, clean.unicodeScalars.count <= 500 else { return false }
        let date = now()
        if isFocused {
            if let existing = orderedConversations.first(where: {
                $0.focusedTalkID == focusedTalkID && $0.focusedMeetingID == focusedMeetingID
                    && $0.focusedPersonID == focusedPersonID && !$0.isReadOnly(at: date)
            }) {
                selectConversation(existing.id)
            } else {
                newConversation()
            }
        }
        ensureConversation(at: date, focusedTalkID: focusedTalkID, focusedMeetingID: focusedMeetingID, focusedPersonID: focusedPersonID)
        focusedReviewID = nil
        exchanges.append(Exchange(question: clean, isPreview: preview, createdAt: date))
        if let index = conversations.firstIndex(where: { $0.id == selectedID }) {
            conversations[index].lastUserMessageAt = date; conversations[index].draft = ""
        }
        persist(); start(exchanges.count - 1, request: request)
        return true
    }
    func retry(_ id: UUID, request: @escaping @MainActor (String) async throws -> PersonalAgentResponse) {
        refreshExpiration()
        guard !isLoading, !isReadOnly, let index = exchanges.firstIndex(where: { $0.id == id }), exchanges[index].response == nil else { return }
        start(index, request: request)
    }
    private func start(_ index: Int, request: @escaping @MainActor (String) async throws -> PersonalAgentResponse) {
        let ticket = UUID(), id = exchanges[index].id, question = exchanges[index].question
        let owner = selectedID
        let startedAt = now()
        generation = ticket; pendingID = id; pendingConversationID = owner; pendingStartedAt = startedAt; partialReply = ""
        exchanges[index].error = nil; exchanges[index].retryable = nil; exchanges[index].displayedMessage = ""
        requestTask = Task { [weak self] in
            do {
                let response = try await request(question)
                try Task.checkCancellation()
                guard let self, self.generation == ticket else { return }
                guard !response.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PersonalAgentContextError.mismatchedResponse }
                // A returned answer remains durable even if the conversation expires or is closed while waiting.
                let seconds = max(1, Int(self.now().timeIntervalSince(startedAt).rounded()))
                self.update(id, in: owner) {
                    $0.response = response
                    $0.displayedMessage = response.message
                    $0.answerSeconds = seconds
                }
                self.persist()
            } catch {
                guard let self, self.generation == ticket else { return }
                self.update(id, in: owner) {
                    $0.error = Self.message(for: error)
                    $0.retryable = Self.allowsRetry(after: error)
                }
            }
            guard let self, self.generation == ticket else { return }
            self.pendingID = nil; self.pendingConversationID = nil; self.pendingStartedAt = nil; self.requestTask = nil
            self.partialReply = ""
            self.refreshExpiration(); self.persist()
        }
    }
    /// Shows the reply written so far, only while that same request is still the one in flight.
    func showPartial(_ text: String, for id: UUID?) {
        guard let id, pendingID == id, partialReply != text else { return }
        partialReply = text
    }
    /// The answered turns before this exchange in the open chat, at most three, so a follow-up keeps its context.
    /// Examples, day reviews and failed questions stay out.
    func history(before id: UUID?) -> [PersonalAgentTurn] {
        let owner = pendingConversationID ?? selectedID
        let current = conversations.first { $0.id == owner }
        let turns = owner == selectedID ? exchanges : current?.exchanges ?? []
        let earlier = turns.prefix { $0.id != id }
        let previous = current?.continuedFromID.flatMap { source in
            conversations.first { $0.id == source && !$0.isLegacy && $0.isReadOnly(at: now()) &&
                $0.focusedTalkID == current?.focusedTalkID && $0.focusedMeetingID == current?.focusedMeetingID &&
                $0.focusedPersonID == current?.focusedPersonID }
        }
        // Never carry preview data, actions or pending replies into a live request.
        let context = (previous?.exchanges ?? []) + Array(earlier)
        return Array(context.reversed().lazy.compactMap { exchange -> PersonalAgentTurn? in
            guard !exchange.isPreview, exchange.dayReview == nil, let response = exchange.response else { return nil }
            let answer = MeminaChatRichReply(text: response.message, resources: []).plainText
            func bounded(_ text: String, _ limit: Int) -> String {
                String(String.UnicodeScalarView(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(limit)))
            }
            let turn = PersonalAgentTurn(question: bounded(exchange.question, 500), answer: bounded(answer, 2000))
            return turn.question.isEmpty || turn.answer.isEmpty ? nil : turn
        }.prefix(3).reversed())
    }
    func stop() {
        generation = UUID(); requestTask?.cancel(); requestTask = nil
        if let id = pendingID {
            update(id, in: pendingConversationID) { if $0.response == nil { $0.error = String(memina: "Response stopped") } }
        }
        pendingID = nil; pendingConversationID = nil; pendingStartedAt = nil; partialReply = ""; persist()
    }
    func reset() { stop(); conversations.removeAll(); selectedID = nil; exchanges.removeAll(); newDraft = ""; persist() }
    func confirm(_ id: UUID, save: (PersonalAgentResponse) -> Bool) {
        refreshExpiration()
        defer { persist() }
        guard !isReadOnly, let index = exchanges.firstIndex(where: { $0.id == id }), exchanges[index].confirmation == .pending,
              let response = exchanges[index].response, response.mode == "draft", response.confirmationRequired, response.draft != nil else { return }
        if exchanges[index].isPreview || save(response) { exchanges[index].confirmation = .saved; exchanges[index].error = nil }
        else { exchanges[index].error = String(memina: "Could not save this draft because its details or sources changed") }
    }
    func dismissDraft(_ id: UUID) {
        refreshExpiration()
        defer { persist() }
        guard !isReadOnly, let index = exchanges.firstIndex(where: { $0.id == id }), exchanges[index].confirmation == .pending else { return }
        exchanges[index].confirmation = .dismissed; exchanges[index].error = nil
    }
    func waitForReply() async { await requestTask?.value }

    #if DEBUG
    /// Local examples for checking sources or stopping a pending turn without sending a question.
    func prepareReplyFixture(talk: ProfileTalk, people: [PersonProfile], waiting: Bool = false) {
        guard historyURL == nil, conversations.isEmpty else { return }
        let date = now()
        for (index, question) in ["Where should I start?", MeminaChatSample.questions[1]].enumerated() {
            let time = date.addingTimeInterval(-60 * Double(index + 1))
            var item = Exchange(question: question, isPreview: true, createdAt: time)
            if !waiting || index != 0 {
                guard let reply = try? MeminaChatSample.response(to: question, talk: talk, people: people) else { continue }
                item.response = reply
                item.displayedMessage = reply.message
                item.answerSeconds = 1
            }
            conversations.append(Conversation(createdAt: time, lastUserMessageAt: time, exchanges: [item]))
        }
        guard let first = conversations.first else { return }
        selectConversation(first.id)
        if waiting {
            pendingID = first.exchanges.first?.id
            pendingConversationID = first.id
            pendingStartedAt = date
        }
    }

    /// In-memory interactions only. No sent messages, stored history or plan writes.
    func prepareReviewFixture(people: [PersonProfile], welcome: Bool = false) {
        guard historyURL == nil, conversations.isEmpty else { return }
        let date = now()
        let ids = people.sorted { $0.fullName < $1.fullName }.prefix(2).map(\.id)
        func review(_ question: String, _ ago: TimeInterval, _ personIDs: [UUID]?, answer: String? = nil) -> Conversation {
            let time = date.addingTimeInterval(-ago)
            let draft = personIDs.map { ids in
                PersonalAgentResponse.Draft(operation: "create_task", planID: nil, expectedVersion: nil,
                    title: "Share the release checklist", date: nil, personIDs: ids, notes: "Include the latest research notes")
            }
            let excerpt = PersonalAgentResponse.Source(talkID: UUID(), talkTitle: "Release review",
                talkStartedAt: time.ISO8601Format(), lineID: UUID(), quote: "Let's review the checklist",
                speakerName: nil, identityStatus: "unknown")
            var item = Exchange(question: question, isPreview: true, createdAt: time)
            item.response = .init(clientRequestID: UUID(), mode: draft == nil ? "answer" : "draft",
                message: answer ?? (draft == nil ? "We discussed the checklist" : "Review the task before adding it to your plans"),
                claims: nil, sources: draft == nil && !welcome ? [excerpt] : [], plans: nil, metrics: [], draft: draft,
                confirmationRequired: draft != nil, usage: nil)
            item.displayedMessage = item.response?.message ?? ""
            return Conversation(createdAt: time, lastUserMessageAt: time, exchanges: [item])
        }
        let current = review(welcome ? "Release checklist" : "Prepare a task for the team", 60, ids)
        if welcome {
            conversations = [current,
                review("Next release", 7_200, nil, answer: "The team agreed to start the beta on Friday."),
                review("Research interview", 86_400, nil, answer: "Maya will share the interview notes."),
                review("Design review", 90_000, nil, answer: "We chose the shorter onboarding flow.")]
            refreshExpiration()
            return
        }
        conversations = [current, review("Check the old task", 120, ids + [UUID()]),
                         review("What did we discuss?", 7_200, nil)]
        selectConversation(current.id)
    }

    /// Only invoked by an explicit isolated UI-test launch, never by a real account.
    func prepareConversationFixture(talk: ProfileTalk, expiring: Bool) {
        guard conversations.isEmpty else { return }
        let date = now()
        var archivedExchange = Exchange(question: "Plan the next release", isPreview: true, createdAt: date.addingTimeInterval(-7_200))
        archivedExchange.response = try? MeminaChatSample.response(to: MeminaChatSample.questions[2], talk: talk)
        archivedExchange.displayedMessage = archivedExchange.response?.message ?? ""
        let archive = Conversation(createdAt: date.addingTimeInterval(-7_200), lastUserMessageAt: date.addingTimeInterval(-7_200), exchanges: [archivedExchange])
        var recentExchange = Exchange(question: "What needs my attention?", isPreview: true, createdAt: date.addingTimeInterval(-120))
        recentExchange.response = try? MeminaChatSample.response(to: MeminaChatSample.questions[0], talk: talk)
        recentExchange.displayedMessage = recentExchange.response?.message ?? ""
        let recent = Conversation(createdAt: date.addingTimeInterval(-120), lastUserMessageAt: date.addingTimeInterval(-120), exchanges: [recentExchange])
        conversations = [archive, recent]
        if expiring {
            var endingExchange = Exchange(question: "Wrapping up", isPreview: true, createdAt: date.addingTimeInterval(-3_575))
            endingExchange.response = recentExchange.response
            endingExchange.displayedMessage = recentExchange.displayedMessage
            let ending = Conversation(createdAt: date.addingTimeInterval(-3_575), lastUserMessageAt: date.addingTimeInterval(-3_575), exchanges: [endingExchange])
            conversations.append(ending); selectedID = ending.id; exchanges = ending.exchanges
        }
        refreshExpiration(); persist()
    }
    #endif

    /// What went wrong, in the app language. A 502 carries the server's reason, such as `agent_refused`.
    static func message(for error: Error) -> String {
        switch error {
        case is CancellationError: String(memina: "Response stopped")
        case PersonalAgentContextError.demoData: String(memina: "Sample data cannot be sent to the assistant")
        case PersonalAgentContextError.serverNotPaired:
            String(memina: "Connect to the server to ask the assistant\nSettings → Connections → Server connection")
        case PersonalAgentContextError.talkUnavailable: String(memina: "Talk unavailable")
        case PersonalAgentContextError.personUnavailable: String(memina: "Person unavailable")
        case PersonalAgentContextError.meetingUnavailable: String(memina: .init("Meeting unavailable", table: "Assistant"))
        case PersonalAgentContextError.emptyQuestion: String(memina: "Write a question of up to 500 characters")
        case PersonalAgentContextError.tooManyPeople, PersonalAgentContextError.tooManyPlans:
            String(memina: "There is too much context for this request\nTry a question about one talk")
        case PersonalAgentContextError.mismatchedResponse:
            String(memina: "The reply could not be checked against your data\nPlease try again")
        case LocalAudioClientError.http(let status, _) where status == 429:
            String(memina: "This month's assistant budget is used up\nIt resets on the 1st or can be raised on the server")
        case LocalAudioClientError.http(let status, _) where status == 503:
            String(memina: .init("The assistant needs an OpenAI API key\nAdd it on the server, then ask again", table: "Assistant"))
        case LocalAudioClientError.http(let status, _) where status == 401 || status == 403:
            String(memina: "Reconnect to the server to continue\nSettings → Connections → Server connection")
        case LocalAudioClientError.http(let status, let detail) where status == 502:
            switch detail {
            case "agent_refused": String(memina: .init("OpenAI declined this question\nTry asking it another way", table: "Assistant"))
            case "agent_invalid": String(memina: "The reply could not be checked against your data\nPlease try again")
            case "agent_incomplete": String(memina: "The reply was cut off\nPlease try again")
            case "agent_auth": String(memina: .init("OpenAI rejected the server’s API key\nCheck the key, then ask again", table: "Assistant"))
            case "agent_busy": String(memina: .init("OpenAI is busy right now\nTry again in a minute", table: "Assistant"))
            default: String(memina: .init("The server can’t reach OpenAI right now\nTry again in a moment", table: "Assistant"))
            }
        default: String(memina: "Could not reach the assistant\nCheck your connection and try again")
        }
    }

    /// Asking the same question again cannot get past a used up budget, a declined question or invalid input.
    static func allowsRetry(after error: Error) -> Bool {
        switch error {
        case PersonalAgentContextError.demoData, PersonalAgentContextError.emptyQuestion, PersonalAgentContextError.talkUnavailable,
             PersonalAgentContextError.meetingUnavailable, PersonalAgentContextError.personUnavailable,
             PersonalAgentContextError.tooManyPeople, PersonalAgentContextError.tooManyPlans: false
        case LocalAudioClientError.http(let status, let detail):
            !(status == 429 || status == 422 || status == 413 || status == 400 || (status == 502 && detail == "agent_refused"))
        default: true
        }
    }
}

/// Local scripted replies for isolated examples. Live requests always use the server.
enum MeminaChatSample {
    nonisolated static let questions = ["What needs my attention?", "Summarize my latest talk", "Draft my next task"]

    private static var checklistQuestion: String {
        String(memina: .init("What goes on the release checklist?", table: "Assistant"))
    }
    private static var timingQuestion: String {
        String(memina: .init("How do I confirm Thursday’s review?", table: "Assistant"))
    }
    private static var preparationQuestion: String {
        String(memina: .init("What should I bring to the review?", table: "Assistant"))
    }
    private static var recapQuestion: String {
        String(memina: .init("Summarize this talk", table: "Assistant"))
    }

    private enum Intent { case attention, summary, task, conversation, checklist, timing, preparation }
    private static func intent(for question: String, talk: ProfileTalk?) -> Intent {
        if question == recapQuestion { return .summary }
        if let talk, question == MeminaChatModel.Exchange.openItemsQuestion(talk.title) { return .attention }
        if talk == nil || talk?.id == MeminaTalkCardFixtures.firstID {
            if question == checklistQuestion { return .checklist }
            if question == timingQuestion { return .timing }
            if question == preparationQuestion { return .preparation }
        }
        let question = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if ["summari", "summary", "latest talk", "recap", "разговор", "перескаж", "выжимк", "resum", "résum", "zusammen"].contains(where: question.contains) { return .summary }
        if ["draft", "task", "задач", "черновик", "tarea", "aufgabe", "tâche", "tarefa"].contains(where: question.contains) { return .task }
        if ["attention", "focus", "next", "вниман", "важн", "дальше", "atenci", "atençã", "aufmerksam"].contains(where: question.contains) { return .attention }
        return .conversation
    }

    static func response(to question: String, talk: ProfileTalk?, plans: [ProfilePlan] = [], people: [PersonProfile] = []) throws -> PersonalAgentResponse {
        let topic = intent(for: question, talk: talk)
        let lines = talk?.transcript.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
        let promise = lines.first { $0.text.lowercased().contains("i will ") }
        let taskPlan = plans.first { $0.kind == .task && !$0.isDone && $0.dismissedAt == nil }
        let taskTitle = taskPlan?.title ?? talk?.analysis?.tasks?.first?.title
            ?? promise?.text.replacingOccurrences(of: "I will ", with: "").capitalized
            ?? talk.map { "Follow up on \($0.title)" } ?? "Prepare the release checklist"
        let knownRelease = talk?.id == MeminaTalkCardFixtures.firstID
        let sourceLines = Array((knownRelease ? lines.filter {
            $0.text == "I will prepare the release checklist" || $0.text == "We can review the new version on Thursday"
        } : lines).prefix(3))
        let sources: [PersonalAgentResponse.Source] = if let talk {
            sourceLines.map { line in
                .init(talkID: talk.id, talkTitle: talk.title, talkStartedAt: talk.startedAt.ISO8601Format(),
                    lineID: line.id, quote: line.text, speakerName: nil, identityStatus: "unknown")
            }
        } else { [] }
        let relatedPerson = talk.flatMap { talk in people.first(where: { talk.includes($0) }) }
        let talkReference = talk.map { "In \($0.title), the focus was a smaller, clearer experience built around the core conversation flow" }
            ?? "The team wants a smaller, clearer experience built around the core conversation flow"
        let personReference = relatedPerson.map { "\n\nYou can open \($0.fullName)’s profile for more context before following up" } ?? ""
        let recap = talk.map { $0.summary.trimmingCharacters(in: .whitespacesAndNewlines) }
        let message: String
        let draft: PersonalAgentResponse.Draft?
        switch topic {
        case .checklist:
            message = "A short release checklist\n\nCheck the core conversation flow from start to finish\n\nFlag anything in the research notes that could block the release\n\nConfirm the review time with the team. Thursday is still a suggestion"
            draft = nil
        case .timing:
            message = "A message you can send\n\n“Would Thursday work for our release review? What time suits everyone? I’ll bring the checklist and research notes.”"
            draft = nil
        case .preparation:
            message = "Bring the checklist and research notes\n\nMark any issues in the conversation flow that still need a decision. Have the relevant notes ready for each one"
            draft = nil
        case .attention:
            if knownRelease || talk == nil {
                message = "Start with the release checklist\n\nYour latest conversation left two concrete follow-ups: prepare the checklist and bring the research notes to the review\n\nThursday was suggested for the review, but the meeting is still unconfirmed\n\nI’d prepare the checklist first, then settle the review time with the team"
            } else if let taskPlan {
                message = "Start with \(taskPlan.title)\n\nIt is still open in your plans\n\nYour latest talk, \(talk?.title ?? ""), also gives you this context:\n\n\(recap?.isEmpty == false ? recap! : sourceLines.first?.text ?? "Review the next step before making a commitment")\n\nYou can review the original excerpts below before deciding what to do next"
            } else {
                message = "The next place to look is \(talk?.title ?? "your latest talk")\n\n\(recap?.isEmpty == false ? recap! : sourceLines.first?.text ?? "The conversation needs a review")\n\nReview the open follow-up and agree any missing timing before turning it into a confirmed plan"
            }
            draft = nil
        case .summary:
            if knownRelease || talk == nil {
                message = "A clearer focus for the next release\n\n\(talkReference)\n\n## Follow-ups\nPrepare the **release checklist** and bring the **research notes**\n\n## Timing\nA review on **Thursday** was suggested, rather than confirmed\n\nThe useful next step is to finish the checklist and agree the review time\(personReference)"
            } else {
                message = "Here’s the recap of \(talk?.title ?? "your latest talk")\n\n\(recap?.isEmpty == false ? recap! : sourceLines.map(\.text).joined(separator: "\n\n"))\n\nThe original excerpts are below if you want to check a detail or return to the conversation"
            }
            draft = nil
        case .task:
            message = "I’d make the next step \(taskTitle.prefix(1).lowercased() + taskTitle.dropFirst())\n\nKeep it focused on one outcome you can review\n\n\(knownRelease || talk == nil ? "Put together the remaining checks and bring the checklist to the release review" : recap?.isEmpty == false ? recap! : "Use the original conversation to check the details")\n\nI’ve prepared the draft below\nReview the title and details before adding it to your plans"
            draft = .init(operation: "create_task", planID: nil, expectedVersion: nil,
                title: taskTitle, date: nil, personIDs: [],
                notes: taskPlan?.notes ?? (knownRelease || talk == nil ? "Prepare the release checklist and review it before the next release" : recap ?? "Review the original conversation before confirming this task"))
        case .conversation:
            message = "Let’s take it one step at a time\n\n\(knownRelease || talk == nil ? "The release checklist is a good place to start, with the research notes ready for the team review" : "Your latest conversation, \(talk?.title ?? ""), is a good place to start\n\n\(recap ?? sourceLines.first?.text ?? "Review what was agreed and what is still open")")\n\nI can help you turn that into a clear next step, recap the conversation or prepare a task for you to review"
            draft = nil
        }
        let followUps: [String]
        if knownRelease || talk == nil {
            followUps = switch topic {
            case .attention, .summary: [checklistQuestion, timingQuestion]
            case .conversation: [checklistQuestion, preparationQuestion]
            case .checklist: [timingQuestion]
            case .preparation: [checklistQuestion]
            case .timing, .task: []
            }
        } else {
            followUps = switch topic {
            case .attention, .conversation: [recapQuestion]
            case .summary: talk.map { [MeminaChatModel.Exchange.openItemsQuestion($0.title)] } ?? []
            default: []
            }
        }
        return PersonalAgentResponse(clientRequestID: UUID(), mode: draft == nil ? "answer" : "draft",
            message: message, claims: nil, sources: sources, plans: nil, metrics: [], draft: draft,
            confirmationRequired: draft != nil, usage: nil, followUps: followUps)
    }
}
