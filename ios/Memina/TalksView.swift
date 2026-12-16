import SwiftUI

/// Talks and People read the same saved conversations and the same demo switch
struct TalksView: View {
    @Environment(AppSession.self) private var session
    @State private var cardArrivals = MeminaCardArrivalLedger()
    @State private var showsCapture = false
    @Bindable var store: PeopleStore
    var allowsDetails = true
    var bookmarksOnly = false
    var homeRequest = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.bandDockHeight) private var dockHeight
    @State private var retainedDockHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var listControlsHeight: CGFloat = 0
    @State private var selectedTalk: TalkRoute?
    @Environment(\.meminaLaunchOptions) private var launchOptions
    #if DEBUG
    @State private var openedTalkPreview = false
    #endif
    @State private var deletion: Deletion?
    /// A deleted talk waits hidden for five seconds with Undo before it is removed.
    @State private var removedTalk: RemovedTalk?
    @Environment(MeminaGlyphCrumbles.self) private var crumbles: MeminaGlyphCrumbles?
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var openTalkActions: AnyHashable?
    @State private var notice: String?
    /// Cache the list using the inputs already available on its first layout.
    @State private var listCache = TalksListContent.Cache()
    private var dateFilter: MeminaTalkDateFilter { session.libraryDateFilter }
    @State private var page = MeminaPageWindow()
    @State private var searchQuery = ""
    @State private var searchOpen = false
    @State private var searchFilter = MeminaSearchUnit.Filter.all
    @State private var closedGroups = Set<TalksListGroup>()
    @State private var groupTransitions: [TalksListGroup: UUID] = [:]
    private var searchTerm: String { searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var favoritesOnly: Bool { bookmarksOnly || searchFilter == .favorites }
    private var listKey: TalksListContent.Key {
        .init(talks: store.profileTalks, people: store.people, search: searchTerm,
              favoritesOnly: favoritesOnly, range: dateFilter.range, hidden: removedTalk?.talk.id)
    }

    enum EmptyReason: Equatable {
        case search, dates, bookmarks, recordings

        var artwork: MeminaMiEmptyState.Artwork {
            switch self {
            case .recordings: .talks
            case .bookmarks: .saved
            case .search, .dates: .search
            }
        }

        /// The visible list is already empty. Check whether anything is available on other dates.
        static func resolve(searching: Bool, favoritesOnly: Bool, dateRestricted: Bool,
                            talks: [ProfileTalk], hidden: UUID?, hasPending: Bool) -> Self? {
            if searching { return .search }
            if dateRestricted && talks.contains(where: {
                $0.id != hidden && (!favoritesOnly || $0.isBookmarked == true)
            }) { return .dates }
            if favoritesOnly { return .bookmarks }
            return hasPending ? nil : .recordings
        }
    }

    private func emptyTitle(_ emptyReason: EmptyReason) -> String {
        switch emptyReason {
        case .search: favoritesOnly ? String(memina: "No matches in Favorites") : String(memina: "No matches")
        case .dates: favoritesOnly ? String(memina: "No favorites in this period") : String(memina: "No talks in this period")
        case .bookmarks: String(memina: "No favorites yet")
        case .recordings: String(memina: "Your first talk")
        }
    }

    private func emptyMessage(_ emptyReason: EmptyReason) -> String {
        switch emptyReason {
        case .search: favoritesOnly ? String(memina: "We checked all dates. Try a different word or name.")
                                    : String(memina: "Try another word or name. We searched all dates.")
        case .dates: favoritesOnly ? String(memina: "See saved talks from other dates.")
                                   : String(memina: "Choose different dates or see all your talks.")
        case .bookmarks: String(memina: "Swipe left on a talk to add it to Favorites.")
        case .recordings: canManage ? String(memina: "Record on this iPhone or use your Memina band.")
                                              : String(memina: "Record a conversation with your Memina band to see it here.")
        }
    }
    private func emptyActionTitle(_ emptyReason: EmptyReason) -> String? {
        switch emptyReason {
        case .search: String(memina: "Clear search")
        case .dates: String(memina: "Show all dates")
        case .bookmarks: bookmarksOnly ? nil : String(memina: "Show all talks")
        case .recordings: nil
        }
    }
    private func clearEmptyFilter(_ emptyReason: EmptyReason) {
        switch emptyReason {
        case .search: searchQuery = ""
        case .dates: session.libraryDateFilter = MeminaTalkDateFilter()
        case .bookmarks: searchFilter = .all
        case .recordings: break
        }
    }

    private enum Deletion: Identifiable {
        case recording(ConversationCaptureModel.Pending)
        case talk(ProfileTalk)
        var id: UUID { switch self { case .recording(let value): value.id; case .talk(let value): value.id } }
        var title: String { switch self { case .recording: String(memina: "Delete recording"); case .talk: String(memina: "Delete talk") } }
        /// Names what goes, so the confirmation is never about an anonymous item.
        var subject: String {
            switch self {
            case .recording(let value): String(memina: "Recording from \(ProfileCopy.date(value.startedAt, format: "MMM d, HH:mm"))")
            case .talk(let value): TalkCardContent(talk: value, people: []).title
            }
        }
        var message: String { String(memina: "This removes it from your iPhone\nThe server keeps any copy it already received") }
    }
    private struct RemovedTalk {
        let talk: ProfileTalk
        let startedAt: Date
        static let duration: TimeInterval = 5
        var deadline: Date { startedAt.addingTimeInterval(Self.duration) }
    }
    private var canManage: Bool { session.usesOwnLibrary && !store.isDemo }
    private var capture: ConversationCaptureModel { session.activeCapture }
    private var recordings: [ConversationCaptureModel.Pending] { store.isDemo ? [] : session.pendingRecordings }
    private var unprocessedRecordings: [ConversationCaptureModel.Pending] {
        let pending = recordings
        guard !pending.isEmpty else { return [] }
        let savedIDs = Set(store.profileTalks.map(\.id))
        return pending.filter { !savedIDs.contains($0.talkID) }
    }
    private let listTopInset = T3TalksSearch.topInset
    private func showsDayHeaders(for list: TalksListContent) -> Bool {
        bookmarksOnly || list.searchesAllDates || dateFilter.range == nil
            || dateFilter.range?.lowerBound != dateFilter.range?.upperBound
    }

    private func listControls(for list: TalksListContent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !bookmarksOnly {
                T3TalksSearch(query: $searchQuery, isOpen: $searchOpen, filter: $searchFilter)
                    .padding(.bottom, T3TalksSearch.bottomSpacing)
            }
            if canManage {
                Button {
                    Task {
                        guard await session.developer.prepareNewRecording() else { return }
                        showsCapture = true
                        session.developer.startRecording(pairing: session.serverPairing)
                    }
                } label: {
                    HStack(spacing: 8) {
                        T3LoginIcon(name: "mic", size: 16)
                        Text("Record talk").meminaText(.button)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                }
                .foregroundStyle(T3LoginTheme.text)
                .background {
                    RoundedRectangle(cornerRadius: MeminaMobileCorners.control).fill(T3LoginTheme.control).frame(height: 36)
                }
                .buttonStyle(T3HomeControlStyle(visualHeight: 36))
                .disabled(!session.developer.canBeginRecording)
                .accessibilityIdentifier("talks-record")
                .padding(.bottom, 12)
            }
            if let error = store.errorMessage, !store.isDemo {
                Text(Copy.clean(error)).meminaText(.caption).foregroundStyle(T3LoginTheme.error)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
            }
            let pendingRows = unprocessedRecordings
            if !pendingRows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("On this iPhone").meminaText(.label)
                        .foregroundStyle(T3LoginTheme.text)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    MeminaPagedRows(pendingRows) { pending in
                        if pending.id != pendingRows.first?.id { rowDivider }
                        recordingRow(pending)
                    }
                }.padding(.bottom, 16)
            }
            if list.searchesAllDates && !list.talks.isEmpty {
                Text(verbatim: String(memina: "\(list.talks.count) talks across all dates"))
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    .padding(.bottom, 8).accessibilityIdentifier("talks-search-scope")
            }
        }
    }

    var body: some View {
        let key = listKey
        let list = listCache.content(for: key, calendar: .current, locale: locale)
        let isEmpty = list.talks.isEmpty
        let emptyReason = isEmpty ? EmptyReason.resolve(searching: !searchTerm.isEmpty, favoritesOnly: favoritesOnly,
            dateRestricted: dateFilter.range != nil, talks: store.profileTalks, hidden: removedTalk?.talk.id,
            hasPending: !unprocessedRecordings.isEmpty) : nil
        let measuresControls = emptyReason != nil && !bookmarksOnly
        let showsDayHeaders = showsDayHeaders(for: list)
        let plansByTalk = Dictionary(grouping: store.profilePlans, by: \.sourceTalkID)
        let groups = favoritesOnly || list.searchesAllDates ? [] : listCache.groups(
            for: list, revision: store.revision, viewedIDs: store.viewedTalkIDs, plansByTalk: plansByTalk)
        // An opening group enables paging once the footer has reached the end of the list.
        let total = groups.isEmpty ? list.talks.count : groups.lazy
            .filter { !closedGroups.contains($0.kind) && groupTransitions[$0.kind] == nil }
            .map { $0.talks.count }.max() ?? 0
        TalksNavigationContainer(embedded: bookmarksOnly) {
            MeminaRefreshScroll(scrollsBehindHeader: !bookmarksOnly) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    listControls(for: list)
                        .onGeometryChange(for: CGFloat?.self) {
                            measuresControls ? $0.size.height : nil
                        } action: { height in
                            if let height { listControlsHeight = height }
                        }
                    if let emptyReason {
                        MeminaMiEmptyState(title: emptyTitle(emptyReason), message: emptyMessage(emptyReason),
                            titleIdentifier: "talks-empty", actionTitle: emptyActionTitle(emptyReason),
                            action: { clearEmptyFilter(emptyReason) },
                            artwork: emptyReason.artwork,
                            pageLayout: bookmarksOnly ? nil : .init(viewportHeight: viewportHeight,
                                bottomInset: retainedDockHeight + 24, sectionTop: listTopInset + listControlsHeight))
                            .modifier(TalksFavoritesArrival(enabled: emptyReason == .bookmarks && !bookmarksOnly))
                            .frame(minHeight: bookmarksOnly ? max(280, viewportHeight - retainedDockHeight - (canManage ? 140 : 48)) : nil)
                            .accessibilityIdentifier("talks-empty-state")
                    } else if !isEmpty {
                        if groups.isEmpty {
                            datedRows(in: list, plans: plansByTalk, showsDayHeaders: showsDayHeaders)
                        } else {
                            ForEach(groups) { group in
                                groupedRows(group, plans: plansByTalk, showsDate: showsDayHeaders)
                            }
                        }
                    }
                    MeminaPageFooter(page: page, total: total,
                                     identifier: "talks-load-more", t3: true)
                }
                .padding(.horizontal, 16).padding(.top, listTopInset)
                .padding(.bottom, retainedDockHeight + 24)
            }
            .onGeometryChange(for: CGFloat?.self) {
                isEmpty ? $0.size.height : nil
            } action: { height in
                if let height { viewportHeight = height }
            }
            .id(homeRequest)
            .accessibilityIdentifier("talks-scroll")
            .scrollDismissesKeyboard(.interactively)
            .background(T3LoginTheme.background)
            .modifier(TalksPageHeader(saved: bookmarksOnly, store: store, back: { dismiss() }))
            .onChange(of: homeRequest) {
                searchQuery = ""
                searchOpen = false
                searchFilter = .all
                closedGroups.removeAll()
                groupTransitions.removeAll()
                openTalkActions = nil
                page.reset()
            }
            // Loaded pages reset only when the filters change, not when recovery adds a talk.
            .onChange(of: dateFilter) { _, _ in page.reset(); openTalkActions = nil }
            .onChange(of: searchQuery) { _, _ in page.reset(); openTalkActions = nil }
            .onChange(of: searchFilter) { _, _ in page.reset(); openTalkActions = nil }
            .onChange(of: key) { _, _ in
                if let id = openTalkActions?.base as? UUID, !list.talks.contains(where: { $0.id == id }) {
                    openTalkActions = nil
                }
            }
            .navigationDestination(isPresented: $showsCapture) {
                MeminaDevRecordingView(workspace: session.developer, pairing: session.serverPairing)
            }
            .navigationDestination(item: $selectedTalk) { talk in
                let workspace = session.usesOwnLibrary ? session.developer : nil
                TalkDetailView(talkID: talk.id, store: store, opensTranscript: talk.opensTranscript,
                               fullText: talk.fullText, lineID: talk.lineID, workspace: workspace)
            }
        }
        .task {
            #if DEBUG
            guard !openedTalkPreview, allowsDetails, session.isDesignCanvas, !session.usesOwnLibrary,
                  launchOptions.contains(.talkPreviewTranscript),
                  let first = store.profileTalks.max(by: { $0.startedAt < $1.startedAt }) else { return }
            openedTalkPreview = true
            selectedTalk = TalkRoute(id: first.id, opensTranscript: true)
            #endif
        }
        .tint(T3LoginTheme.primary)
        // Keep the list's geometry while a detail hides the floating navigation.
        .onChange(of: dockHeight, initial: true) { _, height in
            if height > 0 { retainedDockHeight = height }
        }
        .accessibilityHidden(deletion != nil)
        .meminaTalkNotice($notice, bottom: max(dockHeight, retainedDockHeight) + 12)
        .overlay(alignment: .bottom) {
            if let removedTalk {
                MeminaTalkUndoBar(title: TalkCardContent(talk: removedTalk.talk, people: []).title,
                                  deadline: removedTalk.deadline, duration: RemovedTalk.duration, undo: undoRemovedTalk)
                    .padding(.horizontal, 20).padding(.bottom, max(dockHeight, retainedDockHeight) + 12)
                    .transition(MeminaMotion.noticeTransition(reduced: reduceMotion))
            }
        }
        .animation(reduceMotion ? nil : MeminaMotion.notice, value: removedTalk?.talk.id)
        .task(id: removedTalk?.talk.id) {
            guard let deadline = removedTalk?.deadline else { return }
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
            commitRemovedTalk()
        }
        // Leaving Talks ends the undo window, so the talk never comes back somewhere unexpected.
        .onDisappear {
            openTalkActions = nil
            commitRemovedTalk()
        }
        .overlay {
            if let deletion {
                BandConfirmationOverlay(title: deletion.title,
                    message: deletion.message, subject: deletion.subject,
                    identifier: "talk-delete", cancel: { self.deletion = nil }) { confirmDeletion(deletion) }
                    .transition(.opacity)
            }
        }
        .transformPreference(BandDockHiddenPreference.self) { hidden in
            hidden = hidden || bookmarksOnly || deletion != nil || showsCapture || selectedTalk != nil
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: deletion?.id)
    }

    private var rowDivider: some View {
        Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true)
    }

    @ViewBuilder private func datedRows(in list: TalksListContent, plans: [UUID?: [ProfilePlan]],
                                       showsDayHeaders: Bool) -> some View {
        let arrivals = talkArrivals(in: list.talks)
        ForEach(list.page(limit: page.limit)) { day in
            Section {
                ForEach(day.talks) { talk in
                    card(talk, plans: plans[talk.id] ?? [], arrival: arrivals[talk.id],
                         startsImmediately: talk.id == list.talks.first?.id)
                        .overlay(alignment: .bottom) {
                            if list.searchesAllDates && talk.id != day.talks.last?.id { rowDivider }
                        }
                        .padding(.top, list.searchesAllDates ? 0 : (talk.id == day.talks.first?.id ? (showsDayHeaders ? 2 : 0) : 6))
                        .padding(.bottom, talk.id == day.talks.last?.id ? 12 : 0)
                }
            } header: {
                if showsDayHeaders { dayHeader(day) }
            }
        }
    }

    private func groupedRows(_ group: TalksListGroup.Rows, plans: [UUID?: [ProfilePlan]], showsDate: Bool) -> some View {
        let expanded = !closedGroups.contains(group.kind)
        let isMoving = groupTransitions[group.kind] != nil
        let talks = group.talks.prefix(page.limit)
        let arrivals = talkArrivals(in: group.talks)
        return VStack(alignment: .leading, spacing: 0) {
            groupHeader(group, expanded: expanded)
            TalksGroupReveal(progress: expanded ? 1 : 0) {
                if expanded || isMoving {
                    ForEach(Array(talks.prefix(TalksGroupReveal.frontCount).enumerated()), id: \.element.id) { index, talk in
                        let priority = Double(TalksGroupReveal.frontCount - index)
                        card(talk, plans: plans[talk.id] ?? [], arrival: arrivals[talk.id],
                             startsImmediately: index == 0, showsDate: showsDate)
                            .zIndex(isMoving ? priority : 0)
                            .accessibilitySortPriority(priority)
                            .transition(.identity)
                    }
                    if talks.count > TalksGroupReveal.frontCount {
                        LazyVStack(spacing: TalksGroupReveal.spacing) {
                            ForEach(talks.dropFirst(TalksGroupReveal.frontCount)) { talk in
                                card(talk, plans: plans[talk.id] ?? [], arrival: arrivals[talk.id],
                                     startsImmediately: false, showsDate: showsDate)
                            }
                        }
                        .transition(.identity)
                    }
                }
            }
            .clipped()
            .contentShape(.rect)
            .accessibilityElement(children: .contain)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
        }
    }

    /// Talks a Load more has just brought in, by their order among them.
    private func talkArrivals(in ordered: [ProfileTalk]) -> [UUID: Int] {
        guard let arrival = page.arrival, Date.now.timeIntervalSince(arrival.at) < 1.2 else { return [:] }
        let range = arrival.range.clamped(to: 0..<ordered.count)
        return Dictionary(ordered[range].enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func isNew(_ talk: ProfileTalk) -> Bool {
        !store.viewedTalkIDs.contains(talk.id) && MeminaTalkOverviewContent.hasReadySummary(talk)
    }

    private func groupHeader(_ group: TalksListGroup.Rows, expanded: Bool) -> some View {
        Button {
            openTalkActions = nil
            let motion = reduceMotion ? nil : T3HomeMotion.transition
            let transition = motion.map { _ in UUID() }
            groupTransitions[group.kind] = transition
            withAnimation(motion, completionCriteria: .removed) {
                if expanded { closedGroups.insert(group.kind) } else { closedGroups.remove(group.kind) }
            } completion: {
                // An earlier transition can finish after another tap.
                if let transition, groupTransitions[group.kind] == transition {
                    groupTransitions[group.kind] = nil
                }
            }
        } label: {
            MeminaLibraryGroupHeading(title: Text(memina: group.kind.title), count: group.talks.count, expanded: expanded)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel(Text(memina: group.kind.title))
        .accessibilityValue(Text(group.talks.count.formatted()) + Text(verbatim: ", ")
                            + (expanded ? Text(memina: "Expanded") : Text(memina: "Collapsed")))
        .accessibilityIdentifier("talks-\(group.kind.rawValue)-toggle")
    }

    private func card(_ talk: ProfileTalk, plans: [ProfilePlan], arrival: Int?, startsImmediately: Bool, showsDate: Bool = false) -> some View {
        let query = searchTerm
        let match = searchMatch(talk)
        let open: (() -> Void)? = allowsDetails ? {
            openTalkActions = nil
            selectedTalk = TalkRoute(id: talk.id, lineID: match?.id)
        } : nil
        return MeminaSwipeActionRow(id: talk.id, trailing: talkActions(for: talk),
                                    background: query.isEmpty ? T3LoginTheme.control : nil,
                                    open: $openTalkActions, style: query.isEmpty ? .t3LibraryCard : .t3ListRow) {
            if query.isEmpty {
                MeminaTalkCard(talk: talk, people: store.people, plans: plans, open: open,
                               unviewed: isNew(talk), showsDate: showsDate)
            } else {
                MeminaTalkSearchRow(talk: talk, people: store.people, query: query, match: match, open: open)
            }
        }
            // Results settle out of glyphs when the search settles, new pages as they arrive.
            .meminaGlyphSearch(searchQuery, drawsText: false)
            .meminaGlyphArrival(arrival, drawsText: false)
            .id(talk.id)
            // SwiftUI can start tasks for off-screen rows before it starts the top row.
            .meminaCardArrival(cardArrivals, key: "talk-\(talk.id)",
                               startsImmediately: startsImmediately)
            .meminaGlyphCrumble(talk.id)
    }

    /// Only transcript hits open at a specific passage. Title and participant hits open the overview.
    private func searchMatch(_ talk: ProfileTalk) -> ProfileTranscriptLine? {
        let term = searchTerm
        guard !term.isEmpty else { return nil }
        let content = TalkCardContent(talk: talk, people: store.people)
        guard ![content.title, content.participantAccessibilityLabel].contains(where: { $0.localizedStandardContains(term) })
        else { return nil }
        return talk.transcript.sorted { $0.offset < $1.offset }.first { $0.text.localizedStandardContains(term) }
    }

    private func talkActions<Content: View>(for talk: ProfileTalk) -> [MeminaSwipeActionRow<Content>.Action] {
        let favorite = talk.isBookmarked == true
        let favoriteTitle = favorite
            ? LocalizedStringResource("Remove from Favorites", table: "Talks")
            : LocalizedStringResource("Add to Favorites", table: "Talks")
        let tint = T3LoginTheme.text
        var actions: [MeminaSwipeActionRow<Content>.Action] = [
            .init(String(memina: favorite ? "Remove" : "Save"),
                  systemImage: favorite ? "bookmark-filled" : "bookmark", tint: MeminaT3.link, filled: !favorite,
                  accessibilityTitle: String(memina: favoriteTitle), id: "talk-swipe-bookmark-\(talk.id)") {
                openTalkActions = nil
                let saved = store.toggleTalkBookmark(talk.id)
                notice = MeminaTalkActions.bookmarkNotice(saved: saved, wasBookmarked: favorite)
            },
            .init(String(memina: "Transcript"), systemImage: "file-text", tint: tint,
                  accessibilityTitle: String(memina: "Read transcript"), id: "talk-swipe-transcript-\(talk.id)") {
                openTalkActions = nil
                selectedTalk = TalkRoute(id: talk.id, opensTranscript: true, fullText: true)
            }
        ]
        if !talk.transcript.isEmpty {
            actions.append(.init(String(memina: "Copy"), systemImage: "copy", tint: tint,
                                 accessibilityTitle: String(memina: "Copy transcript"), id: "talk-swipe-copy-\(talk.id)") {
                openTalkActions = nil
                notice = MeminaTalkActions.copyTranscript(
                    TalkVoicesContent(talk: talk, people: store.people, owner: session.account.profile,
                                      newVoices: store.newVoices, includePortraits: false))
            })
        }
        if canManage {
            actions.append(.init(String(memina: "Delete"), systemImage: "trash-2", tint: T3LoginTheme.error,
                                 role: .destructive, filled: true, accessibilityTitle: String(memina: "Delete talk"),
                                 id: "talk-swipe-delete-\(talk.id)") {
                openTalkActions = nil
                deletion = .talk(talk)
            })
        }
        return actions
    }

    private func recordingRow(_ pending: ConversationCaptureModel.Pending) -> some View {
        MeminaRecordingRow(pending: pending, processing: MeminaTalkProcessing(capture: capture, talkID: pending.talkID),
                            open: { if capture.openRecording(pending.id) { showsCapture = true } },
                            remove: canManage ? { deletion = .recording(pending) } : nil)
            .disabled(capture.isBusy)
    }

    /// The talk leaves the store first, keeping its audio while the recording entry still
    /// points at it; the entry then goes with the file. If the entry cannot be removed, the
    /// talk is put back so the two never disagree.
    private func confirmDeletion(_ target: Deletion) {
        guard canManage, !capture.isBusy else { return }
        switch target {
        case .recording(let value):
            if capture.removeRecording(value.id, store: store) { deletion = nil }
        case .talk(let talk):
            deletion = nil
            // An earlier talk still waiting for its Undo goes now; one Undo covers the latest talk.
            commitRemovedTalk()
            let hide = { setRemovedTalk(RemovedTalk(talk: talk, startedAt: .now)) }
            if let crumbles { crumbles.crumble(talk.id, reduceMotion: reduceMotion, then: hide) } else { hide() }
        }
    }

    /// The rows close or open the gap together with the hidden talk.
    private func setRemovedTalk(_ value: RemovedTalk?) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.04)) {
            removedTalk = value
        }
    }

    private func undoRemovedTalk() {
        guard let removed = removedTalk else { return }
        crumbles?.restore(removed.talk.id)
        setRemovedTalk(nil)
    }

    private func commitRemovedTalk() {
        guard let talk = removedTalk?.talk else { return }
        let hasEntry = recordings.contains(where: { $0.id == talk.id })
        if store.deleteProfileTalk(talk.id, keepsAudio: hasEntry) {
            if hasEntry, !capture.removeRecording(talk.id, store: store) {
                store.saveProfileTalk(talk)
                notice = String(memina: "Could not delete this talk")
            }
        } else {
            notice = String(memina: "Could not delete this talk")
        }
        removedTalk = nil
    }

    private func dayHeader(_ day: TalksListContent.Day) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(day.title).meminaText(.label)
                .foregroundStyle(T3LoginTheme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(day.summary).meminaText(.counter).monospacedDigit()
                .foregroundStyle(T3LoginTheme.muted)
                .multilineTextAlignment(.trailing)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 2).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { T3LoginTheme.background.padding(.horizontal, -16) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("talk-day-\(ProfileCopy.date(day.date, format: "yyyyMMdd"))")
    }
}

