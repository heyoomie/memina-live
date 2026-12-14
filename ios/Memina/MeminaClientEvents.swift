import Foundation
import OSLog

nonisolated struct ClientEvent: Sendable, Equatable {
    enum Category: String, Sendable { case band, recording, upload, server }
    enum Level: String, Sendable { case info, warning, error }
    enum Value: Sendable, Equatable {
        case text(String), number(Double), flag(Bool)

    }

    let category: Category
    let event: String
    let level: Level
    let message: String
    let details: [String: Value]
}

@MainActor
final class MeminaClientEvents {
    static let shared = MeminaClientEvents()
    private let logger = Logger(subsystem: "tech.memina.showcase", category: "app")

    func record(_ category: ClientEvent.Category, _ event: String, level: ClientEvent.Level = .info,
                _ message: String, details: [String: ClientEvent.Value] = [:]) {
        record([ClientEvent(category: category, event: event, level: level, message: message, details: details)])
    }

    func record(_ events: [ClientEvent]) {
        guard !events.isEmpty else { return }
        for entry in events {
            logger.log(level: entry.level == .error ? .error : entry.level == .warning ? .default : .info,
                       "\(entry.category.rawValue, privacy: .public) \(entry.event, privacy: .public): \(entry.message, privacy: .private)")
        }
    }
}
