import Foundation

/// Content kinds used by Home and Talks. Raw values select the matching artwork.
enum MeminaSymbolKind: String, CaseIterable, Identifiable {
    case task, meeting, decision, message, reminder, summary
    var id: String { rawValue }

    var title: String {
        switch self {
        case .task: String(memina: "Tasks")
        case .meeting: String(memina: "Meetings")
        case .decision: String(memina: "Decisions")
        case .message: String(memina: "Messages")
        case .reminder: String(memina: "Reminders")
        case .summary: String(memina: "Summary")
        }
    }
}
