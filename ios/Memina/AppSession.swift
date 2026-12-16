import Foundation
import Observation

@Observable
final class AppSession {
    /// Where a session keeps its data. MeminaApp creates exactly one session per launch.
    enum Kind {
        /// The installed app: the own library (developer workspace), account, server pairing, calendar
        /// link and settings persist; the example library lives in memory.
        case product
        /// UI-test stages and previews: everything in memory, examples only.
        case canvas
        /// A persisted live library beside separate examples. Only unit tests use it.
        case library
    }

    let isDesignCanvas: Bool
    var demoLevel = 2
    @ObservationIgnored var demoSettings: UserDefaults?

    func setDemoLevel(_ level: Int) {
        guard !usesOwnLibrary else { return }
        let level = min(5, max(1, level))
        let content = MeminaDemoData.make(level: level)
        if isDesignCanvas { livePeople.replaceExamples(with: content) }
        else { demoPeople.replaceExamples(with: content); demoEnabled = true }
        demoLevel = level
        demoSettings?.set(level, forKey: "memina.demoLevel")
        assistantChat.activateContext(demo: true)
    }
    let assistantChat = MeminaChatModel()
    /// Live band link of the recorder; tests and canvases may set a fixture value.
    var bandStatus: MeminaBandStatus {
        get {
            if let bandStatusFixture { return bandStatusFixture }
            if let bandArchive, bandArchive.connected {
                return MeminaBandStatus(batteryPercent: bandArchive.batteryPercent, connected: true,
                                        microphone: bandArchive.microphone)
            }
            return activeCapture.audio.bandStatus
        }
        set { bandStatusFixture = newValue }
    }
    var bandStatusFixture: MeminaBandStatus?
    var bandArchive: BandArchiveSync?
    var libraryDateFilter = MeminaTalkDateFilter(range: Calendar.current.startOfDay(for: .now)...Calendar.current.startOfDay(for: .now))
    var developerToolsEnabled: Bool {
        didSet { defaults?.set(developerToolsEnabled, forKey: "band.development.tools") }
    }
    var usesOwnLibrary: Bool {
        didSet {
            defaults?.set(usesOwnLibrary, forKey: "memina.devMode")
            demoEnabled = !usesOwnLibrary && (isDesignCanvas || demoLevel > 1)
        }
    }
    let serverPairing: LocalServerPairing
    let agentAccessSync: MeminaAgentAccessSync?
    let developer: MeminaLibraryWorkspace
    /// The sign-in flow can supply a client for the authenticated user. Server pairing is independent.
    private(set) var accountSecurity = MeminaAccountSecurityModel.forCurrentLaunch()

    /// Called by the future login provider on session issuance or renewal.
    /// Without a session the configured origin supports password recovery only.
    func configureAccount(origin: URL, userSession: String?, onSessionEnded: @escaping () -> Void) throws {
        let client = try MeminaAccountClient(origin: origin, userSession: userSession, onSessionEnded: onSessionEnded)
        accountSecurity = MeminaAccountSecurityModel(service: client)
    }

    let account: AccountStore
    let calendars: MeminaCalendarConnection
    var calendarPlans: [ProfilePlan] {
        if calendarShowsExamplePlans { return livePeople.activeProfilePlans }
        return usesOwnLibrary ? developer.store.activeProfilePlans : (isDesignCanvas || demoEnabled ? [] : livePeople.activeProfilePlans)
    }
    /// A canvas may let the calendar link show the example plans.
    @ObservationIgnored var calendarShowsExamplePlans = false
    let ownVoice: MeminaOwnVoiceStore
    var appearance: AppAppearance {
        didSet { defaults?.set(appearance.rawValue, forKey: "band.appearance") }
    }
    var demoEnabled: Bool {
        didSet {
            if usesOwnLibrary && demoEnabled { demoEnabled = false }
            defaults?.set(demoEnabled, forKey: "band.development.demoData")
            assistantChat.activateContext(demo: demoEnabled, development: usesOwnLibrary)
        }
    }
    let livePeople: PeopleStore
    @ObservationIgnored private lazy var demoPeople = PeopleStore(isDemo: true)
    @ObservationIgnored private let defaults: UserDefaults?

