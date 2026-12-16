import CryptoKit
import Foundation
import Security

nonisolated enum MeminaAgentAccess {
    static let port = 8768
    static let talkLimit = 25

    enum Mode: String, Codable, Sendable { case local, oauth }
    enum TalkScope: String, Codable, Sendable { case selected, all }

    struct PublishedTalk: Decodable, Identifiable, Sendable {
        var id: UUID { talkId }
        let talkId: UUID
        let title: String
        let recordedAt: Date
    }

    struct Connection: Decodable, Identifiable, Sendable {
        let id: UUID
        let name: String
        let mode: Mode
        let oauthClientId: String?
        let revision: Int
        let includeQuotes: Bool
        let talkScope: TalkScope?
        let talks: [PublishedTalk]
        let lastUsedAt: Date?
    }

    struct Connections: Decodable, Sendable {
        var connections: [Connection] = []
        var remoteUrl: URL?
    }

    struct Grant: Encodable, Sendable {
        let name: String
        let mode: Mode
        let expectedRevision: Int
        let includeQuotes: Bool
        let talkScope: TalkScope?
        let talks: [Snapshot]
        let key: String?
        let oauthClientId: String?
    }

    struct Rotation: Encodable, Sendable {
        let expectedRevision: Int
        let key: String
    }

    struct Unpublish: Encodable, Sendable { let talkIds: [UUID] }
    struct LibraryBatch: Encodable, Sendable {
        let expectedRevision: Int
        let talks: [Snapshot]
    }

    struct Snapshot: Encodable, Sendable {
        struct Source: Encodable, Sendable {
            let lineId: UUID
            let offsetSeconds: Double
            let quote: String?
        }

        struct Item: Encodable, Sendable {
            enum Kind: String, Encodable, Sendable { case task, decision }
            enum Status: String, Encodable, Sendable {
                case confirmed, reported, proposal, completed, needsReview = "needs_review"
            }
            enum Assignee: String, Encodable, Sendable { case owner, other, unknown }
            enum ConversationStatus: String, Encodable, Sendable { case requested, promised, conditional, unclear }
            let id: UUID
            let kind: Kind
            let title: String
            let status: Status
            var assignee: Assignee? = nil
            var conversationStatus: ConversationStatus? = nil
            let sources: [Source]
        }

        let talkId: UUID
        let title: String
        let recordedAt: Date
        let localDate: String
        let summary: String
        let topics: [String]
        let items: [Item]
    }

    enum Error: Swift.Error, Sendable {
        case keyGeneration, invalidResponse, server(status: Int, code: String?)
    }

    static func makeKey() throws -> String {
        var bytes = Data(count: 32)
        let result = bytes.withUnsafeMutableBytes { buffer in
            guard let start = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, start)
        }
        guard result == errSecSuccess else { throw Error.keyGeneration }
        return "mm_" + bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func bounded(_ input: String, limit: Int) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.unicodeScalars.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MeminaAgentAccess.Snapshot {
    @MainActor init(talk: ProfileTalk, plans: [ProfilePlan], includeQuotes: Bool) {
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = talk.recordingTimeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
        dateFormatter.dateFormat = "yyyy-MM-dd"

        talkId = talk.id
        let safeTitle = MeminaAgentAccess.bounded(talk.title, limit: 200)
        title = safeTitle.isEmpty ? String(memina: "Talk") : safeTitle
        recordedAt = talk.startedAt
        localDate = dateFormatter.string(from: talk.startedAt)
        let hasSummary = talk.summaryStatus == nil || talk.summaryStatus == "completed"
        let recap = talk.summaryDetails?.recap.trimmingCharacters(in: .whitespacesAndNewlines)
        summary = hasSummary ? MeminaAgentAccess.bounded(recap.flatMap { $0.isEmpty ? nil : $0 } ?? talk.summary,
                                                        limit: 1400) : ""
        topics = hasSummary ? Array((talk.summaryDetails?.topics ?? []).lazy.map {
            MeminaAgentAccess.bounded($0.text, limit: 200)
        }.filter { !$0.isEmpty }.prefix(8)) : []

        let lines = Dictionary(talk.transcript.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func source(_ lineID: UUID, quote: String) -> Source? {
            guard let line = lines[lineID], line.offset.isFinite, line.offset >= 0,
                  line.offset <= talk.duration, !TalkVoicesContent.isUnresolvedOverlap(line),
                  !quote.isEmpty, line.text.contains(quote) else { return nil }
            let snippet = includeQuotes && line.needsReview != true ? MeminaAgentAccess.bounded(quote, limit: 360) : nil
            return Source(lineId: line.id, offsetSeconds: line.offset, quote: snippet)
        }

        let decisions = MeminaDecisions.items(in: talk).compactMap { decision -> Item? in
            let title = MeminaAgentAccess.bounded(decision.title, limit: 200)
            guard !title.isEmpty, let evidence = source(decision.anchor.lineID, quote: decision.anchor.quote) else { return nil }
            let status: Item.Status = if decision.needsReview { .needsReview }
            else if talk.decisionReviews?[decision.id.eventID]?.confirmedTitle != nil { .confirmed }
            else { .reported }
            return Item(id: decision.id.eventID, kind: .decision, title: title, status: status, sources: [evidence])
        }
        let matchingPlans = plans.filter { $0.kind == .task && $0.sourceTalkID == talk.id }
        let plansByID = Dictionary(matchingPlans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let analyzed = MeminaTalkContent(talk: talk).analysis?.tasks ?? []
        let analyzedByID = Dictionary(analyzed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func assignment(_ task: TalkAnalysisTask?) -> Item.Assignee {
            guard let evidence = task?.assigneeEvidence, evidence.text == nil,
                  let line = lines[evidence.segmentID], line.identityStatus == "confirmed",
                  line.needsReview != true, !TalkVoicesContent.isUnresolvedOverlap(line) else { return .unknown }
            if line.confirmedPersonID != nil { return .other }
            return line.voiceID == nil || talk.ownerVoiceProfileID.map { $0 == line.voiceID } == true ? .owner : .other
        }
        func conversationStatus(_ task: TalkAnalysisTask?) -> Item.ConversationStatus? {
            task.flatMap { Item.ConversationStatus(rawValue: $0.conversationStatus) }
        }
        let committed = matchingPlans.compactMap { plan -> Item? in
            let title = MeminaAgentAccess.bounded(plan.title, limit: 200)
            guard !title.isEmpty, plan.isConfirmed, plan.dismissedAt == nil else { return nil }
            let refs = (plan.evidence ?? []).lazy.filter { $0.talkID == talk.id }
                .compactMap { source($0.lineID, quote: $0.quote) }.prefix(2)
            return Item(id: plan.id, kind: .task, title: title, status: plan.isDone ? .completed : .confirmed,
                        assignee: assignment(analyzedByID[plan.id]), conversationStatus: conversationStatus(analyzedByID[plan.id]),
                        sources: Array(refs))
        }
        let extracted = MeminaTalkContent(talk: talk).personalTasks.compactMap { task -> Item? in
            let title = MeminaAgentAccess.bounded(task.title, limit: 200)
            guard !title.isEmpty, plansByID[task.id]?.isConfirmed != true, plansByID[task.id]?.dismissedAt == nil else { return nil }
            let evidence = task.currentEvidence.isEmpty ? task.evidence : task.currentEvidence
            let refs = Array(evidence.lazy.compactMap { source($0.segmentID, quote: $0.quote) }.prefix(2))
            let status: Item.Status = switch task.conversationStatus {
            case "requested", "conditional": .proposal
            case "promised" where !refs.isEmpty && task.reviewState != "needs_review": .reported
            default: .needsReview
            }
            return Item(id: task.id, kind: .task, title: title, status: status, assignee: assignment(task),
                        conversationStatus: conversationStatus(task), sources: refs)
        }
        items = Array((committed + decisions + extracted).prefix(18))
    }
}

nonisolated struct MeminaAgentAccessClient: Sendable {
    private let baseURL: URL
    private let token: String
    private let session: URLSession

    private static let transport: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config, delegate: MeminaAgentAccessNoRedirect(), delegateQueue: nil)
    }()

    @MainActor init?(pairing: LocalServerPairing) {
        guard pairing.isConfigured, let url = try? LocalAudioClient.validatedBaseURL(pairing.baseURLText),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.port = MeminaAgentAccess.port
        #if DEBUG
        if let fixture = MeminaAgentAccessFixture(options: .current), url.absoluteString == fixture.address {
            parts.port = fixture.port
        }
        #endif
        parts.path = "/v1/agent-access"
        guard let base = parts.url else { return nil }
        self.init(baseURL: base, token: pairing.token, session: Self.transport)
    }

    init(baseURL: URL, token: String, session: URLSession) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    func connections() async throws -> MeminaAgentAccess.Connections {
        try decode(await request("connections"))
    }

    func save(_ id: UUID, _ grant: MeminaAgentAccess.Grant) async throws -> MeminaAgentAccess.Connection {
        try decode(await request("connections/\(id.uuidString)", method: "PUT", body: encode(grant)))
    }

    func rotate(_ id: UUID, _ rotation: MeminaAgentAccess.Rotation) async throws -> MeminaAgentAccess.Connection {
        try decode(await request("connections/\(id.uuidString)/key", method: "POST", body: encode(rotation)))
    }

    func publish(_ talks: [MeminaAgentAccess.Snapshot], to connection: MeminaAgentAccess.Connection) async throws {
        let batch = MeminaAgentAccess.LibraryBatch(expectedRevision: connection.revision, talks: talks)
        _ = try await request("connections/\(connection.id.uuidString)/talks", method: "PUT", body: encode(batch))
    }

    func revoke(_ id: UUID) async throws {
        _ = try await request("connections/\(id.uuidString)", method: "DELETE")
    }

    func unpublish(_ ids: [UUID]) async throws {
        _ = try await request("unpublish", method: "POST", body: encode(MeminaAgentAccess.Unpublish(talkIds: ids)))
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 12)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw MeminaAgentAccess.Error.invalidResponse }
        guard (200..<300).contains(response.statusCode) else {
            struct Failure: Decodable {
                struct Detail: Decodable { let code: String }
                let detail: Detail
            }
            let code = (try? JSONDecoder().decode(Failure.self, from: data))?.detail.code
            throw MeminaAgentAccess.Error.server(status: response.statusCode, code: code)
        }
        return data
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(value)
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { value in
            let container = try value.singleValueContainer()
            let date = try container.decode(String.self)
            if let result = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(date) { return result }
            if let result = try? Date.ISO8601FormatStyle().parse(date) { return result }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid agent-access date")
        }
        return try decoder.decode(T.self, from: data)
    }
}

