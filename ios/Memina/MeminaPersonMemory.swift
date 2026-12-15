import Foundation
import Observation

nonisolated struct MeminaMemoryFact: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let accountId: String
    let personId: String
    let factType: String
    let key: String
    var value: String
    var status: String
    var version: Int
    var confidenceLevel: String
    let sourceCount: Int?
    let openConflictCount: Int?
    var customTitle: String? = nil
    private enum CodingKeys: String, CodingKey {
        case id, accountId, personId, factType, key, value, status, version, confidenceLevel, sourceCount, openConflictCount
        case customTitle = "title"
    }
    var mainVisible: Bool { status == "active" && ["high", "medium"].contains(confidenceLevel) }
    var title: String {
        if let customTitle, !customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return customTitle }
        return switch key {
        case "birthday": String(memina: "Birthday")
        case "favorite_flowers", "flowers": String(memina: "Favorite flowers")
        case "workplace", "company": String(memina: "Workplace")
        case "hobby", "hobbies": String(memina: "Interests")
        case "user_detail": String(memina: "Personal detail")
        default: key.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " ").capitalized
        }
    }
}
nonisolated struct MeminaMemorySource: Decodable, Identifiable, Sendable {
    let id: String
    let talkId: String
    let utteranceId: String
    let occurredAt: String
    let startSeconds: Double
    let endSeconds: Double
    let quote: String

    @MainActor func verifiedPassage(in talks: [ProfileTalk]) -> (talk: ProfileTalk, route: TalkRoute)? {
        guard let talkID = UUID(uuidString: talkId), let lineID = UUID(uuidString: utteranceId),
              let talk = talks.first(where: { $0.id == talkID }),
              let line = talk.transcript.first(where: { $0.id == lineID }),
              abs(line.offset - startSeconds) < 0.03, line.text.contains(quote) else { return nil }
        return (talk, TalkRoute(id: talkID, lineID: lineID, opensTranscript: true))
    }
}
nonisolated struct MeminaMemoryHistory: Decodable, Identifiable, Sendable {
    var id: Int { version }
    let version: Int
    let operation: String
    let before: MeminaMemoryFact?
    let after: MeminaMemoryFact
    let createdAt: String
}
nonisolated struct MeminaMemoryFactPage: Decodable, Sendable { let facts: [MeminaMemoryFact]; let nextCursor: String? }
nonisolated struct MeminaMemorySourcePage: Decodable, Sendable { let sources: [MeminaMemorySource]; let nextCursor: String? }
nonisolated struct MeminaMemoryHistoryPage: Decodable, Sendable { let history: [MeminaMemoryHistory]; let nextCursor: Int? }
nonisolated struct MeminaMemoryReceipt: Decodable, Sendable { let fact: MeminaMemoryFact }
nonisolated struct MeminaMemorySession: Decodable, Sendable { let accountId: String; let revision: Int }
nonisolated struct MeminaMemoryChanges: Decodable, Sendable { let nextCursor: Int; let revision: Int }

nonisolated struct MeminaMemoryClient: Sendable {
    let baseURL: URL
    let token: String
    private static let transport: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()
    var session: URLSession = Self.transport
    static func memoryURL(_ address: String) throws -> URL {
        let url = try LocalAudioClient.validatedBaseURL(address)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
        if components.port == 8765 { components.port = 8767 }
        components.path = "/v1/memory"
        guard let memory = components.url else { throw URLError(.badURL) }
        return memory
    }
    static func encode<T: Encodable>(_ body: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(body)
    }
    func request<T: Decodable & Sendable>(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.httpMethod = method; request.httpBody = body
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(response.statusCode) else { throw MeminaMemoryError.http(response.statusCode) }
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }
}
nonisolated enum MeminaMemoryError: Error, LocalizedError {
    case http(Int), changedAccount
    var errorDescription: String? {
        switch self {
        case .http(401): String(memina: "Your server connection needs to be paired again")
        case .http(409): String(memina: "This detail changed elsewhere, reload it before trying again")
        case .http(404), .http(410): String(memina: "This detail is no longer available")
        case .http(503): String(memina: "The memory service is not available yet")
        case .changedAccount: String(memina: "The memory account changed, reopen this page")
        default: String(memina: "Could not reach your memory server, try again when it is available")
        }
    }
}
nonisolated struct MeminaMemoryMutation: Encodable, Equatable, Sendable {
    var requestId = UUID()
    let expectedVersion: Int
    var value: String?
    var title: String? = nil
    var reason = ""
}
nonisolated struct MeminaMemoryNewFact: Encodable, Sendable {
    var requestId = UUID()
    let personId: String
    let factType: String
    let key: String
    let value: String
    let cardinality: String
    var title: String? = nil
    let origin = "manual"
    let sources: [String] = []
}