struct MeminaLibraryGroupHeading: View {
    let title: Text
    let count: Int
    let expanded: Bool

    var body: some View {
        HStack(spacing: 8) {
            title.meminaText(.rowTitle)
                .foregroundStyle(T3LoginTheme.text)
            MeminaHomeCountBadge(count: count)
            Spacer(minLength: 8)
            T3LoginIcon(name: "chevron-down", size: 16)
                .rotationEffect(expanded ? .degrees(180) : .zero)
                .foregroundStyle(T3LoginTheme.muted)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// Cards closest to the header unfurl in reading order. Longer pages retain a lazy tail.
private struct TalksGroupReveal: Layout {
    static let frontCount = 4
    static let spacing: CGFloat = 6
    private static let topInset: CGFloat = 4
    private static let bottomInset: CGFloat = 8
    var progress: CGFloat

    private var fraction: CGFloat { min(max(progress, 0), 1) }

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return CGSize(width: proposal.width ?? 0, height: 0) }
        let rowProposal = ProposedViewSize(width: proposal.width, height: nil)
        let visibleFraction = fraction
        let gaps = Self.spacing * CGFloat(subviews.count - 1)
        var size = CGSize(width: 0, height: (Self.topInset + Self.bottomInset + gaps) * visibleFraction)
        for (index, row) in subviews.enumerated() {
            let measured = row.sizeThatFits(rowProposal)
            size.width = max(size.width, measured.width)
            // Let the visible cards establish the motion before exposing the lazy tail.
            let visible = index < Self.frontCount ? visibleFraction : visibleFraction * visibleFraction
            size.height += measured.height * visible
        }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rowProposal = ProposedViewSize(width: bounds.width, height: nil)
        var y = Self.topInset
        for row in subviews.prefix(Self.frontCount) {
            y += row.sizeThatFits(rowProposal).height
            row.place(at: CGPoint(x: bounds.midX, y: bounds.minY + y * fraction),
                      anchor: .bottom, proposal: rowProposal)
            y += Self.spacing
        }
        subviews.dropFirst(Self.frontCount).first?.place(
            at: CGPoint(x: bounds.midX, y: bounds.minY + y * fraction),
            anchor: .top, proposal: rowProposal
        )
    }
}

private enum TalksListGroup: String, CaseIterable {
    case new, confirmation, latest

