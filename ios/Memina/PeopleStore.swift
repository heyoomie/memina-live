import Foundation
import Observation

@Observable
final class PeopleStore {
    private(set) var people: [PersonProfile] = []
    private(set) var accountVoicePeople: [PersonProfile] = []
    var identityPeople: [PersonProfile] { people + accountVoicePeople }
    private(set) var newVoices: [UnassignedVoice] = []
    private(set) var groups: [PersonGroup] = PersonGroup.suggestions
    private(set) var conversationMetrics: [ConversationMetric] = []
    private(set) var profileTalks: [ProfileTalk] = []
    private(set) var viewedTalkIDs: Set<UUID> = []
    private(set) var profilePlans: [ProfilePlan] = []
    var activeProfilePlans: [ProfilePlan] { profilePlans.filter { $0.kind.isActive } }
    @ObservationIgnored private var importanceCache: (revision: Int, from: Date, index: PlanImportanceIndex)?

    func importanceIndex(at now: Date = .now) -> PlanImportanceIndex {
        if let cached = importanceCache, cached.revision == revision,
           now >= cached.from, now < cached.index.validUntil { return cached.index }
        let index = PlanImportanceIndex(talks: profileTalks, savedPlans: profilePlans, now: now)
        importanceCache = (revision, now, index)
        return index
    }

    private(set) var achievementHistory = MeminaMilestoneHistory()
    private(set) var editUndo: PersonEditUndo?
    private(set) var pendingActions: [PersonActionUndo] = []
    private(set) var finalizingDeletionIDs: Set<UUID> = []
    private(set) var deletingPersonIDs: Set<UUID> = []
    var deletionErrorMessage: String?
    var errorMessage: String?
    /// Increases whenever saved content changes, so screens can rebuild derived data once per change.
    private(set) var revision = 0
    let isDemo: Bool
    @ObservationIgnored var onTalkDeleted: ((UUID) -> Void)?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let writer: PeopleStoreWriter
    @ObservationIgnored private var nextVoiceNumber = 1
    @ObservationIgnored private var readFailed = false
    @ObservationIgnored private var talksByPerson: [UUID: (voices: [UUID], talks: [ProfileTalk])] = [:]
    @ObservationIgnored private var averageByPerson: [UUID: (voices: [UUID], value: TimeInterval?)] = [:]
    @ObservationIgnored private var talkMembership: TalkMembership?
    @ObservationIgnored private var metricMembership: MetricMembership?

    private struct TalkMembership {
        var byVoice: [UUID: [Int]] = [:]
        var byID: [UUID: [Int]] = [:]
        var confirmedByPerson: [UUID: Set<UUID>] = [:]
    }

    private struct MetricMembership {
        var byVoice: [UUID: [Int]] = [:]
        var byTalk: [UUID: [Int]] = [:]
    }
    private static var saveFailedMessage: String { String(memina: "Could not save changes\nCheck your available storage and try again") }
    @ObservationIgnored private var stagedVoiceIdentification: PersonActionUndo.Kind?
    @ObservationIgnored private var voiceIdentificationReceipts: [UUID: [UUID: VoiceReceipt]] = [:]
    private struct VoiceReceipt {
        var date: Date
        var languages: Set<ConversationLanguage>
    }
    // Explicit synthetic identities only in fileless libraries, never inferred from names or UUIDs.
    @ObservationIgnored private var examplePersonIDs: Set<UUID> = []
    @ObservationIgnored private var exampleVoiceIDs: Set<UUID> = []

    init(directory: URL? = nil, inMemory: Bool = false, isDemo: Bool = false, now: Date = .now,
         writer: PeopleStoreWriter = .shared, opened: PeopleStoreSnapshot.Opened? = nil) {
        self.isDemo = isDemo
        self.writer = writer
        fileURL = inMemory || isDemo ? nil : PeopleStoreSnapshot.fileURL(
            in: directory ?? URL.applicationSupportDirectory.appendingPathComponent("Flow", isDirectory: true))
        if isDemo {
            let content = ProfileDemo.make(now: now)
            people = content.people
            newVoices = content.voices
            conversationMetrics = content.metrics
            profileTalks = content.talks
            profilePlans = content.plans
            nextVoiceNumber = (newVoices.map(\.number).max() ?? 0) + 1
        } else if let fileURL {
            do {
                let source = opened.flatMap { $0.url == fileURL ? $0 : nil }
                    ?? PeopleStoreSnapshot.Opened(url: fileURL, writer: writer)
                if let snapshot = try source.snapshot.get() {
                    applySnapshot(snapshot)
                }
            } catch {
                readFailed = true
                errorMessage = String(memina: "Could not load people\nYour saved data has not been changed")
            }
        }
        // What the library already held is not news, only a milestone left unwatched last time still lights up.
        let waiting = achievementHistory.unseen
        achievementHistory.include(talks: profileTalks, plans: profilePlans, now: now)
        achievementHistory.markSeen(achievementHistory.unseen.subtracting(waiting))
    }

    /// A Bluetooth launch can precede access to protected files. A failed read must not
    /// permanently turn a healthy library into an empty, unwritable store.
    @discardableResult
    func recoverAfterReadFailure() -> Bool {
        guard readFailed else { return true }
        guard let fileURL else { return false }
        do {
            let snapshot = try PeopleStoreSnapshot.load(from: fileURL)
            applySnapshot(snapshot)
            readFailed = false
            errorMessage = nil
            contentChanged()
            return true
        } catch { return false }
    }

    private func applySnapshot(_ snapshot: PeopleStoreSnapshot) {
        people = snapshot.people
        accountVoicePeople = snapshot.accountVoicePeople ?? []
        newVoices = snapshot.voices
        nextVoiceNumber = snapshot.nextVoiceNumber
        conversationMetrics = snapshot.conversationMetrics ?? []
        profileTalks = snapshot.profileTalks ?? []
        // Existing records are the baseline, never newly arrived merely because the app upgraded.
        viewedTalkIDs = Set(snapshot.viewedTalkIDs ?? profileTalks.map(\.id))
        profilePlans = snapshot.profilePlans ?? []
        achievementHistory = snapshot.achievementHistory ?? MeminaMilestoneHistory()
        var seen = Set<String>()
        groups = snapshot.groups ?? snapshot.people.flatMap(\.groups).filter { seen.insert($0.id).inserted }
    }

    var recordedLanguages: [ConversationLanguage] {
        let recorded = Set(profileTalks.flatMap(\.languages))
        return ConversationLanguage.allCases.filter { recorded.contains($0) }
    }

    /// The person has watched these medals light up, they stay quiet from now on.
    func markMilestonesSeen(_ ids: Set<String>) {
        guard !readFailed else { return }
        achievementHistory.markSeen(ids)
        scheduleWrite()
    }

    /// The band connected today.
    func noteBandDay() {
        guard !readFailed else { return }
        let known = achievementHistory
        achievementHistory.addBandDay()
        if achievementHistory != known { scheduleWrite() }
    }

    /// Only fileless canvas/demo stores can be replaced. Disk-backed user records are never touched.
    func replaceExamples(with content: ProfileDemo.Content) {
        guard fileURL == nil else { return }
        people = content.people
        newVoices = content.voices
        profileTalks = content.talks
        viewedTalkIDs = []
        profilePlans = content.plans
        achievementHistory = MeminaMilestoneHistory()
        achievementHistory.include(talks: content.talks, plans: content.plans)
        // Example talks stand for days with the band, a real library counts them as the band connects.
        for talk in content.talks.sorted(by: { $0.startedAt < $1.startedAt }) { achievementHistory.addBandDay(talk.startedAt) }
        achievementHistory.markSeen(achievementHistory.unseen)
        conversationMetrics = content.metrics
        examplePersonIDs = []
        exampleVoiceIDs = []
        markExamplePeople(content.people.map(\.id))
        nextVoiceNumber = (newVoices.map(\.number).max() ?? 0) + 1
        errorMessage = nil
        contentChanged()
    }

    func person(_ id: UUID) -> PersonProfile? { people.first { $0.id == id } }

    func isTalkUnviewed(_ talk: ProfileTalk) -> Bool {
        !viewedTalkIDs.contains(talk.id) && Self.hasReadableContent(talk)
    }

    /// Called by the visible detail, not by a Home tap or a context action.
    func markTalkViewed(_ id: UUID) {
        guard !readFailed, let talk = profileTalks.first(where: { $0.id == id }),
              Self.hasReadableContent(talk), viewedTalkIDs.insert(id).inserted else { return }
        scheduleWrite()
    }

