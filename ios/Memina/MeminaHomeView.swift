import SwiftUI
import UIKit

/// Home is rebuilt in stages around the shared T3 header and saved conversations.
struct MeminaHomeView: View {
    var selectTab: (AppTab) -> Void = { _ in }
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.bandDockHeight) private var dockHeight
    @Environment(\.meminaLaunchOptions) private var options
    @State private var calendarOpen = false
    @State private var dateTrigger = CGRect.zero
    @Namespace private var calendarSpace
    @State private var deviceOpen = false
    @State private var profileOpen = false
    @State private var selectedTalk: TalkRoute?
    @State private var meetingConversation: MeminaMeetingConversationSource?
    @State private var homePath = NavigationPath()
    @State private var noticeReview: MeminaDayReview?
    @State private var draftReview = MeminaHomeDraftReview()
    @State private var talkActions = MeminaHomeTalkActionState()
    @State private var taskActions = MeminaTaskActions()
    @State private var meetingReminders = MeminaMeetingReminders()
    @State private var retainedDockHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 52
    @State private var bandFrame = CGRect.zero
    @State private var observedDay = Calendar.current.startOfDay(for: .now)
    private var reduced: Bool { appReduced }
    private var canShowAcceptance: Bool {
        homeVisible && !calendarOpen && draftReview.confirmation == nil && meetingReminders.presentation == nil
            && taskActions.moving == nil && taskActions.deleting == nil && taskActions.errorMessage == nil
            && talkActions.target == nil && talkActions.deleting == nil && talkActions.share == nil
            && talkActions.notice == nil && talkActions.error == nil
    }
    private var homeVisible: Bool { isVisible && !deviceOpen && !profileOpen && selectedTalk == nil && homePath.isEmpty }

    var body: some View {
        NavigationStack(path: $homePath) {
            homeContent
                .modifier(MeminaHomeTalkActionHost(state: talkActions, session: session, bottomInset: retainedDockHeight))
                .modifier(MeminaTaskActionHost(store: session.people, actions: taskActions,
                                              topInset: headerHeight, bottomInset: retainedDockHeight))
                .background(BandNavigationGestures(sourceFrame: bandFrame).frame(width: 0, height: 0))
                .navigationDestination(isPresented: $deviceOpen) { MeminaDeviceView() }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $profileOpen) {
                    AccountView(store: session.account, people: session.people)
                }
                .navigationDestination(item: $selectedTalk) { route in
                    MeminaTalkDetailView(talkID: route.id, store: session.people, opensTranscript: route.opensTranscript,
                        initialSourceLine: route.lineID,
                        backAccessibilityLabel: String(memina: "Back to Home"))
                }
                .navigationDestination(for: MeminaHomeNotice.Action.self) { action in
                    noticePage(action)
                }
                .navigationDestination(for: MeminaHomeSectionRoute.self) { section in
                    MeminaHomeSectionPage(section: section, store: session.people, meetingReminders: meetingReminders,
                                          previewTask: previewTask, previewMeeting: { meetingConversation = $0 })
                }
        }
        .task(id: isVisible ? MeminaHomeDraftReview.Library(session.people) : nil) {
            if isVisible { draftReview.refresh(session.people) }
        }
        .accessibilityHidden(draftReview.confirmation != nil || meetingConversation != nil)
        .overlay { draftConfirmation }
        .modifier(MeminaMeetingReminderHost(reminders: meetingReminders,
                                            topInset: headerHeight, bottomInset: retainedDockHeight))
        .modifier(MeminaPlanReviewHost(store: session.people, review: draftReview, preview: $meetingConversation,
            bottomInset: retainedDockHeight + 10, showsFeedback: canShowAcceptance, marksTalksViewed: true))
        .sensoryFeedback(.success, trigger: draftReview.feedback)
        .animation(reduced ? nil : T3HomeMotion.transition, value: draftReview.confirmation != nil)
        .tint(T3LoginTheme.primary)
        .environment(\.meminaHomeArrivalEnabled, true)
        .transformPreference(BandDockHiddenPreference.self) { hidden in
            hidden = hidden || deviceOpen || profileOpen || selectedTalk != nil
                || talkActions.target != nil || talkActions.deleting != nil
                || taskActions.deleting != nil || draftReview.confirmation != nil
        }
        .onChange(of: dockHeight, initial: true) { _, height in
            if height > 0 { retainedDockHeight = height }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in followToday() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { followToday() } else { calendarOpen = false }
        }
        .onChange(of: isVisible) { _, visible in
            if !visible {
                closeCalendar(); taskActions.dismiss(); meetingReminders.presentation = nil
                draftReview.confirmation = nil
                draftReview.acceptance = nil
            }
        }
        .onChange(of: ObjectIdentifier(session.people)) { meetingReminders.presentation = nil }
    }

    private var homeContent: some View {
        dashboard
            .meminaScrollHeaderFade(height: headerHeight)
            .accessibilityHidden(calendarOpen)
            .overlay(alignment: .top) {
                T3CalendarPopover(isOpen: calendarOpen, trigger: dateTrigger, space: calendarSpace,
                                  headerHeight: headerHeight, bottomInset: retainedDockHeight,
                                  horizontalInset: 16, close: closeCalendar) { calendarPanel }
            }
            .overlay(alignment: .top) {
                header
                    .environment(\.bandIsVisible, homeVisible)
                    .background {
                        // The gaps in the floating header must not activate rows hidden by the mask.
                        Color.clear.contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    .accessibilitySortPriority(1)
            }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-t3-canvas")
        .coordinateSpace(.named(calendarSpace))
    }

    private var dashboard: some View {
        MeminaHomeScroll(headerHeight: headerHeight,
                         refreshEnabled: session.demoEnabled && !session.usesOwnLibrary && homeVisible && !calendarOpen) {
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    greeting.meminaHomeArrival(.label)
                    MeminaHomeRecordingSummary(selectTab: selectTab)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
                MeminaHomeNotices(isVisible: homeVisible, open: openNotice)
                    .id(ObjectIdentifier(session.people))
                if !session.people.profileTalks.isEmpty {
                    MeminaHomeDrafts(store: session.people, review: draftReview,
                        preview: { previewDraft($0, sourceOnly: false) }, openSource: { previewDraft($0, sourceOnly: true) })
                }
                MeminaHomeTasksSection(store: session.people, actions: taskActions, preview: previewTask)
                MeminaHomeMeetingsSection(reminders: meetingReminders,
                                          previewSource: { meetingConversation = $0 })
                MeminaHomeLatestTalks(store: session.people, filter: session.libraryDateFilter,
                    openTalk: { id in
                        if let talk = session.people.profileTalks.first(where: { $0.id == id }) {
                            meetingConversation = .init(talk: talk)
                        }
                    },
                    showActions: { id, frame in talkActions.show(id: id, frame: frame) },
                    menuTalkID: talkActions.target?.id,
                    viewAll: { selectTab(.conversations) },
                    showAllDates: {
                        session.libraryDateFilter = .init()
                        selectTab(.conversations)
                    })
                MeminaHomeDecisions(store: session.people, filter: session.libraryDateFilter,
                                    previewSource: { meetingConversation = $0 })
            }
            .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
            .padding(.bottom, retainedDockHeight + 24)
        }
    }

    private func previewTask(_ task: ProfilePlan) {
        meetingConversation = .forTask(task, in: session.people)
    }

    private func previewDraft(_ draft: MeminaHomeDraft, sourceOnly: Bool) {
        let talk = session.people.profileTalks.first { $0.id == draft.talkID }
        if sourceOnly {
            guard let talk else { return }
            let evidence = draft.lineID.map { ProfilePlanEvidence(talkID: draft.talkID, lineID: $0, quote: draft.detail) }
            meetingConversation = .init(talk: talk, evidence: evidence)
        } else {
            meetingConversation = .forDraft(draft, in: talk, store: session.people)
        }
    }

    private func openNotice(_ action: MeminaHomeNotice.Action, review: MeminaDayReview?) {
        switch action {
        case .resume:
            let audio = session.activeCapture.audio
            guard audio.state == .paused else { return }
            audio.resume()
            homePath.append(MeminaHomeNotice.Action.capture)
        case .recordings:
            session.libraryDateFilter = .init()
            selectTab(.conversations)
        case .summary:
            guard let review else { return }
            noticeReview = review
            homePath.append(action)
        default:
            homePath.append(action)
        }
    }

    @ViewBuilder private func noticePage(_ action: MeminaHomeNotice.Action) -> some View {
        let backLabel = String(memina: "Back to Home")
        switch action {
        case .band:
            MeminaDeviceView(backLabel: backLabel)
        case .capture:
            MeminaDevRecordingView(workspace: session.developer, pairing: session.serverPairing,
                                   backLabel: backLabel)
        case .mac:
            MeminaMorePage(title: String(memina: "Server connection"), identifier: "home-mac-connection", backLabel: backLabel) {
                LocalServerConnectionView(pairing: session.serverPairing, showsHeader: false)
            }
        case .settings:
            MeminaMorePage(title: String(memina: "App settings"), identifier: "home-app-settings", backLabel: backLabel) {
                MeminaAppSettingsView()
            }
        case .summary:
            if let noticeReview {
                MeminaMorePage(title: String(memina: "Daily Summary"), identifier: "home-day-summary", backLabel: backLabel) {
                    ScrollView { MeminaDayReviewMessage(review: noticeReview).padding(20) }.scrollIndicators(.hidden)
                }
            }
        case .resume, .recordings:
            EmptyView()
        }
    }

    @ViewBuilder private var draftConfirmation: some View {
        if let confirmation = draftReview.confirmation {
            let reminds = confirmation.reminderFrame != nil
            BandConfirmationOverlay(
                title: String(memina: LocalizedStringResource(reminds ? "Accept and remind me" : "Decline this plan?", table: "HomeDrafts")),
                message: String(memina: LocalizedStringResource(reminds ? "Accept this plan to choose a reminder time" : "It will be removed from your unconfirmed plans", table: "HomeDrafts")),
                subject: confirmation.draft.title,
                confirmTitle: reminds ? String(memina: LocalizedStringResource("Accept", table: "HomeDrafts"))
                    : String(memina: LocalizedStringResource("Decline", table: "HomeDrafts")),
                cancelTitle: String(memina: "Cancel"), destructive: !reminds, entryFrom: confirmation.swipeSource,
                compact: true,
                identifier: "home-draft-review",
                cancel: { draftReview.confirmation = nil }, confirm: {
                    draftReview.confirmation = nil
                    let store = session.people
                    let accepted = draftReview.resolve(confirmation.draft, in: store, accept: reminds)
                    if accepted, let frame = confirmation.reminderFrame,
                       let plan = store.profilePlans.first(where: { $0.id == confirmation.draft.id }),
                       let target = MeminaMeetingReminderTarget(localPlan: plan) {
                        let scope: MeminaMeetingReminders.Scope = options.isIsolated ? .preview : session.demoEnabled ? .demo : .library
                        meetingReminders.presentation = .init(target: target, scope: scope, now: MeminaTestClock.fixtureNow(.now), frame: frame)
                    }
                }
            )
            .transition(.opacity)
        }
    }

    private var greeting: some View {
        let name = session.account.profile.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = name.isEmpty
            ? LocalizedStringResource("Hello", table: "HomePlaceholders")
            : LocalizedStringResource("Hello, \(name)", table: "HomePlaceholders", comment: "A greeting with the first name from the account profile.")

        return Text(memina: message)
            .meminaText(.secondary)
            .foregroundStyle(T3LoginTheme.muted)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")
    }

    private var header: some View {
        @Bindable var session = session
        return T3HomeHeader(bandVariant: .integrated, filter: $session.libraryDateFilter, calendarOpen: $calendarOpen,
            openDevice: {
                calendarOpen = false
                withAnimation(reduced ? nil : T3HomeMotion.transition) { deviceOpen = true }
            },
            openProfile: {
                calendarOpen = false
                withAnimation(reduced ? nil : T3HomeMotion.transition) { profileOpen = true }
            }, bandFrameChanged: { bandFrame = $0 }, floatsOverContent: true,
            calendarSpace: calendarSpace, dateTriggerChanged: { dateTrigger = $0 })
    }

    private var calendarPanel: some View {
        @Bindable var session = session
        let starts = session.people.profileTalks.map(\.startedAt)
        return T3HomeCalendar(filter: $session.libraryDateFilter, firstDate: starts.min(),
                              talkDays: Set(starts.map { Calendar.current.startOfDay(for: $0) }), close: closeCalendar)
    }

    private func closeCalendar() { calendarOpen = false }
    private func followToday() {
        let today = Calendar.current.startOfDay(for: .now)
        session.libraryDateFilter.followToday(from: observedDay, to: today)
        observedDay = today
    }
}