    var title: LocalizedStringResource {
        switch self {
        case .new: "New"
        case .confirmation: .init("Needs confirmation", table: "Talks")
        case .latest: .init("Latest", table: "Talks")
        }
    }

    struct Rows: Identifiable {
        let kind: TalksListGroup
        let talks: [ProfileTalk]
        var id: TalksListGroup { kind }
    }
}

/// The Talks list after search and filters, grouped by day. Built only when its inputs change.
struct TalksListContent {
    @MainActor fileprivate final class Cache {
        private var key: Key?
        private var calendar: Calendar?
        private var locale: Locale?
        private var value = TalksListContent()
        private var groupRevision: Int?
        private var groupViews = Set<UUID>()
        private var grouped: [TalksListGroup.Rows] = []
        private var participantLabels: [UUID: String] = [:]

        func content(for key: Key, calendar: Calendar, locale: Locale) -> TalksListContent {
            if self.key != key || self.calendar != calendar || self.locale != locale {
                if self.key?.talks != key.talks || self.key?.people != key.people || self.locale != locale {
                    participantLabels.removeAll(keepingCapacity: true)
                }
                groupRevision = nil
                grouped.removeAll(keepingCapacity: true)
                value = TalksListContent(key, calendar: calendar) { talk, people in
                    if let label = participantLabels[talk.id] { return label }
                    let label = TalkCardContent(talk: talk, people: people).participantAccessibilityLabel
                    participantLabels[talk.id] = label
                    return label
                }
                self.key = key
                self.calendar = calendar
                self.locale = locale
            }
            return value
        }

        func groups(for list: TalksListContent, revision: Int, viewedIDs: Set<UUID>,
                    plansByTalk: [UUID?: [ProfilePlan]]) -> [TalksListGroup.Rows] {
            guard groupRevision != revision || groupViews != viewedIDs else { return grouped }
            var rows: [TalksListGroup: [ProfileTalk]] = [:]
            for talk in list.talks {
                let kind: TalksListGroup
                if !viewedIDs.contains(talk.id), MeminaTalkOverviewContent.hasReadySummary(talk) {
                    kind = .new
                } else if MeminaTalkResultGroup.requiresConfirmation(talk, plans: plansByTalk[talk.id] ?? []) {
                    kind = .confirmation
                } else {
                    kind = .latest
                }
                rows[kind, default: []].append(talk)
            }
            grouped = TalksListGroup.allCases.compactMap { kind in
                rows[kind].map { .init(kind: kind, talks: $0) }
            }
            groupRevision = revision
            groupViews = viewedIDs
            return grouped
        }
    }

