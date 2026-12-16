import SwiftUI

/// 39 uses only the accepted playback technique, in memina's own quote layout.
struct MeminaAudioQuote: View {
    let data: MeminaConversationAudio
    let segmentID: String
    let sourceDate: Date?
    let onOpenSource: (UUID, Double) -> Void
    @State private var transport: MeminaConversationTransport
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    init(data: MeminaConversationAudio, segmentID: String, sourceDate: Date? = nil,
         onOpenSource: @escaping (UUID, Double) -> Void) {
        self.data = data; self.segmentID = segmentID; self.sourceDate = sourceDate; self.onOpenSource = onOpenSource
        _transport = State(initialValue: MeminaConversationTransport(data: data,
            initialTime: data.segments.first { $0.id == segmentID }?.start ?? 0))
    }
    private var segment: MeminaConversationAudio.Segment? { data.segments.first { $0.id == segmentID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let segment, data.validationError == nil {
                Text(segment.text).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button {
                        if transport.phase == .playing { transport.pause() }
                        else { if transport.time >= segment.end { transport.seek(segment.start) }; transport.play() }
                    } label: {
                        MeminaPlaybackGlyph(progress: transport.phase == .playing ? 1 : 0)
                            .fill(MeminaPieceTheme.text).frame(width: 20, height: 20)
                            .frame(width: 44, height: 44).background(MeminaPieceTheme.control, in: Circle())
                            .animation(reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.42), value: transport.phase)
                    }.accessibilityLabel(transport.phase == .playing ? "Pause quote" : "Play quote")
                        .accessibilityIdentifier("selected-39-play")
                    MeminaMeasuredWave(peaks: quotePeaks(segment),
                        progress: (transport.time - segment.start) / (segment.end - segment.start))
                        .frame(height: 46)
                    Text(MeminaConversationTimeline.timestamp(max(0, transport.time - segment.start)))
                        .font(MeminaPieceFont.caption).monospacedDigit()
                }
                MeminaAudioScrubber(progress: (transport.time - segment.start) / (segment.end - segment.start)) {
                    transport.seek(segment.start + $0 * (segment.end - segment.start))
                }
                ViewThatFits(in: .horizontal) {
                    HStack { attribution(segment); Spacer(); sourceButton(segment) }
                    VStack(alignment: .leading, spacing: 8) { attribution(segment); sourceButton(segment) }
                }
                if let error = transport.error {
                    Text(error).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.error)
                }
            } else { Text(data.validationError ?? String(memina: "Quote unavailable")).font(MeminaPieceFont.body) }
        }.foregroundStyle(MeminaPieceTheme.text).buttonStyle(MeminaSoftPressStyle())
            .onChange(of: transport.time) { _, time in
                if let segment, time >= segment.end, transport.phase == .playing {
                    transport.pause(); transport.seek(segment.end)
                }
            }
            .onChange(of: scene) { _, phase in if phase != .active { transport.pause() } }
            .onChange(of: data.revision) { _, _ in
                transport.replace(data); transport.seek(segment?.start ?? 0)
            }
            .onChange(of: segmentID) { _, _ in transport.pause(); transport.seek(segment?.start ?? 0) }
            .onScrollVisibilityChange(threshold: 0.05) { if !$0 { transport.pause() } }
            .onDisappear { transport.stop() }
    }
    private func attribution(_ segment: MeminaConversationAudio.Segment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(data.speaker(segment.speakerID)?.name ?? String(memina: "Unidentified"))
                .font(MeminaPieceFont.subheadline)
                .foregroundStyle(Color(hex: data.speaker(segment.speakerID)?.colorHex ?? MeminaReferenceColors.dataSilver))
            if let sourceDate { Text(sourceDate, format: .dateTime.month(.abbreviated).day().hour().minute()).font(MeminaPieceFont.caption) }
        }
    }
    private func sourceButton(_ segment: MeminaConversationAudio.Segment) -> some View {
        Button { transport.pause(); onOpenSource(data.recordingID, segment.start) } label: {
            MeminaPieceLabel(String(memina: "Open talk"), icon: "arrow-up-right").font(MeminaPieceFont.footnote).frame(minHeight: 44)
        }.accessibilityIdentifier("selected-39-source")
    }
    private func quotePeaks(_ segment: MeminaConversationAudio.Segment) -> [Double] {
        guard data.duration.isFinite, data.duration > 0 else { return [] }
        let lower = min(data.peaks.count, max(0, Int(segment.start / data.duration * Double(data.peaks.count))))
        let upper = min(data.peaks.count, max(lower, Int(segment.end / data.duration * Double(data.peaks.count))))
        return Array(data.peaks[lower..<upper])
    }
}

/// 43 remains a library study. Waveforms are supplied samples, never invented
/// activity in the production component or a timer masquerading as two people.
struct MeminaSpeakerChannels: View {
    struct Channel: Identifiable {
        let speaker: MeminaConversationAudio.Speaker
        let samples: [Double]
        var id: String { speaker.id }
    }
    let channels: [Channel]
    let activeSpeakerIDs: Set<String>
    let caption: String
    let onSelect: (String) -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(channels) { channel in
                let active = activeSpeakerIDs.contains(channel.id)
                Button { onSelect(channel.id) } label: {
                    HStack {
                        Text(channel.speaker.name).font(MeminaPieceFont.subheadline)
                        Spacer()
                        Text(active ? (activeSpeakerIDs.count > 1 ? "Speaking together" : "Speaking") : "Listening")
                            .font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                            .contentTransition(.numericText())
                    }.frame(minHeight: 44)
                }.accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("selected-43-speaker-" + channel.id)
                MeminaMeasuredWave(peaks: channel.samples.map { $0.isFinite ? min(1, abs($0)) : 0 },
                    progress: 1, tint: Color(hex: channel.speaker.colorHex))
                    .frame(height: 66).opacity(active ? 1 : 0.28)
                    .animation(reduced ? nil : .spring(duration: 0.55, bounce: 0.08), value: active)
            }
            Text(caption).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity).animation(reduced ? nil : .spring(duration: 0.55, bounce: 0.08), value: caption)
        }.foregroundStyle(MeminaPieceTheme.text).buttonStyle(MeminaSoftPressStyle())
    }
}