private nonisolated final class MeminaAgentAccessNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Publishes the owner's library to opted-in grants and retries outstanding deletions.
@MainActor final class MeminaAgentAccessSync {
    private struct Upload {
        let revision: Int
        var fingerprints: [UUID: SHA256.Digest] = [:]
    }

    private let defaults: UserDefaults?
    private let pairing: LocalServerPairing
    private var flushing = false
    private var syncing = false
    private var syncRequested = false
    private var retryTask: Task<Void, Never>?
    private var received: [String: [UUID: Upload]] = [:]
    private var inMemory: [String: [String: Set<String>]] = [:]
    private static let sharedKey = "memina.agentAccess.sharedTalks"
    private static let pendingKey = "memina.agentAccess.deletedTalks"
    private static let librariesKey = "memina.agentAccess.wholeLibraries"

    init(defaults: UserDefaults?, pairing: LocalServerPairing) {
        self.defaults = defaults
        self.pairing = pairing
    }

    func enableLibrary(for identity: String) {
        var libraries = read(Self.librariesKey)
        libraries[identity] = ["all"]
        write(libraries, key: Self.librariesKey)
    }

    func scheduleLibrarySync(_ library: PeopleStore) {
        guard !library.isDemo, let identity = pairing.client?.serverIdentity,
              read(Self.librariesKey)[identity] != nil else { return }
        // Coalesce requests during upload or retry. Each pass reads the latest saved data.
        syncRequested = true
        guard retryTask == nil else { return }
        retryTask = Task { [weak self] in
            defer { self?.retryTask = nil }
            for delay in [0, 2, 10, 30] {
                do {
                    if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                    try await self?.synchronizeLibrary(library)
                    return
                } catch is CancellationError { return }
                catch {}
            }
        }
    }