    struct Key: Equatable {
        var talks: [ProfileTalk] = []
        var people: [PersonProfile] = []
        var search = ""
        var favoritesOnly = false
        var range: ClosedRange<Date>?
        /// A deleted talk waiting for its Undo.
        var hidden: UUID?
    }
    struct Day: Identifiable {
        let date: Date
        let talks: [ProfileTalk]
        /// Count and recorded time of every matching talk that day, loaded or not.
        let count: Int
        let seconds: TimeInterval
        var id: Date { date }

        var title: String {
            let calendar = Calendar.current
            if calendar.isDateInToday(date) { return String(memina: "Today") }
            if calendar.isDateInYesterday(date) { return String(memina: "Yesterday") }
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: .now)
            return ProfileCopy.date(date, format: sameYear ? "MMM d" : "MMM d, yyyy")
        }
        /// "3 talks  1 h 12 min" in the shared duration format; two spaces separate the parts.
        var summary: String {
            let talks = String(memina: "\(count) talks")
            return seconds > 0 ? talks + "  " + ConversationDuration.text(seconds) : talks
        }
    }

    /// Matching talks, newest first.
    private(set) var talks: [ProfileTalk] = []
    private(set) var days: [Day] = []
    /// A search reaches every date; the date window applies again when the search is cleared.
    private(set) var searchesAllDates = false

