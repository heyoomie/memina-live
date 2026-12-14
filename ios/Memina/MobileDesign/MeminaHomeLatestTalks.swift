import SwiftUI
import UIKit
import CoreText

enum MeminaLatestTalkMetadata {
    static func duration(_ talk: ProfileTalk) -> String {
        guard talk.duration.isFinite, talk.duration > 0 else { return String(memina: "No data") }
        return talk.duration < 60 ? MeminaDurationFormat.precise(talk.duration) : MeminaDurationFormat.compact(talk.duration)
    }

    static func participants(_ content: TalkVoicesContent, fallback: String, people: [PersonProfile]) -> String {
        let shown = Array(content.voices.prefix(2))
        guard !shown.isEmpty else { return fallback }
        func key(_ value: String) -> String { value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }
        let counts = Dictionary(grouping: people.filter { !$0.firstName.isEmpty }, by: { key($0.firstName) }).mapValues(\.count)
        let names = shown.map { voice in
            var name = voice.name
            if voice.kind == .person, let first = voice.name.split(whereSeparator: \.isWhitespace).first,
               counts[key(String(first)), default: 0] < 2 { name = String(first) }
            return name + (voice.suggested ? "?" : "")
        }
        let extra = max(0, content.voices.count - shown.count) + content.additionalParticipants
        return names.joined(separator: ", ") + (extra > 0 ? " +\(extra)" : "")
    }
}

/// A bounded read-only projection of the same date selection used by Talks.
struct MeminaLatestTalksContent {
    static let maximumCount = 3
    let talks: [ProfileTalk]
    let total: Int

    init(talks: [ProfileTalk], filter: MeminaTalkDateFilter, calendar: Calendar = .current) {
        guard !talks.isEmpty else {
            self.talks = []
            total = 0
            return
        }
        let window = filter.instantRange(calendar: calendar)
        var latest: [Int] = []
        var total = 0
        var seen = Set<UUID>()
        for index in talks.indices {
            let start = talks[index].startedAt
            guard filter.includes(talks[index], window: window, calendar: calendar),
                  seen.insert(talks[index].id).inserted else { continue }
            total += 1
            let position = latest.firstIndex {
                let existing = talks[$0].startedAt
                return start > existing || (start == existing && talks[index].id.uuidString < talks[$0].id.uuidString)
            } ?? latest.endIndex
            if position < Self.maximumCount {
                latest.insert(index, at: position)
                if latest.count > Self.maximumCount { latest.removeLast() }
            }
        }
        self.talks = latest.map { talks[$0] }
        self.total = total
    }

    @MainActor final class Cache {
        private struct Key: Equatable {
            let revision: Int
            let filter: MeminaTalkDateFilter
            let calendar: Calendar
        }

        private weak var store: PeopleStore?
        private var entry: (key: Key, content: MeminaLatestTalksContent)?

        func content(store: PeopleStore, filter: MeminaTalkDateFilter, calendar: Calendar = .current) -> MeminaLatestTalksContent {
            let key = Key(revision: store.revision, filter: filter, calendar: calendar)
            if self.store === store, let entry, entry.key == key { return entry.content }
            let content = MeminaLatestTalksContent(talks: store.profileTalks, filter: filter, calendar: calendar)
            self.store = store
            entry = (key, content)
            return content
        }
    }
}

/// WHOOP's activity-row composition adapted to saved memina talks and the audited T3 tokens.
struct MeminaHomeLatestTalks: View {
    let store: PeopleStore
    let filter: MeminaTalkDateFilter
    let openTalk: (UUID) -> Void
    let showActions: (UUID, CGRect) -> Void
    let menuTalkID: UUID?
    let viewAll: () -> Void
    let showAllDates: () -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var badgeFontSize = 12.0
    @State private var latestTalks = MeminaLatestTalksContent.Cache()

    var body: some View {
        let content = latestTalks.content(store: store, filter: filter)
        let sectionInset = MeminaHomeSectionLayout.layerInset * 2
        VStack(alignment: .leading, spacing: MeminaHomeSectionLayout.spacing) {
            header(opensAllDates: content.talks.isEmpty && !store.profileTalks.isEmpty)
                .padding(.horizontal, sectionInset)
                .meminaHomeArrival(.label)
            if content.talks.isEmpty {
                empty.meminaHomeArrival(.row, order: 1)
            } else {
                let width = badgeWidth(content.talks)
                ForEach(Array(content.talks.enumerated()), id: \.element.id) { index, talk in
                    MeminaHomeLatestTalkRow(talk: talk, people: store.visiblePeople, owner: session.account.profile,
                        badgeWidth: width, unviewed: store.isTalkUnviewed(talk), menuOpen: menuTalkID == talk.id,
                        open: { openTalk(talk.id) }, showActions: { showActions(talk.id, $0) })
                        .meminaHomeArrival(.row, order: index + 1)
                }
            }
        }
        .padding(.top, sectionInset + 4)
        .padding(.bottom, content.talks.isEmpty ? 0 : sectionInset)
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-latest-talks")
    }