    func synchronizeLibrary(_ library: PeopleStore) async throws {
        guard !library.isDemo else { return }
        syncRequested = true
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        while syncRequested, let identity = pairing.client?.serverIdentity,
              read(Self.librariesKey)[identity] != nil,
              let client = MeminaAgentAccessClient(pairing: pairing) {
            syncRequested = false
            await flush()
            try Task.checkCancellation()
            let connections = try await client.connections().connections.filter { $0.talkScope == .all }
            guard pairing.client?.serverIdentity == identity else { continue }
            if connections.isEmpty {
                received[identity] = nil
                // A grant may have been added while the inventory request was in flight.
                if !syncRequested {
                    var libraries = read(Self.librariesKey)
                    libraries[identity] = nil
                    write(libraries, key: Self.librariesKey)
                }
                continue
            }
            let ids = Set(connections.map(\.id))
            received[identity] = received[identity]?.filter { ids.contains($0.key) }
            let talks = library.profileTalks
            // Track before the first suspension so an in-flight snapshot cannot resurrect a deletion.
            track(Set(talks.map(\.id)))
            let plans = Dictionary(grouping: library.activeProfilePlans, by: \.sourceTalkID)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            for connection in connections where pairing.client?.serverIdentity == identity {
                try await uploadTalks(talks, plans: plans, connection: connection, identity: identity,
                                      client: client, encoder: encoder)
            }
        }
    }