    init() {}

    init(_ key: Key, calendar: Calendar = .current,
         participantLabel: (ProfileTalk, [PersonProfile]) -> String = { talk, people in
             TalkCardContent(talk: talk, people: people).participantAccessibilityLabel
         }) {
        let term = key.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = MeminaTalkDateFilter(range: key.range)
        let dateWindow = term.isEmpty ? filter.instantRange(calendar: calendar) : nil
        searchesAllDates = !term.isEmpty
        talks = TalksOverview(talks: key.talks) { talk in
            guard talk.id != key.hidden else { return false }
            guard !key.favoritesOnly || talk.isBookmarked == true else { return false }
            guard !term.isEmpty else {
                return filter.includes(talk, window: dateWindow, calendar: calendar)
            }
            return TalkCardContent.displayTitle(talk.title).localizedStandardContains(term)
                || participantLabel(talk, key.people).localizedStandardContains(term)
                || talk.transcript.contains { $0.text.localizedStandardContains(term) }
        }.talks
        var grouped: [(Date, [ProfileTalk])] = []
        for talk in talks {
            let day = calendar.startOfDay(for: talk.startedAt)
            if let last = grouped.indices.last, grouped[last].0 == day { grouped[last].1.append(talk) }
            else { grouped.append((day, [talk])) }
        }
        days = grouped.map { date, talks in
            Day(date: date, talks: talks, count: talks.count,
                seconds: talks.reduce(0) { $0 + TalksOverview.validDuration($1.duration) })
        }
    }

