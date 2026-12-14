import SwiftUI

/// The same live, stationary silk ribbon in People and Talks capture.
struct MeminaCaptureWaveform: View {
    let audio: AudioService
    @Environment(AppSession.self) private var session
    var body: some View {
        MeminaVoiceRibbon(seed: session.account.profile.avatar.seed,
                          level: max(audio.level, audio.peakLevel * 0.8),
                          recording: audio.state == .recording)
            .accessibilityHidden(true)
    }
}
