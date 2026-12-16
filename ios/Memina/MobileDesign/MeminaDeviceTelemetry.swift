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

/// Time-derived demonstration values never replace connected hardware telemetry.
struct MeminaDeviceTelemetry {
    let status: MeminaBandStatus
    let recording: MeminaLibraryRecordingState
    let demoBattery: Bool
    let demoAudio: Bool
    let charging: Bool
    /// The microphone of the take in progress, so titles never claim the iPhone records band audio.
    var source: AudioCaptureSource = .phone

    // Example values read like a connected band; the interface never labels them as demo
    var connectionTitle: String { status.connected ? String(memina: "Connected") : String(memina: "Not connected") }
    var recordingTitle: String {
        if demoAudio { return recording == .paused ? String(memina: "Paused") : String(memina: "Recording") }
        return recording.title(on: source)
    }
}

nonisolated enum MeminaDeviceSignal {
    static let sampleInterval = 0.14
    static let capacity = 64

    static func battery(at date: Date) -> (percent: Int, charging: Bool) {
        let cycle = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 640)
        let phase = (cycle + 640).truncatingRemainder(dividingBy: 640)
        let charging = phase < 320
        let progress = charging ? phase / 320 : (640 - phase) / 320
        return (Int((18 + 80 * progress).rounded()), charging)
    }

    static func demoLevel(at time: TimeInterval) -> Double {
        let speech = pow(max(0, sin(time * 1.55) * 0.7 + sin(time * 0.61) * 0.3), 2)
        let texture = 0.72 + 0.28 * abs(sin(time * 16.1))
        return min(0.88, 0.06 + 0.76 * speech * texture)
    }

    /// A level/headroom heuristic, not an intelligibility or speech-recognition score.
    static func score(level: Double, peak: Double) -> Int {
        guard level.isFinite, peak.isFinite else { return 1 }
        let level = min(1, max(0, level)), peak = min(1, max(0, peak))
        let audibility = min(1, level / 0.45)
        let headroom = peak > 0.92 ? max(0.15, 1 - (peak - 0.92) / 0.08) : 1
        return max(1, min(100, Int((100 * audibility * headroom).rounded())))
    }
}

extension AppSession {
    func deviceTelemetry(at date: Date) -> MeminaDeviceTelemetry {
        let actual = MeminaLibraryRecordingState.current(in: self)
        var demo = !usesOwnLibrary && (isDesignCanvas || demoEnabled) && demoLevel > 1 && !bandStatus.connected
        #if DEBUG
        if MeminaLaunchOptions.current.contains(.deviceLiveFixture) || MeminaBandTakeFixture.active { demo = false }
        #endif
        let microphoneIdle = activeCapture.audio.state == .idle && activeEnrollment.audio.state == .idle
        let demoAudio = demo && microphoneIdle
        let battery = MeminaDeviceSignal.battery(at: date)
        let capture = activeCapture.audio
        return MeminaDeviceTelemetry(
            status: demo ? MeminaBandStatus(batteryPercent: battery.percent, connected: true, microphone: .on) : bandStatus,
            recording: demoAudio && actual == .idle ? .recording : actual,
            demoBattery: demo, demoAudio: demoAudio, charging: demo && battery.charging,
            source: capture.state != .idle ? capture.recordingSource : bandArchive?.capturing == true ? .band : .phone)
    }
}
