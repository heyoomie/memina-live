import SwiftUI

struct MeminaHomeDraft: Identifiable, Equatable {
    let id: UUID
    let talkID: UUID
    let lineID: UUID?
    let sourceOffset: TimeInterval?
    let source: String
    let title: String
    let kind: ProfilePlanKind
    let date: Date?
    let schedule: String
    let detail: String
    let stored: Bool
    let hasKnownDate: Bool

    var previewExcerpt: String {
        let words = detail.split(whereSeparator: \.isWhitespace)
        guard !words.elementsEqual(title.split(whereSeparator: \.isWhitespace)) else { return "" }
        return words.joined(separator: " ")
    }

    func review(in store: PeopleStore, confirmed: Bool) -> Bool {
        stored ? store.reviewPlan(id, confirmed: confirmed)
            : store.reviewTalkResult(talkID: talkID, resultID: id, confirmed: confirmed)
    }

    static func storedPlan(_ plan: ProfilePlan, in talk: ProfileTalk) -> Self {
        let citation = plan.evidence?.first { $0.talkID == talk.id }
        let offset = citation.flatMap { source in
            talk.transcript.first { $0.id == source.lineID }?.offset
        }
        let time = plan.kind == .task ? MeminaTaskDeadline(plan).text
            : plan.date.map { ProfileCopy.date($0, format: "MMM d, HH:mm") } ?? ""
        return .init(id: plan.id, talkID: talk.id, lineID: citation?.lineID, sourceOffset: offset,
                     source: talk.title, title: plan.title, kind: plan.kind,
                     date: plan.taskDueDateOnly == true ? nil : plan.date, schedule: time,
                     detail: citation?.quote ?? plan.notes, stored: true, hasKnownDate: plan.date != nil)
    }

    static func extracted(_ result: MeminaTalkContent.Result, in talk: ProfileTalk) -> Self? {
        guard let kind = result.planKind, let citation = result.evidence.first else { return nil }
        return .init(id: result.id, talkID: talk.id, lineID: citation.segmentID, sourceOffset: citation.start,
                     source: talk.title, title: result.title, kind: kind, date: result.date,
                     schedule: result.cardSchedule,
                     detail: citation.quote, stored: false, hasKnownDate: result.date != nil || result.dateOnly != nil)
    }

    static func load(from store: PeopleStore, plans: [ProfilePlan]? = nil, conversations: [ProfileTalk]? = nil) -> [Self] {
        let known = Set(store.profilePlans.map(\.id))
        let pending = (plans ?? store.activeProfilePlans).filter { !$0.isConfirmed && !$0.isDone && $0.dismissedAt == nil }
        let sourceIDs = Set(pending.compactMap(\.sourceTalkID))
        let talks = Dictionary(store.profileTalks.lazy.filter { sourceIDs.contains($0.id) }.map { ($0.id, $0) },
                               uniquingKeysWith: { first, _ in first })
        var drafts: [(Self, Date)] = []
        for plan in pending {
            guard let sourceID = plan.sourceTalkID, let talk = talks[sourceID] else { continue }
            drafts.append((storedPlan(plan, in: talk), talk.startedAt))
        }
        for talk in (conversations ?? store.profileTalks) where talk.analysis != nil {
            for result in MeminaTalkContent(talk: talk).results {
                guard !known.contains(result.id), let draft = extracted(result, in: talk) else { continue }
                drafts.append((draft, talk.startedAt))
            }
        }
        var seen: Set<UUID> = []
        return drafts.sorted {
            if $0.0.date != $1.0.date { return ($0.0.date ?? .distantFuture) < ($1.0.date ?? .distantFuture) }
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.id.uuidString < $1.0.id.uuidString
        }.map(\.0).filter { seen.insert($0.id).inserted }
    }
}

@Observable final class MeminaHomeDraftReview {
    struct Confirmation {
        let draft: MeminaHomeDraft
        let reminderFrame: CGRect?
        var swipeSource: CGPoint? = nil
    }

    struct Acceptance: Identifiable {
        let id = UUID()
        let store: ObjectIdentifier
        let plan: ProfilePlan
        let wasStored: Bool

        func isCurrent(in library: PeopleStore) -> Bool {
            store == ObjectIdentifier(library) && library.profilePlans.contains(plan)
                && library.profileTalks.contains { $0.id == plan.sourceTalkID }
        }
    }

    var acceptance: Acceptance?
    private(set) var items: [MeminaHomeDraft] = []
    var confirmation: Confirmation?
    var error: String?
    var feedback = 0
    private var loaded: Library?

