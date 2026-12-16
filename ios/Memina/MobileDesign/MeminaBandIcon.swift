import SwiftUI

/// The recording title reads the take in progress, from the iPhone microphone or Memina band.
enum MeminaLibraryRecordingState {
    case idle, recording, paused

    @MainActor static func current(in session: AppSession) -> Self {
        #if DEBUG
        let options = MeminaLaunchOptions.current
        if options.contains(.bandTakeFixture) { return MeminaBandTakeFixture.shared.state }
        if options.contains(.talkCards) {
            if options.contains(.bandRecordingFixture) { return .recording }
            if options.contains(.bandPausedFixture) { return .paused }
        }
        #endif
        let states = [session.activeCapture.audio.state, session.activeEnrollment.audio.state]
        if states.contains(.recording) { return .recording }
        if states.contains(.paused) { return .paused }
        if session.bandArchive?.connected == true, session.bandArchive?.capturing == true { return .recording }
        return .idle
    }

    var title: String { title(on: .phone) }

    func title(on source: AudioCaptureSource) -> String {
        switch self {
        case .idle: String(memina: "No active recording")
        case .recording: String(memina: "Recording on \(source.title)")
        case .paused: String(memina: "Recording paused on \(source.title)")
        }
    }
}

struct MeminaBandIcon: View {
    let recording: MeminaLibraryRecordingState
    let status: MeminaBandStatus
    var recordingTitle: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Image("MeminaBandMark").resizable().scaledToFit().frame(width: 28, height: 28)
                    .overlay(alignment: .topTrailing) {
                        MeminaBandMicrophoneIndicator(state: status.microphone).offset(x: 5, y: -3)
                    }
                HStack(spacing: 3) {
                    MeminaBatteryGlyph(percent: status.validBatteryPercent, width: 13, height: 7)
                    if let percent = status.validBatteryPercent {
                        Text("\(percent)%").meminaText(.counter).monospacedDigit()
                            .foregroundStyle(MeminaBatteryTone.color(percent))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }.fixedSize(horizontal: true, vertical: false)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }.frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel("Memina band")
        .accessibilityValue("\(status.connected ? String(memina: "Connected") : String(memina: "Not connected")), \(status.microphone.title), \(recordingTitle ?? recording.title), \(status.validBatteryPercent.map { String(memina: "Battery \($0) percent") } ?? String(memina: "Battery unavailable"))")
        .accessibilityHint("Opens your device")
        .accessibilityIdentifier("talk-band-status")
    }
}

/// The reported power state of the band's microphone, independent of active recordings.
struct MeminaBandMicrophoneIndicator: View {
    let state: MeminaBandMicrophoneState

    var body: some View {
        let appearance: (icon: String, color: Color)? = switch state {
        case .on: ("mic", T3LoginTheme.success)
        case .off: ("mic-off", T3LoginTheme.error)
        case .unavailable: nil
        }
        if let appearance {
            T3LoginIcon(name: appearance.icon, size: 13)
                .foregroundStyle(appearance.color)
                .allowsHitTesting(false)
        }
    }
}

extension MeminaBandStatus {
    var validBatteryPercent: Int? {
        guard connected, let batteryPercent, (0...100).contains(batteryPercent) else { return nil }
        return batteryPercent
    }
}

/// One continuous fill, never recording bars or a made-up percentage.
struct MeminaBatteryGlyph: View {
    let percent: Int?
    var width: CGFloat = 40
    var height: CGFloat = 18

    var body: some View {
        let radius = height * 0.23
        let inset: CGFloat = 2.5
        let innerRadius = MeminaMobileCorners.innerRadius(outerRadius: radius, inset: inset)
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(percent == nil ? T3LoginTheme.muted : T3LoginTheme.text, lineWidth: 1.2)
                if let percent, percent > 0 {
                    RoundedRectangle(cornerRadius: innerRadius)
                        .fill(MeminaBatteryTone.color(percent))
                        .frame(width: (width - 3 - 2 * inset) * CGFloat(percent) / 100, height: height - 2 * inset)
                        .padding(.leading, inset)
                } else if percent == nil {
                    Rectangle().fill(T3LoginTheme.muted)
                        .frame(width: 1, height: height * 0.7).rotationEffect(.degrees(40))
                        .frame(maxWidth: .infinity)
                }
            }.frame(width: width - 3, height: height)
            RoundedRectangle(cornerRadius: 1).fill(T3LoginTheme.muted)
                .frame(width: 1.5, height: height * 0.4)
        }.frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}

/// State color supplements the always-readable percentage, never replaces it.
enum MeminaBatteryTone {
    static func color(_ percent: Int) -> Color {
        if percent <= 20 { return T3LoginTheme.error }
        if percent <= 50 { return T3DeviceTone.warning }
        return T3LoginTheme.success
    }
}
