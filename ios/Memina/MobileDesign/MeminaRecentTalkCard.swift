import SwiftUI

/// What one Recent talk card shows. The saved analysis is validated once here, not on every redraw.
struct MeminaRecentTalkPreview {
    struct Counts: Equatable {
        let tasks: Int
        let meetings: Int
        let decisions: Int
    }
    let record: HomeOverview.Record
    let content: MeminaHomeRecentContent
    let counts: Counts?

    init(record: HomeOverview.Record, plans: [ProfilePlan]) {
        self.record = record
        guard let talk = record.talk else {
            content = MeminaHomeRecentContent(record: record, analysis: nil)
            counts = nil
            return
        }
        let reading = MeminaTalkContent(talk: talk)
        let analysis = reading.analysis
        content = MeminaHomeRecentContent(record: record, analysis: analysis)
        guard analysis != nil else { counts = nil; return }
        let fresh = reading.results.filter { result in
            result.planKind != nil && !plans.contains { $0.id == result.id && $0.sourceTalkID == talk.id && ($0.isConfirmed || $0.dismissedAt != nil) }
        }
        counts = Counts(tasks: fresh.filter { $0.kind == .task }.count,
                        meetings: fresh.filter { $0.kind == .meeting }.count,
                        decisions: reading.results.filter { $0.kind == .decision }.count)
    }

    init(talk: ProfileTalk, plans: [ProfilePlan]) {
        self.init(record: HomeOverview.Record(id: talk.id, start: talk.startedAt,
            duration: TalksOverview.validDuration(talk.duration), talk: talk, pending: nil), plans: plans)
    }
}