    /// - Parameters:
    ///   - directory: redirects every persisted store (tests); `nil` uses the app's own folders.
    ///   - calendarAccess: calendar access for a canvas, which otherwise has none.
    ///   - developerRoot: a disposable own-library folder for the live developer integration test.
    init(kind: Kind, defaults: UserDefaults = .standard, directory: URL? = nil,
         accountOverride: AccountStore? = nil, pairingOverride: LocalServerPairing? = nil,
         calendarAccess: (any MeminaCalendarAccess)? = nil, developerRoot: URL? = nil,
         openedLibrary: PeopleStoreSnapshot.Opened? = nil) {
        let canvas = kind == .canvas
        let calendarIsolated = canvas || directory != nil
        calendars = MeminaCalendarConnection(access: calendarIsolated ? calendarAccess : MeminaEventKitAccess(),
                                             defaults: calendarIsolated ? nil : defaults)
        isDesignCanvas = kind != .library
        self.defaults = canvas ? nil : defaults
        let savedOwnLibrary = !canvas && defaults.bool(forKey: "memina.devMode")
        #if DEBUG
        let startsInOwnLibrary = savedOwnLibrary
        #else
        let startsInOwnLibrary = kind == .product || savedOwnLibrary
        #endif
        usesOwnLibrary = startsInOwnLibrary
        developerToolsEnabled = kind == .library ? defaults.bool(forKey: "band.development.tools") : false
        let pairing = pairingOverride ?? LocalServerPairing(defaults: defaults, inMemory: canvas || directory != nil)
        serverPairing = pairing
        let persistAgentAccess = kind == .product && directory == nil && !MeminaLaunchOptions.current.isIsolated
        #if DEBUG
        let fixtureAgentAccess = MeminaAgentAccessFixture(options: .current) != nil
        #else
        let fixtureAgentAccess = false
        #endif
        agentAccessSync = persistAgentAccess || fixtureAgentAccess
            ? MeminaAgentAccessSync(defaults: persistAgentAccess ? defaults : nil, pairing: pairing) : nil
        developer = MeminaLibraryWorkspace(inMemory: developerRoot == nil && canvas,
                                       directory: developerRoot?.appending(path: "app-store") ?? directory?.appending(path: "DevMode"),
                                       recordingsDirectory: developerRoot?.appending(path: "audio"), opened: openedLibrary)
        appearance = .dark
        if kind == .library { defaults.set("dark", forKey: "band.appearance") }
        demoEnabled = !startsInOwnLibrary && (kind != .library || defaults.bool(forKey: "band.development.demoData"))
        let accountDirectory = directory?.appending(path: "Account", directoryHint: .isDirectory)
        account = accountOverride ?? AccountStore(directory: accountDirectory,
                                                  inMemory: canvas || (kind == .product && directory != nil))
        ownVoice = MeminaOwnVoiceStore(inMemory: canvas, directory: directory?.appending(path: "OwnVoice"))
        livePeople = PeopleStore(directory: directory, inMemory: kind != .library)
        developer.ownVoice = ownVoice
        if let agentAccessSync {
            developer.store.onTalkDeleted = { [weak agentAccessSync] in agentAccessSync?.enqueue($0) }
        }
        if let client = serverPairing.client {
            pinEarlierTalkOrigins(address: serverPairing.baseURLText, identity: client.serverIdentity)
            synchronizeOwnVoice()
        }
        if kind != .canvas && directory == nil {
            // iPhone events reach the server log viewer through the current pairing only.
            let pairing = serverPairing
            MeminaClientEvents.shared.clientProvider = { [weak pairing] in pairing?.client }
        }
        if kind == .product && directory == nil && !MeminaLaunchOptions.current.isIsolated {
            let sync = BandArchiveSync()
            bandArchive = sync
            sync.onConversations = { [weak self] conversations in
                guard let self else { return [] }
                let savedTalks = Set(self.developer.store.profileTalks.lazy.map(\.id))
                let alreadySaved = conversations.lazy.map(\.id).filter(savedTalks.contains)
                let unsaved = conversations.filter { !savedTalks.contains($0.id) }
                return self.developer.capture.importBandConversations(unsaved).union(alreadySaved)
            }
            sync.onInboxChanged = { [weak self] in
                guard let self else { return }
                self.developer.processBandInbox(pairing: self.serverPairing)
            }
            sync.start()
        }
        if kind == .library {
            assistantChat.configureStorage(directory: (directory ?? URL.applicationSupportDirectory.appendingPathComponent("Flow"))
                .appendingPathComponent("Assistant"), demo: demoEnabled, development: usesOwnLibrary)
        }
    }

