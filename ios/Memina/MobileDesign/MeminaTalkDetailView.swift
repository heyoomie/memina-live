import SwiftUI

/// A single conversation keeps its Overview and chronological Transcript in place.
/// The detail cache is keyed by saved content; only the audio controls observe the playback clock.
struct MeminaTalkDetailView: View {
    let talkID: UUID
    @Bindable var store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scene
    @Environment(\.bandIsVisible) private var rootIsVisible
    @State private var readingVisible = false
    @State private var transcript: Bool
    @State private var player = AudioPlayerService()
    @State private var live = MeminaTalkLiveModel()
    @State private var cache = MeminaTalkDetailCache()
    @State private var waveform: MeminaTalkWaveform?
    @State private var preparedAudio: String?
    @State private var sourceLine: UUID?
    @State private var sourceRevision = 0
    @State private var followRevision = 0
    @State private var overviewPerson: UUID?
    @State private var overviewResult: MeminaMeetingConversationSource?
    @State private var draftReview = MeminaHomeDraftReview()
    @State private var participantMenu: MeminaTalkParticipantSelection?
    @State private var participantMenuFrame = CGRect.zero
    @State private var resumeAfterScrub: Bool?
    @State private var showsMenu = false
    @State private var menuGlyphOpen = false
    @State private var menuButtonFrame = MeminaTalkFrameBox()
    @State private var menuFrame = CGRect.zero
    @State private var notice: String?
    @State private var summaryAttempt = 0
    @State private var analysisAttempt = 0
    @State private var retriesFailedSummary = false
    private let workspace: MeminaLibraryWorkspace?
    private let backAccessibilityLabel: String
    private let showsQuestionBar: Bool
    private var activeWorkspace: MeminaLibraryWorkspace? {
        workspace ?? (session.usesOwnLibrary && store === session.developer.store ? session.developer : nil)
    }
    private var talk: ProfileTalk? { store.profileTalks.first { $0.id == talkID } }
    private var talkClient: LocalAudioClient? {
        guard let client = session.serverPairing.client else { return nil }
        if let origin = talk?.serverCredentialIdentity, origin != client.serverIdentity { return nil }
        return client
    }
    private var motion: Animation? { reduceMotion ? nil : T3LoginTheme.transition }
    private var duration: Double { player.duration > 0 ? player.duration : TalkVoicesContent.validOffset(talk?.duration ?? 0) }

    /// - Parameters:
    ///   - opensTranscript: Start on the Transcript tab.
    ///   - fullText: Open Transcript directly when requested by an existing Read transcript route.
    ///   - initialSourceLine: Open Transcript at this passage, paused.
    init(talkID: UUID, store: PeopleStore, opensTranscript: Bool = false, fullText: Bool = false,
         initialSourceLine: UUID? = nil, workspace: MeminaLibraryWorkspace? = nil,
         backAccessibilityLabel: String = String(memina: "Back to Talks"), showsQuestionBar: Bool = true) {
        self.talkID = talkID
        self.store = store
        self.workspace = workspace
        self.backAccessibilityLabel = backAccessibilityLabel
        self.showsQuestionBar = showsQuestionBar
        let requested = fullText || initialSourceLine != nil
        let startsInTranscript = opensTranscript || requested
        _transcript = State(initialValue: startsInTranscript)
        _sourceLine = State(initialValue: initialSourceLine)
    }