/// A recent conversation and its source metadata, used in a person's profile and talk history.
struct MeminaRecentTalkCard: View {
    let preview: MeminaRecentTalkPreview?
    let people: [PersonProfile]
    let owner: AccountProfile
    /// Without a label the card opens with its date alone.
    var label: LocalizedStringResource? = "Recent talk"
    var showsSummary = true
    var identifier = "home-recent"
    /// On that person's own pages their name says nothing new, so only the others are listed.
    var hiddenPerson: UUID? = nil
    var openPending: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            if let preview, let talk = preview.record.talk {
                NavigationLink(value: talk.id) { card(preview) }
                    .buttonStyle(T3HomeControlStyle.disclosure).accessibilityIdentifier("\(identifier)-open")
            } else if let preview {
                Button(action: openPending) { card(preview) }
                    .buttonStyle(T3HomeControlStyle.disclosure).accessibilityIdentifier("\(identifier)-open-pending")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    headerLabel
                    MeminaEmptyCard(title: Text(memina: "No recent conversations"))
                }
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("\(identifier)-talk")
    }

    private func card(_ preview: MeminaRecentTalkPreview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    headerLabel
                    headerDate(preview)
                }
            } else {
                // One line while both fit; a longer translation drops the date below.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) {
                        headerLabel.lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        headerDate(preview)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        headerLabel
                        headerDate(preview)
                    }
                }
            }
            let summary = showsSummary ? preview.content.summary : nil
            Text(verbatim: summary ?? preview.record.title)
                .meminaText(.rowTitle).meminaBalancedLines()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("\(identifier)-title")
                .accessibilityValue(summary == nil ? "Conversation title" : "Conversation summary")
            if showsSummary, let notice = preview.content.notice {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    MeminaPieceIcon(notice.icon, size: 13)
                        .foregroundStyle(notice.isFailure ? MeminaT3.warning : MeminaT3.muted)
                    Text(notice.label).meminaText(.caption)
                        .foregroundStyle(MeminaT3.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.top, 6).accessibilityElement(children: .combine)
                    .accessibilityIdentifier("\(identifier)-status")
            }
            footer(preview).padding(.top, 8)
        }.padding(14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .foregroundStyle(MeminaT3.text)
            .meminaPanel(radius: MeminaMobileCorners.largeContainer)
            .contentShape(.rect)
    }

    @ViewBuilder private var headerLabel: some View {
        if let label {
            Text(memina: label).meminaText(.caption).foregroundStyle(MeminaT3.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier)-label")
        }
    }

    private func headerDate(_ preview: MeminaRecentTalkPreview) -> some View {
        HStack(spacing: 8) {
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(verbatim: ProfileCopy.date(preview.record.start, format: Calendar.current.isDateInToday(preview.record.start) ? "HH:mm" : "MMM d, HH:mm"))
                .meminaText(.counter)
                .foregroundStyle(MeminaT3.muted).monospacedDigit()
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            T3LoginIcon(name: "arrow-up-right", size: 14)
                .foregroundStyle(MeminaT3.muted).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func footer(_ preview: MeminaRecentTalkPreview) -> some View {
        if let talk = preview.record.talk {
            let content = TalkVoicesContent(talk: talk, people: people, owner: owner, includePortraits: false)
            let voices = content.voices.filter { $0.id != hiddenPerson?.uuidString }
            if hiddenPerson == nil || !voices.isEmpty {
                let metadata = stats(preview)
                let names = participants(voices, content: content)
                let stacked = VStack(alignment: .leading, spacing: 8) {
                    metadata
                    names
                }
                if typeSize.isAccessibilitySize {
                    stacked
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            metadata.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            names.fixedSize(horizontal: true, vertical: false)
                        }
                        stacked
                    }
                }
            } else {
                stats(preview)
            }
        } else {
            stats(preview)
        }
    }

    private func participants(_ voices: [TalkVoicesContent.Voice], content: TalkVoicesContent) -> some View {
        let shown = Array(voices.prefix(2))
        let extra = max(0, voices.count - shown.count) + content.additionalParticipants
        return HStack(spacing: 6) {
            HStack(spacing: -7) {
                ForEach(shown) { voice in
                    PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: 20)
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(MeminaT3.surface, lineWidth: 1) }
                }
            }.accessibilityHidden(true)
            Text(shown.isEmpty ? String(memina: "Not identified") : shown.map { ($0.name.components(separatedBy: " ").first ?? $0.name) + ($0.suggested ? "?" : "") }.joined(separator: ", ") + (extra > 0 ? " +\(extra)" : ""))
                .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityIdentifier("\(identifier)-people")
            .accessibilityLabel("Participants")
            .accessibilityValue(voices.map { $0.suggested ? String(memina: "\($0.name), suggested match") : $0.name }.joined(separator: "; ")
                + (content.additionalParticipants > 0 ? "; " + String(memina: "\(content.additionalParticipants) not identified") : ""))
    }

    private func stats(_ preview: MeminaRecentTalkPreview) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { duration(preview.record); findings(preview.counts) }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { duration(preview.record); findings(preview.counts) }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 8) { duration(preview.record); findings(preview.counts) }
                }
            }
        }.meminaText(.counter).foregroundStyle(MeminaT3.muted)
            .accessibilityElement(children: .contain).accessibilityIdentifier("\(identifier)-stats")
    }

    private func duration(_ record: HomeOverview.Record) -> some View {
        HStack(spacing: 5) {
            MeminaInlineIcon("clock")
            Text(MeminaDurationFormat.standard(record.duration)).monospacedDigit()
        }.fixedSize().accessibilityElement(children: .combine).accessibilityLabel("\(MeminaDurationFormat.standard(record.duration)) recorded")
    }

    @ViewBuilder private func findings(_ counts: MeminaRecentTalkPreview.Counts?) -> some View {
        if let counts {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                finding(counts.tasks, label: "\(counts.tasks) new tasks", kind: .task)
                finding(counts.meetings, label: "\(counts.meetings) new meetings", kind: .meeting)
                finding(counts.decisions, label: "\(counts.decisions) decisions", kind: .decision)
            }
        }
    }

    private func finding(_ count: Int, label: LocalizedStringResource, kind: MeminaSymbolKind) -> some View {
        HStack(spacing: 5) {
            MeminaTalkResultIcon(kind: kind)
            Text("\(count)").monospacedDigit()
        }.fixedSize().accessibilityElement(children: .combine).accessibilityLabel(Text(label))
    }
}
