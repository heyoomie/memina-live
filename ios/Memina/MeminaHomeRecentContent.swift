import Foundation

/// A read-only preview of saved content. Never infers a decision or starts processing.
struct MeminaHomeRecentContent {
    enum Notice: Equatable {
        case saved, talkSaved, awaitingProcessing, processingFailed
        case summaryPending, summaryFailed, summaryNotRequested, summaryUnavailable, summaryReady
        case analysisPending, analysisFailed, analysisNotRequested, analysisUnavailable

        var label: LocalizedStringResource {
            switch self {
            case .saved: "Saved on iPhone"
            case .talkSaved: "Talk saved"
            case .awaitingProcessing: "Awaiting processing"
            case .processingFailed: "Processing failed, open to review"
            case .summaryPending: "Summary pending"
            case .summaryFailed: "Summary failed, open to review"
            case .summaryNotRequested: "Talk saved, summary not started"
            case .summaryUnavailable: "Summary unavailable"
            case .summaryReady: "Summary ready to read"
            case .analysisPending: "Analysis pending"
            case .analysisFailed: "Analysis failed, open to review"
            case .analysisNotRequested: "Analysis not started"
            case .analysisUnavailable: "Current analysis unavailable"
            }
        }
        var isFailure: Bool {
            self == .summaryFailed || self == .analysisFailed || self == .processingFailed
        }
        var icon: String {
            if isFailure { return "exclamation-mark" }
            return switch self {
            case .awaitingProcessing, .summaryPending, .analysisPending: "clock"
            default: "file-text"
            }
        }
    }

    let summary: String?
    let notice: Notice?

    init(record: HomeOverview.Record) {
        self.init(record: record, analysis: record.talk.flatMap { MeminaTalkContent(talk: $0).analysis })
    }

    /// `analysis` is the talk's already validated analysis, so the card validates it only once.
    init(record: HomeOverview.Record, analysis: TalkAnalysis?) {
        guard let talk = record.talk else {
            summary = nil
            notice = record.pending?.failedOnServer == true ? .processingFailed
                : record.pending?.jobID == nil ? .saved : .awaitingProcessing
            return
        }
        // Imports retain the old summary on failure or while a replacement is pending.
        // A stored string alone does not establish that this result is ready.
        guard talk.summaryStatus == "completed" else {
            summary = nil
            switch talk.summaryStatus {
            case "pending", "queued", "processing": notice = .summaryPending
            case "failed": notice = .summaryFailed
            case nil: notice = Self.analysisNotice(talk, analysis: analysis) ?? .talkSaved
            case "not_requested": notice = Self.analysisNotice(talk, analysis: analysis) ?? .summaryNotRequested
            default: notice = .summaryUnavailable
            }
            return
        }
        let recap = talk.summaryDetails?.recap.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = recap?.isEmpty == false ? recap! : talk.summary
        summary = Self.preview(source)
        notice = Self.analysisNotice(talk, analysis: analysis) ?? (summary == nil
            ? (source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .summaryUnavailable : .summaryReady)
            : nil)
    }

    private static func analysisNotice(_ talk: ProfileTalk, analysis: TalkAnalysis?) -> Notice? {
        switch talk.analysisStatus {
        case "pending", "queued", "processing": .analysisPending
        case "failed": .analysisFailed
        case "not_requested": .analysisNotRequested
        case "completed": analysis == nil ? .analysisUnavailable : nil
        case nil: nil
        default: .analysisUnavailable
        }
    }

    /// Keep a complete opening thought, never a clipped clause or an invented recap.
    /// Unusually long openings stay in Talk instead of filling the Home card.
    private static func preview(_ source: String) -> String? {
        let paragraph = source.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        guard !paragraph.isEmpty else { return nil }
        let compact = paragraph.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let excerpt: String
        if compact.count <= 220 {
            excerpt = compact
        } else {
            var first = ""
            compact.enumerateSubstrings(in: compact.startIndex..., options: .bySentences) { value, _, _, stop in
                first = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                stop = true
            }
            guard !first.isEmpty, first.count <= 220 else { return nil }
            excerpt = first
        }
        return excerpt
    }
}
