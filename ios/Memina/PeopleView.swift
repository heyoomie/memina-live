import SwiftUI

enum PeopleEmptyState: Equatable {
    case welcome(canAdd: Bool), likes, participants, search, searchLikes, searchEmpty

    init(searching: Bool, likes: Bool, participants: Bool, canAdd: Bool, libraryEmpty: Bool) {
        if searching {
            if likes { self = .searchLikes }
            else if libraryEmpty && canAdd && !participants { self = .searchEmpty }
            else { self = .search }
        } else if likes { self = .likes }
        else if participants { self = .participants }
        else { self = .welcome(canAdd: canAdd) }
    }

    var isWelcome: Bool {
        if case .welcome = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .welcome: String(memina: "People you talk to")
        case .likes: String(memina: "No likes yet")
        case .participants: String(memina: "No participants identified")
        case .search: String(memina: "No matching people")
        case .searchLikes: String(memina: "No matches in Likes")
        case .searchEmpty: String(memina: "No one to search for yet")
        }
    }

    var message: String {
        switch self {
        case .welcome(true): String(memina: "Tap + to add a voice profile.")
        case .welcome(false): String(memina: "People you save from a talk will appear here.")
        case .likes: String(memina: "Tap the heart on a profile to find it here.")
        case .participants: String(memina: "No one was identified in talks on these dates.")
        case .search: String(memina: "Try another name or part of a name.")
        case .searchLikes: String(memina: "Try another name or clear the search to see everyone you liked.")
        case .searchEmpty: String(memina: "Clear the search to add your first voice profile.")
        }
    }

    var actionTitle: String? {
        switch self {
        case .welcome: nil
        case .likes, .participants: String(memina: "Show all people")
        case .search, .searchLikes, .searchEmpty: String(memina: "Clear search")
        }
    }
}