    /// The first `limit` talks, still grouped by day, with each day's full count and time.
    func page(limit: Int, excluding: Set<UUID> = []) -> [Day] {
        var left = max(0, limit)
        var result: [Day] = []
        for day in days {
            guard left > 0 else { break }
            let eligible = excluding.isEmpty ? day.talks : day.talks.filter { !excluding.contains($0.id) }
            guard !eligible.isEmpty else { continue }
            let slice = Array(eligible.prefix(left))
            left -= slice.count
            let seconds = excluding.isEmpty ? day.seconds : eligible.reduce(0) { $0 + TalksOverview.validDuration($1.duration) }
            result.append(Day(date: day.date, talks: slice, count: eligible.count, seconds: seconds))
        }
        return result
    }
}

private struct MeminaTalkSearchRow: View {
    let talk: ProfileTalk
    let people: [PersonProfile]
    let query: String
    let match: ProfileTranscriptLine?
    let open: (() -> Void)?

    var body: some View {
        let content = TalkCardContent(talk: talk, people: people)
        let time = ProfileCopy.date(talk.startedAt, format: "HH:mm")
        let detail = match?.text ?? content.participantAccessibilityLabel
        Button { open?() } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    highlighted(content.title)
                        .meminaText(.rowTitle).meminaBalancedLines()
                        .foregroundStyle(T3LoginTheme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if talk.isBookmarked == true {
                        T3LoginIcon(name: "bookmark", size: 12)
                    }
                    Text(verbatim: time).meminaText(.caption)
                        .monospacedDigit().fixedSize()
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let match {
                        Text(verbatim: TalkVoicesContent.timestamp(match.offset))
                            .meminaText(.counter)
                            .monospacedDigit().fixedSize()
                    }
                    highlighted(detail)
                        .meminaText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(T3LoginTheme.muted)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .disabled(open == nil)
        .accessibilityLabel(content.title)
        .accessibilityValue([time, content.participantAccessibilityLabel,
                             talk.isBookmarked == true ? String(memina: "Saved") : nil,
                             match.map { String(memina: "found: \($0.text)") }].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(match == nil ? "Open talk" : "Opens the talk at the found passage")
        .accessibilityIdentifier("talk-card-\(talk.id)")
    }

    private func highlighted(_ text: String) -> Text {
        Text(MeminaSearchHighlight.text(text, query: query, color: MeminaT3.link))
    }
}

private struct MeminaRecordingRow: View {
    let pending: ConversationCaptureModel.Pending
    let processing: MeminaTalkProcessing?
    let open: () -> Void
    let remove: (() -> Void)?

    var body: some View {
        let status = MeminaRecordingStatus(pending)
        return HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 12) {
                    T3LoginIcon(name: "audio-lines", size: 18).foregroundStyle(T3LoginTheme.muted)
                        .accessibilityHidden(true)
                    // The status sits beside the length, so the date keeps the full width and
                    // stays on one line at the default size.
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ProfileCopy.date(pending.startedAt, format: "MMM d, HH:mm"))
                            .meminaText(.label).foregroundStyle(T3LoginTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        let duration = Text(ConversationDuration.text(pending.duration))
                            .meminaText(.counter).foregroundStyle(T3LoginTheme.muted)
                        let chip = MeminaRecordingStatusChip(status: status, processing: processing)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { duration; chip }
                            VStack(alignment: .leading, spacing: 6) { duration; chip }
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.vertical, 10).padding(.leading, 4).frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(T3HomeControlStyle()).accessibilityIdentifier("pending-recording-\(pending.id)")
            if let remove {
                Button(action: remove) {
                    T3LoginIcon(name: "trash-2", size: 16).foregroundStyle(T3LoginTheme.muted)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle())
                .accessibilityLabel("Delete saved recording")
                .accessibilityIdentifier("delete-recording-\(pending.id)")
            }
        }
    }
}

