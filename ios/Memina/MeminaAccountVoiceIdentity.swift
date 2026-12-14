import Foundation

/// Account identity stays separate from contacts, while retaining existing voice IDs.
@MainActor @discardableResult
func synchronizeAccountVoice(in store: PeopleStore, ownVoice: MeminaOwnVoiceStore, serverIdentity: String) -> Bool {
    var owners: [PersonProfile] = []
    if let legacy = store.identityPeople.first(where: {
        $0.id == MeminaOwnVoiceStore.legacyPersonID
        && $0.voiceProfileIDs.contains(MeminaOwnVoiceStore.legacyProfileID)
        && $0.voiceServerKeys[MeminaOwnVoiceStore.legacyProfileID] == serverIdentity
    }) { owners.append(legacy) }
    let record = ownVoice.record
    if record.serverIdentity == serverIdentity, !record.profiles.isEmpty {
        let ids = record.profiles.map(\.id)
        owners.append(PersonProfile(id: record.personID, voiceProfileIDs: ids, firstName: "You",
            avatar: AvatarRecipe(voiceID: record.personID),
            voiceServerKeys: Dictionary(uniqueKeysWithValues: ids.map { ($0, serverIdentity) })))
    }
    return store.setAccountVoicePeople(owners, serverIdentity: serverIdentity)
}
