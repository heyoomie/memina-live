import SwiftUI

/// Mount a tab on its first visit and retain its navigation, scroll position and loaded pages.
struct MeminaNavigationCanvas: View {
    @Environment(\.meminaPieceReduceMotion) private var systemReduceMotion
    @Environment(\.meminaUserReduceMotion) private var userReduceMotion
    @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize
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
    let stage: MeminaCanvasStage
    private var largeText: Bool { stage.largeText }
    private var reducedMotion: Bool { stage.reducedMotion }
    private var effectiveTypeSize: DynamicTypeSize {
        if stage.largeText { return .accessibility3 }
        if stage.largerText { return .xxxLarge }
        return systemDynamicTypeSize
    }
    private var stageWidth: CGFloat { stage.compact ? 320 : stage.width ?? .infinity }

    init(session: AppSession, stage: MeminaCanvasStage = .init(), agentTalk: Binding<TalkRoute?> = .constant(nil)) {
        self.session = session
        self.stage = stage
        _incomingAgentTalk = agentTalk
        _selection = State(initialValue: stage.initialTab)
        // The real launch continues the static launch screen; previews and UI test stages start ready.
        _showsLaunchHandoff = State(initialValue: stage.showsLaunchHandoff)
    }

    private var assistantIsThinking: Bool { stage.miThinking || session.assistantChat.isLoading }

    private var stillMotion: Bool { reducedMotion || systemReduceMotion || userReduceMotion }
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
        .overlay {
            #if DEBUG
            if stage.miKeyboardFixture { MeminaMiDockKeyboardFixture() }
            #endif
        }
        .modifier(MeminaAudioExpiry(session: session))
        .background(BandNavigationGestures().frame(width: 0, height: 0))
    }

    @ViewBuilder private func tabRoot(_ tab: AppTab) -> some View {
        // A root is rebuilt only when its data source changes (sample, own or developer library).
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
            if stage.savedTalksOnly {
                NavigationStack {
                    TalksView(store: session.people, bookmarksOnly: true)
                }.id(source)
            } else {
                TalksView(store: session.people, homeRequest: talksRequest).id(source)
            }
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
            .frame(maxWidth: stageWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .background(MeminaPieceTheme.background.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .accessibilityHidden(showsAssistant)
            .bandSheet(isPresented: $showsAssistant) {
                MeminaChatView()
                    .dynamicTypeSize(effectiveTypeSize)
                    .environment(\.meminaPieceReduceMotion, stillMotion)
            }
            .bandSheet(item: $agentTalk) { route in
                TalkDetailView(talkID: route.id, store: session.developer.store, opensTranscript: route.opensTranscript,
                               fullText: route.fullText, lineID: route.lineID, workspace: session.developer)
            }
            .bandNotice(String(memina: "Talk unavailable"), message: $agentTalkError)
            .onChange(of: incomingAgentTalk, initial: true) { _, route in
                guard var route else { return }
                incomingAgentTalk = nil
                guard let talk = session.developer.store.profileTalks.first(where: { $0.id == route.id }) else {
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
                session.agentAccessSync?.scheduleLibrarySync(session.developer.store)
            }
            .onChange(of: session.developer.store.revision) { _, _ in
                session.agentAccessSync?.scheduleLibrarySync(session.developer.store)
            }
            .onChange(of: session.serverPairing.client?.serverIdentity) { _, _ in
                Task {
                    await session.agentAccessSync?.flush()
                    session.agentAccessSync?.scheduleLibrarySync(session.developer.store)
                }
            }
            .meminaInfoHost()
            .dynamicTypeSize(effectiveTypeSize)
            .environment(\.meminaPieceReduceMotion, stillMotion)
            .modifier(MeminaOnboardingPresentation(enabled: stage.onboardingEnabled))
            .environment(session)
            .environment(crumbles)
            .environment(streams)
            .environment(\.openMeminaAssistant, { showsAssistant = true })
            .modifier(MeminaCalendarLifecycle(session: session))
            .modifier(MeminaRecordingRecovery(session: session))
            .environment(\.bandPresentationWidth, stageWidth)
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

/// How the shell starts for one launch: the installed app, a UI-test stage or a preview.
/// Only DEBUG launches and previews change the defaults.
struct MeminaCanvasStage {
    var initialTab: AppTab = .home
    /// Accessibility 3 text, for checking the largest layouts.
    var largeText = false
    /// Extra extra extra large text, the largest size before accessibility sizes.
    var largerText = false
    /// The narrowest iPhone width, 320 pt.
    var compact = false
    /// A stage width between 320 and 430 pt; nil fills the screen.
    var width: CGFloat?
    var reducedMotion = false
    /// Continues the static launch screen once per cold launch.
    var showsLaunchHandoff = false
    var onboardingEnabled = false
    /// Talks shows only the saved (bookmarked) talks, as the merge recovery check expects.
    var savedTalksOnly = false
    var miThinking = false
    var miKeyboardFixture = false

    static let product = MeminaCanvasStage(showsLaunchHandoff: true)
}

#if DEBUG
extension MeminaNavigationCanvas {
    /// A preview of the shell with its own in-memory canvas session.
    init(initialTab: AppTab = .home, largeText: Bool = false, compact: Bool = false,
         reducedMotion: Bool = false, emptyTalks: Bool = false) {
        self.init(session: .canvas(emptyTalks: emptyTalks),
                  stage: .init(initialTab: initialTab, largeText: largeText, compact: compact, reducedMotion: reducedMotion))
    }
}

#Preview("Floating navigation") { MeminaNavigationCanvas().id("floating-default") }
#Preview("Compact navigation") { MeminaNavigationCanvas(compact: true).id("floating-compact") }
#Preview("Large navigation") { MeminaNavigationCanvas(largeText: true).id("floating-large") }
#Preview("Still navigation") { MeminaNavigationCanvas(reducedMotion: true).id("floating-still") }
#endif