/// Where a recording saved on this iPhone stands.
private enum MeminaRecordingStatus: Equatable {
    case ready, processing, retry
    init(_ pending: ConversationCaptureModel.Pending) {
        self = pending.failedOnServer ? .retry : pending.jobID == nil ? .ready : .processing
    }
    var title: String {
        switch self {
        case .ready: String(memina: "Ready to process")
        case .processing: String(memina: "Processing")
        case .retry: String(memina: "Ready to retry")
        }
    }
}

/// A quiet status chip; a failed upload uses the error tint. Processing names the real stage in
/// glyph progress: the bright share is the stage's place in the pipeline.
private struct MeminaRecordingStatusChip: View {
    let status: MeminaRecordingStatus
    /// The stage the server reports, when this take is the one being processed.
    var processing: MeminaTalkProcessing?
    private var tint: Color {
        switch status {
        case .ready, .processing: T3LoginTheme.muted
        case .retry: T3LoginTheme.error
        }
    }
    var body: some View {
        Group {
            if status == .processing {
                MeminaGlyphProgressLabel(title: processing?.title ?? status.title, share: processing?.share ?? 0.1)
            } else {
                Text(status.title)
            }
        }
            .meminaText(.counter)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("pending-recording-status")
    }
}

private struct TalksFavoritesArrival: ViewModifier {
    let enabled: Bool
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    @State private var revealed = false