    private static func hasReadableContent(_ talk: ProfileTalk) -> Bool {
        MeminaTalkOverviewContent.hasReadySummary(talk)
            || talk.transcript.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            || TalkAnalysisValidation.current(for: talk) != nil
    }

    /// Writes any pending change now. The app also does this before moving to the background.
    func flushPendingWrites() {
        guard let fileURL else { return }
        writer.flush(fileURL)
    }

    private func contentChanged(talksChanged: Bool = true, metricsChanged: Bool = true) {
        if talksChanged {
            talkMembership = nil
            talksByPerson = [:]
        }
        if metricsChanged { metricMembership = nil }
        if talksChanged || metricsChanged { averageByPerson = [:] }
        revision &+= 1
    }

    func markExamplePeople(_ ids: [UUID]) {
        guard fileURL == nil else { return }
        for person in people where ids.contains(person.id) && person.voiceServerKeys.isEmpty {
            examplePersonIDs.insert(person.id)
            exampleVoiceIDs.formUnion(person.voiceProfileIDs)
        }
    }

    var pendingDeletionIDs: Set<UUID> {
        Set(pendingActions.compactMap { action in
            if case .deletion(let id) = action.kind { return id }
            return nil
        }).union(finalizingDeletionIDs)
    }
    var visiblePeople: [PersonProfile] {
        let hidden = pendingDeletionIDs
        return hidden.isEmpty ? people : people.filter { !hidden.contains($0.id) }
    }

    /// Keep the saved profile and its voice intact until the full undo window expires.
    @discardableResult
    func stagePersonDeletion(_ id: UUID, now: Date = .now) -> Bool {
        guard let person = person(id), !pendingDeletionIDs.contains(id), !deletingPersonIDs.contains(id) else { return false }
        deletionErrorMessage = nil
        pendingActions.append(.init(kind: .deletion(personID: id), name: person.fullName, startedAt: now))
        return true
    }

    @discardableResult
    func undoPersonAction(_ actionID: UUID, now: Date = .now) -> Bool {
        guard canUndoPersonAction(actionID, now: now),
              let index = pendingActions.firstIndex(where: { $0.id == actionID }) else { return false }
        let action = pendingActions[index]
        switch action.kind {
        case .deletion: break
        case .favorite(let id, let before, let after):
            guard let personIndex = people.firstIndex(where: { $0.id == id }),
                  people[personIndex].isFavorite == after,
                  !pendingActions.dropFirst(index + 1).contains(where: { $0.personID == id }) else { return false }
            var updated = people
            updated[personIndex].isFavorite = before
            guard commit(people: updated, voices: newVoices) else { return false }
        case .voiceIdentification(let voice, let before, let after):
            guard let current = person(after.id) else { return false }
            var updated = people
            let receipts = voiceIdentificationReceipts[voice.id] ?? [:]
            let activeReceipts = receipts.filter { current.voiceProfileIDs.contains($0.key) }
            let otherReceipts = activeReceipts.filter { $0.key != voice.id }
            let receivedLanguages = activeReceipts.values.reduce(into: Set<ConversationLanguage>()) { $0.formUnion($1.languages) }
            let expectedDate = ([after.lastConversationAt] + activeReceipts.values.map { Optional($0.date) }).compactMap { $0 }.max()
            if let before {
                var restored = current
                restored.voiceProfileIDs.removeAll { $0 == voice.id }
                if Set(current.languages) == Set(after.languages).union(receivedLanguages) {
                    restored.languages = Array(otherReceipts.values.reduce(into: Set(before.languages)) { $0.formUnion($1.languages) })
                        .sorted { $0.rawValue < $1.rawValue }
                }
                let linkedVoiceOwnsRecency = profileTalks.contains {
                    $0.startedAt == current.lastConversationAt && $0.voiceIDs.contains(voice.id) && !$0.includes(restored)
                }
                if current.lastConversationAt == expectedDate || linkedVoiceOwnsRecency {
                    restored.lastConversationAt = ([before.lastConversationAt] + otherReceipts.values.map { Optional($0.date) }
                        + profileTalks.filter { $0.includes(restored) }.map { Optional($0.startedAt) })
                        .compactMap { $0 }.max()
                }
                guard let index = updated.firstIndex(where: { $0.id == after.id }) else { return false }
                updated[index] = restored
            } else {
                updated.removeAll { $0.id == after.id }
            }
            var restoredVoice = voice
            let newerTalks = profileTalks.filter { $0.voiceIDs.contains(voice.id) }
            restoredVoice.lastConversationAt = max(voice.lastConversationAt, newerTalks.map(\.startedAt).max() ?? voice.lastConversationAt)
            if let received = receipts[voice.id] { restoredVoice.lastConversationAt = max(restoredVoice.lastConversationAt, received.date) }
            if before == nil { restoredVoice.lastConversationAt = max(restoredVoice.lastConversationAt, current.lastConversationAt ?? voice.lastConversationAt) }
            restoredVoice.languages = Array(Set(voice.languages + newerTalks.flatMap(\.languages) + Array(receipts[voice.id]?.languages ?? []) + (before == nil ? current.languages : []))).sorted { $0.rawValue < $1.rawValue }
            guard commit(people: updated, voices: newVoices + [restoredVoice]) else { return false }
            voiceIdentificationReceipts.removeValue(forKey: voice.id)
        }
        pendingActions.removeAll { $0.id == actionID }
        return true
    }

    func canUndoPersonAction(_ actionID: UUID, now: Date = .now) -> Bool {
        guard let index = pendingActions.firstIndex(where: { $0.id == actionID }),
              now < pendingActions[index].deadline else { return false }
        switch pendingActions[index].kind {
        case .deletion: return true
        case .favorite(let id, _, let after):
            return person(id)?.isFavorite == after
                && !pendingActions.dropFirst(index + 1).contains { $0.personID == id }
        case .voiceIdentification(let voice, let before, let after):
            guard let current = person(after.id), current.voiceProfileIDs.contains(voice.id),
                  current.voiceServerKeys[voice.id] == nil, !pendingDeletionIDs.contains(after.id),
                  !deletingPersonIDs.contains(after.id), !newVoices.contains(where: { $0.id == voice.id }),
                  !pendingActions.dropFirst(index + 1).contains(where: { $0.personID == after.id }) else { return false }
            if before == nil {
                var comparable = current
                comparable.lastConversationAt = after.lastConversationAt
                comparable.languages = after.languages
                return comparable == after && !profilePlans.contains { $0.personIDs.contains(after.id) }
                    && !profileTalks.contains { talk in
                        talk.transcript.contains { $0.confirmedPersonID == after.id }
                            || (talk.speakerCorrections?.contains { $0.personID == after.id } ?? false)
                    }
            }
            return true
        }
    }

    /// Reverse only unexpired changes, newest first so repeated favorite edits unwind correctly.
    @discardableResult
    func undoPendingPersonActions(now: Date = .now) -> Bool {
        var changed = false
        for action in pendingActions.reversed() where now < action.deadline {
            if undoPersonAction(action.id, now: now) { changed = true }
        }
        return changed
    }

    /// The caller supplies the existing authenticated deletion path. No remote request runs before expiry.
    /// The returned task finishes once every expired deletion has completed.
    @discardableResult
    func expirePersonActions(now: Date = .now, delete: @escaping (UUID) async -> Bool) -> Task<Void, Never>? {
        let expired = pendingActions.filter { now >= $0.deadline }
        pendingActions.removeAll { now >= $0.deadline }
        var deletions: [Task<Void, Never>] = []
        for action in expired {
            if case .voiceIdentification(let voice, _, _) = action.kind { voiceIdentificationReceipts.removeValue(forKey: voice.id) }
            guard case .deletion(let id) = action.kind else { continue }
            finalizingDeletionIDs.insert(id)
            deletions.append(Task {
                _ = await delete(id)
                finalizingDeletionIDs.remove(id)
            })
        }
        guard !deletions.isEmpty else { return nil }
        return Task { for deletion in deletions { await deletion.value } }
    }

