import Foundation

/// One draft result of a talk, with the line it
/// came from. Read only from the validated analysis; a finding is a suggestion, not a plan.
struct MeminaTalkFinding: Identifiable, Equatable {
    let id: String
    let talkID: UUID
    let kind: MeminaSymbolKind
    let title: String
    let status: String
    let sourceLineID: UUID?
    let sourceTime: Double?
    /// The local time it was said, then who, when and where as the talk said them; only what is known.
    var details: [Detail] = []
    /// The words it came from, when they say more than the title.
    var quote: String?
    /// Sets the picture of its Results card.
    var mood: MeminaAsciiMood = .kept
    /// Its place among its kind, which sets the colour and filling of its picture. Each talk starts
    /// somewhere of its own and each kind one further on, so single cards differ too.
    var artTurn = 0

    struct Detail: Equatable {
        let label: String
        let value: String
    }

    static let kinds: [MeminaSymbolKind] = [.task, .meeting, .decision]

    /// The same finding keeps its picture between launches, which `Hashable` would not give.
    var artSeed: UInt64 { Self.stableHash(id) }

    static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
}

extension MeminaSymbolKind {
    /// One item of the kind, for a label on a single finding.
    var singular: String {
        switch self {
        case .task: String(memina: "Task")
        case .meeting: String(memina: "Meeting")
        case .decision: String(memina: "Decision")
        case .message: String(memina: "Message")
        case .reminder: String(memina: "Reminder")
        case .summary: String(memina: "Summary")
        }
    }
}

extension MeminaTalkContent {
    /// Every finding in kind order, each kind in the order it came up in the talk.
    var findings: [MeminaTalkFinding] {
        guard let analysis else { return [] }
        let offsets = Dictionary(talk.transcript.map { ($0.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        // The clock where the talk was recorded, so the moment reads as the person lived it.
        let zoneID = [talk.recordingTimeZoneID, analysis.timeZone].compactMap { $0 }
            .first { TimeZone(identifier: $0) != nil } ?? TimeZone.current.identifier
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(identifier: zoneID)
        clock.dateFormat = "HH:mm"
        func finding(_ key: String, _ kind: MeminaSymbolKind, _ title: String, _ status: String,
                     _ evidence: [TalkEvidence], details: [MeminaTalkFinding.Detail] = [],
                     unsettled: Bool = false) -> MeminaTalkFinding {
            let line = evidence.first?.segmentID
            let time = line.flatMap { offsets[$0] }
            let quote = evidence.first?.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            let says = quote.map { !$0.isEmpty && $0.localizedCaseInsensitiveCompare(title) != .orderedSame } ?? false
            let moment = time.map { talk.startedAt.addingTimeInterval($0) }
            let said = moment.map { MeminaTalkFinding.Detail(label: String(memina: "Said at"), value: clock.string(from: $0) + " " + MeminaClock.offset(zoneID, at: $0)) }
            return .init(id: "\(talk.id)-\(key)", talkID: talk.id, kind: kind, title: title, status: status,
                         sourceLineID: line, sourceTime: time,
                         details: (said.map { [$0] } ?? []) + details, quote: says ? quote : nil,
                         mood: MeminaAsciiMood(kind: kind, unsettled: unsettled))
        }
        let tasks = Dictionary((analysis.tasks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let events = Dictionary(analysis.events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func details(_ result: Result) -> [MeminaTalkFinding.Detail] {
            var rows: [MeminaTalkFinding.Detail] = []
            func add(_ label: String, _ value: String?) {
                guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
                rows.append(.init(label: label, value: value))
            }
            if let task = tasks[result.id] {
                add(String(memina: "Who"), task.assigneeText)
                add(String(memina: "Due"), task.dueText)
            } else if let event = events[result.id] {
                add(String(memina: "When"), event.whenText)
                add(String(memina: "Where"), event.locationText)
            }
            if result.date != nil { add(String(memina: "Date"), result.schedule.replacingOccurrences(of: "\n", with: ", ")) }
            return rows
        }
        let all = results.map { result in
            let stood = tasks[result.id]?.conversationStatus ?? events[result.id]?.conversationStatus
            return finding(result.id.uuidString, result.kind, result.title, result.status, result.evidence,
                           details: details(result), unsettled: ["declined", "rejected", "cancelled", "unclear"].contains(stood))
        }
        let order = Dictionary(uniqueKeysWithValues: MeminaTalkFinding.kinds.enumerated().map { ($1, $0) })
        let start = Int(MeminaTalkFinding.stableHash(talk.id.uuidString) % 60)
        var turns = order.mapValues { $0 + start }
        return all.enumerated().sorted { a, b in
            let kindA = order[a.element.kind] ?? order.count, kindB = order[b.element.kind] ?? order.count
            if kindA != kindB { return kindA < kindB }
            let timeA = a.element.sourceTime ?? .infinity, timeB = b.element.sourceTime ?? .infinity
            return timeA != timeB ? timeA < timeB : a.offset < b.offset
        }.map { item in
            var finding = item.element
            finding.artTurn = turns[finding.kind, default: 0]
            turns[finding.kind, default: 0] += 1
            return finding
        }
    }
}