struct PeopleView: View {
    @Bindable var store: PeopleStore
    @Binding var homeRequest: ObjectIdentifier?
    @State private var scrollRevision = 0
    @State private var summary = MeminaHomeSummaryCache()
    @State private var scopedToHome = false
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.bandDockHeight) private var dockHeight
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppSession.self) private var session
    @State private var cardArrivals = MeminaCardArrivalLedger()
    @State private var enrollmentPresented = false
    @State private var editor: PersonEditorTarget?
    @State private var voicesCollapsed = false
    @State private var knownPeopleCollapsed = false
    @State private var namingVoice: UnassignedVoice?
    @State private var appliedVoiceFixture = false
    @State private var lastProfilesRefresh: Date?
    @State private var openPersonActions: AnyHashable?
    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var searchFocused = false
    @State private var searchOpen = false
    @State private var searchRowHeight: CGFloat = 0
    private var searchFilter: Binding<MeminaSearchUnit.Filter> {
        Binding(get: { favoritesOnly ? .favorites : .all }, set: { favoritesOnly = $0 == .favorites })
    }

    private func filteredPeople(_ search: String) -> [PersonProfile] {
        let participants = scopedToHome ? summary.content(
            store: store, pending: store.isDemo ? [] : session.pendingRecordings,
            filter: session.libraryDateFilter, now: .now
        ).participantIDs : nil
        return store.visiblePeople.filter {
            (participants?.contains($0.id) ?? true) && (!favoritesOnly || $0.isFavorite) && $0.matchesSearch(search)
        }.sorted {
            if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
            return ($0.lastConversationAt ?? .distantPast) > ($1.lastConversationAt ?? .distantPast)
        }
    }
    private func filteredNewVoices(_ search: String) -> [UnassignedVoice] {
        store.newVoices.filter { search.isEmpty || $0.temporaryName.localizedCaseInsensitiveContains(search) }
            .sorted { $0.lastConversationAt == $1.lastConversationAt ? $0.number < $1.number : $0.lastConversationAt > $1.lastConversationAt }
    }

    var requestDelete: (PersonProfile) -> Void

    private var motion: Animation? { reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.02) }

    /// The latest voice given to each person, while its Undo runs: that card takes the voice in glyphs.
    private var voiceArrivals: [UUID: UUID] {
        store.pendingActions.reduce(into: [:]) { arrivals, action in
            if case .voiceIdentification = action.kind { arrivals[action.personID] = action.id }
        }
    }

    var body: some View {
        // Filter and sort once per body; the list, empty states and animation share these values
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredPeople = filteredPeople(search)
        let filteredNewVoices = scopedToHome ? [] : filteredNewVoices(search)
        let topInset = T3TalksSearch.topInset
        NavigationStack {
            GeometryReader { viewport in
            MeminaRefreshScroll(scrollsBehindHeader: true) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        T3TalksSearch(query: $query, isOpen: $searchOpen, filter: searchFilter,
                                      placeholder: String(memina: "Search people"),
                                      allTitle: scopedToHome ? String(memina: "Participants") : String(memina: "All people"),
                                      favoritesTitle: String(memina: "Likes"),
                                      favoritesIcon: "heart", favoritesColor: MeminaLikeStyle.color,
                                      onFocusChanged: { searchFocused = $0 })
                        if session.usesOwnLibrary {
                            Button { enrollmentPresented = true } label: {
                                // A bare accent icon: icon buttons never sit on a tile of their own.
                                MeminaPieceIcon("plus", size: 21)
                                    .frame(width: T3TalksSearch.controlSize, height: T3TalksSearch.controlSize)
                                    .contentShape(.rect)
                                    .foregroundStyle(MeminaAppearance.accent)
                            }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Add voice profile")
                                .accessibilityIdentifier("people-voice-setup").disabled(session.developer.busy)
                        }
                    }
                    .padding(.bottom, T3TalksSearch.bottomSpacing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { searchRowHeight = $0 }
                    if !filteredNewVoices.isEmpty && !favoritesOnly {
                        PeopleNewVoicesSection(voices: filteredNewVoices, talks: store.profileTalks, collapsed: $voicesCollapsed) { voice in
                            searchOpen = false
                            searchFocused = false
                            namingVoice = voice
                        }
                        .padding(.bottom, filteredPeople.isEmpty ? 0 : 24)
                    }
                    if !filteredPeople.isEmpty {
                        knownPeopleSection(filteredPeople, search: search)
                    } else if favoritesOnly || filteredNewVoices.isEmpty {
                        let state = PeopleEmptyState(searching: !search.isEmpty, likes: favoritesOnly,
                                                     participants: scopedToHome, canAdd: session.usesOwnLibrary,
                                                     libraryEmpty: store.visiblePeople.isEmpty && store.newVoices.isEmpty)
                        MeminaMiEmptyState(title: state.title, message: state.message,
                            titleIdentifier: state.isWelcome ? "people-empty-title" : "mi-empty-title",
                            actionTitle: state.actionTitle, action: {
                                if !search.isEmpty { query = "" } else { showAllPeople() }
                            }, artwork: state.isWelcome ? .people : .search,
                            pageLayout: .init(viewportHeight: viewport.size.height, bottomInset: dockHeight + 24,
                                              sectionTop: topInset + searchRowHeight))
                            .accessibilityIdentifier(state.isWelcome ? "placeholder-people" : "people-filter-empty")
                    }
                }
                .padding(.horizontal, 16).padding(.top, topInset)
                .padding(.bottom, dockHeight + 24)
            }
            }
            .id(scrollRevision)
            .scrollDismissesKeyboard(.interactively)
            .background(MeminaPieceTheme.background)
            // Cards pass fully under the controls, as in Talks, instead of showing through them.
            .meminaLibraryHeader(store: store)
            .onChange(of: homeRequest, initial: true) {
                guard homeRequest == ObjectIdentifier(store) else { return }
                homeRequest = nil
                showAllPeople()
                scopedToHome = true
                scrollRevision += 1
            }
            .onChange(of: query) {
                openPersonActions = nil
                if !search.isEmpty { knownPeopleCollapsed = false }
            }
            .onChange(of: favoritesOnly) {
                openPersonActions = nil
                if favoritesOnly { knownPeopleCollapsed = false }
            }
            .onChange(of: isVisible) { if !isVisible { openPersonActions = nil } }
            .onChange(of: filteredPeople.map(\.id)) { _, ids in
                if let id = openPersonActions?.base as? UUID, !ids.contains(id) {
                    openPersonActions = nil
                }
            }
            .task(id: isVisible) {
                guard isVisible else { return }
                #if DEBUG
                if !appliedVoiceFixture {
                    appliedVoiceFixture = true
                    PeopleVoiceIdentificationFixture.apply(to: store)
                }
                #endif
                // Returning to People refreshes at most once a minute.
                if session.usesOwnLibrary, let client = session.serverPairing.client, !session.developer.checking,
                   lastProfilesRefresh.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true {
                    await session.developer.refreshProfiles(using: client)
                    if !Task.isCancelled { lastProfilesRefresh = .now }
                }
            }
            .navigationDestination(isPresented: $enrollmentPresented) {
                MeminaDevEnrollmentView(workspace: session.developer, pairing: session.serverPairing, personID: nil)
            }
            // A person and a talk have distinct route types, so no lookup decides what an ID means
            .navigationDestination(for: PersonRoute.self) { route in
                PersonProfileView(personID: route.id, store: store)
                    .navigationBarTitleDisplayMode(.inline)
                    .onAppear { openPersonActions = nil }
            }
            .navigationDestination(for: UUID.self) { id in
                MeminaTalkDetailView(talkID: id, store: store, opensTranscript: true, backAccessibilityLabel: String(memina: "Back to person"))
            }
            #if DEBUG
            .modifier(PersonProfilePreviewRoute(store: store))
            #endif
            .bandSheet(item: $editor, onDismiss: { store.activateEditUndo() }) { target in
                PersonEditorView(target: target, store: store)
            }
            .bandSheet(item: $namingVoice, onDismiss: { store.activateVoiceIdentificationUndo() }) { voice in
                PeopleVoiceIdentificationView(voiceID: voice.id, store: store)
            }
            .bandNotice(String(memina: "Could not update people"), message: Binding(get: { editor == nil && namingVoice == nil ? store.errorMessage : nil }, set: { store.errorMessage = $0 }))
        }
        .tint(MeminaPieceTheme.ice)
        .transformPreference(BandDockHiddenPreference.self) { hidden in
            hidden = hidden || searchFocused || enrollmentPresented
        }
    }

    private func showAllPeople() {
        scopedToHome = false
        query = ""
        favoritesOnly = false
        searchOpen = false
        openPersonActions = nil
        knownPeopleCollapsed = false
    }

    private func knownPeopleSection(_ people: [PersonProfile], search: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if scopedToHome {
                HStack(spacing: 8) {
                    Text(verbatim: session.libraryDateFilter.title)
                        .meminaText(.rowTitle)
                    MeminaHomeCountBadge(count: people.count)
                    Spacer(minLength: 4)
                    Button(action: showAllPeople) {
                        Text(memina: "Show all people").meminaText(.segment)
                            .foregroundStyle(T3LoginTheme.primary).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(T3HomeControlStyle())
                    .accessibilityIdentifier("people-show-all")
                }
                .padding(.horizontal, 8)
            } else {
                Button {
                    openPersonActions = nil
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) { knownPeopleCollapsed.toggle() }
                } label: {
                    MeminaLibraryGroupHeading(title: Text(memina: "Known"), count: people.count, expanded: !knownPeopleCollapsed)
                }
                .buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityLabel(Text(memina: "Known"))
                .accessibilityValue(Text(people.count, format: .number) + Text(verbatim: ", ")
                                    + (knownPeopleCollapsed ? Text(memina: "Collapsed") : Text(memina: "Expanded")))
                .accessibilityIdentifier("people-toggle-known")
            }

            if !knownPeopleCollapsed {
                let voiceArrivals = voiceArrivals
                let plans = PersonPlanIndex(store.profilePlans)
                LazyVStack(spacing: 6) {
                    MeminaPagedRows(people, resetsOnFirstChange: false, identifier: "people-load-more") { person in
                        personCard(person, plans: plans, search: search, voiceArrived: voiceArrivals[person.id])
                            // Keep the card together when a like changes its place in the list.
                            .geometryGroup()
                            .meminaCardArrival(cardArrivals, key: "person-\(person.id)", enabled: query.isEmpty)
                            .meminaGlyphSearch(search, drawsText: false)
                            .meminaGlyphCrumble(person.id)
                    }
                    .id(query)
                }
                .animation(reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.46, bounce: 0),
                           value: people.map(\.id))
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-known")
    }

    private func personCard(_ person: PersonProfile, plans: PersonPlanIndex, search: String, voiceArrived: UUID?) -> some View {
        let talks = store.talks(for: person)
        return MeminaSwipeActionRow(id: person.id, trailing: personActions(for: person), background: T3LoginTheme.control,
                                    open: $openPersonActions, style: .t3LibraryCard) {
            PersonCard(person: person, totalTalks: talks.count, lastTalkAt: talks.first?.startedAt,
                       plans: plans.plans(for: person.id, talks: talks),
                       highlight: search, voiceArrived: voiceArrived)
        }
    }

    private func personActions(for person: PersonProfile) -> [MeminaSwipeActionRow<PersonCard>.Action] {
        [
            .init(String(memina: "Edit"), systemImage: "pencil", tint: T3LoginTheme.text,
                  accessibilityTitle: String(memina: "Edit person"), id: "person-action-edit") {
                openPersonActions = nil
                searchOpen = false
                searchFocused = false
                if let current = store.person(person.id) { editor = .person(current) }
            },
            .init(String(memina: person.isFavorite ? "Unlike" : "Like"),
                  systemImage: person.isFavorite ? "heart-filled" : "heart", tint: MeminaLikeStyle.color,
                  accessibilityTitle: String(memina: person.isFavorite ? "Remove like" : "Like person"),
                  id: "person-action-favorite") {
                openPersonActions = nil
                guard let current = store.person(person.id) else { return }
                withAnimation(motion) { _ = store.setFavorite(person.id, to: !current.isFavorite) }
            },
            .init(String(memina: "Delete"), systemImage: "trash-2", tint: T3LoginTheme.error,
                  role: .destructive, filled: true, accessibilityTitle: String(memina: "Delete person"),
                  id: "person-action-delete") {
                openPersonActions = nil
                if let current = store.person(person.id) { requestDelete(current) }
            }
        ]
    }
}