    /// A named person may exist before their first voice recording
    func createEnrollmentPerson(firstName: String, lastName: String) -> PersonProfile? {
        guard !isDemo else { return nil }
        let first = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, first.count + last.count + (last.isEmpty ? 0 : 1) <= 80 else {
            errorMessage = String(memina: "Enter a name with up to 80 characters")
            return nil
        }
        let id = UUID()
        let person = PersonProfile(id: id, voiceProfileIDs: [], firstName: first, lastName: last,
                                   avatar: AvatarRecipe(voiceID: id))
        return commit(people: people + [person], voices: newVoices) ? person : nil
    }

    /// Move the owner's contact into account storage without deleting a voice or Talk.
    @discardableResult
    func setAccountVoicePeople(_ owners: [PersonProfile], serverIdentity: String) -> Bool {
        guard !isDemo, !owners.isEmpty else { return true }
        var archived = accountVoicePeople
        for owner in owners {
            let existing = identityPeople.first { $0.id == owner.id } ?? owner
            var merged = existing
            for voiceID in owner.voiceProfileIDs {
                guard !identityPeople.contains(where: { $0.id != owner.id && $0.voiceProfileIDs.contains(voiceID) }) else { return false }
                if !merged.voiceProfileIDs.contains(voiceID) { merged.voiceProfileIDs.append(voiceID) }
                if let key = owner.voiceServerKeys[voiceID] { merged.voiceServerKeys[voiceID] = key }
            }
            archived.removeAll { $0.id == owner.id }
            archived.append(merged)
        }
        let ownerIDs = Set(archived.map(\.id))
        let eligible = Set(archived.flatMap { person in
            person.voiceProfileIDs.filter { person.voiceServerKeys[$0] == serverIdentity }
        })
        let talks = profileTalks.map { source in
            guard source.serverCredentialIdentity == serverIdentity else { return source }
            var talk = source
            for index in talk.transcript.indices {
                let line = talk.transcript[index]
                guard let voiceID = line.matchedVoiceProfileID, eligible.contains(voiceID),
                      line.voiceID == voiceID,
                      line.identityStatus == "candidate",
                      !TalkVoicesContent.isUnresolvedOverlap(line) else { continue }
                talk.transcript[index].voiceID = nil
                talk.ownerVoiceProfileID = voiceID
            }
            return talk
        }
        return commit(people: people.filter { !ownerIDs.contains($0.id) },
                      voices: newVoices.filter { !eligible.contains($0.id) }, talks: talks, accountOwners: archived)
    }

    func accountOwners(on serverIdentity: String) -> [PersonProfile] {
        accountVoicePeople.compactMap { value in
            var person = value
            person.voiceProfileIDs = value.voiceProfileIDs.filter { value.voiceServerKeys[$0] == serverIdentity }
            return person.voiceProfileIDs.isEmpty ? nil : person
        }
    }