typealias MeminaUndoSleep = @Sendable (Duration) async throws -> Void

nonisolated struct MeminaMemoryConfirmation: Identifiable {
    let id = UUID()
    let fact: MeminaMemoryFact
    let deadline: Date
    var isCommitting = false
}

@MainActor @Observable final class MeminaPersonMemory {
    private(set) var facts: [MeminaMemoryFact] = []
    private(set) var uncertain: [MeminaMemoryFact] = []
    private(set) var confirmations: [MeminaMemoryConfirmation] = []
    @ObservationIgnored private var confirmationTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var scopeID = UUID()
    var undoableConfirmations: [MeminaMemoryConfirmation] { confirmations.filter { !$0.isCommitting } }
    private(set) var loading = false
    private(set) var busy = false
    private(set) var loaded = false
    private(set) var nextCursor: String?
    private(set) var uncertainCursor: String?
    private(set) var confirmationListRevision = 0
    var error: String?
    var notice: String?
    var needsPairing = false
    @ObservationIgnored private var client: MeminaMemoryClient?
    @ObservationIgnored private let transport: URLSession?
    private var accountId: String?
    @ObservationIgnored private var personId = ""
    @ObservationIgnored private var uncertainPages = 1
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var pending: (String, String, MeminaMemoryMutation)?
    @ObservationIgnored private var pendingNew: MeminaMemoryNewFact?
    /// The undo window reads time and waits through these, so tests can run it without real waiting.
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: MeminaUndoSleep
    static let undoWindow: Duration = .seconds(5)

    init(session: URLSession? = nil, now: @escaping () -> Date = { .now },
         sleep: @escaping MeminaUndoSleep = { try await Task.sleep(for: $0) }) {
        transport = session
        self.now = now
        self.sleep = sleep
    }