    private func uploadTalks(_ talks: [ProfileTalk], plans: [UUID?: [ProfilePlan]],
                             connection: MeminaAgentAccess.Connection, identity: String,
                             client: MeminaAgentAccessClient, encoder: JSONEncoder) async throws {
        var upload = received[identity]?[connection.id]
            .flatMap { $0.revision == connection.revision ? $0 : nil } ?? Upload(revision: connection.revision)
        let ids = Set(talks.map(\.id))
        upload.fingerprints = upload.fingerprints.filter { ids.contains($0.key) }
        var batch: [MeminaAgentAccess.Snapshot] = []
        var fingerprints: [UUID: SHA256.Digest] = [:]
        for (index, talk) in talks.enumerated() {
            let snapshot = MeminaAgentAccess.Snapshot(talk: talk, plans: plans[talk.id] ?? [],
                                                      includeQuotes: connection.includeQuotes)
            let fingerprint = SHA256.hash(data: try encoder.encode(snapshot))
            if upload.fingerprints[talk.id] != fingerprint {
                batch.append(snapshot)
                fingerprints[talk.id] = fingerprint
            }
            if !batch.isEmpty && (batch.count == MeminaAgentAccess.talkLimit || index == talks.count - 1) {
                try Task.checkCancellation()
                guard pairing.client?.serverIdentity == identity else { return }
                try await client.publish(batch, to: connection)
                upload.fingerprints.merge(fingerprints) { _, new in new }
                received[identity, default: [:]][connection.id] = upload
                batch.removeAll(keepingCapacity: true)
                fingerprints.removeAll(keepingCapacity: true)
            }
        }
    }

    func track(_ talkIDs: Set<UUID>) {
        guard !talkIDs.isEmpty, let identity = pairing.client?.serverIdentity else { return }
        var tracked = read(Self.sharedKey)
        tracked[identity, default: []].formUnion(talkIDs.map(\.uuidString))
        write(tracked, key: Self.sharedKey)
    }

