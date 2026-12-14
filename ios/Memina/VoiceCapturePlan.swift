import Foundation

enum VoiceCapturePosition: String, Codable {
    case nearPhone, armsLength

    var title: String { self == .nearPhone ? String(memina: "Close to your phone") : String(memina: "At arm’s length") }
    var instruction: String {
        self == .nearPhone
            ? String(memina: "Hold the phone near you and speak naturally")
            : String(memina: "Hold the phone at arm’s length and keep your usual speaking voice")
    }
    var step: String { self == .nearPhone ? String(memina: "Sample 1 of 2") : String(memina: "Sample 2 of 2") }
}

struct VoiceCapturePlan: Codable {
    var personID: UUID
    var position: VoiceCapturePosition = .nearPhone
    var firstSampleAccepted = false
    var completed = false
    var serverIdentity: String?
    var firstAcceptedSampleCount: Int?
}
