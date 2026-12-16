import SwiftUI

/// Recording state and sound quality from the current take. Recent microphone levels feed the
/// existing level/headroom score, with a one-second schedule only while this screen is recording.
struct MeminaDeviceRecordingGraph: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduced: Bool { appReduced }
    @State private var mounted = false
    @State private var frozenDate = Date.now
    @State private var samples: [Sample] = []
    private struct Sample { let level: Double; let peak: Double }
    private var audio: AudioService {
        let capture = session.activeCapture.audio, enrollment = session.activeEnrollment.audio
        if capture.state == .recording { return capture }
        if enrollment.state == .recording { return enrollment }
        return capture.state == .paused ? capture : enrollment.state == .paused ? enrollment : capture
    }
    private var recording: MeminaLibraryRecordingState { session.deviceTelemetry(at: .now).recording }
    private var runs: Bool { mounted && isVisible && scenePhase == .active && recording == .recording }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !runs)) { tick in
            let telemetry = session.deviceTelemetry(at: tick.date)
            let date = runs ? tick.date : frozenDate
            let time = date.timeIntervalSince1970
            let score = quality(telemetry: telemetry, time: time)
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 16) {
                        recordingLabel(telemetry)
                        signal(score, alignment: .leading)
                    }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        recordingLabel(telemetry)
                        Spacer(minLength: 0)
                        signal(score, alignment: .trailing)
                    }
                }
            }.modifier(T3DevicePanel())
        }
        .onAppear { mounted = true; frozenDate = .now }
        .onDisappear { mounted = false }
        .onChange(of: recording) { _, state in
            frozenDate = .now
            if state == .idle { samples.removeAll(keepingCapacity: true) }
        }
        .onChange(of: scenePhase) { _, _ in frozenDate = .now }
        .onChange(of: audio.meterRevision) { _, _ in
            guard mounted, isVisible, scenePhase == .active, audio.state == .recording else { return }
            samples.append(Sample(level: audio.level, peak: audio.peakLevel))
            if samples.count > MeminaDeviceSignal.capacity { samples.removeFirst(samples.count - MeminaDeviceSignal.capacity) }
        }
    }
    private func recordingLabel(_ telemetry: MeminaDeviceTelemetry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            HStack(spacing: 8) {
                if telemetry.recording == .recording {
                    Circle().fill(T3LoginTheme.primary).frame(width: 6, height: 6).accessibilityHidden(true)
                } else if telemetry.recording == .paused {
                    T3LoginIcon(name: "pause", size: 12).foregroundStyle(T3LoginTheme.muted).accessibilityHidden(true)
                }
                Text(verbatim: telemetry.recordingTitle).meminaText(.section)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("device-recording-state")
            }
        }
    }
    private func signal(_ score: Int?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            Text("Sound quality").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            Text(score.map { "\($0)/100" } ?? String(memina: "No signal"))
                .meminaText(score == nil ? .section : .screenTitle).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(score == nil ? T3LoginTheme.muted : T3LoginTheme.text)
                .contentTransition(reduced || score == nil ? .identity : .numericText(value: Double(score ?? 0)))
                .animation(reduced ? nil : T3LoginTheme.transition, value: score)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Sound quality")
            .accessibilityHint("Based on audio level and headroom")
            .accessibilityValue(score.map { "\($0) out of 100" } ?? "No active signal")
            .accessibilityIdentifier("device-signal-quality")
    }
    private func quality(telemetry: MeminaDeviceTelemetry, time: Double) -> Int? {
        guard telemetry.recording != .idle else { return nil }
        if telemetry.demoAudio {
            let second = floor(time)
            let window = (0..<12).map { MeminaDeviceSignal.demoLevel(at: second - Double($0) * 0.14) }
            return MeminaDeviceSignal.score(level: window.reduce(0, +) / Double(window.count),
                                           peak: min(1, (window.max() ?? 0) + 0.1))
        }
        guard !samples.isEmpty else {
            return audio.state == .recording ? MeminaDeviceSignal.score(level: audio.level, peak: audio.peakLevel) : nil
        }
        let recent = samples.suffix(16)
        return MeminaDeviceSignal.score(level: recent.map(\.level).reduce(0, +) / Double(recent.count),
                                       peak: recent.map(\.peak).max() ?? 0)
    }
}