    func enqueue(_ talkID: UUID) {
        var tracked = read(Self.sharedKey)
        var pending = read(Self.pendingKey)
        var changed = false
        for server in Array(tracked.keys) where tracked[server]?.remove(talkID.uuidString) != nil {
            pending[server, default: []].insert(talkID.uuidString)
            changed = true
        }
        guard changed else { return }
        write(pending, key: Self.pendingKey)
        write(tracked, key: Self.sharedKey)
        Task { await flush() }
    }

    func flush() async {
        guard !flushing, let identity = pairing.client?.serverIdentity,
              read(Self.pendingKey)[identity]?.isEmpty == false,
              let client = MeminaAgentAccessClient(pairing: pairing) else { return }
        flushing = true
        defer { flushing = false }
        while !Task.isCancelled, pairing.client?.serverIdentity == identity {
            let batch = Set(read(Self.pendingKey)[identity, default: []].prefix(MeminaAgentAccess.talkLimit))
            guard !batch.isEmpty else { break }
            do {
                try await client.unpublish(batch.compactMap(UUID.init(uuidString:)))
                var pending = read(Self.pendingKey)
                pending[identity, default: []].subtract(batch)
                write(pending, key: Self.pendingKey)
            } catch { break }
        }
    }

    private func read(_ key: String) -> [String: Set<String>] {
        guard let defaults else { return inMemory[key, default: [:]] }
        return (defaults.object(forKey: key) as? [String: [String]] ?? [:]).mapValues(Set.init)
    }

    private func write(_ values: [String: Set<String>], key: String) {
        let values = values.filter { !$0.value.isEmpty }
        if let defaults { defaults.set(values.mapValues(Array.init), forKey: key) }
        else { inMemory[key] = values }
    }
}

enum MeminaAgentTalkLink {
    static func route(for url: URL) -> TalkRoute? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "memina", parts.host?.lowercased() == "talk",
              parts.port == nil, parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.path.hasPrefix("/"), let talk = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
        let query = parts.queryItems ?? []
        guard !query.isEmpty else { return TalkRoute(id: talk) }
        guard query.count == 1, query[0].name == "line", let value = query[0].value,
              let line = UUID(uuidString: value) else { return nil }
        return TalkRoute(id: talk, lineID: line, opensTranscript: true, fullText: true)
    }
}

#if DEBUG
/// The local walkthrough uses an in-memory library and a disposable loopback server.
struct MeminaAgentAccessFixture {
    let port: Int
    var address: String { "http://127.0.0.1:\(port)" }

    init?(options: MeminaLaunchOptions) {
        guard options.isIsolated, let port = options.integer(after: .agentAccessTestPort),
              (1024...65535).contains(port), port != MeminaAgentAccess.port else { return nil }
        self.port = port
    }

    func seed(_ session: AppSession) {
        let library = session.developer.store
        let quote = "К пятнице пришлю чертёж корпуса"
        let line = ProfileTranscriptLine(offset: 27, text: quote, endOffset: 30)
        let otherVoice = UUID()
        let casing = ProfileTalk(title: "Встреча по корпусу", startedAt: .now, duration: 60,
                                 voiceIDs: [otherVoice], summary: "Согласовали чертёж корпуса", transcript: [line])
        let supplies = ProfileTalk(title: "Хронология закупок", startedAt: .now.addingTimeInterval(-3600), duration: 45,
                                    voiceIDs: [otherVoice], summary: "Сверили список поставок")
        _ = library.saveProfileTalk(casing)
        _ = library.saveProfileTalk(supplies)
        let commitment = ProfilePlan(kind: .task, personIDs: [], title: "Прислать чертёж корпуса", isConfirmed: true,
                                     sourceTalkID: casing.id, evidence: [.init(talkID: casing.id, lineID: line.id, quote: quote)])
        _ = library.saveReviewedTalkPlan(commitment)
        try? session.serverPairing.save(baseURLText: address, token: "synthetic-agent-access-test-credential")
    }
}
#endif