    /// Earlier spelling of the three kinds, kept for unit tests: `preview` is a canvas, and a preview
    /// that persists developer data is the installed app.
    convenience init(preview: Bool = false, defaults: UserDefaults = .standard, directory: URL? = nil,
                     accountOverride: AccountStore? = nil, pairingOverride: LocalServerPairing? = nil,
                     persistDeveloperData: Bool = false) {
        self.init(kind: preview ? (persistDeveloperData ? .product : .canvas) : .library, defaults: defaults,
                  directory: directory, accountOverride: accountOverride, pairingOverride: pairingOverride)
    }

    /// The installed app's session: persisted own library, account, pairing and settings, and the
    /// example library at the level the person chose last.
    static func product(defaults: UserDefaults = .standard, openedLibrary: PeopleStoreSnapshot.Opened? = nil) -> AppSession {
        let session = AppSession(kind: .product, defaults: defaults, openedLibrary: openedLibrary)
        #if DEBUG
        session.demoSettings = defaults
        let ownLibrary = session.usesOwnLibrary
        session.usesOwnLibrary = false
        session.setDemoLevel(defaults.object(forKey: "memina.demoLevel") as? Int ?? 2)
        session.usesOwnLibrary = ownLibrary
        #endif
        session.assistantChat.configureStorage(directory: URL.applicationSupportDirectory.appendingPathComponent("Flow/Assistant"),
                                               demo: session.demoEnabled, development: session.usesOwnLibrary,
                                               preloadHistory: true)
        return session
    }

    var people: PeopleStore { usesOwnLibrary ? developer.store : isDesignCanvas ? livePeople : demoEnabled ? demoPeople : livePeople }
    /// Recording and voice samples belong to the own library; the example library has none.
    var activeCapture: ConversationCaptureModel { developer.capture }
    var activeEnrollment: VoiceEnrollmentModel { developer.enrollment }
    /// Unprocessed recordings shown beside the library that owns them.
    var pendingRecordings: [ConversationCaptureModel.Pending] { usesOwnLibrary ? developer.capture.recordings : [] }

    func pinEarlierTalkOrigins(address: String, identity: String) {
        SavedTalkServerRead.pinEarlierOrigins(in: developer.store, address: address, identity: identity)
        SavedTalkServerRead.pinEarlierOrigins(in: livePeople, address: address, identity: identity)
    }

    func synchronizeOwnVoice() {
        guard let client = serverPairing.client else { return }
        for store in [developer.store, livePeople] {
            ownVoice.adoptLegacyIdentity(from: store.identityPeople, serverIdentity: client.serverIdentity)
            synchronizeAccountVoice(in: store, ownVoice: ownVoice, serverIdentity: client.serverIdentity)
        }
    }

    @discardableResult
    func deletePerson(_ id: UUID, from store: PeopleStore) async -> Bool {
        // A voice sample in progress belongs to the own library's person, never to an example.
        let enrollment = store === developer.store ? developer.enrollment : nil
        let pending = enrollment?.pending.flatMap { $0.personID == id ? $0 : nil }
        if !store.isDemo, pending != nil, enrollment?.isBusy == true {
            store.deletionErrorMessage = String(memina: "Wait for this voice sample to finish before deleting the person")
            return false
        }
        if !store.isDemo, let url = pending?.serverURL, url != serverPairing.baseURLText {
            store.deletionErrorMessage = String(memina: "Reconnect to the server that received this voice sample")
            return false
        }
        guard await store.deletePerson(id, using: serverPairing.client, requiresServer: pending?.serverURL != nil) else { return false }
        if !store.isDemo { enrollment?.discardRemovedPerson(in: store) }
        return true
    }
}