    /// Enrollment is an explicit identity assignment, unlike a candidate match in a talk
    @discardableResult
    func importRegisteredVoices(_ profiles: [ServerVoiceProfile], serverIdentity: String) -> Bool {
        guard !isDemo, Set(profiles.map(\.id)).count == profiles.count,
              profiles.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 80
                  && $0.sampleCount > 0 && $0.speechSeconds.isFinite && $0.speechSeconds > 0 }) else { return false }
        var updated = identityPeople
        for profile in profiles {
            guard !updated.contains(where: { $0.id != profile.personID && $0.voiceProfileIDs.contains(profile.id) }) else { return false }
            if !updated.contains(where: { $0.id == profile.personID }) {
                updated.append(PersonProfile(id: profile.personID, voiceProfileIDs: [], firstName: profile.name,
                                             lastName: "", avatar: AvatarRecipe(voiceID: profile.personID)))
            }
            guard let index = updated.firstIndex(where: { $0.id == profile.personID }) else { return false }
            if !updated[index].voiceProfileIDs.contains(profile.id) { updated[index].voiceProfileIDs.append(profile.id) }
            updated[index].voiceServerKeys[profile.id] = serverIdentity
        }
        let ownerIDs = Set(accountVoicePeople.map(\.id))
        return commit(people: updated.filter { !ownerIDs.contains($0.id) },
                      voices: newVoices.filter { voice in !profiles.contains { $0.id == voice.id } },
                      accountOwners: updated.filter { ownerIDs.contains($0.id) })
    }

    /// Enrollment is an explicit identity assignment, unlike a candidate match in a talk
    @discardableResult
    func attachEnrolledVoice(_ voiceID: UUID, to personID: UUID, serverIdentity: String? = nil) -> Bool {
        guard !isDemo, !deletingPersonIDs.contains(personID), let index = people.firstIndex(where: { $0.id == personID }) else {
            errorMessage = String(memina: "This person is no longer available")
            return false
        }
        guard !people.contains(where: { $0.id != personID && $0.voiceProfileIDs.contains(voiceID) }) else {
            errorMessage = String(memina: "This voice is already linked to another person")
            return false
        }
        var updated = people
        if !updated[index].voiceProfileIDs.contains(voiceID) { updated[index].voiceProfileIDs.append(voiceID) }
        if let serverIdentity { updated[index].voiceServerKeys[voiceID] = serverIdentity }
        // The server already holds this voice, so the link is on disk before enrollment reports success
        guard commit(people: updated, voices: newVoices.filter { $0.id != voiceID }, durable: true) else { return false }
        if serverIdentity != nil {
            examplePersonIDs.remove(personID)
            exampleVoiceIDs.remove(voiceID)
        }
        return true
    }

    /// Entry point for future confirmed speaker results, never called by demo mode on the real store
    @discardableResult
    func receiveVoice(id: UUID, languages: [ConversationLanguage], conversationAt: Date) -> Bool {
        if accountVoicePeople.contains(where: { $0.voiceProfileIDs.contains(id) }) { return true }
        var people = people, voices = newVoices
        if let index = people.firstIndex(where: { $0.voiceProfileIDs.contains(id) }) {
            people[index].lastConversationAt = max(people[index].lastConversationAt ?? conversationAt, conversationAt)
            people[index].languages = Array(Set(people[index].languages + languages)).sorted { $0.rawValue < $1.rawValue }
        } else if let index = voices.firstIndex(where: { $0.id == id }) {
            voices[index].lastConversationAt = max(voices[index].lastConversationAt, conversationAt)
            voices[index].languages = Array(Set(voices[index].languages + languages)).sorted { $0.rawValue < $1.rawValue }
        } else {
            voices.append(UnassignedVoice(id: id, number: nextVoiceNumber, languages: languages, lastConversationAt: conversationAt, avatar: AvatarRecipe(voiceID: id)))
            return commit(people: people, voices: voices, nextNumber: nextVoiceNumber + 1)
        }
        let saved = commit(people: people, voices: voices)
        if saved, let owner = people.first(where: { $0.voiceProfileIDs.contains(id) }) {
            recordVoiceIdentificationReceipt(voiceID: id, personID: owner.id, languages: languages, date: conversationAt)
        }
        return saved
    }

    private func recordVoiceIdentificationReceipt(voiceID: UUID, personID: UUID, languages: [ConversationLanguage], date: Date) {
        let kinds = pendingActions.map(\.kind) + (stagedVoiceIdentification.map { [$0] } ?? [])
        for kind in kinds {
            guard case .voiceIdentification(let identified, _, let after) = kind, after.id == personID else { continue }
            var receipt = voiceIdentificationReceipts[identified.id]?[voiceID] ?? VoiceReceipt(date: date, languages: [])
            receipt.date = max(receipt.date, date)
            receipt.languages.formUnion(languages)
            voiceIdentificationReceipts[identified.id, default: [:]][voiceID] = receipt
        }
    }

    @discardableResult
    func createPerson(from voiceID: UUID, draft: PersonProfile) -> Bool {
        guard let voice = newVoices.first(where: { $0.id == voiceID }) else {
            errorMessage = String(memina: "This voice has already been named")
            return false
        }
        var person = draft
        person.firstName = person.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        person.lastName = person.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !person.firstName.isEmpty else {
            errorMessage = String(memina: "Add a first name")
            return false
        }
        person.groups = canonicalGroups(draft.groups)
        person.voiceProfileIDs = [voice.id]
        person.avatar = voice.avatar
        person.lastConversationAt = voice.lastConversationAt
        return commit(people: people + [person], voices: newVoices.filter { $0.id != voiceID })
    }

    /// Manual identification affects saved local identity only. It neither enrolls a biometric
    /// profile nor claims that the server matched the voice.
    @discardableResult
    func nameNewVoice(_ voiceID: UUID, name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80 else {
            errorMessage = String(memina: "Enter a name with up to 80 characters")
            return nil
        }
        guard let voice = newVoices.first(where: { $0.id == voiceID }) else {
            errorMessage = String(memina: "This voice has already been named")
            return nil
        }
        let draft = PersonProfile(voiceProfileIDs: [voice.id], firstName: name, languages: voice.languages,
                                  lastConversationAt: voice.lastConversationAt, avatar: voice.avatar)
        guard createPerson(from: voice.id, draft: draft), let saved = person(draft.id) else { return nil }
        activateVoiceIdentificationUndo()
        voiceIdentificationReceipts[voice.id] = [:]
        stagedVoiceIdentification = .voiceIdentification(voice: voice, before: nil, after: saved)
        return saved.id
    }

    @discardableResult
    func linkNewVoice(_ voiceID: UUID, to personID: UUID) -> Bool {
        guard let voice = newVoices.first(where: { $0.id == voiceID }) else {
            errorMessage = String(memina: "This voice has already been named")
            return false
        }
        guard let index = people.firstIndex(where: { $0.id == personID }),
              !pendingDeletionIDs.contains(personID), !deletingPersonIDs.contains(personID),
              !identityPeople.contains(where: { $0.voiceProfileIDs.contains(voiceID) }) else {
            errorMessage = String(memina: "This person is no longer available")
            return false
        }
        let before = people[index]
        var updated = people
        updated[index].voiceProfileIDs.append(voice.id)
        updated[index].languages = Array(Set(before.languages + voice.languages)).sorted { $0.rawValue < $1.rawValue }
        updated[index].lastConversationAt = max(before.lastConversationAt ?? voice.lastConversationAt, voice.lastConversationAt)
        guard commit(people: updated, voices: newVoices.filter { $0.id != voiceID }) else { return false }
        activateVoiceIdentificationUndo()
        voiceIdentificationReceipts[voice.id] = [:]
        stagedVoiceIdentification = .voiceIdentification(voice: voice, before: before, after: updated[index])
        return true
    }

    /// The five-second window starts after the naming sheet has actually closed.
    func activateVoiceIdentificationUndo(now: Date = .now) {
        guard let kind = stagedVoiceIdentification,
              case .voiceIdentification(_, _, let person) = kind else { return }
        stagedVoiceIdentification = nil
        pendingActions.append(.init(kind: kind, name: person.fullName, startedAt: now))
    }

    @discardableResult
    func updatePerson(_ id: UUID, draft: PersonProfile) -> Bool {
        guard let index = people.firstIndex(where: { $0.id == id }) else {
            errorMessage = String(memina: "This person is no longer available")
            return false
        }
        let firstName = draft.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !firstName.isEmpty else { errorMessage = String(memina: "Add a first name"); return false }
        var people = people
        // Copy only editable fields onto the latest record
        // A speaker update received while the sheet is open must keep its identity and timestamp
        people[index].firstName = firstName
        people[index].lastName = draft.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        people[index].relationship = draft.relationship.trimmingCharacters(in: .whitespacesAndNewlines)
        people[index].languages = draft.languages
        people[index].isFavorite = draft.isFavorite
        people[index].photoData = draft.photoData
        people[index].groups = canonicalGroups(draft.groups)
        people[index].details = draft.details
        return commit(people: people, voices: newVoices)
    }

    @discardableResult
    func setFavorite(_ id: UUID, to value: Bool, now: Date = .now) -> Bool {
        guard let index = people.firstIndex(where: { $0.id == id }), !pendingDeletionIDs.contains(id) else { return false }
        let before = people[index].isFavorite
        var people = people
        people[index].isFavorite = value
        guard commit(people: people, voices: newVoices) else { return false }
        if before != value {
            pendingActions.append(.init(kind: .favorite(personID: id, before: before, after: value),
                                        name: people[index].fullName, startedAt: now))
        }
        return true
    }

    @discardableResult
    func savePersonEdits(_ id: UUID, draft: PersonProfile) -> Bool {
        guard let before = person(id), updatePerson(id, draft: draft), let after = person(id) else { return false }
        // The countdown starts after the editor closes, giving five visible seconds
        // One Revert covers every edited field, including Like, so no second undo bar is added
        editUndo = before == after ? nil : PersonEditUndo(before: before, after: after)
        return true
    }

    func activateEditUndo(now: Date = .now) {
        guard editUndo != nil, editUndo?.startedAt == nil else { return }
        editUndo?.startedAt = now
    }

    func expireEditUndo(_ id: UUID, now: Date = .now) {
        guard let undo = editUndo, undo.id == id, let expires = undo.expiresAt, now >= expires else { return }
        editUndo = nil
    }

    @discardableResult
    func revertPersonEdits(_ undoID: UUID, now: Date = .now) -> Bool {
        guard let undo = editUndo, undo.id == undoID, let expires = undo.expiresAt else { return false }
        guard now < expires, var current = person(undo.before.id) else { editUndo = nil; return false }
        // Revert only the edited fields that still equal this save
        // New speaker results and later changes must survive an undo
        if current.firstName == undo.after.firstName { current.firstName = undo.before.firstName }
        if current.lastName == undo.after.lastName { current.lastName = undo.before.lastName }
        if current.relationship == undo.after.relationship { current.relationship = undo.before.relationship }
        if current.languages == undo.after.languages { current.languages = undo.before.languages }
        if current.isFavorite == undo.after.isFavorite { current.isFavorite = undo.before.isFavorite }
        if current.photoData == undo.after.photoData { current.photoData = undo.before.photoData }
        if current.details == undo.after.details { current.details = undo.before.details }
        if current.groups.map(\.id) == undo.after.groups.map(\.id) { current.groups = canonicalGroups(undo.before.groups) }
        guard updatePerson(current.id, draft: current) else { return false }
        editUndo = nil
        return true
    }

    func canonicalGroups(_ selected: [PersonGroup]) -> [PersonGroup] {
        var seen = Set<String>()
        return selected.compactMap { group in
            guard seen.insert(group.id).inserted else { return nil }
            return groups.first { $0.id == group.id }
        }
    }

    @discardableResult
    func saveGroup(_ draft: PersonGroup) -> Bool {
        var group = draft
        group.name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hex = group.colorHex { group.colorHex = hex.uppercased() }
        guard !group.name.isEmpty, group.name.count <= 24 else {
            errorMessage = String(memina: "Use a group name from 1 to 24 characters")
            return false
        }
        guard !groups.contains(where: { $0.id != group.id && $0.name.compare(group.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) else {
            errorMessage = String(memina: "A group with this name already exists")
            return false
        }
        var catalog = groups
        if let index = catalog.firstIndex(where: { $0.id == group.id }) { catalog[index] = group }
        else { catalog.append(group) }
        let updated = people.map { person in
            var person = person
            person.groups = person.groups.map { $0.id == group.id ? group : $0 }
            return person
        }
        return commit(people: updated, voices: newVoices, groups: catalog)
    }

    @discardableResult
    func deleteGroup(_ id: String) -> Bool {
        guard groups.contains(where: { $0.id == id }) else { return false }
        let updated = people.map { person in
            var person = person
            person.groups.removeAll { $0.id == id }
            return person
        }
        return commit(people: updated, voices: newVoices, groups: groups.filter { $0.id != id })
    }

    /// Newest first. People cards and profiles share the same conversation membership.
    func talks(for person: PersonProfile) -> [ProfileTalk] {
        _ = revision
        if let cached = talksByPerson[person.id], cached.voices == person.voiceProfileIDs { return cached.talks }
        let membership = indexedTalks()
        var positions: Set<Int> = []
        for talkID in membership.confirmedByPerson[person.id] ?? [] {
            if let matches = membership.byID[talkID] { positions.formUnion(matches) }
        }
        for voice in person.voiceProfileIDs {
            if let matches = membership.byVoice[voice] { positions.formUnion(matches) }
        }
        let talks = positions.sorted { first, second in
            let a = profileTalks[first].startedAt
            let b = profileTalks[second].startedAt
            return a == b ? first < second : a > b
        }.map { profileTalks[$0] }
        talksByPerson[person.id] = (person.voiceProfileIDs, talks)
        return talks
    }

    private func indexedTalks() -> TalkMembership {
        if let talkMembership { return talkMembership }
        var membership = TalkMembership()
        for position in profileTalks.indices {
            let talk = profileTalks[position]
            for voice in talk.voiceIDs { membership.byVoice[voice, default: []].append(position) }
            let transcript = talk.transcript
            for line in transcript.indices {
                if let personID = transcript[line].confirmedPersonID {
                    membership.confirmedByPerson[personID, default: []].insert(talk.id)
                }
            }
        }
        // Only manual links need an ID lookup in addition to the voice lookup.
        if !membership.confirmedByPerson.isEmpty {
            let linked = Set(membership.confirmedByPerson.values.joined())
            for position in profileTalks.indices {
                let id = profileTalks[position].id
                if linked.contains(id) { membership.byID[id, default: []].append(position) }
            }
        }
        talkMembership = membership
        return membership
    }

    func plans(for personID: UUID, kind: ProfilePlanKind) -> [ProfilePlan] {
        activeProfilePlans.filter { $0.personIDs.contains(personID) && $0.kind == kind && $0.dismissedAt == nil }.sorted {
            if $0.isDone != $1.isDone { return !$0.isDone }
            return ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture)
        }
    }

    /// Local explicit review never writes an external calendar or marks a plan done
    @discardableResult
    func reviewPlan(_ id: UUID, confirmed: Bool) -> Bool {
        guard let index = profilePlans.firstIndex(where: { $0.id == id }),
              profilePlans[index].kind.isActive, !profilePlans[index].isDone, !profilePlans[index].isConfirmed,
              profilePlans[index].dismissedAt == nil else { return false }
        if confirmed, !profileTalks.contains(where: { $0.id == profilePlans[index].sourceTalkID }) {
            errorMessage = String(memina: "The source conversation is not available")
            return false
        }
        var next = profilePlans
        next[index].isConfirmed = confirmed
        next[index].dismissedAt = confirmed ? nil : .now
        return commit(people: people, voices: newVoices, plans: next)
    }

    /// Reverse this acceptance only. A task edited or completed since then belongs to the user.
    func undoPlanAcceptance(_ accepted: ProfilePlan, wasStored: Bool) -> Bool {
        guard accepted.isConfirmed, !accepted.isDone, accepted.dismissedAt == nil,
              let index = profilePlans.firstIndex(of: accepted),
              let talk = profileTalks.first(where: { $0.id == accepted.sourceTalkID }) else {
            errorMessage = String(memina: "This result changed or its sources are unavailable")
            return false
        }
        var next = profilePlans
        if wasStored {
            next[index].isConfirmed = false
        } else {
            // The suggestion comes from analysis. Remove its local copy only if it can reappear.
            guard MeminaTalkContent(talk: talk).results.contains(where: {
                $0.id == accepted.id && $0.planKind == accepted.kind && !$0.evidence.isEmpty
            }) else {
                errorMessage = String(memina: "This result changed or its sources are unavailable")
                return false
            }
            next.remove(at: index)
        }
        return commit(plans: next, durable: true)
    }

    @discardableResult
    func receivePlan(_ value: ProfilePlan) -> Bool {
        var value = value
        value.title = value.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.title.isEmpty else { errorMessage = String(memina: "Add a title"); return false }
        guard !value.personIDs.isEmpty else { errorMessage = String(memina: "Choose a person for this conversation suggestion"); return false }
        guard let source = value.sourceTalkID, profileTalks.contains(where: { $0.id == source }) else {
            errorMessage = String(memina: "The source conversation is not available")
            return false
        }
        var next = profilePlans.filter { $0.id != value.id }
        next.append(value)
        return commit(people: people, voices: newVoices, plans: next)
    }

    /// Call only after the user confirms the exact agent draft shown in the app.
    /// The server cannot mutate this local store and is not authoritative for versions.
    @discardableResult
    func confirmAgentDraft(_ response: PersonalAgentResponse) -> Bool {
        guard !isDemo, response.mode == "draft", response.confirmationRequired,
              let draft = response.draft else {
            errorMessage = String(memina: "This agent draft cannot be saved")
            return false
        }
        guard ["move_meeting", "create_task"].contains(draft.operation) else {
            errorMessage = String(memina: "This agent action is not supported")
            return false
        }
        if let existing = profilePlans.first(where: { $0.id == response.clientRequestID }),
           draft.operation != "move_meeting" {
            let evidence = response.sources.map {
                ProfilePlanEvidence(talkID: $0.talkID, lineID: $0.lineID, quote: $0.quote)
            }
            let matches = existing.kind == .task && existing.title == draft.title &&
                existing.notes == (draft.notes ?? "") && existing.personIDs == draft.personIDs &&
                existing.date == draft.date.flatMap(Self.agentDate) &&
                existing.sourceTalkID == response.sources.first?.talkID &&
                (existing.evidence ?? []) == evidence
            if !matches { errorMessage = String(memina: "This agent request was already used for another record") }
            return matches
        }
        guard response.sources.allSatisfy({ source in
            profileTalks.first(where: { $0.id == source.talkID })?.transcript.contains(where: {
                $0.id == source.lineID && $0.text == source.quote
            }) == true
        }) else {
            errorMessage = String(memina: "A source conversation changed, ask the agent again")
            return false
        }
        switch draft.operation {
        case "move_meeting":
            guard let id = draft.planID, let version = draft.expectedVersion,
                  let dateText = draft.date, let date = Self.agentDate(dateText),
                  draft.title == nil, draft.notes == nil, draft.personIDs.isEmpty,
                  let index = profilePlans.firstIndex(where: { $0.id == id }),
                  profilePlans[index].kind == .meeting,
                  profilePlans[index].isConfirmed, !profilePlans[index].isDone,
                  profilePlans[index].dismissedAt == nil,
                  PersonalAgentPlanVersion.value(for: profilePlans[index]) == version else {
                errorMessage = String(memina: "The meeting changed, ask the agent again")
                return false
            }
            var next = profilePlans
            next[index].date = date
            let newEvidence = response.sources.map {
                ProfilePlanEvidence(talkID: $0.talkID, lineID: $0.lineID, quote: $0.quote)
            }
            var combined = next[index].evidence ?? []
            for item in newEvidence where !combined.contains(item) { combined.append(item) }
            if !combined.isEmpty { next[index].evidence = combined }
            return commit(people: people, voices: newVoices, plans: next)
        case "create_task":
            guard draft.planID == nil, draft.expectedVersion == nil,
                  let title = draft.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, title.count <= 240,
                  (draft.notes?.count ?? 0) <= 1000,
                  Set(draft.personIDs).count == draft.personIDs.count,
                  draft.personIDs.count <= 20,
                  Set(draft.personIDs).isSubset(of: Set(people.map(\.id))),
                  draft.date == nil || Self.agentDate(draft.date!) != nil else {
                errorMessage = String(memina: "This agent draft contains invalid details")
                return false
            }
            let sourceID = response.sources.first?.talkID
            let evidence = response.sources.map {
                ProfilePlanEvidence(talkID: $0.talkID, lineID: $0.lineID, quote: $0.quote)
            }
            let nextPlan = ProfilePlan(id: response.clientRequestID, kind: .task,
                personIDs: draft.personIDs, title: title,
                date: draft.date.flatMap(Self.agentDate), notes: draft.notes ?? "",
                isConfirmed: true, sourceTalkID: sourceID, evidence: evidence)
            return commit(people: people, voices: newVoices, plans: profilePlans + [nextPlan])
        default:
            errorMessage = String(memina: "This agent action is not supported")
            return false
        }
    }

    private static func agentDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    /// Internal storage primitive used after source validation by saveTalkResult.
    func saveReviewedTalkPlan(_ plan: ProfilePlan) -> Bool {
        commit(people: people, voices: newVoices, plans: profilePlans + [plan])
    }

    /// Completion is explicit and reversible, and cannot silently accept a suggestion
    @discardableResult
    func setPlanCompleted(_ id: UUID, completed: Bool) -> Bool {
        guard let index = profilePlans.firstIndex(where: { $0.id == id }),
              profilePlans[index].isConfirmed, profilePlans[index].dismissedAt == nil,
              profilePlans[index].kind.isActive else { return false }
        var next = profilePlans
        next[index].isDone = completed
        return commit(people: people, voices: newVoices, plans: next)
    }

    func moveTask(_ id: UUID, to day: Date, calendar: Calendar = .current) -> Bool {
        guard day.timeIntervalSince1970.isFinite else { return false }
        return changePendingTask(id) { task in
            if let previous = task.date, task.taskDueDateOnly != true {
                let time = calendar.dateComponents([.hour, .minute, .second], from: previous)
                task.date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                                          second: time.second ?? 0, of: day,
                                          matchingPolicy: .nextTimePreservingSmallerComponents) ?? day
            } else {
                task.date = calendar.startOfDay(for: day)
                task.taskDueDateOnly = true
            }
        }
    }

    /// Keep the dismissal so the same finding does not reappear as a new task.
    func deleteTask(_ id: UUID) -> Bool {
        changePendingTask(id) { $0.dismissedAt = .now }
    }

    private func changePendingTask(_ id: UUID, _ change: (inout ProfilePlan) -> Void) -> Bool {
        guard let index = profilePlans.firstIndex(where: { $0.id == id && $0.isPendingTask }) else {
            errorMessage = String(memina: "Could not save these changes")
            return false
        }
        var next = profilePlans
        change(&next[index])
        return commit(plans: next, durable: true)
    }

    @discardableResult
    func reviewDecision(_ expected: MeminaDecision, confirmedTitle: String?) -> Bool {
        guard let index = profileTalks.firstIndex(where: { $0.id == expected.id.talkID }),
              let current = MeminaDecisions.items(in: profileTalks[index]).first(where: { $0.id == expected.id }),
              current.matchesReview(of: expected) else {
            errorMessage = String(memina: "This result changed or its sources are unavailable")
            return false
        }
        let title = confirmedTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title != "" else { errorMessage = String(memina: "Add a title"); return false }
        var talks = profileTalks
        var reviews = talks[index].decisionReviews ?? [:]
        reviews[expected.id.eventID] = .init(anchor: expected.anchor, confirmedTitle: title)
        talks[index].decisionReviews = reviews
        return commit(talks: talks, durable: true)
    }

    /// Confirmed logical talks arrive here as one record, not one record per transport file
    @discardableResult
    func saveProfileTalk(_ talk: ProfileTalk, durable: Bool = false) -> Bool {
        var talk = talk
        if let previous = profileTalks.first(where: { $0.id == talk.id }) {
            if let corrections = previous.speakerCorrections, talk.speakerCorrections == nil {
                talk = TalkSpeakerCorrection.retaining(corrections, in: talk)
            }
            if let saved = previous.isBookmarked { talk.isBookmarked = saved }
            talk.decisionReviews = previous.decisionReviews
        }
        // Replace in place: a repeated poll with the same result leaves the library equal, so nothing is written
        var talks = profileTalks
        if let index = talks.firstIndex(where: { $0.id == talk.id }) { talks[index] = talk } else { talks.append(talk) }
        var metrics = conversationMetrics
        let metric = ConversationMetric(id: talk.id, voiceIDs: talk.voiceIDs, duration: talk.duration)
        if let index = metrics.firstIndex(where: { $0.id == talk.id }) { metrics[index] = metric } else { metrics.append(metric) }
        var updatedPeople = people
        if let previous = profileTalks.first(where: { $0.id == talk.id }) {
            for index in updatedPeople.indices where previous.includes(updatedPeople[index])
                && !talk.includes(updatedPeople[index]) && updatedPeople[index].lastConversationAt == previous.startedAt {
                updatedPeople[index].lastConversationAt = talks.filter { $0.includes(updatedPeople[index]) }.map(\.startedAt).max()
            }
        }
        if talk.serverJobID != nil {
            for index in updatedPeople.indices where talk.includes(updatedPeople[index]) {
                updatedPeople[index].lastConversationAt = max(updatedPeople[index].lastConversationAt ?? .distantPast, talk.startedAt)
            }
        }
        return commit(people: updatedPeople, voices: newVoices, metrics: metrics, talks: talks, durable: durable)
    }

    /// Pins earlier records to an already saved pairing in one library update.
    func pinEarlierTalkOrigins(address: String, identity: String) {
        let unpinned = profileTalks.indices.filter { index in
            let talk = profileTalks[index]
            return talk.serverAddress == address && talk.serverJobID != nil && talk.serverCredentialIdentity == nil
        }
        guard !unpinned.isEmpty else { return }

        var talks = profileTalks
        var metrics = conversationMetrics
        let metricIndices = Dictionary(uniqueKeysWithValues: metrics.enumerated().map { ($0.element.id, $0.offset) })
        var newestByVoice: [UUID: Date] = [:]
        var newestByPerson: [UUID: Date] = [:]
        for index in unpinned {
            talks[index].serverCredentialIdentity = identity
            let talk = talks[index]
            let metric = ConversationMetric(id: talk.id, voiceIDs: talk.voiceIDs, duration: talk.duration)
            if let metricIndex = metricIndices[talk.id] {
                metrics[metricIndex] = metric
            } else {
                metrics.append(metric)
            }
            for voiceID in talk.voiceIDs {
                newestByVoice[voiceID] = max(newestByVoice[voiceID] ?? .distantPast, talk.startedAt)
            }
            for line in talk.transcript {
                if let personID = line.confirmedPersonID {
                    newestByPerson[personID] = max(newestByPerson[personID] ?? .distantPast, talk.startedAt)
                }
            }
        }
        let updatedPeople = people.map { person in
            var person = person
            let latestVoice = person.voiceProfileIDs.compactMap { newestByVoice[$0] }.max()
            let latestConfirmed = newestByPerson[person.id]
            if let latest = [latestVoice, latestConfirmed].compactMap({ $0 }).max() {
                person.lastConversationAt = max(person.lastConversationAt ?? .distantPast, latest)
            }
            return person
        }
        _ = commit(people: updatedPeople, metrics: metrics, talks: talks)
    }

    /// The caller shows the source speaker and selected person before this explicit action.
    @discardableResult
    func correctTalkSpeaker(talkID: UUID, lineID: UUID, personID: UUID?, owner: Bool = false) -> Bool {
        guard let talk = profileTalks.first(where: { $0.id == talkID }),
              let source = talk.transcript.first(where: { $0.id == lineID }),
              !TalkVoicesContent.isUnresolvedOverlap(source), owner || personID != nil else {
            errorMessage = String(memina: "Choose a separated voice from this talk")
            return false
        }
        let key = TalkSpeakerCorrection.key(for: source)
        let lines = talk.transcript.filter { TalkSpeakerCorrection.key(for: $0) == key && !TalkVoicesContent.isUnresolvedOverlap($0) }
        return correctTalkParticipant(talkID: talkID, lineIDs: Set(lines.map(\.id)), personID: personID, owner: owner)
    }

    @discardableResult
    func restoreAutomaticTalkSpeaker(talkID: UUID, lineID: UUID) -> Bool {
        guard var talk = profileTalks.first(where: { $0.id == talkID }),
              let line = talk.transcript.first(where: { $0.id == lineID }) else { return false }
        let key = TalkSpeakerCorrection.key(for: line)
        let corrections = (talk.speakerCorrections ?? []).filter { $0.key == key }
        guard !corrections.isEmpty else { return false }
        let missingParticipants = TalkVoicesContent(talk: talk, people: people, includePortraits: false).additionalParticipants
        for correction in corrections { talk = correction.restoring(in: talk) }
        let remaining = (talk.speakerCorrections ?? []).filter { $0.key != key }
        // An explicit empty array distinguishes undo from an incoming server refresh.
        talk = TalkSpeakerCorrection.retaining(remaining, in: talk)
        talk.speakerCorrections = remaining
        talk.participantCount = TalkVoicesContent(talk: talk, people: people, includePortraits: false).voices.count + missingParticipants
        return saveProfileTalk(talk)
    }

    @discardableResult
    func toggleTalkBookmark(_ id: UUID) -> Bool {
        var updated = profileTalks
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return false }
        updated[index].isBookmarked = !(updated[index].isBookmarked ?? false)
        return commit(people: people, voices: newVoices, talks: updated)
    }

    @discardableResult
    /// Unconfirmed suggestions from the talk are dismissed in the same commit; saved plans keep
    /// their quoted evidence. `keepsAudio` lets a caller that still owns the recording entry
    /// remove the file itself afterwards.
    func deleteProfileTalk(_ id: UUID, keepsAudio: Bool = false) -> Bool {
        guard let talk = profileTalks.first(where: { $0.id == id }) else { return false }
        let remaining = profileTalks.filter { $0.id != id }
        var updatedPeople = people
        for index in updatedPeople.indices where talk.includes(updatedPeople[index]) && updatedPeople[index].lastConversationAt == talk.startedAt {
            updatedPeople[index].lastConversationAt = remaining.filter { $0.includes(updatedPeople[index]) }.map(\.startedAt).max()
        }
        var plans = profilePlans
        for index in plans.indices where plans[index].sourceTalkID == id && !plans[index].isConfirmed && plans[index].dismissedAt == nil {
            plans[index].dismissedAt = .now
        }
        guard commit(people: updatedPeople, voices: newVoices, metrics: conversationMetrics.filter { $0.id != id }, talks: remaining, plans: plans) else { return false }
        if viewedTalkIDs.remove(id) != nil { scheduleWrite() }
        onTalkDeleted?(id)
        if !isDemo, !keepsAudio, let filename = talk.audioFilename, !remaining.contains(where: { $0.audioFilename == filename }) {
            try? FileManager.default.removeItem(at: AudioService.recordingURL(filename: filename))
        }
        return true
    }

    /// Persist the transcript and results before removing any local audio. Only files
    /// already owned by completed Talks are considered, never the directory contents.
    func expireAudio(_ policy: MeminaAudioRetention, in directory: URL, protecting pending: Set<String>, now: Date) {
        guard !isDemo, !readFailed, policy != .forever else { return }
        let expired = policy.expiredFiles(in: profileTalks, protecting: pending, now: now)
        guard !expired.isEmpty else { return }
        if let fileURL, !writer.writeNow(currentSnapshot(), to: fileURL) { return }
        let removed = Set(expired.filter { MeminaAudioRetention.remove($0, from: directory) })
        guard !removed.isEmpty else { return }
        var talks = profileTalks
        for index in talks.indices {
            if let file = talks[index].audioFilename, removed.contains(file) {
                talks[index].audioFilename = nil
            }
        }
        // A failed commit leaves the missing references eligible for repair at the next check.
        _ = commit(talks: talks, durable: true)
    }

    @discardableResult
    func toggleHighlight(talkID: UUID, lineID: UUID) -> Bool {
        guard var talk = profileTalks.first(where: { $0.id == talkID }),
              let index = talk.transcript.firstIndex(where: { $0.id == lineID }) else { return false }
        talk.transcript[index].isHighlighted.toggle()
        var updated = profileTalks
        guard let index = updated.firstIndex(where: { $0.id == talkID }) else { return false }
        updated[index] = talk
        return commit(people: people, voices: newVoices, talks: updated)
    }

    func averageDuration(for person: PersonProfile) -> TimeInterval? {
        _ = revision
        if let cached = averageByPerson[person.id], cached.voices == person.voiceProfileIDs { return cached.value }
        guard !conversationMetrics.isEmpty else { return nil }
        let membership = indexedMetrics()
        var positions: Set<Int> = []
        for voice in person.voiceProfileIDs {
            if let matches = membership.byVoice[voice] { positions.formUnion(matches) }
        }
        for talkID in indexedTalks().confirmedByPerson[person.id] ?? [] {
            if let matches = membership.byTalk[talkID] { positions.formUnion(matches) }
        }
        // Preserve the saved accumulation order, including fractional durations.
        let total = positions.sorted().reduce(0) { $0 + conversationMetrics[$1].duration }
        let value = positions.isEmpty ? nil : total / Double(positions.count)
        averageByPerson[person.id] = (person.voiceProfileIDs, value)
        return value
    }

    private func indexedMetrics() -> MetricMembership {
        if let metricMembership { return metricMembership }
        var membership = MetricMembership()
        for (position, metric) in conversationMetrics.enumerated() {
            for voice in metric.voiceIDs { membership.byVoice[voice, default: []].append(position) }
            membership.byTalk[metric.id, default: []].append(position)
        }
        metricMembership = membership
        return membership
    }

    /// Upsert by logical conversation ID so retries, split files and multiple matching voices count once
    @discardableResult
    func recordConversation(_ metric: ConversationMetric) -> Bool {
        var metrics = conversationMetrics.filter { $0.id != metric.id }
        metrics.append(metric)
        return commit(people: people, voices: newVoices, metrics: metrics)
    }

    @discardableResult
    func removeConversationMetric(_ id: UUID) -> Bool {
        commit(people: people, voices: newVoices, metrics: conversationMetrics.filter { $0.id != id })
    }

    /// Removing the profile does not delete recordings or other participants' metrics
    @discardableResult
    func deletePerson(_ id: UUID) -> Bool {
        guard people.contains(where: { $0.id == id }) else { return false }
        // A confirmed deletion, often already done on the server, must not return after a relaunch
        guard commit(people: people.filter { $0.id != id }, voices: newVoices, durable: true) else { return false }
        if editUndo?.before.id == id { editUndo = nil }
        examplePersonIDs.remove(id)
        return true
    }

    /// Retain the local person until the server acknowledges removal
    /// A failed or interrupted request is safe to retry after relaunch
    @discardableResult
    func deletePerson(_ id: UUID, using client: LocalAudioClient?, requiresServer: Bool = false) async -> Bool {
        guard let person = person(id), !deletingPersonIDs.contains(id) else { return false }
        deletionErrorMessage = nil
        func removeLocally() -> Bool {
            guard deletePerson(id) else {
                deletionErrorMessage = errorMessage ?? String(memina: "Could not save the deletion\nTry again to finish removal")
                errorMessage = nil
                return false
            }
            return true
        }
        let synthetic = examplePersonIDs.contains(id) && person.voiceServerKeys.isEmpty
            && person.voiceProfileIDs.allSatisfy { exampleVoiceIDs.contains($0) }
        if !requiresServer && (isDemo || synthetic || person.voiceProfileIDs.isEmpty) { return removeLocally() }
        guard let client else {
            deletionErrorMessage = String(memina: "Connect to the server to delete this person and their saved voice\nThe person has not been removed")
            return false
        }
        guard person.voiceServerKeys.values.allSatisfy({ $0 == client.serverIdentity }) else {
            deletionErrorMessage = String(memina: "Reconnect to the server that saved this voice\nThe person has not been removed")
            return false
        }
        deletingPersonIDs.insert(id)
        defer { deletingPersonIDs.remove(id) }
        do {
            try await client.deleteVoiceProfiles(personID: id, profileIDs: person.voiceProfileIDs.filter { !exampleVoiceIDs.contains($0) })
            try Task.checkCancellation()
            return removeLocally()
        } catch is CancellationError {
            deletionErrorMessage = String(memina: "Deletion was interrupted\nTry again to finish removal")
            return false
        } catch {
            deletionErrorMessage = String(memina: "Could not finish deleting this person\n\(error.localizedDescription)\nTry again to finish removal")
            return false
        }
    }

    /// Full check for a library read from disk.
    nonisolated static func validSnapshot(_ snapshot: PeopleStoreSnapshot) -> Bool {
        let talks = snapshot.profileTalks ?? []
        let plans = snapshot.profilePlans ?? []
        let metrics = snapshot.conversationMetrics ?? []
        return PeopleStoreSnapshot.supportedVersions.contains(snapshot.version)
            && validIdentities(people: snapshot.people, owners: snapshot.accountVoicePeople ?? [],
                               voices: snapshot.voices, nextVoiceNumber: snapshot.nextVoiceNumber)
            && validGroups(people: snapshot.people, catalog: snapshot.groups)
            && unique(talks.map(\.id)) && talks.allSatisfy(validTalk)
            && unique(plans.map(\.id)) && plans.allSatisfy(validPlan)
            && unique(metrics.map(\.id)) && metrics.allSatisfy(validMetric)
    }

    nonisolated private static func unique<ID: Hashable>(_ ids: [ID]) -> Bool { Set(ids).count == ids.count }

    nonisolated private static func validIdentities(people: [PersonProfile], owners: [PersonProfile], voices: [UnassignedVoice], nextVoiceNumber: Int) -> Bool {
        let identities = people + owners
        return unique(identities.map(\.id))
            && unique(identities.flatMap(\.voiceProfileIDs) + voices.map(\.id)) && nextVoiceNumber > 0
            && identities.allSatisfy { !$0.firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.avatar.version == AvatarRecipe.currentVersion }
            && voices.allSatisfy { $0.number > 0 && $0.number < nextVoiceNumber && $0.avatar.version == AvatarRecipe.currentVersion }
    }

    /// One pass over the catalog and memberships. Every copy of a group must match.
    nonisolated private static func validGroups(people: [PersonProfile], catalog: [PersonGroup]?) -> Bool {
        let memberships = people.flatMap(\.groups)
        var seen: [String: PersonGroup] = [:]
        for group in (catalog ?? []) + memberships {
            guard !group.id.isEmpty, !group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, group.name.count <= 24,
                  group.icon.map(PersonGroup.icons.contains) ?? true,
                  group.colorHex.map({ $0.count == 6 && UInt($0, radix: 16) != nil }) ?? true else { return false }
            if let first = seen[group.id] {
                guard first == group else { return false }
            } else {
                seen[group.id] = group
            }
        }
        guard people.allSatisfy({ unique($0.groups.map(\.id)) }) else { return false }
        guard let catalog else { return true }
        let catalogIDs = Set(catalog.map(\.id))
        return catalogIDs.count == catalog.count && memberships.allSatisfy { catalogIDs.contains($0.id) }
    }

    nonisolated private static func validTalk(_ talk: ProfileTalk) -> Bool {
        guard !talk.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              talk.startedAt.timeIntervalSince1970.isFinite,
              talk.duration.isFinite, talk.duration > 0,
              !talk.voiceIDs.isEmpty else { return false }
        let voices = Set(talk.voiceIDs)
        guard voices.count == talk.voiceIDs.count else { return false }
        // An explicit correction can merge a saved voice into the owner. The retained
        // voice ID is then a recording reference, not an additional participant.
        let minimumParticipants = talk.serverJobID == nil && (talk.speakerCorrections ?? []).isEmpty
            ? talk.voiceIDs.count + 1 : 0
        guard talk.participantCount >= minimumParticipants,
              talk.audioFilename.map({ !$0.isEmpty && $0 == ($0 as NSString).lastPathComponent }) ?? true
        else { return false }

        var lineIDs = Set<UUID>(minimumCapacity: talk.transcript.count)
        for line in talk.transcript {
            guard line.offset.isFinite, line.offset >= 0, line.offset <= talk.duration,
                  line.voiceID.map(voices.contains) ?? true,
                  lineIDs.insert(line.id).inserted else { return false }
        }
        return true
    }

    nonisolated private static func validPlan(_ plan: ProfilePlan) -> Bool {
        let evidence = plan.evidence ?? []
        let declinedExtraction = !plan.isConfirmed && plan.dismissedAt != nil
            && plan.sourceTalkID != nil && !evidence.isEmpty
        return !plan.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!plan.personIDs.isEmpty || declinedExtraction
                || (plan.isConfirmed && (plan.kind != .meeting || (plan.sourceTalkID != nil && !evidence.isEmpty))))
            && unique(plan.personIDs)
            && (plan.date?.timeIntervalSince1970.isFinite ?? true)
            && evidence.allSatisfy { !$0.quote.isEmpty && $0.quote.unicodeScalars.count <= 600 }
            && unique(evidence)
    }

    nonisolated private static func validMetric(_ metric: ConversationMetric) -> Bool {
        metric.duration.isFinite && metric.duration > 0 && !metric.voiceIDs.isEmpty && unique(metric.voiceIDs)
    }

    /// Checks only the parts that changed, applies them, then schedules one background write.
    /// A call that changes nothing neither writes nor notifies observers.
    private func commit(people newPeople: [PersonProfile]? = nil, voices newVoiceList: [UnassignedVoice]? = nil, nextNumber: Int? = nil,
                        metrics: [ConversationMetric]? = nil, groups newGroups: [PersonGroup]? = nil, talks: [ProfileTalk]? = nil,
                        plans: [ProfilePlan]? = nil, accountOwners: [PersonProfile]? = nil, durable: Bool = false) -> Bool {
        guard !readFailed else {
            errorMessage = String(memina: "Saving is unavailable\nYour original data is protected")
            return false
        }
        let changedPeople = newPeople.flatMap { $0 == people ? nil : $0 }
        let changedOwners = accountOwners.flatMap { $0 == accountVoicePeople ? nil : $0 }
        let changedVoices = newVoiceList.flatMap { $0 == newVoices ? nil : $0 }
        let changedNumber = nextNumber.flatMap { $0 == nextVoiceNumber ? nil : $0 }
        let changedGroups = newGroups.flatMap { $0 == groups ? nil : $0 }
        let changedMetrics = metrics.flatMap { $0 == conversationMetrics ? nil : $0 }
        let changedTalks = talks.flatMap { $0 == profileTalks ? nil : $0 }
        let changedPlans = plans.flatMap { $0 == profilePlans ? nil : $0 }
        var history = achievementHistory
        history.include(talks: changedTalks ?? profileTalks, plans: changedPlans ?? profilePlans)
        let identitiesChanged = changedPeople != nil || changedOwners != nil || changedVoices != nil || changedNumber != nil
        guard identitiesChanged || changedGroups != nil || changedMetrics != nil || changedTalks != nil
                || changedPlans != nil || history != achievementHistory else {
            errorMessage = nil
            return true
        }
        let finalPeople = changedPeople ?? people
        let finalGroups = changedGroups ?? groups
        guard !identitiesChanged || Self.validIdentities(people: finalPeople, owners: changedOwners ?? accountVoicePeople,
                                                         voices: changedVoices ?? newVoices, nextVoiceNumber: changedNumber ?? nextVoiceNumber),
              changedPeople == nil && changedGroups == nil || Self.validGroups(people: finalPeople, catalog: finalGroups),
              changedTalks.map({ Self.validChanges($0, previous: profileTalks, check: Self.validTalk) }) ?? true,
              changedPlans.map({ Self.validChanges($0, previous: profilePlans, check: Self.validPlan) }) ?? true,
              changedMetrics.map({ Self.validChanges($0, previous: conversationMetrics, check: Self.validMetric) }) ?? true
        else {
            errorMessage = String(memina: "Could not save these changes")
            return false
        }
        let previous = (people, accountVoicePeople, newVoices, nextVoiceNumber, groups, conversationMetrics,
                        profileTalks, profilePlans, achievementHistory)
        if let changedPeople { people = changedPeople }
        if let changedOwners { accountVoicePeople = changedOwners }
        if let changedVoices { newVoices = changedVoices }
        if let changedNumber { nextVoiceNumber = changedNumber }
        if let changedGroups { groups = changedGroups }
        if let changedMetrics { conversationMetrics = changedMetrics }
        if let changedTalks { profileTalks = changedTalks }
        if let changedPlans { profilePlans = changedPlans }
        if history != achievementHistory { achievementHistory = history }
        // A durable change is on disk before it is reported as done; if the disk refuses it, nothing changes
        if durable, let fileURL, !writer.writeNow(currentSnapshot(), to: fileURL) {
            (people, accountVoicePeople, newVoices, nextVoiceNumber, groups, conversationMetrics,
             profileTalks, profilePlans, achievementHistory) = previous
            errorMessage = Self.saveFailedMessage
            return false
        }
        errorMessage = nil
        contentChanged(talksChanged: changedTalks != nil, metricsChanged: changedMetrics != nil)
        if !durable { scheduleWrite() }
        return true
    }

    /// Unchanged records were already checked when they were saved.
    private static func validChanges<Record: Identifiable & Equatable>(_ records: [Record], previous: [Record], check: (Record) -> Bool) -> Bool where Record.ID: Hashable {
        guard unique(records.map(\.id)) else { return false }
        let saved = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return records.allSatisfy { saved[$0.id] == $0 || check($0) }
    }

    private func currentSnapshot() -> PeopleStoreSnapshot {
        PeopleStoreSnapshot(people: people, voices: newVoices, nextVoiceNumber: nextVoiceNumber,
            conversationMetrics: conversationMetrics, groups: groups, profileTalks: profileTalks, profilePlans: profilePlans,
            achievementHistory: achievementHistory, accountVoicePeople: accountVoicePeople,
            viewedTalkIDs: viewedTalkIDs.sorted { $0.uuidString < $1.uuidString })
    }

    private func scheduleWrite() {
        guard let fileURL else { return }
        writer.schedule(currentSnapshot(), to: fileURL) { [weak self] saved in
            Task { @MainActor in self?.finishWrite(saved: saved) }
        }
    }

    private func finishWrite(saved: Bool) {
        if !saved { errorMessage = Self.saveFailedMessage }
        else if errorMessage == Self.saveFailedMessage { errorMessage = nil }
    }
}