    struct Library: Equatable {
        let store: ObjectIdentifier
        let revision: Int
        let language: MeminaAppLanguage

        init(_ store: PeopleStore) {
            self.store = ObjectIdentifier(store)
            revision = store.revision
            language = MeminaLanguage.shared.current
        }
    }

    func refresh(_ store: PeopleStore) {
        let library = Library(store)
        guard loaded != library else { return }
        if let acceptance, !acceptance.isCurrent(in: store) {
            self.acceptance = nil
        }
        loaded = library
        items = MeminaHomeDraft.load(from: store)
    }

    func resolve(_ draft: MeminaHomeDraft, in store: PeopleStore, accept: Bool) -> Bool {
        // Detail screens only need to validate the open suggestion, never the entire Home queue.
        guard let talk = store.profileTalks.first(where: { $0.id == draft.talkID }),
              MeminaHomeDraft.load(from: store, plans: store.profilePlans.filter { $0.id == draft.id },
                                   conversations: draft.stored ? [] : [talk]).contains(draft) else {
            if loaded != nil { refresh(store) }
            error = String(memina: "This result changed or its sources are unavailable")
            return false
        }
        let saved = draft.review(in: store, confirmed: accept)
        guard saved else {
            error = store.errorMessage ?? String(memina: "This result changed or its sources are unavailable")
            if loaded != nil { refresh(store) }
            return false
        }
        if accept, let plan = store.profilePlans.first(where: { $0.id == draft.id }) {
            acceptance = Acceptance(store: ObjectIdentifier(store), plan: plan, wasStored: draft.stored)
        }
        items.removeAll { $0.id == draft.id }
        error = nil
        feedback += 1
        return true
    }

    func undo(_ receipt: Acceptance, in store: PeopleStore) {
        guard receipt.id == acceptance?.id, receipt.store == ObjectIdentifier(store) else { return }
        acceptance = nil
        let saved = store.undoPlanAcceptance(receipt.plan, wasStored: receipt.wasStored)
        error = saved ? nil : store.errorMessage
        if loaded != nil { refresh(store) }
    }
}

/// All three entry points use the same receipt, starting its timer only after the preview closes.
struct MeminaPlanReviewHost: ViewModifier {
    let store: PeopleStore
    let review: MeminaHomeDraftReview
    @Binding var preview: MeminaMeetingConversationSource?
    var bottomInset: CGFloat = 12
    var showsFeedback = true
    var marksTalksViewed = false
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                ZStack { acceptanceBar }
                    .animation(reduced ? nil : MeminaMotion.notice, value: review.acceptance?.id)
            }
            .fullScreenCover(item: $preview) { source in
                MeminaMeetingConversationSheet(source: source, store: store, owner: session.account.profile,
                    reviewDraft: { draft, confirmed in review.resolve(draft, in: store, accept: confirmed) })
                    .onAppear {
                        if marksTalksViewed, source.task == nil, source.draft == nil, let talk = source.talk {
                            store.markTalkViewed(talk.id)
                        }
                    }
                    .transaction { $0.disablesAnimations = false }
            }
            .transaction(value: preview?.id) { transaction in
                // The inset reader animates its own surface.
                transaction.disablesAnimations = true
                transaction.animation = nil
            }
            .meminaTalkNotice(Binding(get: { review.error }, set: { review.error = $0 }), bottom: bottomInset)
            .onChange(of: preview?.id) { _, id in
                if id != nil { review.acceptance = nil }
            }
    }

    @ViewBuilder private var acceptanceBar: some View {
        if let receipt = review.acceptance, preview == nil, showsFeedback,
           review.error == nil, receipt.isCurrent(in: store) {
            MeminaDraftAcceptedBar(plan: receipt.plan, open: {
                review.acceptance = nil
                if receipt.plan.kind == .task {
                    preview = .forTask(receipt.plan, in: store)
                } else if let talk = store.profileTalks.first(where: { $0.id == receipt.plan.sourceTalkID }) {
                    preview = .forMeeting(receipt.plan, in: talk, store: store)
                }
            }, undo: {
                review.undo(receipt, in: store)
            })
            .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
            .padding(.bottom, bottomInset)
            .id(receipt.id)
            .transition(MeminaMotion.noticeTransition(reduced: reduced))
            .task(id: receipt.id) {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, review.acceptance?.id == receipt.id else { return }
                review.acceptance = nil
            }
        }
    }
}

