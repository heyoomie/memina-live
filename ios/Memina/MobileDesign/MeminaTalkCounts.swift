import Foundation

/// Counts refer to extracted candidates, never to calendar entries or completed actions.
struct MeminaTalkCounts: Equatable {
    let tasks: Int
    let meetings: Int
    let decisions: Int

    init?(talk: ProfileTalk) {
        let content = MeminaTalkContent(talk: talk)
        guard let analysis = content.analysis else { return nil }
        tasks = Set(content.personalTasks.filter {
            ["requested", "promised", "conditional"].contains($0.conversationStatus)
        }.map(\.id)).count
        meetings = Set(analysis.events.filter {
            $0.kind == "meeting" && ["proposed", "agreed", "conditional"].contains($0.conversationStatus)
        }.map(\.id)).count
        decisions = Set(analysis.events.filter {
            $0.kind == "decision" && $0.conversationStatus == "decided"
        }.map(\.id)).count
    }

    var accessibilityLabel: String {
        String(memina: "Extracted results to review: \(tasks) tasks, \(meetings) meetings, \(decisions) decisions")
    }
}