    private func badgeWidth(_ talks: [ProfileTalk]) -> CGFloat {
        guard let base = UIFont(name: MDSFont.name(.medium), size: badgeFontSize) else { return 68 }
        let descriptor = base.fontDescriptor.addingAttributes([.featureSettings: [
            [UIFontDescriptor.FeatureKey.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]
        ]])
        let font = UIFont(descriptor: descriptor, size: badgeFontSize)
        let textWidth = talks.map { (MeminaLatestTalkMetadata.duration($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return max(68, ceil(textWidth) + 38)
    }

    private func header(opensAllDates: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            MeminaHomeSectionTitle(text: Text("Latest talks", tableName: "HomeLatest"))
                .accessibilityIdentifier("home-latest-heading")
            Button(action: opensAllDates ? showAllDates : viewAll) {
                MeminaHomeSectionAction(title: Text(memina: "All talks"))
            }
            .buttonStyle(T3HomeControlStyle())
            // Keep a full touch target above the compact visual heading, clear of the first row.
            .frame(height: typeSize.isAccessibilitySize ? nil : MeminaHomeSectionLayout.headerHeight, alignment: .bottom)
            .accessibilityIdentifier("home-latest-view-all")
            .layoutPriority(1)
        }
        .padding(.horizontal, 4)
    }

    private var empty: some View {
        let libraryIsEmpty = store.profileTalks.isEmpty
        let title: Text
        if libraryIsEmpty {
            title = Text(memina: "Your conversations start here")
        } else if let range = filter.range, range.lowerBound == range.upperBound {
            title = Text("No talks on this day", tableName: "HomeLatest")
        } else {
            title = Text(memina: "No talks on these dates")
        }
        return MeminaHomeEmptyState(title: title)
            .accessibilityIdentifier("home-latest-empty")
    }
}

struct MeminaHomeLatestTalkRow: View {
    let talk: ProfileTalk
    let people: [PersonProfile]
    let owner: AccountProfile
    let badgeWidth: CGFloat
    let unviewed: Bool
    let menuOpen: Bool
    let open: () -> Void
    let showActions: (CGRect) -> Void
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var avatarSize = 16.0
    @State private var rowFrame = MeminaTalkFrameBox()
    @State private var held = false
    private var badgeInset: CGFloat { typeSize.isAccessibilitySize ? 12 : 8 }
    private var validDuration: TimeInterval? {
        talk.duration.isFinite && talk.duration > 0 && talk.duration <= 31_536_000 ? talk.duration : nil
    }
    private var duration: String {
        MeminaLatestTalkMetadata.duration(talk)
    }

    var body: some View {
        let content = TalkCardContent(talk: talk, people: people)
        let voices = TalkVoicesContent(talk: talk, people: people, owner: owner, includePortraits: false)
        Button { if held { held = false } else { open() } } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 12) {
                        durationBadge
                        information(content, voices: voices)
                        timeRange
                    }
                    .padding(badgeInset)
                } else {
                    HStack(alignment: .center, spacing: 8) {
                        durationBadge
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                MeminaHomeCardDisclosure {
                                    Text(content.title).meminaText(.planTitle)
                                        .lineLimit(typeSize > .large ? 3 : 1)
                                        .truncationMode(.tail)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if talk.isBookmarked == true { T3LoginIcon(name: "bookmark", size: 12).foregroundStyle(T3LoginTheme.muted) }
                                if unviewed { newTalkLabel }
                            }
                            HStack(spacing: 8) {
                                participants(content, voices: voices)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                timeRange
                            }
                            if failed {
                                Text(failureTitle).meminaText(.caption)
                                    .foregroundStyle(T3LoginTheme.error)
                                    .lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, badgeInset).padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, minHeight: MeminaHomeSectionLayout.rowHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(selected: menuOpen, radius: MeminaHomeSectionLayout.rowRadius))
        .meminaPanel(radius: MeminaHomeSectionLayout.rowRadius)
        .meminaTrackFrame(rowFrame)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
            held = true
            showActions(rowFrame.rect)
        })
        .onChange(of: menuOpen) { _, open in if !open { held = false } }
        .accessibilityLabel(content.title)
        .accessibilityValue("\(timeDescription()), \(ConversationDuration.text(validDuration)), \(content.participantAccessibilityLabel)\(unviewed ? ", " + String(memina: LocalizedStringResource("New talk", table: "HomeLatest")) : "")\(statusTitle.map { ", " + $0 } ?? "")")
        .accessibilityHint("Open talk")
        .accessibilityAction(named: Text("Talk actions", tableName: "HomeLatest")) { showActions(rowFrame.rect) }
        .accessibilityIdentifier("home-latest-talk-\(talk.id)")
    }

    private var durationBadge: some View {
        HStack(spacing: 4) {
            if processing != nil {
                T3OnboardingLoader(size: 18)
                    .environment(\.meminaPieceReduceMotion, reduceMotion || !isVisible)
                    .accessibilityHidden(true)
            } else {
                T3LoginIcon(name: "audio-lines", size: 18)
                    .meminaHomeArrival(.icon, order: 1)
                Text(duration).meminaText(.counter)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(width: badgeWidth)
        .frame(minHeight: 32)
        .background(T3LoginTheme.primary, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.innerRadius(
            outerRadius: MeminaHomeSectionLayout.rowRadius, inset: badgeInset)))
    }

    private func information(_ content: TalkCardContent, voices: TalkVoicesContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MeminaHomeCardDisclosure {
                Text(content.title)
                    .meminaText(.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if unviewed { newTalkLabel }
            participants(content, voices: voices)
            if failed {
                Text(failureTitle).meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private var newTalkLabel: some View {
        Text(verbatim: String(memina: "New"))
            .meminaText(.counter)
            // The T3 Standard dark update foreground has better text contrast than primary.
            .foregroundStyle(MeminaT3.link)
            .fixedSize()
            .accessibilityHidden(true)
    }

    private func participants(_ content: TalkCardContent, voices: TalkVoicesContent) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: -4) {
                ForEach(voices.voices.prefix(2)) { voice in
                    PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: avatarSize)
                }
            }.accessibilityHidden(true)
            Text(typeSize.isAccessibilitySize ? content.participantLabel : MeminaLatestTalkMetadata.participants(voices, fallback: content.participantLabel, people: people)).meminaText(.caption)
                .foregroundStyle(T3LoginTheme.muted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var failed: Bool { talk.summaryStatus == "failed" || talk.analysisStatus == "failed" }
    private var failureTitle: String { String(memina: "Processing failed") }
    private var processing: MeminaTalkProcessing? {
        failed ? nil : MeminaTalkProcessing(talk: talk, capture: nil)
    }
    private var statusTitle: String? { failed ? failureTitle : processing?.title }

    private var timeRange: some View {
        let showsEnd = endDate.map {
            !Calendar.current.isDate(talk.startedAt, equalTo: $0, toGranularity: .minute)
        } ?? true
        return Group {
            if typeSize.isAccessibilitySize {
                Text(verbatim: timeDescription(includeEnd: showsEnd))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 4) {
                    Text(ProfileCopy.date(talk.startedAt, format: "HH:mm"))
                    if showsEnd {
                        T3LoginIcon(name: "arrow-right", size: 10)
                        Text(endTime)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .meminaText(.counter)
        .foregroundStyle(T3LoginTheme.muted)
        .monospacedDigit()
        .accessibilityHidden(true)
    }

    private var endDate: Date? {
        validDuration.map { talk.startedAt.addingTimeInterval($0) }
    }

    private var endTime: String {
        guard let end = endDate else { return String(memina: "No data") }
        return ProfileCopy.date(end, format: Calendar.current.isDate(talk.startedAt, inSameDayAs: end) ? "HH:mm" : "MMM d, HH:mm")
    }

    private func timeDescription(includeEnd: Bool = true) -> String {
        let start = String(memina: LocalizedStringResource("Start", table: "HomeLatest"))
        let startTime = "\(start): \(ProfileCopy.date(talk.startedAt, format: "MMM d, HH:mm"))"
        guard includeEnd else { return startTime }
        let end = String(memina: LocalizedStringResource("End", table: "HomeLatest"))
        return "\(startTime), \(end): \(endTime)"
    }
}