/// Navigation value for a person's profile. Talks keep their plain UUID route across the app.
struct PersonRoute: Hashable {
    let id: UUID
}

extension PersonProfile {
    /// Search includes the person's saved relationship and work details.
    func matchesSearch(_ search: String) -> Bool {
        search.isEmpty || [fullName, relationship, details.role, details.company]
            .contains { $0.localizedCaseInsensitiveContains(search) }
    }
}

struct PersonPlanIndex {
    private var byPerson: [UUID: [ProfilePlan]] = [:]
    private var byTalk: [UUID: [ProfilePlan]] = [:]

    init(_ plans: [ProfilePlan], includesDrafts: Bool = false) {
        for plan in plans where (plan.isConfirmed || includesDrafts) && !plan.isDone && plan.dismissedAt == nil && plan.kind.isActive {
            var people = Set(plan.personIDs)
            if let requester = plan.requestedByPersonID { people.insert(requester) }
            // A source talk links an item only when the saved plan has no explicit person links.
            if people.isEmpty, let talkID = plan.sourceTalkID { byTalk[talkID, default: []].append(plan) }
            for personID in people { byPerson[personID, default: []].append(plan) }
        }
    }

    func plans(for personID: UUID, talks: [ProfileTalk]) -> [ProfilePlan] {
        var matches = byPerson[personID] ?? []
        if !byTalk.isEmpty {
            for talkID in Set(talks.map(\.id)) { matches += byTalk[talkID] ?? [] }
        }
        return matches.sorted { first, second in
            let firstDate = first.date ?? .distantFuture
            let secondDate = second.date ?? .distantFuture
            if firstDate != secondDate { return firstDate < secondDate }
            return first.id.uuidString < second.id.uuidString
        }
    }
}

