import Foundation
import OSLog
import UIKit

/// One technical event from the iPhone for the server log viewer.
/// Never carries talk text, names, audio or tokens.
nonisolated struct ClientEvent: Codable, Sendable, Equatable {
    enum Category: String, Codable, Sendable { case band, recording, upload, server }
    enum Level: String, Codable, Sendable { case info, warning, error }
    enum Value: Codable, Sendable, Equatable {
        case text(String), number(Double), flag(Bool)

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let flag = try? container.decode(Bool.self) { self = .flag(flag) }
            else if let number = try? container.decode(Double.self) { self = .number(number) }
            else { self = .text(try container.decode(String.self)) }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let text): try container.encode(text)
            case .number(let number): try container.encode(number)
            case .flag(let flag): try container.encode(flag)
            }
        }
    }

    static let messageLimit = 300
    static let detailLimit = 20
    static let detailTextLimit = 200

    let id: UUID
    let at: Date
    let category: Category
    let event: String
    let level: Level
    let message: String
    let details: [String: Value]

    init(id: UUID = UUID(), at: Date = .now, category: Category, event: String, level: Level = .info,
         message: String, details: [String: Value] = [:]) {
        self.id = id
        self.at = at
        self.category = category
        self.event = event
        self.level = level
        self.message = String(message.prefix(Self.messageLimit))
        self.details = Dictionary(uniqueKeysWithValues: details.sorted { $0.key < $1.key }.prefix(Self.detailLimit).map { key, value in
            if case .text(let text) = value { return (key, .text(String(text.prefix(Self.detailTextLimit)))) }
            return (key, value)
        })
    }

    private enum CodingKeys: String, CodingKey { case id, at, category, event, level, message, details }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        guard let date = try? Self.timestamp.parse(try container.decode(String.self, forKey: .at)) else {
            throw DecodingError.dataCorruptedError(forKey: .at, in: container, debugDescription: "Invalid time")
        }
        at = date
        category = try container.decode(Category.self, forKey: .category)
        event = try container.decode(String.self, forKey: .event)
        level = try container.decode(Level.self, forKey: .level)
        message = try container.decode(String.self, forKey: .message)
        details = try container.decode([String: Value].self, forKey: .details)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id.uuidString.lowercased(), forKey: .id)
        try container.encode(at.formatted(Self.timestamp), forKey: .at)
        try container.encode(category, forKey: .category)
        try container.encode(event, forKey: .event)
        try container.encode(level, forKey: .level)
        try container.encode(message, forKey: .message)
        try container.encode(details, forKey: .details)
    }

    private static let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

nonisolated struct ClientEventBatch: Encodable, Sendable {
    struct Device: Encodable, Sendable {
        let platform: String
        let os_version: String
        let model: String
        let app_version: String
        let app_build: String
    }
    let device: Device
    let events: [ClientEvent]
}

nonisolated struct ClientEventReceipt: Decodable, Sendable {
    let accepted: Int
    let duplicates: Int?
}

/// Keeps iPhone events until the paired server accepts them. Events survive relaunch and an
/// unreachable or older server; delivery retries at most once a minute after a failure.
@MainActor
final class MeminaClientEvents {
    static let shared = MeminaClientEvents(fileURL: MeminaClientEvents.isolated ? nil : MeminaClientEvents.defaultFileURL)

    static let capacity = 500
    static let batchSize = 50
    static let retryDelay: Duration = .seconds(60)

    /// Set by the live app session; previews and tests leave it nil, so nothing is sent.
    var clientProvider: (() -> LocalAudioClient?)? {
        didSet { if clientProvider != nil { scheduleFlush() } }
    }
    private(set) var queue: [ClientEvent] = []
    private(set) var droppedCount = 0
    private let fileURL: URL?
    private let flushDelay: Duration
    private var flushTask: Task<Void, Never>?
    private var sending = false
    private var deliveryFailing = false
    private let logger = Logger(subsystem: "tech.memina.showcase", category: "client-events")

    init(fileURL: URL?, flushDelay: Duration = .seconds(2)) {
        self.fileURL = fileURL
        self.flushDelay = flushDelay
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([ClientEvent].self, from: data) {
            queue = Array(stored.suffix(Self.capacity))
        }
    }

    func record(_ category: ClientEvent.Category, _ event: String, level: ClientEvent.Level = .info,
                _ message: String, details: [String: ClientEvent.Value] = [:]) {
        record([ClientEvent(category: category, event: event, level: level, message: message, details: details)])
    }

    func record(_ events: [ClientEvent]) {
        guard !events.isEmpty else { return }
        for entry in events {
            logger.log(level: entry.level == .error ? .error : entry.level == .warning ? .default : .info,
                       "\(entry.category.rawValue, privacy: .public) \(entry.event, privacy: .public): \(entry.message, privacy: .public)")
        }
        queue.append(contentsOf: events)
        if queue.count > Self.capacity {
            droppedCount += queue.count - Self.capacity
            queue.removeFirst(queue.count - Self.capacity)
        }
        save()
        scheduleFlush()
    }

    /// Sends queued events in order. Returns whether the queue is empty afterwards.
    @discardableResult
    func flush() async -> Bool {
        guard !sending else { return false }
        guard let client = clientProvider?() else { return queue.isEmpty }
        sending = true
        defer { sending = false }
        while !queue.isEmpty {
            let batch = Array(queue.prefix(Self.batchSize))
            do {
                _ = try await client.sendClientEvents(ClientEventBatch(device: Self.device, events: batch))
            } catch {
                if !deliveryFailing {
                    logger.log("delivery paused: \(error.localizedDescription, privacy: .public)")
                }
                deliveryFailing = true
                scheduleFlush(after: Self.retryDelay)
                return false
            }
            // A 200 covers the whole batch: accepted, duplicate and rejected events are all settled.
            let sent = Set(batch.map(\.id))
            queue.removeAll { sent.contains($0.id) }
            save()
            if deliveryFailing {
                deliveryFailing = false
                logger.log("delivery resumed")
                // Queued after the batch, so it reaches the server in this same flush.
                record(.server, "events_delivery_resumed", "iPhone events reach the server again",
                       details: ["pending": .number(Double(queue.count))])
            }
        }
        return true
    }

    private func scheduleFlush(after delay: Duration? = nil) {
        guard flushTask == nil, clientProvider != nil, !queue.isEmpty else { return }
        let wait = delay ?? flushDelay
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, !Task.isCancelled else { return }
            self.flushTask = nil
            await self.flush()
        }
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(queue).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            logger.error("event queue not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Unit tests, previews and UI-test stages keep no event queue on disk.
    private static var isolated: Bool { MeminaLaunchOptions.current.isIsolated }

    private static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "ClientEvents", directoryHint: .isDirectory)
            .appending(path: "queue.json", directoryHint: .notDirectory)
    }

    private static let device: ClientEventBatch.Device = {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let bundle = Bundle.main
        return ClientEventBatch.Device(
            platform: "iOS", os_version: UIDevice.current.systemVersion, model: model,
            app_version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            app_build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }()
}
