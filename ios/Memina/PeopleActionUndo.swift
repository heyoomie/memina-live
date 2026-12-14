import Foundation

struct PersonActionUndo: Identifiable {
    enum Kind {
        case favorite(personID: UUID, before: Bool, after: Bool)
        case deletion(personID: UUID)
        case voiceIdentification(voice: UnassignedVoice, before: PersonProfile?, after: PersonProfile)
    }
    let id = UUID()
    let kind: Kind
    let name: String
    let startedAt: Date
    static let duration: TimeInterval = 5
    var deadline: Date { startedAt.addingTimeInterval(Self.duration) }
    var personID: UUID {
        switch kind {
        case .favorite(let id, _, _), .deletion(let id): id
        case .voiceIdentification(_, _, let person): person.id
        }
    }
    var title: String {
        switch kind {
        case .favorite(_, _, let after): after ? String(memina: "Person liked") : String(memina: "Like removed")
        case .deletion: String(memina: "Person removed")
        case .voiceIdentification(_, let before, _): before == nil ? String(memina: "Name saved") : String(memina: "Voice linked")
        }
    }
    var icon: String {
        switch kind { case .favorite: "heart.fill"; case .deletion: "trash"; case .voiceIdentification: "checkmark" }
    }
}