struct PersonCard: View {
    let person: PersonProfile
    let totalTalks: Int
    let lastTalkAt: Date?
    let plans: [ProfilePlan]
    var highlight = ""
    var voiceArrived: UUID? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var voicesTaken = 0

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date)
            let tasks = plans.filter(\.isPendingTask)
            let meetings = plans.filter { $0.kind == .meeting && ($0.date ?? .distantPast) >= now }
            card(now: now, tasks: tasks, meetings: meetings)
        }
        .foregroundStyle(T3LoginTheme.text)
        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.cardFace))
        .padding(MeminaMobileCorners.cardInset)
        .meminaGlyphSettle(trigger: voicesTaken, duration: 0.8, drawsText: false)
        .onChange(of: voiceArrived) { _, id in if id != nil { voicesTaken += 1 } }
    }

    private func card(now: Date, tasks: [ProfilePlan], meetings: [ProfilePlan]) -> some View {
        let rows = Array(tasks.prefix(meetings.isEmpty ? 2 : 1)) + Array(meetings.prefix(tasks.isEmpty ? 2 : 1))
        let remaining = tasks.count + meetings.count - rows.count
        return NavigationLink(value: PersonRoute(id: person.id)) {
            VStack(alignment: .leading, spacing: 12) {
                identity(now: now)
                if !rows.isEmpty { ongoing(rows, remaining: remaining, now: now) }
            }
            .meminaGlyphCrumbling()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.cardFace))
        .accessibilityIdentifier("person-card-\(person.id)")
        .accessibilityValue(person.isFavorite ? "Liked" : "")
    }

    private func identity(now: Date) -> some View {
        PeopleIdentityHeader(recipe: person.avatar, photoData: person.photoData) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(MeminaSearchHighlight.text(person.fullName, query: highlight, color: T3LoginTheme.link)).meminaBalancedLines()
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if person.isFavorite {
                    MeminaFavoriteGlyph(isOn: true, size: 12).foregroundStyle(MeminaLikeStyle.color)
                        .accessibilityHidden(true)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.5)))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.16) : .easeInOut(duration: 0.3), value: person.isFavorite)
        } detail: {
            metadata(now: now)
        }
    }

    private func metadata(now: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                recency(now: now).fixedSize()
                talkCount.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                recency(now: now)
                talkCount
            }
        }
    }

    private var talkCount: some View {
        HStack(spacing: 5) {
            MeminaInlineIcon("audio-lines", beside: .caption)
            Text(memina: "\(totalTalks) talks")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(memina: "\(totalTalks) recorded conversations"))
        .accessibilityIdentifier("person-metric-total-\(person.id)")
    }

    private func recency(now: Date) -> some View {
        let last = lastTalkAt ?? person.lastConversationAt
        return HStack(spacing: 5) {
            MeminaInlineIcon("clock", beside: .caption)
            if let last {
                Text(verbatim: PersonMetricFormat.recency(last, now: now))
            } else {
                Text(memina: "No conversations yet")
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(last.map { String(memina: "Last conversation \(PersonMetricFormat.dateTime($0, .long))") }
                            ?? String(memina: "No conversations yet"))
        .accessibilityIdentifier("person-metric-last-\(person.id)")
    }

    private func ongoing(_ plans: [ProfilePlan], remaining: Int, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(memina: "Ongoing")
                    .meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.muted)
                if remaining > 0 {
                    Text("+\(remaining)")
                        .meminaText(.counter)
                        .monospacedDigit()
                        .foregroundStyle(T3LoginTheme.muted)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(MeminaT3.raised, in: .capsule)
                        .accessibilityIdentifier("person-ongoing-overflow-\(person.id)")
                }
            }
            ForEach(plans) { plan in
                ongoingRow(plan, now: now)
            }
        }
    }

    private func ongoingRow(_ plan: ProfilePlan, now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            MeminaTalkResultIcon(kind: plan.kind == .task ? .task : .meeting, role: .planTitle)
                .foregroundStyle(T3LoginTheme.muted)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: plan.title)
                    .meminaText(.planTitle)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if plan.kind == .task {
                    MeminaTaskDueLabel(task: plan, now: now)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                } else {
                    ongoingMeetingDetails(date: plan.date, location: plan.location)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ongoingMeetingDetails(date: Date?, location: String) -> some View {
        let location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let joinURL = MeminaAgendaEntry.meetingJoinURL(location: location)
        let place = joinURL?.host ?? location
        let time = date.map { ProfileCopy.date($0, format: "MMM d, HH:mm") } ?? String(memina: "Meeting time not set")
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ongoingMeetingLabel(time, icon: "clock")
                .layoutPriority(1)
            if !place.isEmpty {
                ongoingMeetingLabel(place, icon: joinURL == nil ? "map-pin" : "globe")
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .meminaText(.counter)
        .foregroundStyle(T3LoginTheme.muted)
    }

    private func ongoingMeetingLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: 5) {
            MeminaInlineIcon(icon)
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A compact avatar spans the visible height of the name and its supporting line.
struct PeopleIdentityHeader<Title: View, Detail: View>: View {
    let recipe: AvatarRecipe
    let photoData: Data?
    let title: Title
    let detail: Detail
    @ScaledMetric(relativeTo: .body) private var titleSize = MeminaTextRole.rowTitle.size
    @ScaledMetric(relativeTo: .caption) private var detailLine = MeminaTextRole.caption.line
    private let lineGap: CGFloat = 5

    init(recipe: AvatarRecipe, photoData: Data? = nil,
         @ViewBuilder title: () -> Title, @ViewBuilder detail: () -> Detail) {
        self.recipe = recipe
        self.photoData = photoData
        self.title = title()
        self.detail = detail()
    }

    var body: some View {
        let nameFont = UIFont(name: MDSFont.name(MeminaTextRole.rowTitle.weight), size: titleSize) ?? .systemFont(ofSize: titleSize, weight: .semibold)
        let titleLine = MeminaTextRole.rowTitle.line * titleSize / MeminaTextRole.rowTitle.size
        // Sora’s rounded capitals extend slightly above its cap-height line.
        let capInset = max(0, (titleLine - nameFont.lineHeight) / 2 + nameFont.ascender - nameFont.capHeight - 0.5)
        let portraitSize = min(56, floor(titleLine + lineGap + detailLine - capInset))
        HStack(alignment: .top, spacing: 10) {
            PersonAvatar(recipe: recipe, photoData: photoData, size: portraitSize)
                .padding(.top, capInset)
            VStack(alignment: .leading, spacing: lineGap) {
                title.meminaText(.rowTitle)
                detail.meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The shared press feedback under its earlier name, for files of other packages that still use it.
/// It now honours Reduce animations like every other MeminaSoftPressStyle.
typealias PeoplePressStyle = MeminaSoftPressStyle

#if DEBUG
#Preview("People") { MeminaNavigationCanvas(initialTab: .people) }
#endif