enum MeminaHomeSectionLayout {
    static let pageInset: CGFloat = 16
    static let headerHeight: CGFloat = 24
    static let rowHeight: CGFloat = 48
    static let spacing: CGFloat = 4
    static let layerInset = MeminaMobileCorners.cardInset
    static let surfaceRadius = MeminaMobileCorners.cardFace
    static let rowRadius = MeminaMobileCorners.innerRadius(outerRadius: surfaceRadius, inset: layerInset)
}

struct MeminaHomeSection<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: MeminaHomeSectionLayout.spacing) {
            content
        }
        .padding(MeminaHomeSectionLayout.layerInset)
        .padding(.top, 4)
        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaHomeSectionLayout.surfaceRadius))
        .padding(MeminaHomeSectionLayout.layerInset)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer, fill: T3LoginTheme.control)
        .foregroundStyle(T3LoginTheme.text)
    }
}

struct MeminaHomeSectionTitle: View {
    let text: Text
    var fillsWidth = true

    var body: some View {
        text
            .meminaText(.rowTitle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: MeminaHomeSectionLayout.headerHeight, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct MeminaHomeSectionAction: View {
    let title: Text

    var body: some View {
        title
            .meminaText(.counter)
            .foregroundStyle(T3LoginTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
            .frame(minWidth: 44, minHeight: 44, alignment: .bottomTrailing)
            .contentShape(.rect)
    }
}

struct MeminaHomeEmptyState: View {
    let title: Text
    var followedBySection = true

    var body: some View {
        MeminaEmptyCard(title: title)
            .padding(.bottom, followedBySection ? 24 : 8)
    }
}

#if DEBUG
#Preview("Home") { MeminaNavigationCanvas() }
#endif
