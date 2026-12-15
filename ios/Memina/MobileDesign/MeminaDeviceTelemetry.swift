import Foundation

enum MeminaBandMicrophoneState: Equatable {
    case on, off, unavailable

    init(reportedValue: Int?, bandState: String? = nil) {
        switch bandState {
        case "off", "mic_off", "taken_off": self = .off
        default:
            switch reportedValue {
            case 1: self = .on
            case 0: self = .off
            default: self = .unavailable
            }
        }
    }

    var title: String {
        switch self {
        case .on: String(memina: "Band microphone on")
        case .off: String(memina: "Band microphone off")
        case .unavailable: String(memina: "Band microphone status unavailable")
        }
    }
}

/// Hardware telemetry stays absent until an actual band transport provides it
struct MeminaBandStatus: Equatable {
    let batteryPercent: Int?
    let connected: Bool
    let microphone: MeminaBandMicrophoneState
    static let disconnected = MeminaBandStatus(batteryPercent: nil, connected: false)

    init(batteryPercent: Int?, connected: Bool, microphone: MeminaBandMicrophoneState = .unavailable) {
        self.batteryPercent = batteryPercent
        self.connected = connected
        self.microphone = connected ? microphone : .unavailable
    }

    var batteryText: String {
        guard connected, let batteryPercent, (0...100).contains(batteryPercent) else { return "N/A" }
        return "\(batteryPercent)%"
    }
}

struct MeminaDeviceTelemetry {
    let status: MeminaBandStatus
    let recording: MeminaLibraryRecordingState
    let charging: Bool
    /// The microphone of the take in progress, so titles never claim the iPhone records band audio.
    var source: AudioCaptureSource = .phone

    var connectionTitle: String { status.connected ? String(memina: "Connected") : String(memina: "Not connected") }
    var recordingTitle: String {
        return recording.title(on: source)
    }
}

extension AppSession {
    func deviceTelemetry(at date: Date) -> MeminaDeviceTelemetry {
        let actual = MeminaLibraryRecordingState.current(in: self)
        let capture = activeCapture.audio
        return MeminaDeviceTelemetry(
            status: bandStatus, recording: actual, charging: false,
            source: capture.state != .idle ? capture.recordingSource : bandArchive?.capturing == true ? .band : .phone)
    }
}