private struct MeminaDraftAcceptedBar: View {
    let plan: ProfilePlan
    let open: () -> Void
    let undo: () -> Void

    private var destination: String {
        if plan.kind == .task {
            return String(memina: LocalizedStringResource("Added to Tasks", table: "HomeDrafts"))
        }
        if plan.date == nil {
            return String(memina: LocalizedStringResource("Meeting saved without a time", table: "HomeDrafts"))
        }
        return String(memina: LocalizedStringResource("Added to Meetings", table: "HomeDrafts"))
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 10) {
                    MeminaTalkResultIcon(kind: plan.kind == .task ? .task : .meeting)
                        .foregroundStyle(T3LoginTheme.primary).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: destination).meminaText(.label)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: plan.title).meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted).lineLimit(1)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    T3LoginIcon(name: "chevron-right", size: 14)
                        .foregroundStyle(T3LoginTheme.muted).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("home-draft-open")
            Button(action: undo) {
                Text(memina: "Undo").meminaText(.button)
                    .foregroundStyle(T3LoginTheme.primary).fixedSize()
                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("home-draft-undo")
        }
        .buttonStyle(T3HomeControlStyle())
        .foregroundStyle(T3LoginTheme.text)
        .padding(.horizontal, 16).padding(.vertical, 7)
        .meminaPanel()
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .onAppear { AccessibilityNotification.Announcement(destination).post() }
    }
}

struct MeminaHomeDrafts: View {
    let store: PeopleStore
    let review: MeminaHomeDraftReview
    let preview: (MeminaHomeDraft) -> Void
    let openSource: (MeminaHomeDraft) -> Void
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var swipe = MeminaHomeDeckSwipe()
    @State private var deckFrame = MeminaTalkFrameBox()
    @State private var width: CGFloat = 0
    @State private var departing: MeminaHomeDraft?
    @State private var removalDirection: CGFloat = 1

