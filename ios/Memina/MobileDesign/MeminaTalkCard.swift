import SwiftUI

/// The face of a chronological row, with actions revealed by its swipe container.
struct MeminaTalkCard: View {
    let talk: ProfileTalk
    let people: [PersonProfile]
    var plans: [ProfilePlan] = []
    var open: (() -> Void)? = nil
    var unviewed = false
    var showsDate = false
    @Environment(AppSession.self) private var session: AppSession?
    @Environment(\.dynamicTypeSize) private var typeSize

    private let contentInset: CGFloat = 12

    private var time: String { ProfileCopy.date(talk.startedAt, format: "HH:mm") }
    private var duration: String { MeminaLatestTalkMetadata.duration(talk) }
    private var failed: Bool { talk.analysisStatus == "failed" || talk.summaryStatus == "failed" }

    var body: some View {
        let content = TalkCardContent(talk: talk, people: people)
        let hasAnalysis = TalkAnalysisValidation.current(for: talk) != nil
        let processing = !hasAnalysis
            ? MeminaTalkProcessing(talk: talk, capture: session?.usesOwnLibrary == true ? session?.activeCapture : nil) : nil
        let results = MeminaTalkResultGroup.groups(for: talk, plans: plans)
        let resultCounts = results.map(\.countLabel).joined(separator: "   ")
        let summary = TalkCardContent.summaryPreview(for: talk)
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let open {
                    Button(action: open) {
                        row(content, summary: summary, results: results, hasAnalysis: hasAnalysis, processing: processing)
                    }
                    .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.cardFace))
                } else {
                    row(content, summary: summary, results: results, hasAnalysis: hasAnalysis, processing: processing)
                        .accessibilityElement(children: .ignore)
                }
            }
            .accessibilityLabel(content.title)
            .accessibilityValue(accessibilityValue(content, summary: summary, resultCounts: resultCounts,
                                                   processing: processing, hasAnalysis: hasAnalysis))
            .accessibilityHint(open == nil ? "" : "Open talk")
            .accessibilityIdentifier("talk-card-\(talk.id)")

        }
        .padding(contentInset)
        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.cardFace))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-card-panel-\(talk.id)")
        .padding(MeminaMobileCorners.cardInset)
    }

    private func row(_ content: TalkCardContent, summary: String?, results: [MeminaTalkResultGroup],
                     hasAnalysis: Bool, processing: MeminaTalkProcessing?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(content)
            analysisStatus(hasAnalysis: hasAnalysis, processing: processing)
            if let summary {
                MeminaTalkCardSummary(summary: summary)
                    .padding(.top, 4)
            }
            if !results.isEmpty || unviewed {
                footer(results)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
    }

    private func header(_ content: TalkCardContent) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow(alignment: .firstTextBaseline) {
                title(content)
                startTime.gridColumnAlignment(.trailing)
            }
            GridRow(alignment: .firstTextBaseline) {
                participants(content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                durationLabel
            }
        }
    }

    private func title(_ content: TalkCardContent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: content.title)
                .meminaText(.rowTitle).meminaBalancedLines()
                .foregroundStyle(T3LoginTheme.text)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .truncationMode(.tail)
                .meminaGlyphCrumbling()
            if talk.isBookmarked == true {
                T3LoginIcon(name: "bookmark", size: 12)
                    .foregroundStyle(T3LoginTheme.muted)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footer(_ results: [MeminaTalkResultGroup]) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            if !results.isEmpty {
                MeminaChatTextFlow {
                    ForEach(results) { result in
                        HStack(spacing: 5) {
                            MeminaTalkResultIcon(kind: result.kind)
                            Text(verbatim: result.countLabel)
                                .meminaText(.counter)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .chatWordGap(8)
                    }
                }
                .foregroundStyle(T3LoginTheme.muted)
            }
            if unviewed {
                if results.isEmpty { Spacer(minLength: 0) }
                Text(memina: "New").meminaText(.counter)
                    .foregroundStyle(MeminaT3.link)
                    .fixedSize()
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var startTime: some View {
        metadata(.init("Start", table: "Talks"), value: time, icon: "clock",
                 date: showsDate ? ProfileCopy.date(talk.startedAt, format: "MMM d") : nil)
            .accessibilityLabel(Text(memina: LocalizedStringResource("Started at \(time)", table: "Talks")))
            .accessibilityIdentifier("talk-card-metadata-\(talk.id)")
    }

    private var durationLabel: some View {
        metadata(.init("Duration", table: "Talks"), value: duration, icon: "watch")
            .accessibilityLabel(Text(memina: LocalizedStringResource("Duration \(duration)", table: "Talks")))
    }

    private func metadata(_ title: LocalizedStringResource, value: String, icon: String, date: String? = nil) -> some View {
        HStack(spacing: 4) {
            if let date { Text(verbatim: date) }
            MeminaInlineIcon(icon)
            if !typeSize.isAccessibilitySize { Text(memina: title) }
            Text(verbatim: value)
        }
        .meminaText(.counter)
        .monospacedDigit()
        .foregroundStyle(T3LoginTheme.muted)
        .lineLimit(1)
        .fixedSize()
        .meminaGlyphCrumbling()
    }

    private func participants(_ content: TalkCardContent) -> some View {
        let owner = talk.transcript.contains { $0.voiceID == nil } ? session?.account.profile : nil
        return HStack(spacing: 6) {
            if content.participants.isEmpty && owner == nil {
                MeminaInlineIcon("users", beside: .caption).foregroundStyle(T3LoginTheme.muted)
            } else {
                HStack(spacing: -4) {
                    if let owner { PersonAvatar(recipe: owner.avatar, photoData: owner.photoData, size: 16) }
                    ForEach(content.participants.prefix(owner == nil ? 2 : 1)) { person in
                        PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: 16)
                    }
                }
                .accessibilityHidden(true)
            }
            Text(verbatim: content.participantLabel)
                .meminaText(.caption)
                .foregroundStyle(T3LoginTheme.muted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .meminaGlyphCrumbling()
        }
    }

    @ViewBuilder private func analysisStatus(hasAnalysis: Bool, processing: MeminaTalkProcessing?) -> some View {
        if let processing {
            MeminaGlyphProgressLabel(title: processing.title, share: processing.share)
                .meminaText(.caption)
                .foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("talk-card-processing-\(talk.id)")
        } else if !hasAnalysis {
            Text(verbatim: failed ? String(memina: "Analysis failed") : String(memina: "Not analyzed yet"))
                .meminaText(.caption)
                .foregroundStyle(failed ? T3LoginTheme.error : T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(failed ? "talk-card-analysis-failed-\(talk.id)" : "talk-card-not-analyzed-\(talk.id)")
        }
    }

    private func accessibilityValue(_ content: TalkCardContent, summary: String?, resultCounts: String,
                                    processing: MeminaTalkProcessing?, hasAnalysis: Bool) -> String {
        let status = processing?.title ?? (hasAnalysis ? nil
            : failed ? String(memina: "Analysis failed") : String(memina: "Not analyzed yet"))
        let extras = [status, summary, resultCounts.isEmpty ? nil : resultCounts,
                      unviewed ? String(memina: LocalizedStringResource("New talk", table: "HomeLatest")) : nil,
                      talk.isBookmarked == true ? String(memina: "Saved") : nil].compactMap { $0 }
        let spokenDuration = TalksOverview.validDuration(talk.duration) > 0
            ? MeminaDurationFormat.precise(talk.duration) : String(memina: "Duration unavailable")
        return ([ProfileCopy.date(talk.startedAt),
                 String(memina: LocalizedStringResource("Started at \(time)", table: "Talks")),
                 String(memina: LocalizedStringResource("Duration \(spokenDuration)", table: "Talks")),
                 content.participantAccessibilityLabel] + extras).joined(separator: ", ")
    }
}

struct MeminaTalkCardSummary: View {
    let summary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(memina: "Summary").meminaText(.counter)
            } icon: {
                MeminaInlineIcon("file-text")
            }
            .foregroundStyle(T3LoginTheme.muted)
            Text(verbatim: summary)
                .meminaText(.secondary).meminaBalancedLines()
                .foregroundStyle(T3LoginTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MeminaTalkResultIcon: View {
    let kind: MeminaSymbolKind
    var role: MeminaTextRole = .counter

    var body: some View {
        if let name {
            MeminaInlineIcon(name, beside: role)
        }
    }

    private var name: String? {
        switch kind {
        case .task: "talk-task"
        case .meeting: "talk-meeting"
        case .decision: "talk-decision"
        default: nil
        }
    }
}

/// The trigger stays in the card while its two outer dots extend into the strokes of the Lucide X.
struct T3TalkMenuGlyph: View {
    let open: Bool
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    // Match the 16 pt ellipsis and 18 pt X at the endpoints of the existing Lucide assets.
    private let dotDiameter: CGFloat = 16 * 3.75 / 24
    private let dotOffset: CGFloat = 16 * 7 / 24
    private let crossStroke: CGFloat = 18 * 1.75 / 24

    var body: some View {
        ZStack {
            stroke(upper: true)
            stroke(upper: false)
            Circle().frame(width: dotDiameter, height: dotDiameter)
                .opacity(open ? 0 : 1)
        }
        .frame(width: 18, height: 18)
        .foregroundStyle(open ? T3LoginTheme.text : T3LoginTheme.muted)
        .animation(appReduced ? nil : T3LoginTheme.transition, value: open)
        .accessibilityHidden(true)
    }

    private func stroke(upper: Bool) -> some View {
        Capsule()
            .frame(width: open ? 9 * sqrt(2) + crossStroke : dotDiameter,
                   height: open ? crossStroke : dotDiameter)
            .rotationEffect(.degrees(open ? (upper ? 45 : -45) : 0))
            .offset(y: open ? 0 : (upper ? -dotOffset : dotOffset))
    }
}

/// Where memina's work on a talk stands, read from the real pipeline: the stage the server reports
/// for the take being processed, otherwise the summary and analysis statuses saved on the talk.
/// `share` orders the stages for the glyph progress; it is not a time estimate.
struct MeminaTalkProcessing: Equatable {
    let title: String
    let share: Double
}

extension MeminaTalkProcessing {
    static let waiting: Set<String> = ["pending", "processing", "queued"]

    /// The take being sent or processed right now, if it is this one.
    init?(capture: ConversationCaptureModel?, talkID: UUID) {
        guard let capture, capture.isBusy, capture.pending?.talkID == talkID else { return nil }
        guard capture.phase == .processing else { self.init(title: String(memina: "Sending to the server"), share: 0.08); return }
        switch capture.stage {
        case "queued": self.init(title: String(memina: "Waiting for the server"), share: 0.14)
        case "decoding": self.init(title: String(memina: "Preparing the recording"), share: 0.22)
        case "loading_models": self.init(title: String(memina: "Preparing speech models"), share: 0.3)
        case "identifying_speakers": self.init(title: String(memina: "Finding the speakers"), share: 0.42)
        case "transcribing": self.init(title: String(memina: "Transcribing"), share: 0.55)
        case "separating_voices": self.init(title: String(memina: "Separating voices"), share: 0.65)
        case "summary": self.init(title: String(memina: "Preparing the summary"), share: 0.78)
        case "analysis": self.init(title: String(memina: "Finding the details"), share: 0.9)
        default: self.init(title: String(memina: "Processing"), share: 0.1)
        }
    }

    init?(talk: ProfileTalk, capture: ConversationCaptureModel?) {
        if let current = MeminaTalkProcessing(capture: capture, talkID: talk.id) { self = current; return }
        if Self.waiting.contains(talk.summaryStatus ?? "") {
            self.init(title: String(memina: "Preparing the summary"), share: 0.78)
        } else if Self.waiting.contains(talk.analysisStatus ?? "") {
            self.init(title: String(memina: "Finding the details"), share: 0.9)
        } else {
            return nil
        }
    }
}
