import SwiftUI

/// Mount a tab on its first visit and retain its navigation, scroll position and loaded pages.
struct MeminaNavigationCanvas: View {
    @Environment(\.meminaPieceReduceMotion) private var systemReduceMotion
    @Environment(\.meminaUserReduceMotion) private var userReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Binding private var incomingAgentTalk: TalkRoute?
    @State private var agentTalk: TalkRoute?
    @State private var agentTalkError: String?
    @State private var selection: AppTab
    @State private var talksRequest = 0
    @State private var peopleRequest: ObjectIdentifier?
    @State private var dockHiddenTabs: Set<AppTab> = []
    @State private var showsAssistant = false
    @State private var deletingPerson: PersonProfile?
    /// Deleted talk and person cards crumble into glyphs and settle back on Undo.
    @State private var crumbles = MeminaGlyphCrumbles()
    @State private var streams = MeminaGlyphStreams()
    @State private var dockHeight: CGFloat = 0
    @State private var showsLaunchHandoff: Bool
    /// Made once per launch by MeminaApp (or by a preview) and never replaced by this view.
    let session: AppSession
    init(session: AppSession, agentTalk: Binding<TalkRoute?> = .constant(nil)) {
        self.session = session
        _incomingAgentTalk = agentTalk
        _selection = State(initialValue: .home)
        _showsLaunchHandoff = State(initialValue: true)
    }

    private var assistantIsThinking: Bool { session.assistantChat.isLoading }

    private var stillMotion: Bool { systemReduceMotion || userReduceMotion }
    /// Only the visible root can hide the dock; hidden roots keep their own detail pages open.
    private var hidesDock: Bool { dockHiddenTabs.contains(selection) }

    private var page: some View {
        TabView(selection: $selection) {
            ForEach(AppTab.allCases) { tab in
                tabRoot(tab)
                    .environment(\.bandIsVisible, tab == selection)
                    .onPreferenceChange(BandDockHiddenPreference.self) { hidden in
                        guard dockHiddenTabs.contains(tab) != hidden else { return }
                        if hidden { dockHiddenTabs.insert(tab) } else { dockHiddenTabs.remove(tab) }
                    }
                    .toolbar(.hidden, for: .tabBar)
                    .tag(tab)
            }
        }
        .background(BandNavigationGestures().frame(width: 0, height: 0))
    }

    @ViewBuilder private func tabRoot(_ tab: AppTab) -> some View {
        let source = ObjectIdentifier(session.people)
        switch tab {
        case .home:
            MeminaHomeView { destination in
                // Only explicit Home links reset list filters. Dock switches preserve each tab.
                if destination == .conversations { talksRequest += 1 }
                if destination == .people { peopleRequest = source }
                selection = destination
            }.id(source)
        case .conversations:
            TalksView(store: session.people, homeRequest: talksRequest).id(source)
        case .people:
            PeopleView(store: session.people, homeRequest: $peopleRequest, requestDelete: { person in
                // A new request never shows the previous person's failure.
                session.people.deletionErrorMessage = nil
                deletingPerson = person
            }).id(source)
        case .more:
            MoreView(store: session.people, selectTab: { selection = $0 })
        }
    }

    var body: some View {
        MeminaDockStage(showsDock: !hidesDock, dockHeight: dockHeight) {
            page
        } dock: {
            MeminaBottomBar(selection: $selection, openAssistant: { showsAssistant = true },
                            reduceMotionOverride: stillMotion,
                            assistantIsThinking: assistantIsThinking)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let person = deletingPerson {
                    PersonDeletionOverlay(person: person, isDeleting: session.people.deletingPersonIDs.contains(person.id),
                        errorMessage: session.people.deletionErrorMessage, cancel: { deletingPerson = nil }) {
                        // The card crumbles into glyphs first; the five second Undo starts once it has gone.
                        deletingPerson = nil
                        let people = session.people
                        crumbles.crumble(person.id, reduceMotion: stillMotion) { people.stagePersonDeletion(person.id) }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: stillMotion ? 0.16 : 0.2), value: deletingPerson?.id)
            .overlay(alignment: .bottom) {
                MeminaPeopleFeedback(store: session.people, bottomInset: hidesDock ? 0 : dockHeight)
            }
            .overlay { MeminaGlyphStreamOverlay(streams: streams).ignoresSafeArea() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .background(MeminaPieceTheme.background.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .accessibilityHidden(showsAssistant)
            .bandSheet(isPresented: $showsAssistant) {
                MeminaChatView()
                    .environment(\.meminaPieceReduceMotion, stillMotion)
            }
            .bandSheet(item: $agentTalk) { route in
                TalkDetailView(talkID: route.id, store: session.ownLibrary.store, opensTranscript: route.opensTranscript,
                               fullText: route.fullText, lineID: route.lineID, workspace: session.ownLibrary)
            }
            .bandNotice(String(memina: "Talk unavailable"), message: $agentTalkError)
            .onChange(of: incomingAgentTalk, initial: true) { _, route in
                guard var route else { return }
                incomingAgentTalk = nil
                guard let talk = session.ownLibrary.store.profileTalks.first(where: { $0.id == route.id }) else {
                    agentTalkError = String(memina: "This Talk is unavailable on this iPhone")
                    return
                }
                if let source = route.lineID, !talk.transcript.contains(where: { $0.id == source }) {
                    route = TalkRoute(id: route.id)
                }
                agentTalk = route
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await session.agentAccessSync?.flush()
                session.agentAccessSync?.scheduleLibrarySync(session.ownLibrary.store)
            }
            .onChange(of: session.ownLibrary.store.revision) { _, _ in
                session.agentAccessSync?.scheduleLibrarySync(session.ownLibrary.store)
            }
            .onChange(of: session.serverPairing.client?.serverIdentity) { _, _ in
                Task {
                    await session.agentAccessSync?.flush()
                    session.agentAccessSync?.scheduleLibrarySync(session.ownLibrary.store)
                }
            }
            .meminaInfoHost()
            .environment(\.meminaPieceReduceMotion, stillMotion)
            .environment(session)
            .environment(crumbles)
            .environment(streams)
            .environment(\.openMeminaAssistant, { showsAssistant = true })
            .modifier(MeminaCalendarLifecycle(session: session))
            .modifier(MeminaRecordingRecovery(session: session))
            .overlay {
                if showsLaunchHandoff {
                    MeminaLaunchHandoff(reduceMotion: stillMotion) { showsLaunchHandoff = false }
                }
            }
    }
}

struct MeminaLaunchCover: View {
    var scale: CGFloat = 1

    var body: some View {
        ZStack {
            Color("MeminaLaunchBackground")
            Text(verbatim: "Memina")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(MeminaT3.text)
                .scaleEffect(scale)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Continues the static launch screen into the app once per cold launch.
private struct MeminaLaunchHandoff: View {
    var reduceMotion: Bool
    var finished: () -> Void
    @State private var leaving = false

    var body: some View {
        MeminaLaunchCover(scale: leaving && !reduceMotion ? 1.035 : 1)
            .opacity(leaving ? 0 : 1)
            .task {
                // Let the appearance update finish, then reveal the mounted Home.
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(MeminaT3.transition, completionCriteria: .removed) {
                    leaving = true
                } completion: {
                    finished()
                }
            }
    }
}