    private var reduced: Bool { appReduced }
    private var title: String { String(memina: LocalizedStringResource("Unconfirmed plans", table: "HomeDrafts")) }
    private var motion: Animation? { reduced ? nil : MeminaMotion.acceptance }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading.meminaHomeArrival(.label)
            if let first = departing ?? review.items.first {
                deck(first)
            }
        }
        .padding(.bottom, 12)
        .accessibilityIdentifier("home-drafts")
        .animation(motion, value: review.items.map(\.id))
        .onChange(of: review.items.first?.id) {
            if departing == nil { swipe.reset() }
        }
    }

    private func deck(_ first: MeminaHomeDraft) -> some View {
        MeminaT3SwipeTrack(x: swipe.offset, presentation: swipe.presentation) {
            draftLayers(first, at: $0)
                // The track suppresses implicit motion during a drag. Animate card replacement inside it.
                .animation(departing == nil ? motion : nil, value: first.id)
        }
        .meminaTrackFrame(deckFrame)
        .padding(.bottom, 12)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(swipe.pan(width: width, reduced: reduced, canStart: { departing == nil && review.confirmation == nil }) {
            reviewSwipe(first, direction: $0, velocity: $1)
        })
        .sensoryFeedback(.alignment, trigger: swipe.armedDirection) { _, direction in direction != 0 }
        .meminaHomeArrival(.row, order: 1)
        .accessibilityIdentifier("home-drafts-stack")
    }

    private func draftLayers(_ first: MeminaHomeDraft, at x: CGFloat) -> some View {
        // An immediate undo can restore the outgoing card before its swipe finishes.
        let hasFront = review.items.first?.id == first.id
        let count = min(3, review.items.count + (hasFront ? 0 : 1))
        let lift = reduced ? 0 : MeminaHomeDeckSwipe.lift(x, width: width)
        let reveal = reduced ? 0 : MeminaHomeDeckSwipe.progress(abs(x) / max(1, width), from: 0.38, to: 0.70)
        let next = review.items.first { $0.id != first.id }
        let visible = [first] + (reveal > 0 ? next.map { [$0] } ?? [] : [])
        return ZStack(alignment: .top) {
            ForEach(visible) { draft in
                let front = draft.id == first.id
                article(draft, showsActions: front)
                    .scaleEffect(front ? 1 : 1 - 0.04 * (1 - lift), anchor: .bottom)
                    .rotationEffect(MeminaHomeDeckSwipe.tilt(front && !reduced ? x : 0, width: width))
                    .offset(x: front ? x : 0, y: front ? -5 * lift : (1 - lift) * 6)
                    .opacity(front ? 1 : reveal)
                    .allowsHitTesting(front && departing == nil)
                    .accessibilityHidden(!front)
                    .zIndex(front ? 3 : 1)
                    .transition(reduced ? .identity : .asymmetric(
                        insertion: .offset(y: 9).combined(with: .scale(scale: 0.96, anchor: .top)).combined(with: .opacity),
                        removal: .offset(x: 32 * removalDirection, y: -12).combined(with: .scale(scale: 0.96)).combined(with: .opacity)
                    ))
            }
            MeminaHomeDeckSwipeAction(x: x, width: width, reduced: reduced, isExiting: departing != nil,
                title: x > 0 ? acceptTitle : String(memina: "Delete"),
                glyph: x > 0 ? .accept : .delete, armedDirection: swipe.armedDirection,
                tint: x > 0 ? MeminaT3.success : MeminaT3.error)
                .zIndex(2)
        }
        .background(alignment: .bottom) {
            if count > 1 {
                ForEach(Array((1..<count).reversed()), id: \.self) { slot in
                    let depth = CGFloat(slot) - lift
                    let shape = MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer)
                    shape.fill(MeminaT3.surface)
                        .overlay { shape.strokeBorder(MeminaT3.border) }
                        .padding(.horizontal, depth * 8)
                        .offset(y: depth * 6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var acceptTitle: String {
        String(memina: LocalizedStringResource("Accept", table: "HomeDrafts"))
    }

    private func reviewSwipe(_ draft: MeminaHomeDraft, direction: CGFloat, velocity: CGFloat) {
        removalDirection = direction
        if direction < 0 {
            let frame = deckFrame.rect
            let source = frame.isEmpty ? nil : CGPoint(x: frame.maxX - 28, y: frame.midY)
            swipe.settle(to: 0, velocity: velocity, reduced: reduced, keepsArmed: true)
            review.confirmation = .init(draft: draft, reminderFrame: nil, swipeSource: source)
            return
        }

        guard review.resolve(draft, in: store, accept: true) else {
            swipe.settle(to: 0, velocity: velocity, reduced: reduced)
            return
        }
        departing = draft
        swipe.settle(to: width + 32, velocity: velocity, reduced: reduced) {
            withTransaction(Transaction(animation: nil)) {
                departing = nil
                swipe.reset()
            }
        }
    }

    private var heading: some View {
        let label = MeminaHomeSectionTitle(text: Text(verbatim: title), fillsWidth: false)
            .foregroundStyle(MeminaT3.text)
        let count = MeminaHomeCountBadge(count: review.items.count)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) { label; count }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 4) { label; count }
        }
        .foregroundStyle(MeminaT3.muted)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(review.items.count, format: .number))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home-drafts-heading")
    }

    private func article(_ draft: MeminaHomeDraft, showsActions: Bool) -> some View {
        MeminaHomeDraftCard(draft: draft, showsActions: showsActions,
                            actionsAnimation: reduced ? nil : .easeOut(duration: 0.17),
                            preview: { preview(draft) }, openSource: { openSource(draft) }, accept: {
            removalDirection = 1
            withAnimation(motion) { _ = review.resolve(draft, in: store, accept: true) }
        }, decline: {
            removalDirection = -1
            review.confirmation = .init(draft: draft, reminderFrame: nil)
        }, remind: { frame in
            review.confirmation = .init(draft: draft, reminderFrame: frame)
        })
    }
}

struct MeminaHomeDraftCard: View {
    let draft: MeminaHomeDraft
    let showsActions: Bool
    let actionsAnimation: Animation?
    let preview: () -> Void
    let openSource: () -> Void
    let accept: () -> Void
    let decline: () -> Void
    let remind: (CGRect) -> Void
    @State private var frame = MeminaTalkFrameBox()
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var sourceRowHeight: CGFloat = 44
    private let cardPadding: CGFloat = 14
    private let acceptHitInset: CGFloat = 3

    private var canRemind: Bool { draft.date.map { $0 > MeminaTestClock.fixtureNow() } ?? false }
    private var schedule: String {
        if draft.kind == .meeting, !draft.hasKnownDate { return String(memina: "Time not set") }
        return draft.schedule
    }

    private func titleText(_ text: String) -> some View {
        Text(verbatim: text)
            .meminaText(.section)
            .foregroundStyle(MeminaT3.text)
    }

    private func captionText(_ text: String) -> some View {
        Text(verbatim: text)
            .meminaText(.caption)
            .foregroundStyle(MeminaT3.muted)
    }