    func connect(person: UUID, pairing: LocalServerPairing, observesChanges: Bool = true) async {
        let url = try? MeminaMemoryClient.memoryURL(pairing.baseURLText)
        let sameScope = personId == person.uuidString && client?.baseURL == url && client?.token == pairing.token
        epoch += 1
        if !sameScope {
            resetConfirmations()
            facts = []; uncertain = []; loaded = false; nextCursor = nil; uncertainCursor = nil
            uncertainPages = 1
            client = nil; accountId = nil; pending = nil; pendingNew = nil
        }
        error = nil; if !sameScope { notice = nil }; personId = person.uuidString
        needsPairing = !pairing.isConfigured
        guard !needsPairing, let base = try? MeminaMemoryClient.memoryURL(pairing.baseURLText) else { return }
        client = .init(baseURL: base, token: pairing.token)
        if let transport { client?.session = transport }
        var cursor = 0, delay = 1, handshake = true
        while !Task.isCancelled {
            do {
                guard let client else { return }
                if handshake || !loaded {
                    let session: MeminaMemorySession = try await client.request("session")
                    if let accountId, accountId != session.accountId {
                        resetConfirmations()
                        facts = []; uncertain = []; uncertainCursor = nil; uncertainPages = 1
                        pending = nil; pendingNew = nil
                    }
                    accountId = session.accountId; cursor = session.revision
                    try await fetchMain(reset: true); handshake = false
                }
                if !observesChanges { return }
                let changes: MeminaMemoryChanges = try await client.request("changes", query: [.init(name: "after", value: String(cursor)), .init(name: "wait_seconds", value: "25")])
                if changes.nextCursor != cursor { try await fetchMain(reset: true) }
                cursor = changes.nextCursor; error = nil; delay = 1
            } catch {
                guard !Task.isCancelled else { return }
                self.error = Self.message(error)
                if !observesChanges { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                delay = min(16, delay * 2)
            }
        }
    }
    func refresh() async {
        do {
            if accountId == nil, let client {
                let session: MeminaMemorySession = try await client.request("session")
                accountId = session.accountId
            }
            try await fetchMain(reset: true); error = nil
        } catch { self.error = Self.message(error) }
    }
    func more() async {
        guard nextCursor != nil, !loading else { return }
        do { try await fetchMain(reset: false) } catch { self.error = Self.message(error) }
    }
    private func checked(_ rows: [MeminaMemoryFact]) throws -> [MeminaMemoryFact] {
        guard rows.allSatisfy({ $0.accountId == accountId && $0.personId == personId }) else {
            resetConfirmations()
            facts = []; uncertain = []; uncertainCursor = nil; uncertainPages = 1
            loaded = false; accountId = nil; pending = nil; pendingNew = nil
            throw MeminaMemoryError.changedAccount
        }
        return rows
    }
    private func fetchMain(reset: Bool) async throws {
        guard let client else { return }
        let readEpoch = epoch
        loading = true; defer { loading = false }
        let target = reset ? max(25, facts.count) : 25
        var cursor = reset ? nil : nextCursor
        var collected: [MeminaMemoryFact] = []
        repeat {
            var query = [URLQueryItem(name: "person_id", value: personId), .init(name: "limit", value: "25")]
            if let cursor { query.append(.init(name: "after", value: cursor)) }
            let page: MeminaMemoryFactPage = try await client.request("facts", query: query)
            guard readEpoch == epoch else { return }
            collected += try checked(page.facts).filter(\.mainVisible)
            guard page.nextCursor != cursor || page.nextCursor == nil else { throw URLError(.badServerResponse) }
            cursor = page.nextCursor
        } while reset && collected.count < target && cursor != nil
        if reset {
            facts = collected
            confirmationListRevision += 1
        } else {
            facts.append(contentsOf: collected.filter { row in !facts.contains { $0.id == row.id } })
        }
        nextCursor = cursor; loaded = true
    }

    func loadUncertain(more: Bool = false) async {
        if more && (busy || uncertainCursor == nil) { return }
        while busy {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        guard let client else { return }
        let readEpoch = epoch
        busy = true; defer { busy = false }
        do {
            var cursor = more ? uncertainCursor : nil
            var rows: [MeminaMemoryFact] = []
            var pagesRead = 0
            for _ in 0..<(more ? 1 : uncertainPages) {
                var query = [URLQueryItem(name: "person_id", value: personId), .init(name: "view", value: "details"), .init(name: "limit", value: "25")]
                if let cursor { query.append(.init(name: "after", value: cursor)) }
                let page: MeminaMemoryFactPage = try await client.request("facts", query: query)
                guard readEpoch == epoch, !Task.isCancelled else { return }
                rows += try checked(page.facts).filter { !$0.mainVisible && $0.status != "deleted" }
                guard page.nextCursor != cursor || page.nextCursor == nil else { throw URLError(.badServerResponse) }
                pagesRead += 1
                cursor = page.nextCursor
                if cursor == nil { break }
            }
            if more {
                uncertain.append(contentsOf: rows.filter { row in !uncertain.contains { $0.id == row.id } })
                uncertainPages += pagesRead
            } else {
                uncertain = rows
                uncertainPages = pagesRead
            }
            uncertainCursor = cursor; error = nil
        } catch {
            if readEpoch == epoch && !Task.isCancelled { self.error = Self.message(error) }
        }
    }
    func allows(_ fact: MeminaMemoryFact) -> Bool {
        fact.personId == personId && fact.accountId == accountId
    }
    func detail(_ id: String) async throws -> MeminaMemoryFact {
        guard let client else { throw URLError(.notConnectedToInternet) }
        let receipt: MeminaMemoryReceipt = try await client.request("facts/" + id + "/details")
        return try checked([receipt.fact])[0]
    }
    func sources(_ id: String, after: String? = nil) async throws -> MeminaMemorySourcePage {
        guard let client else { throw URLError(.notConnectedToInternet) }
        return try await client.request("facts/" + id + "/sources", query: [.init(name: "limit", value: "20")] + (after.map { [.init(name: "after", value: $0)] } ?? []))
    }
    func history(_ id: String, after: Int? = nil) async throws -> MeminaMemoryHistoryPage {
        guard let client else { throw URLError(.notConnectedToInternet) }
        return try await client.request("facts/" + id + "/history", query: [.init(name: "limit", value: "20")] + (after.map { [.init(name: "after", value: String($0))] } ?? []))
    }
    func confirmationPreview(for fact: MeminaMemoryFact) -> MeminaMemoryFact {
        guard confirmations.contains(where: { $0.fact.id == fact.id }) else { return fact }
        var preview = fact
        preview.confidenceLevel = "high"
        return preview
    }
    func isConfirming(_ fact: MeminaMemoryFact) -> Bool {
        confirmations.contains { $0.fact.id == fact.id }
    }
    @discardableResult func confirmWithUndo(_ fact: MeminaMemoryFact) -> Bool {
        guard !busy, allows(fact), fact.status != "deleted", fact.confidenceLevel != "high", !isConfirming(fact) else { return false }
        let window = Self.undoWindow.components
        let confirmation = MeminaMemoryConfirmation(fact: fact, deadline: now().addingTimeInterval(Double(window.seconds)))
        confirmations.append(confirmation)
        error = nil
        // Keep this operation alive when the page closes. Undo cancels before any server mutation.
        let sleep = sleep
        confirmationTasks[confirmation.id] = Task {
            do { try await sleep(Self.undoWindow) } catch { return }
            await commitConfirmation(confirmation.id)
        }
        return true
    }
    /// Waits until every confirmation still in its window has been committed or cancelled.
    func settleConfirmations() async {
        for task in Array(confirmationTasks.values) { await task.value }
    }
    @discardableResult func undoConfirmations(now date: Date? = nil) -> Bool {
        let now = date ?? now()
        let ids = Set(confirmations.filter { !$0.isCommitting && now < $0.deadline }.map(\.id))
        for id in ids { confirmationTasks.removeValue(forKey: id)?.cancel() }
        confirmations.removeAll { ids.contains($0.id) }
        return !ids.isEmpty
    }
    private func commitConfirmation(_ id: UUID) async {
        guard let index = confirmations.firstIndex(where: { $0.id == id }) else { return }
        let original = confirmations[index].fact
        confirmations[index].isCommitting = true
        defer {
            confirmations.removeAll { $0.id == id }
            confirmationTasks[id] = nil
        }
        // Other details may be saving. Preserve this confirmation until their request finishes.
        while busy {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !Task.isCancelled, confirmations.contains(where: { $0.id == id }), allows(original) else { return }
        _ = await mutate(original, operation: "confirm")
    }
    private func resetConfirmations() {
        scopeID = UUID()
        for task in confirmationTasks.values { task.cancel() }
        confirmationTasks = [:]
        confirmations = []
    }
    func mutate(_ fact: MeminaMemoryFact, operation: String, value: String? = nil, title: String? = nil) async -> MeminaMemoryFact? {
        guard !busy else { return nil }
        guard allows(fact) else { error = MeminaMemoryError.changedAccount.errorDescription; return nil }
        let mutationScope = scopeID
        busy = true; defer { busy = false }
        epoch += 1; error = nil; notice = nil
        if pending?.0 != fact.id || pending?.1 != operation || pending?.2.expectedVersion != fact.version || pending?.2.value != value || pending?.2.title != title {
            pending = (fact.id, operation, .init(expectedVersion: fact.version, value: value, title: title))
        }
        do {
            let changed: MeminaMemoryFact
            guard let client, let pending else { return nil }
            let path = "facts/" + fact.id + (operation == "confirm" ? "/confirm" : "")
            let receipt: MeminaMemoryReceipt = try await client.request(path, method: operation == "confirm" ? "POST" : operation == "delete" ? "DELETE" : "PATCH", body: try MeminaMemoryClient.encode(pending.2))
            guard mutationScope == scopeID, !Task.isCancelled else { return nil }
            changed = try checked([receipt.fact])[0]
            self.pending = nil; facts.removeAll { $0.id == changed.id }; uncertain.removeAll { $0.id == changed.id }
            if changed.mainVisible { facts.append(changed) }
            do { try await fetchMain(reset: true) } catch { self.error = Self.message(error) }
            return changed
        } catch {
            if mutationScope == scopeID, !Task.isCancelled { self.error = Self.message(error) }
            return nil
        }
    }
    func add(title: String, value: String) async -> Bool {
        let key = pendingNew?.title == title && pendingNew?.value == value
            ? pendingNew!.key : "custom_" + UUID().uuidString.lowercased()
        return await add(key: key, value: value, title: title)
    }
    func add(key: String, value: String, title: String? = nil) async -> Bool {
        guard !busy else { return false }; busy = true; defer { busy = false }; epoch += 1; error = nil; notice = nil
        let multiple = key.hasPrefix("custom_") || ["favorite_flowers", "hobby", "user_detail"].contains(key)
        if pendingNew?.key != key || pendingNew?.value != value || pendingNew?.title != title {
            pendingNew = .init(personId: personId, factType: "personal", key: key, value: value, cardinality: multiple ? "multiple" : "single", title: title)
        }
        do {
            let fact: MeminaMemoryFact
            guard let client, let pendingNew else { return false }
            let receipt: MeminaMemoryReceipt = try await client.request("facts", method: "POST", body: try MeminaMemoryClient.encode(pendingNew))
            fact = try checked([receipt.fact])[0]
            self.pendingNew = nil
            if !fact.mainVisible {
                facts.removeAll { $0.key == fact.key && $0.factType == fact.factType }; uncertain.append(fact)
                notice = String(memina: "This detail needs confirmation")
            }
            else { facts.removeAll { $0.id == fact.id }; facts.append(fact) }
            do { try await fetchMain(reset: true) } catch { self.error = Self.message(error) }
            return true
        } catch { self.error = Self.message(error); return false }
    }
    private static func message(_ error: Error) -> String {
        (error as? MeminaMemoryError)?.errorDescription ?? String(memina: "Could not reach your memory server, try again when it is available")
    }
}
