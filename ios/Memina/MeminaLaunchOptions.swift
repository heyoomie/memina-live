import SwiftUI

/// Launch flags for UI tests, previews and developer canvases, parsed once per process.
/// Only a DEBUG build reads its launch arguments and environment. A Release build always gets
/// `.none`, so no flag below can change the shipped app.
/// Views read the value from the environment (`\.meminaLaunchOptions`, injected by MeminaApp);
/// models and initialisers that run before a view exists read `MeminaLaunchOptions.current`.
nonisolated struct MeminaLaunchOptions: Sendable, Equatable {
    let arguments: [String]
    let environment: [String: String]
    private let present: Set<String>

    init(arguments: [String], environment: [String: String] = [:]) {
        self.arguments = arguments
        self.environment = environment
        present = Set(arguments)
    }

    static let none = MeminaLaunchOptions(arguments: [])

    static let current: MeminaLaunchOptions = {
        #if DEBUG
        let info = ProcessInfo.processInfo
        return MeminaLaunchOptions(arguments: info.arguments, environment: info.environment)
        #else
        return .none
        #endif
    }()

    func contains(_ flag: Flag) -> Bool { present.contains(flag.rawValue) }

    /// The argument that follows a flag, as in `-memina-demo-level 3`.
    func value(after flag: Flag) -> String? {
        guard let index = arguments.firstIndex(of: flag.rawValue), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    func integer(after flag: Flag) -> Int? { value(after: flag).flatMap { Int($0) } }
    func number(after flag: Flag) -> Double? { value(after: flag).flatMap { Double($0) } }

    /// Any memina flag marks a canvas, gallery or UI-test launch; such launches never read or write
    /// the user's own preferences.
    var isIsolated: Bool {
        isRenderingPreview || isHostingUnitTests || arguments.contains { $0.hasPrefix("-memina-") || $0.hasPrefix("-mds-") }
    }

    var isRenderingPreview: Bool { environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" }

    /// Unit tests run inside Memina.app. With no UI-test flag the app shows nothing and opens no
    /// Keychain, calendar or recordings, so tests never touch the user's data.
    var isHostingUnitTests: Bool {
        environment["XCTestConfigurationFilePath"] != nil
            && !arguments.contains { $0.hasPrefix("-memina-") || $0.hasPrefix("-mds-") }
    }

    /// A disposable folder prepared on the Mac for the live developer integration test.
    var developerLiveRoot: URL? {
        environment["MEMINA_DEV_LIVE_ROOT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Every flag a test, preview or developer canvas may pass. A flag with no reader or no test is removed.
    enum Flag: String, CaseIterable, Sendable {
        // Roots: the product canvas and the developer galleries
        case floatingNavigation = "-memina-floating-navigation"
        case talkCards = "-memina-talk-cards"
        case cardGallery = "-memina-card-gallery"
        case designSystem = "-memina-design-system"
        #if DEBUG
        case motionStudio = "-memina-motion-studio"
        #endif
        case selectedComponents = "-memina-selected-components"
        case selectedPiece = "-memina-selected-piece"
        case agentComponentsPreview = "-memina-agent-components-preview"
        case timeGallery = "-memina-time-gallery"
        case componentLab = "-memina-component-lab"
        case piece = "-memina-piece"
        case navigationPreview = "-memina-navigation-preview"
        case orbDetail = "-memina-orb-detail"
        case mdsLight = "-mds-light"
        case mdsPage = "-mds-page"
        case mdsMotion = "-mds-motion"
        case mdsReduced = "-mds-reduced"

        // Stage of the product canvas
        case navigationLarge = "-memina-navigation-large"
        case navigationLarger = "-memina-navigation-larger"
        case navigationCompact = "-memina-navigation-compact"
        case navigationWidth = "-memina-navigation-width"
        case navigationReducedMotion = "-memina-navigation-reduced-motion"
        case previewTab = "-memina-preview-tab"
        case demoLevel = "-memina-demo-level"
        case ownLibrary = "-memina-own-library"
        case agentAccessTestPort = "-memina-agent-access-test-port"
        case uiSilentAudio = "-memina-ui-silent-audio"

        // Onboarding
        case onboarding = "-memina-onboarding"
        case onboardingTesting = "-memina-onboarding-testing"
        case onboardingReset = "-memina-onboarding-reset"
        case onboardingDeveloper = "-memina-onboarding-dev"
        case onboardingConsent = "-memina-onboarding-consent"
        case onboardingProfile = "-memina-onboarding-profile"
        /// Opens language selection. The former "day" value opens the combined profile.
        case onboardingSetup = "-memina-onboarding-setup"
        case onboardingQuiet = "-memina-onboarding-quiet"
        case onboardingStill = "-memina-onboarding-still"

        // Talks
        case talkGrouping = "-memina-talk-grouping"
        case talkPending = "-memina-talk-pending"
        case analysisArrives = "-memina-analysis-arrives"
        case summaryRewrite = "-memina-summary-rewrite"
        case talkAudio = "-memina-talk-audio"
        case talkMissingAudio = "-memina-talk-missing-audio"
        case talkUnknownSpeaker = "-memina-talk-unknown-speaker"
        case talkLongTranscript = "-memina-talk-long-transcript"
        case talkPreviewTranscript = "-memina-talk-preview-transcript"
        case talkTimeline = "-memina-talk-timeline"
        case overlapFixture = "-memina-overlap-fixture"
        case participantsFixture = "-memina-participants-fixture"
        case participantsEmpty = "-memina-participants-empty"
        case participantsPaged = "-memina-participants-paged"
        case mergeUnknownVoice = "-memina-merge-unknown-voice"
        case mergeSavedDate = "-memina-merge-saved-date"

        // Home
        case homeFixture = "-memina-home-fixture"
        case homeNoticeCards = "-memina-home-notice-cards"
        case homeReminderDelivery = "-memina-home-reminder-delivery"
        case planImportanceFixture = "-memina-plan-importance-fixture"
        case homeTasksFixture = "-memina-home-tasks-fixture"
        case homeLive = "-memina-home-live"
        case homeEmpty = "-memina-home-empty"
        case homeGaugeExtremes = "-memina-home-gauge-extremes"
        case homeDense = "-memina-home-dense"
        case homePending = "-memina-home-pending"
        case homeRecentState = "-memina-home-recent-state"
        case homeActionsFixture = "-memina-home-actions-fixture"
        case homeTimelineUnlinked = "-memina-home-timeline-unlinked"
        case homeMidnight = "-memina-home-midnight"
        case homeRange = "-memina-home-range"
        /// Starts the shared date filter on every date; the calendar now picks one day only.
        case allDates = "-memina-all-dates"
        case emptyVariant = "-memina-empty-variant"
        case emptyPhase = "-memina-empty-phase"

        // People
        case personMetricsStress = "-memina-person-metrics-stress"
        case personWorkspaceFixture = "-memina-person-workspace-fixture"
        case personProfileFixture = "-memina-person-profile-fixture"
        case personProfileEmpty = "-memina-person-profile-empty"
        case personDeletionFixture = "-memina-person-deletion-fixture"
        case openPersonProfile = "-memina-open-person-profile"
        case openPersonDetails = "-memina-open-person-details"
        case openProfilePlan = "-memina-open-profile-plan"
        case memoryEmpty = "-memina-memory-empty"
        case peopleIdentificationFixture = "-memina-people-identification-fixture"
        case peopleIdentificationCount = "-memina-people-identification-count"
        case peopleIdentificationNoSource = "-memina-people-identification-no-source"

        // Own profile, account and milestones
        case accountSettings = "-memina-account-settings"
        case accountInteractions = "-memina-account-interactions"
        case accountUITesting = "-memina-account-ui-testing"
        case milestonesFixture = "-memina-milestones-fixture"
        case milestoneGalleryFixture = "-memina-milestone-gallery-fixture"
        case openMilestone = "-memina-open-milestone"
        case milestoneTiltSweep = "-memina-milestone-tilt-sweep"
        case ownVoiceSaved = "-memina-own-voice-saved"
        case ownVoiceReview = "-memina-own-voice-review"
        case ownVoiceRibbon = "-memina-own-voice-ribbon"
        case silkLevel = "-memina-silk-level"
        case silkSeed = "-memina-silk-seed"

        // More
        case changelogCompact = "-memina-changelog-compact"
        case changelogEmpty = "-memina-changelog-empty"
        case devSettings = "-memina-dev-settings"
        case nativeMorePreview = "-memina-native-more-preview"
        case calendarFixture = "-memina-calendar-fixture"
        case calendarDenied = "-memina-calendar-denied"
        case calendarConnectedFixture = "-memina-calendar-connected-fixture"
        case calendarOtherFixture = "-memina-calendar-other-fixture"
        case calendarPlansFixture = "-memina-calendar-plans-fixture"

        // Own library (developer workspace), recording and the band
        case devFixture = "-memina-dev-fixture"
        case devFailed = "-memina-dev-failed"
        case devRetryArrives = "-memina-dev-retry-arrives"
        case exportPaced = "-memina-export-paced"
        case devAnalysisNotStarted = "-memina-dev-analysis-not-started"
        case devSpeakerAlias = "-memina-dev-speaker-alias"
        case devRecordingList = "-memina-dev-recording-list"
        case voiceRecorderFixture = "-memina-voice-recorder-fixture"
        case voiceSecondDistance = "-memina-voice-second-distance"
        case deviceLiveFixture = "-memina-device-live-fixture"
        case bandBatteryFixture = "-memina-band-battery-fixture"
        case bandRecordingFixture = "-memina-band-recording-fixture"
        case bandPausedFixture = "-memina-band-paused-fixture"
        case bandTakeFixture = "-memina-band-take-fixture"
        case bandFake = "-memina-band-fake"
        case bandFakeMissing = "-memina-band-fake-missing"
        case bandFakeLoss = "-memina-band-fake-loss"
        case bandFakeSkip = "-memina-band-fake-skip"

        // Assistant
        case chatHistoryFixture = "-memina-chat-history-fixture"
        case resetChatHistoryFixture = "-reset-memina-chat-history-fixture"
        case chatThreadsFixture = "-memina-chat-threads-fixture"
        case chatWelcomeFixture = "-memina-chat-welcome-fixture"
        case chatReplyFixture = "-memina-chat-reply-fixture"
        case chatReviewFixture = "-memina-chat-review-fixture"
        case chatExpiringFixture = "-memina-chat-expiring-fixture"
        case dayReviewFixture = "-memina-day-review-fixture"
        case miThinkingPreview = "-memina-mi-thinking-preview"
        case miKeyboardFixture = "-memina-mi-keyboard-fixture"
        case miLab = "-memina-mi-lab"
        case agentHeldRequest = "-memina-agent-held-request"
        case agentVisibleWaitFixture = "-memina-agent-visible-wait-fixture"
        case agentVoiceFixture = "-memina-agent-voice-fixture"
        case agentVoiceDenied = "-memina-agent-voice-denied"
        case agentVoicePartialFailure = "-memina-agent-voice-partial-failure"
        case agentMotionPreview = "-memina-agent-motion-preview"
        case agentMotionStill = "-memina-agent-motion-still"

        // Component studies
        case study = "-memina-study"
        case studySlowOperations = "-memina-study-slow-operations"
        case libraryCleanStart = "-memina-library-clean-start"
    }
}

extension EnvironmentValues {
    @Entry var meminaLaunchOptions: MeminaLaunchOptions = .current
}