    private var planInfo: some View {
        let kind = HStack(spacing: 5) {
            MeminaTalkResultIcon(kind: draft.kind == .meeting ? .meeting : .task)
            Text(verbatim: draft.kind.title)
                .meminaText(.counter)
        }
        .foregroundStyle(MeminaT3.muted)
        let time = HStack(spacing: 5) {
            T3LoginIcon(name: draft.kind == .meeting ? "calendar-days" : "clock", size: 13)
                .accessibilityHidden(true)
            captionText(schedule)
        }
        .foregroundStyle(MeminaT3.muted)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                kind
                time
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                kind
                time.fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
        }
        .padding(.trailing, canRemind ? 38 : 0)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            summaryHeader
            let excerpt = draft.previewExcerpt
            // SwiftUI reserves only one line for an empty Text, even with reservesSpace.
            captionText(excerpt.isEmpty ? "\u{00a0}" : excerpt)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: draft.detail))
                .accessibilityHidden(excerpt.isEmpty)
        }
    }

    private var summaryHeader: some View {
        Button(action: preview) {
            VStack(alignment: .leading, spacing: 0) {
                planInfo
                MeminaHomeCardDisclosure {
                    titleText(draft.title)
                        .lineLimit(1, reservesSpace: true)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(MeminaSoftPressStyle())
        .accessibilityLabel(Text(verbatim: [draft.kind.title, draft.title, schedule].joined(separator: ", ")))
        .accessibilityIdentifier("home-draft-title")
        .overlay(alignment: .topTrailing) {
            if canRemind {
                Button { remind(frame.rect) } label: {
                    T3LoginIcon(name: "bell", size: 17)
                        .foregroundStyle(MeminaT3.muted)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(MeminaSoftPressStyle())
                .padding(.trailing, -cardPadding)
                .accessibilityLabel(Text(memina: LocalizedStringResource("Remind me", table: "HomePlaceholders")))
                .accessibilityIdentifier("home-draft-reminder")
                .opacity(showsActions ? 1 : 0)
                .animation(actionsAnimation, value: showsActions)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            summary
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
            layout {
                Button(action: openSource) {
                    HStack(spacing: 6) {
                        MeminaSourceIcon().accessibilityHidden(true)
                        if let offset = draft.sourceOffset, offset.isFinite, offset >= 0 {
                            MeminaSourceTimestamp(offset: offset)
                        }
                        Text(verbatim: draft.source)
                            .meminaText(.counter)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(MeminaT3.muted)
                    .frame(maxWidth: .infinity, minHeight: max(44, sourceRowHeight), alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(MeminaSoftPressStyle())
                .accessibilityIdentifier("home-draft-source")

                HStack(spacing: 6) {
                    Button(role: .destructive, action: decline) {
                        T3LoginIcon(name: "trash-2", size: 18)
                            .foregroundStyle(MeminaT3.error).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(MeminaSoftPressStyle())
                    .accessibilityLabel(Text(memina: LocalizedStringResource("Decline", table: "HomeDrafts")))
                    .accessibilityIdentifier("home-draft-decline")
                    Button(action: accept) {
                        Text(memina: LocalizedStringResource("Accept", table: "HomeDrafts"))
                            .meminaText(.button)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                            .frame(minHeight: 38)
                            .background(MeminaT3.primary, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.innerRadius(
                                outerRadius: MeminaMobileCorners.largeContainer, inset: cardPadding)))
                            .padding(.vertical, acceptHitInset)
                            .contentShape(.rect)
                    }
                    .buttonStyle(MeminaSoftPressStyle())
                    .accessibilityIdentifier("home-draft-accept")
                }
                .layoutPriority(1)
            }
            .opacity(showsActions ? 1 : 0)
            .animation(actionsAnimation, value: showsActions)
        }
        .padding(.horizontal, cardPadding)
        .padding(.bottom, cardPadding - acceptHitInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer)
        .meminaTrackFrame(frame)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-draft-card-\(draft.id)")
    }
}

/// Reserve the preview height while keeping the complete text available to accessibility tools.
struct MeminaHomePreviewLines: ViewModifier {
    let count: Int
    let label: String
    let reservesSpace: Bool

    init(_ count: Int, label: String, reservesSpace: Bool = false) {
        self.count = count
        self.label = label
        self.reservesSpace = reservesSpace
    }

    func body(content: Content) -> some View {
        content.lineLimit(count, reservesSpace: reservesSpace)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                content.fixedSize(horizontal: false, vertical: true)
            }
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
    }
}
