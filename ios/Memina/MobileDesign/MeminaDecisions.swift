import Foundation

/// The exact passage and the extracted wording identify what the person reviewed.
nonisolated struct MeminaDecisionAnchor: Codable, Hashable, Sendable {
    let lineID: UUID
    let quote: String
    let extractedTitle: String
}

nonisolated struct MeminaDecisionReview: Codable, Equatable, Sendable {
    let anchor: MeminaDecisionAnchor
    /// Nil records a dismissal. The transcript and server analysis stay intact.
    let confirmedTitle: String?
}

struct MeminaDecision: Identifiable, Equatable {
    struct ID: Hashable, Identifiable {
        let talkID: UUID
        let eventID: UUID
        var id: Self { self }
    }

    let id: ID
    let title: String
    let anchor: MeminaDecisionAnchor
    let talkTitle: String
    let topic: String?
    let saidAt: Date
    let offset: TimeInterval
    let needsReview: Bool

    var sourceRoute: TalkRoute { .init(id: id.talkID, lineID: anchor.lineID, opensTranscript: true) }

    func matchesReview(of previous: Self) -> Bool {
        id == previous.id && anchor == previous.anchor && title == previous.title && needsReview == previous.needsReview
    }
}

struct MeminaDecisions {
    let saved: [MeminaDecision]
    let pending: [MeminaDecision]

    init(talks: [ProfileTalk], filter: MeminaTalkDateFilter? = nil) {
        let items = talks.lazy.filter { filter?.contains($0.startedAt) ?? true }
            .flatMap(Self.items(in:))
            .sorted {
                if $0.saidAt != $1.saidAt { return $0.saidAt > $1.saidAt }
                return ($0.id.talkID.uuidString, $0.id.eventID.uuidString) < ($1.id.talkID.uuidString, $1.id.eventID.uuidString)
            }
        self.saved = items.filter { !$0.needsReview }
        self.pending = items.filter(\.needsReview)
    }

    func recent(now: Date, calendar: Calendar) -> ArraySlice<MeminaDecision> {
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let latestDay = saved.first.map { calendar.startOfDay(for: $0.saidAt) } ?? weekStart
        let firstVisibleDay = min(weekStart, latestDay)
        return saved.prefix { $0.saidAt >= firstVisibleDay }
    }

    static func items(in talk: ProfileTalk) -> [MeminaDecision] {
        let reviews = talk.decisionReviews ?? [:]
        guard !reviews.isEmpty || talk.analysis?.events.contains(where: { $0.kind == "decision" }) == true else { return [] }

        let lines = Dictionary(talk.transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let topics = topicsByLine(in: talk, lines: lines)
        func item(_ eventID: UUID, anchor: MeminaDecisionAnchor, title: String,
                  line: ProfileTranscriptLine, topic: String?, needsReview: Bool) -> MeminaDecision {
            .init(id: .init(talkID: talk.id, eventID: eventID), title: title, anchor: anchor, talkTitle: talk.title, topic: topic,
                  saidAt: talk.startedAt.addingTimeInterval(line.offset), offset: line.offset, needsReview: needsReview)
        }

        let extracted: [MeminaDecision] = (TalkAnalysisValidation.current(for: talk)?.events ?? []).compactMap { event in
            guard event.kind == "decision", event.conversationStatus == "decided" || event.conversationStatus == "unclear" else {
                return nil
            }
            let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let sources = event.currentEvidence.flatMap { $0.isEmpty ? nil : $0 } ?? event.evidence
            guard !title.isEmpty, let source = sources.max(by: { $0.start < $1.start }),
                  let line = lines[source.segmentID], !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            let anchor = MeminaDecisionAnchor(lineID: line.id, quote: line.text, extractedTitle: title)
            let needsReview = event.conversationStatus == "unclear"
                || sources.contains { lines[$0.segmentID]?.needsReview == true }
            let matched = topics.isEmpty ? [] : Set(event.evidence.flatMap { topics[$0.segmentID] ?? [] })
            return item(event.id, anchor: anchor, title: title, line: line, topic: uniqueTopic(matched), needsReview: needsReview)
        }

        // Keep user-reviewed wording across reanalysis as long as its exact source still exists.
        let byAnchor = reviews.isEmpty ? [:] : Dictionary(extracted.map { ($0.anchor, $0) }, uniquingKeysWith: { first, _ in first })
        var reviewedAnchors = Set<MeminaDecisionAnchor>()
        var confirmedIDs = Set<UUID>()
        var items: [MeminaDecision] = []
        for (eventID, review) in reviews.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let line = lines[review.anchor.lineID], line.text == review.anchor.quote,
                  line.offset.isFinite, line.offset >= 0, line.offset < talk.duration,
                  line.overlap != true || line.overlapResolved == true,
                  reviewedAnchors.insert(review.anchor).inserted else { continue }
            if let title = review.confirmedTitle {
                confirmedIDs.insert(eventID)
                let topic = if let current = byAnchor[review.anchor] { current.topic } else { uniqueTopic(topics[line.id] ?? []) }
                items.append(item(eventID, anchor: review.anchor, title: title, line: line,
                                  topic: topic, needsReview: false))
            }
        }

        for decision in extracted where !confirmedIDs.contains(decision.id.eventID) {
            if reviewedAnchors.insert(decision.anchor).inserted { items.append(decision) }
        }
        return items
    }

    private static func topicsByLine(in talk: ProfileTalk, lines: [UUID: ProfileTranscriptLine]) -> [UUID: Set<String>] {
        guard talk.summaryStatus == nil || talk.summaryStatus == "completed",
              let summary = talk.summaryDetails else { return [:] }
        var topics: [UUID: Set<String>] = [:]
        for topic in summary.topics {
            let text = topic.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.localizedCaseInsensitiveCompare(talk.title) != .orderedSame else { continue }
            for anchor in topic.anchors {
                guard anchor.startMS.isFinite, anchor.startMS >= 0, let line = lines[anchor.segmentID],
                      abs(line.offset - anchor.startMS / 1000) < 0.02, line.offset < talk.duration,
                      line.needsReview != true, !TalkVoicesContent.isUnresolvedOverlap(line) else { continue }
                topics[line.id, default: []].insert(text)
            }
        }
        return topics
    }

    private static func uniqueTopic(_ matches: Set<String>) -> String? {
        matches.count == 1 ? matches.first : nil
    }
}