    func body(content: Content) -> some View {
        let reduceMotion = appReduceMotion
        let hidden = enabled && !reduceMotion && !revealed

        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? 4 : 0)
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
            .task(id: enabled) {
                guard enabled else {
                    revealed = false
                    return
                }
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : T3LoginTheme.transition) {
                    revealed = true
                }
            }
    }
}

private struct TalksPageHeader: ViewModifier {
    let saved: Bool
    let store: PeopleStore
    let back: () -> Void
    func body(content: Content) -> some View {
        if saved {
            content.toolbar(.hidden, for: .navigationBar)
                .background(BandNavigationGestures().frame(width: 0, height: 0))
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack {
                        Button(action: back) {
                            MeminaNavigationArrow.back.frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(T3HomeControlStyle())
                        .accessibilityLabel("Back to Settings")
                        .accessibilityIdentifier("saved-back")
                        Text("Saved talks").meminaText(.section)
                        Spacer()
                    }.foregroundStyle(T3LoginTheme.text).padding(.horizontal, 16).padding(.vertical, 4)
                        .accessibilityElement(children: .contain)
                        .background(T3LoginTheme.background)
                }
        } else {
            content.meminaLibraryHeader(store: store)
        }
    }
}

/// A collection pushed from More shares that stack instead of nesting a second authority.
private struct TalksNavigationContainer<Content: View>: View {
    let embedded: Bool
    @ViewBuilder let content: Content
    var body: some View {
        if embedded { content }
        else { NavigationStack { content } }
    }
}

#if DEBUG
#Preview("Talks") { MeminaNavigationCanvas(initialTab: .conversations) }
#endif

/// The five second Undo after a talk is deleted, in the same quiet surface as the People undo.
private struct MeminaTalkUndoBar: View {
    /// The deleted talk's name under the notice.
    let title: String
    let deadline: Date
    let duration: TimeInterval
    let undo: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30)) { tick in
            let remaining = max(0, deadline.timeIntervalSince(tick.date))
            HStack(spacing: 10) {
                MeminaPieceIcon("trash", size: 19).foregroundStyle(MeminaPieceTheme.ice).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Talk deleted").meminaText(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .meminaGlyphMelt(left: remaining / duration, at: tick.date, reduceMotion: reduceMotion)
                    // The name stays readable for the whole countdown; only the notice melts.
                    Text(title).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("talk-delete-title")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: undo) {
                    HStack(spacing: 8) {
                        Text("Undo")
                        ZStack {
                            Circle().stroke(MeminaPieceTheme.control, lineWidth: 2)
                            Circle().trim(from: 0, to: min(1, remaining / duration))
                                .stroke(MeminaPieceTheme.ice, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(max(1, Int(remaining.rounded(.up))))").meminaText(.caption).monospacedDigit()
                        }.frame(width: 24, height: 24).accessibilityHidden(true)
                    }
                }.buttonStyle(MDSActionStyle(role: .text))
                    .accessibilityLabel("Undo talk deletion")
                    .accessibilityHint("Available for five seconds")
                    .accessibilityIdentifier("talk-delete-undo")
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .meminaPanel()
            .foregroundStyle(MeminaPieceTheme.text)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("talk-delete-feedback")
        }
    }
}