    var body: some View {
        let content = talk.map { talk in
            cache.content(for: .init(talk: talk, people: store.people, owner: session.account.profile,
                                     newVoices: store.newVoices, duration: duration))
        }
        VStack(spacing: 0) {
            toolbar
            if let content {
                ZStack {
                    MeminaTalkOverviewView(content: content, store: store,
                        decisions: MeminaDecisions.items(in: content.talk),
                        planGroups: MeminaTalkResultGroup.planGroups(for: content.talk, plans: store.activeProfilePlans),
                        recovery: recovery,
                        openPerson: { overviewPerson = $0 }, openSource: { openOverviewSource($0, content: content) },
                        openDecision: { decision in
                            pausePlayback()
                            let score = store.importanceIndex(at: MeminaTestClock.fixtureNow())
                                .score(talkID: content.talk.id, resultID: decision.id.eventID)?.tenths
                            overviewResult = .init(talk: content.talk, kind: .decision(decision), importance: score)
                        },
                        openPlan: { openOverviewPlan($0, in: content.talk) },
                        participantActions: openParticipantMenu)
                        .opacity(transcript ? 0 : 1)
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(transcript)
                        .allowsHitTesting(!transcript)

                    if transcript {
                        VStack(spacing: 0) {
                            // Leave room for the player and passages at accessibility sizes.
                            if !typeSize.isAccessibilitySize {
                                MeminaTalkTitleBlock(talk: content.talk)
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                            }
                            MeminaTalkTranscriptPage(content: content, player: player, live: live, waveform: waveform,
                                sourceLine: sourceLine, sourceRevision: sourceRevision,
                                followRevision: followRevision, actions: transcriptActions)
                        }
                        .transition(.identity)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if showsQuestionBar, store === session.people {
                        MeminaQuestionBar(talk: content.talk, onSend: pausePlayback)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
            } else {
                MeminaEmptyCard(title: Text(memina: "Talk unavailable"))
                    .padding(16).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .tint(T3LoginTheme.primary)
        .background(T3LoginTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .accessibilityHidden(showsMenu || participantMenu != nil)
        .onChange(of: transcript) { _, visible in
            if !visible { pausePlayback() }
        }
        .onChange(of: scene) { _, phase in
            if phase != .active { pausePlayback() }
        }
        .onChange(of: rootIsVisible) { _, visible in
            if !visible { pausePlayback() }
        }
        .onAppear { readingVisible = true; markViewedIfVisible() }
        .onDisappear { readingVisible = false }
        .onChange(of: rootIsVisible) { _, _ in markViewedIfVisible() }
        .onChange(of: scene) { _, _ in markViewedIfVisible() }
        .onChange(of: store.revision) { _, _ in markViewedIfVisible() }
        .onDisappear {
            participantMenu = nil
            // A person profile pushed from here keeps the recording and position for the return.
            if overviewPerson != nil { player.pause() } else { player.stop(); preparedAudio = nil }
            summaryAttempt = 0; analysisAttempt = 0
        }
        .navigationDestination(item: $overviewPerson) { personID in
            PersonProfileView(personID: personID, store: store, backTitle: String(memina: "Back to talk"))
        }
        .modifier(MeminaPlanReviewHost(store: store, review: draftReview, preview: $overviewResult))
        .overlay { menuOverlay }
        .meminaTalkNotice($notice, bottom: 16)
        .task(id: talk?.audioFilename) { await prepareAudio() }
        .task(id: talkID) {
            #if DEBUG
            MeminaTalkTimelineFixture.apply(to: store, talkID: talkID)
            #endif
            if let workspace = activeWorkspace, let client = talkClient {
                await workspace.refreshResults(talkID, using: client, serverURL: session.serverPairing.baseURLText)
            }
        }
        .task(id: summaryAttempt) {
            if summaryAttempt > 0, let workspace = activeWorkspace, let client = talkClient {
                await workspace.retrySummary(talkID, using: client, serverURL: session.serverPairing.baseURLText,
                                             retryFailed: retriesFailedSummary)
            }
        }
        .task(id: analysisAttempt) {
            if analysisAttempt > 0, let workspace = activeWorkspace, let client = talkClient {
                await workspace.analyze(talkID, using: client, serverURL: session.serverPairing.baseURLText)
            }
        }
    }

    private func openOverviewPlan(_ id: UUID, in talk: ProfileTalk) {
        pausePlayback()
        if let stored = store.profilePlans.first(where: { $0.id == id }) {
            guard stored.sourceTalkID == talk.id, stored.dismissedAt == nil else { return }
            if stored.kind.isActive && !stored.isConfirmed && !stored.isDone {
                showOverviewDraft(.storedPlan(stored, in: talk), in: talk)
            } else if stored.kind == .task {
                overviewResult = .forTask(stored, in: store)
            } else if stored.kind == .meeting {
                overviewResult = .forMeeting(stored, in: talk, store: store)
            }
        } else if let result = MeminaTalkContent(talk: talk).results.first(where: { $0.id == id }),
                  let draft = MeminaHomeDraft.extracted(result, in: talk) {
            showOverviewDraft(draft, in: talk)
        }
    }

    private func showOverviewDraft(_ draft: MeminaHomeDraft, in talk: ProfileTalk) {
        overviewResult = .forDraft(draft, in: talk, store: store)
    }

    // MARK: Header

    private func markViewedIfVisible() {
        guard readingVisible, rootIsVisible, scene == .active else { return }
        store.markTalkViewed(talkID)
    }

    private var toolbar: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 8) {
            Button { dismiss() } label: {
                T3LoginIcon(name: "chevron-left").frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(visualHeight: 36))
            .accessibilityLabel(backAccessibilityLabel)
            .accessibilityIdentifier("talk-back")
            if talk != nil {
                TalkDetailSegments(first: "Overview", second: "Transcript", ids: ("talk-section-overview", "talk-section-transcript"),
                                   secondSelected: transcript) { selection in
                    selectTranscript(selection)
                }
                Button { openMenu() } label: {
                    T3TalkMenuGlyph(open: menuGlyphOpen)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(opensPopup: true, visualHeight: 36))
                .meminaTrackFrame(menuButtonFrame)
                .accessibilityLabel("Talk actions").accessibilityIdentifier("talk-detail-more")
            } else { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
    }

    // MARK: Menus

    private var menuOverlay: some View {
        GeometryReader { proxy in
            if showsMenu, let talk {
                let origin = proxy.frame(in: .global).origin
                MeminaTalkActionMenu(talk: talk, anchor: menuFrame.offsetBy(dx: -origin.x, dy: -origin.y),
                    stage: proxy.size, close: closeMenu, bookmark: {
                        let wasBookmarked = talk.isBookmarked == true
                        notice = MeminaTalkActions.bookmarkNotice(saved: store.toggleTalkBookmark(talkID), wasBookmarked: wasBookmarked)
                    }, read: {
                        selectTranscript(true)
                    }, copy: {
                        if let content = cache.current { notice = MeminaTalkActions.copyTranscript(content.voices) }
                    }, onClosing: { menuGlyphOpen = false })
            } else if let participantMenu {
                let origin = proxy.frame(in: .global).origin
                MeminaTalkParticipantMenu(talkID: talkID, selection: participantMenu, store: store,
                    anchor: participantMenuFrame.offsetBy(dx: -origin.x, dy: -origin.y), stage: proxy.size, close: {
                        self.participantMenu = nil
                    })
                    .transition(.identity)
            }
        }
    }

    private func openMenu() {
        menuFrame = menuButtonFrame.rect
        showsMenu = true
        menuGlyphOpen = true
    }

    private func closeMenu() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showsMenu = false; menuGlyphOpen = false }
    }

    /// Speaker corrections open the anchored picker over this page, so playback, zoom and
    /// position stay exactly where they were.
    private func openParticipantMenu(_ selection: MeminaTalkParticipantSelection, _ frame: CGRect) {
        participantMenuFrame = frame
        participantMenu = selection
    }

    // MARK: Playback

    private var transcriptActions: MeminaTalkTranscriptPage.Actions {
        .init(seek: seekFromPlayer, scrubbing: setScrubbing, play: {
            if let filename = talk?.audioFilename {
                if !player.isPlaying { sourceLine = nil }
                player.toggle(filename: filename)
            }
        }, jumpToPassage: { line in
            pausePlayback()
            sourceLine = line.id
            seek(line.offset)
        }, correct: openParticipantMenu, copied: { notice = String(memina: "Message copied") })
    }

    private func selectTranscript(_ selected: Bool) {
        withAnimation(motion) { transcript = selected }
    }

    private func pausePlayback() {
        resumeAfterScrub = nil
        player.pause()
    }

    private var recovery: MeminaTalkOverviewRecovery? {
        guard let workspace = activeWorkspace else { return nil }
        let connected = talkClient != nil
        let reason: String? = !connected ? String(memina: "Reconnect to the server that processed this recording")
            : workspace.busy && !workspace.summarizing && !workspace.analyzing
            ? String(memina: "Retry is available once the server finishes the current task") : nil
        return .init(summaryBusy: workspace.summarizing, analysisBusy: workspace.analyzing,
                     enabled: !workspace.busy && connected, disabledReason: reason,
                     error: workspace.errorMessage,
                     retrySummary: { failed in retriesFailedSummary = failed; summaryAttempt += 1 },
                     retryAnalysis: { analysisAttempt += 1 })
    }

    private func seek(_ position: Double) {
        guard player.duration > 0, position.isFinite else { return }
        player.seek(to: position / player.duration)
    }

    private func openOverviewSource(_ source: MeminaTalkOverviewContent.Source, content: MeminaTalkDetailContent) {
        guard let line = content.talk.transcript.first(where: { $0.id == source.id }),
              abs(line.offset - source.time) < 0.02 else { return }
        pausePlayback()
        sourceLine = source.id
        sourceRevision += 1
        seek(source.time)
        selectTranscript(true)
    }

    private func seekFromPlayer(_ position: Double) {
        sourceLine = nil
        seek(position)
        if resumeAfterScrub == nil { followRevision += 1 }
    }

    private func setScrubbing(_ active: Bool) {
        if active {
            guard resumeAfterScrub == nil else { return }
            resumeAfterScrub = player.isPlaying
            player.pause()
        } else if let resume = resumeAfterScrub {
            resumeAfterScrub = nil
            followRevision += 1
            if resume, scene == .active, transcript, rootIsVisible, player.progress < 1, let filename = talk?.audioFilename {
                player.toggle(filename: filename)
            }
        }
    }

    private func prepareAudio() async {
        let filename = talk?.audioFilename
        // Returning from a pushed page reuses the prepared recording, waveform and position.
        if let filename, filename == preparedAudio, player.duration > 0 { return }
        player.stop(); waveform = nil; preparedAudio = nil
        guard let filename else { return }
        player.prepare(filename: filename)
        guard player.duration > 0 else { return }
        if let sourceLine, let line = talk?.transcript.first(where: { $0.id == sourceLine }) { seek(line.offset) }
        do {
            let measured = try await MeminaTalkWaveform.read(AudioService.playbackURL(filename: filename))
            guard !Task.isCancelled else { return }
            waveform = measured
        } catch is CancellationError { return }
        catch { waveform = nil }
        // Only a finished preparation is reused; an interrupted one starts again on return.
        preparedAudio = filename
    }
}

struct MeminaTalkTitleBlock: View {
    let talk: ProfileTalk

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(TalkCardContent.displayTitle(talk.title))
                .meminaText(.title).meminaBalancedLines()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("talk-title")
            MeminaTalkTiming(talk: talk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-detail-header")
    }
}

/// One selection surface travels between the two labels, like the filter in Talks.
struct TalkDetailSegments: View {
    let first: LocalizedStringResource
    let second: LocalizedStringResource
    let ids: (String, String)
    let secondSelected: Bool
    let select: (Bool) -> Void
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var space
    @State private var firstFrame = CGRect.zero
    @State private var secondFrame = CGRect.zero
    @State private var availableWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var labelScale: CGFloat = 1

    private var railInset: CGFloat { typeSize.isAccessibilitySize ? 0 : 4 }
    private var selectionPadding: CGFloat { railInset + T3TalkSegmentGeometry.inset }

    var body: some View {
        let firstWidth = segmentWidth(first)
        let secondWidth = segmentWidth(second)
        let needed = firstWidth + secondWidth + 2 + 2 * T3TalkSegmentGeometry.inset
        let stacked = typeSize.isAccessibilitySize || (availableWidth > 0 && availableWidth < needed)
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 2))
        let frame = secondSelected ? secondFrame : firstFrame
        let segmentSpace = space
        layout {
            button(first, id: ids.0, second: false, minimumWidth: stacked ? 44 : firstWidth)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(segmentSpace)) } action: { firstFrame = $0 }
            button(second, id: ids.1, second: true, minimumWidth: stacked ? 44 : secondWidth)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(segmentSpace)) } action: { secondFrame = $0 }
        }
        .padding(.horizontal, T3TalkSegmentGeometry.inset)
        .background {
            RoundedRectangle(cornerRadius: T3TalkSegmentGeometry.selectionRadius)
                .fill(T3LoginTheme.input.opacity(0.72))
                .frame(width: frame.width, height: max(0, frame.height - 2 * selectionPadding))
                .position(x: frame.midX, y: frame.midY)
                .animation(appReduced ? nil : T3LoginTheme.transition, value: secondSelected)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background {
            RoundedRectangle(cornerRadius: MeminaMobileCorners.control).fill(T3LoginTheme.control).padding(.vertical, railInset)
        }
        .coordinateSpace(.named(space))
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }

    private func segmentWidth(_ title: LocalizedStringResource) -> CGFloat {
        max(44, ceil(MeminaTextRole.selectedSegment.labelWidth(String(memina: title)) * labelScale) + 12)
    }

    private func button(_ title: LocalizedStringResource, id: String, second: Bool, minimumWidth: CGFloat) -> some View {
        let selected = second == secondSelected
        return Button { select(second) } label: {
            Text(title).meminaText(.segment(selected: selected))
                .foregroundStyle(selected ? T3LoginTheme.text : T3LoginTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .frame(minWidth: minimumWidth, maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: T3TalkSegmentGeometry.selectionRadius,
                                        visualInsets: EdgeInsets(top: selectionPadding, leading: 0, bottom: selectionPadding, trailing: 0)))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// Keeps the last built detail content. Reading it during a render never invalidates a view.
final class MeminaTalkDetailCache {
    private var key: MeminaTalkDetailContent.Key?
    private(set) var current: MeminaTalkDetailContent?

    func content(for key: MeminaTalkDetailContent.Key) -> MeminaTalkDetailContent {
        if let current, key == self.key { return current }
        let built = MeminaTalkDetailContent(key)
        self.key = key
        current = built
        return built
    }
}
