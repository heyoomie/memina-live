import Foundation
import Observation

@Observable
final class AppSession {
    let assistantChat = MeminaChatModel()
    var bandStatus: MeminaBandStatus {
        if let bandArchive, bandArchive.connected {
            return MeminaBandStatus(batteryPercent: bandArchive.batteryPercent, connected: true,
                                    microphone: bandArchive.microphone)
        }
        return activeCapture.audio.bandStatus
    }
    var bandArchive: BandArchiveSync?
    var libraryDateFilter = MeminaTalkDateFilter(range: Calendar.current.startOfDay(for: .now)...Calendar.current.startOfDay(for: .now))
    let serverPairing: LocalServerPairing
    let agentAccessSync: MeminaAgentAccessSync?
    let ownLibrary: MeminaLibraryWorkspace
    let account: AccountStore
    let calendars: MeminaCalendarConnection
    var calendarPlans: [ProfilePlan] {
        ownLibrary.store.activeProfilePlans
    }
    let ownVoice: MeminaOwnVoiceStore
    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: "band.appearance") }
    }
    @ObservationIgnored private let defaults: UserDefaults

    private init(defaults: UserDefaults, openedLibrary: PeopleStoreSnapshot.Opened?) {
        self.defaults = defaults
        calendars = MeminaCalendarConnection(access: MeminaEventKitAccess(), defaults: defaults)
        let pairing = LocalServerPairing(defaults: defaults)
        serverPairing = pairing
        agentAccessSync = MeminaAgentAccessSync(defaults: defaults, pairing: pairing)
        ownLibrary = MeminaLibraryWorkspace(opened: openedLibrary)
        appearance = .dark
        account = AccountStore()
        ownVoice = MeminaOwnVoiceStore()
        ownLibrary.ownVoice = ownVoice
        if let agentAccessSync {
            ownLibrary.store.onTalkDeleted = { [weak agentAccessSync] in agentAccessSync?.enqueue($0) }
        }
        if let client = serverPairing.client {
            pinEarlierTalkOrigins(address: serverPairing.baseURLText, identity: client.serverIdentity)
            synchronizeOwnVoice()
        }
        let sync = BandArchiveSync()
        bandArchive = sync
        sync.onConversations = { [weak self] conversations in
            guard let self else { return [] }
            let savedTalks = Set(self.ownLibrary.store.profileTalks.lazy.map(\.id))
            let alreadySaved = conversations.lazy.map(\.id).filter(savedTalks.contains)
            let unsaved = conversations.filter { !savedTalks.contains($0.id) }
            return self.ownLibrary.capture.importBandConversations(unsaved).union(alreadySaved)
        }
        sync.onInboxChanged = { [weak self] in
            guard let self else { return }
            self.ownLibrary.processBandInbox(pairing: self.serverPairing)
        }
        sync.start()
    }

    static func product(defaults: UserDefaults = .standard, openedLibrary: PeopleStoreSnapshot.Opened? = nil) -> AppSession {
        let session = AppSession(defaults: defaults, openedLibrary: openedLibrary)
        session.assistantChat.configureStorage(directory: URL.applicationSupportDirectory.appendingPathComponent("Memina/Assistant"),
                                               preloadHistory: true)
        return session
    }

    var people: PeopleStore { ownLibrary.store }
    var activeCapture: ConversationCaptureModel { ownLibrary.capture }
    var activeEnrollment: VoiceEnrollmentModel { ownLibrary.enrollment }
    /// Unprocessed recordings shown beside the library that owns them.
    var pendingRecordings: [ConversationCaptureModel.Pending] { ownLibrary.capture.recordings }

    func pinEarlierTalkOrigins(address: String, identity: String) {
        SavedTalkServerRead.pinEarlierOrigins(in: ownLibrary.store, address: address, identity: identity)
    }

    func synchronizeOwnVoice() {
        guard let client = serverPairing.client else { return }
        let store = ownLibrary.store
        ownVoice.adoptLegacyIdentity(from: store.identityPeople, serverIdentity: client.serverIdentity)
        synchronizeAccountVoice(in: store, ownVoice: ownVoice, serverIdentity: client.serverIdentity)
    }

    @discardableResult
    func deletePerson(_ id: UUID, from store: PeopleStore) async -> Bool {
        let enrollment = store === ownLibrary.store ? ownLibrary.enrollment : nil
        let pending = enrollment?.pending.flatMap { $0.personID == id ? $0 : nil }
        if pending != nil, enrollment?.isBusy == true {
            store.deletionErrorMessage = String(memina: "Wait for this voice sample to finish before deleting the person")
            return false
        }
        if let url = pending?.serverURL, url != serverPairing.baseURLText {
            store.deletionErrorMessage = String(memina: "Reconnect to the server that received this voice sample")
            return false
        }
        guard await store.deletePerson(id, using: serverPairing.client, requiresServer: pending?.serverURL != nil) else { return false }
        enrollment?.discardRemovedPerson(in: store)
        return true
    }
}
