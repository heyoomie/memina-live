import SwiftUI

/// The recording page. Recording and processing run in MeminaLibraryWorkspace, so reading the
/// transcript or opening Server connection on top of this page never stops them.
/// Locking the iPhone or switching apps keeps the take recording; leaving the page saves it.
struct MeminaRecordingView: View {
    @Bindable var workspace: MeminaLibraryWorkspace
    @Bindable var pairing: LocalServerPairing
    var backLabel = String(memina: "Back to Talks")
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    /// The pause control grows with text size so its icon stays inside the circle.
    @ScaledMetric(relativeTo: .body) private var controlSize = 56.0
    @State private var resultID: UUID?
    @State private var showsConnection = false
    private var model: ConversationCaptureModel { workspace.capture }
    private var audio: AudioService { model.audio }
    private var recording: Bool { audio.state != .idle }
    /// The band is being found or reconnected; Cancel replaces Record until audio flows.
    private var connectingBand: Bool { (audio.isStarting && audio.source == .band) || audio.isResuming }
    private var talk: ProfileTalk? { model.savedTalkID.flatMap { id in workspace.store.profileTalks.first { $0.id == id } } }
    private var issue: String? {
        model.errorMessage ?? audio.errorMessage ?? model.player.errorMessage
            ?? (workspace.processRequested ? workspace.errorMessage : nil)
    }
    /// Seconds left before the take stops by itself, shown only in its last five minutes.
    private var remaining: TimeInterval? {
        guard recording else { return nil }
        let left = ConversationCaptureModel.recordingLimit - audio.elapsed
        return left <= 300 ? max(0, left) : nil
    }
    private var stateTitle: String {
        if connectingBand {
            switch audio.bandPhase {
            case .idle, .scanning, .failed: return "Searching for Memina band"
            case .connecting, .discovering, .subscribing: return "Connecting to Memina band"
            case .ready, .starting, .streaming: return "Memina band ready"
            }
        }
        if audio.isFinishing { return "Saving" }
        if audio.state == .recording { return "Recording" }
        if audio.state == .paused { return "Paused" }
        if workspace.busy { return workspace.analyzing ? "Finding the details" : model.statusText.replacingOccurrences(of: "\n", with: " ") }
        if talk != nil { return "Talk saved" }
        return model.pending == nil ? "Ready" : "Saved on this iPhone"
    }
    /// The microphone this take uses, shown while it records or connects.
    private var chipSource: AudioCaptureSource? {
        if recording { return audio.recordingSource }
        if audio.isStarting { return audio.source }
        return nil
    }

    var body: some View {
        MeminaSubpage(title: "New talk", backLabel: backLabel) {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 32)
                        VStack(spacing: 14) {
                            Text(TalkVoicesContent.timestamp(talk?.duration ?? model.elapsed))
                                .meminaText(.metric)
                                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("library-recording-time")
                            Text(stateTitle).font(MeminaPieceFont.subheadline)
                                .foregroundStyle(MeminaPieceTheme.muted).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("library-recording-state")
                            if let chipSource {
                                MeminaRecordingSourceChip(source: chipSource, live: audio.state == .recording,
                                                          bars: audio.bandSignalBars, lostPackets: audio.bandLostPackets)
                                    .transition(reduceMotion ? .identity : .opacity)
                            }
                        }.animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: chipSource)
                        MeminaCaptureWaveform(audio: audio).frame(height: 210).padding(.horizontal, -24).padding(.top, 12)
                        if workspace.busy { processingTrack.padding(.top, 24) }
                        Spacer(minLength: 40)
                        VStack(spacing: 16) {
                            if let issue {
                                Text(Copy.clean(issue)).font(MeminaPieceFont.caption)
                                    .foregroundStyle(MeminaPieceTheme.error).multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("library-recording-error")
                            } else if let notice = model.notice {
                                Text(notice).font(MeminaPieceFont.caption)
                                    .foregroundStyle(MeminaPieceTheme.muted).multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("library-recording-notice")
                            }
                            controls
                            if !recording && !workspace.busy && !audio.isStarting { secondaryActions }
                        }
                    }.padding(.horizontal, 24).padding(.bottom, 24)
                        .frame(minHeight: max(0, geometry.size.height), alignment: .center)
                }.accessibilityIdentifier("library-recording-scroll")
            }
        }.navigationDestination(item: $resultID) { MeminaResultView(talkID: $0, workspace: workspace) }
            .navigationDestination(isPresented: $showsConnection) {
                MeminaSubpage(title: "Server connection") { LocalServerConnectionView(pairing: pairing, showsHeader: false) }
            }
            .onDisappear {
                // Pages opened on top keep the take and its processing running.
                guard resultID == nil, !showsConnection else { return }
                if recording { model.player.stop(); workspace.finishRecording(pairing: pairing) }
                else { workspace.cancelStart(); model.suspend() }
            }
    }

    @ViewBuilder private var controls: some View {
        if recording {
            HStack(spacing: 12) {
                if audio.isResuming {
                    MDSButton(title: "Cancel", icon: "x", role: .secondary) { audio.cancelResume() }
                        .accessibilityIdentifier("library-recording-cancel")
                } else {
                    pauseButton
                }
                MDSButton(title: "Finish", icon: "check", busy: audio.isFinishing, expands: true) {
                    workspace.finishRecording(pairing: pairing)
                }.accessibilityIdentifier("library-recording-finish")
            }
            if let remaining {
                Text("\(TalkVoicesContent.timestamp(remaining.rounded(.up))) left")
                    .font(MeminaPieceFont.caption).monospacedDigit().foregroundStyle(MeminaPieceTheme.muted)
                    .accessibilityLabel("Recording stops by itself in \(Int(remaining.rounded(.up) / 60)) minutes \(Int(remaining.rounded(.up)) % 60) seconds")
                    .accessibilityIdentifier("library-recording-remaining")
            }
        } else if connectingBand {
            MDSButton(title: "Cancel", icon: "x", role: .secondary, expands: true) { workspace.cancelStart() }
                .accessibilityIdentifier("library-recording-cancel")
        } else if workspace.busy {
            if let talk {
                MDSButton(title: "Read transcript", icon: "file-text", expands: true) { resultID = talk.id }
                    .accessibilityIdentifier("library-open-result")
            }
        } else if let talk {
            MDSButton(title: "Open talk", icon: "file-text", expands: true) { resultID = talk.id }
                .accessibilityIdentifier("library-open-result")
        } else if model.pending?.rejected == true {
            MDSButton(title: "New recording", icon: "microphone", expands: true) { model.newRecording() }
                .accessibilityIdentifier("library-recording-primary")
        } else {
            VStack(spacing: 12) {
                MDSButton(title: model.pending == nil ? "Record" : "Process talk",
                          icon: model.pending == nil ? "microphone" : "arrow-up",
                          busy: audio.isStarting, expands: true) {
                    if model.pending == nil { workspace.startRecording(pairing: pairing) }
                    else if let client = pairing.client { workspace.startProcessing(using: client, serverURL: pairing.baseURLText) }
                    else { showsConnection = true }
                }.accessibilityIdentifier("library-recording-primary")
                if model.pending == nil, !audio.isStarting, audio.bandFailure?.offersPhone == true {
                    MDSButton(title: "Record with iPhone instead", icon: "device-mobile", role: .secondary, expands: true) {
                        workspace.startRecording(pairing: pairing, source: .phone)
                    }.accessibilityIdentifier("library-recording-phone")
                }
            }
        }
    }

    /// Pause and resume, with a quiet ring for the last five minutes before the take stops.
    private var pauseButton: some View {
        let paused = audio.state == .paused
        let size = min(max(56, controlSize), 84)
        return Button {
            if paused { audio.resume() } else { audio.pause() }
        } label: {
            MeminaPieceIcon(paused ? "player-play" : "player-pause", size: 24)
                .frame(width: size, height: size).background(MeminaPieceTheme.surface, in: Circle())
                .overlay {
                    if let remaining {
                        Circle().trim(from: 0, to: remaining / 300)
                            .stroke(MeminaPieceTheme.ice.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(-4)
                            .animation(reduceMotion ? nil : .linear(duration: 0.3), value: remaining)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: size + 8, height: size + 8).contentShape(Circle())
        }.buttonStyle(MeminaSoftPressStyle())
            .accessibilityLabel(paused ? "Resume recording" : "Pause recording")
            .accessibilityIdentifier("library-recording-pause")
    }

    /// Listen and Connect to server, each with its own 44 point target.
    private var secondaryActions: some View {
        MDSButtonGroup {
            if let filename = model.pending?.filename ?? talk?.audioFilename {
                Button(model.player.isPlaying ? "Pause audio" : "Listen") { model.player.toggle(filename: filename) }
                    .buttonStyle(MDSActionStyle(role: .text)).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("library-recording-listen")
            }
            if !pairing.isConfigured || issue != nil {
                Button("Connect to server") { showsConnection = true }
                    .buttonStyle(MDSActionStyle(role: .text)).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("library-recording-connection")
            }
        }
    }

    private var processingTrack: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { index in
                Capsule().fill(index == 0 || (index == 1 && talk != nil) || workspace.analyzing ? MeminaPieceTheme.ice : MeminaPieceTheme.control)
                    .frame(height: 4)
            }
        }.accessibilityHidden(true)
    }
}

/// Which microphone records the take. For memina band it also shows how well packets arrive
/// and how much audio was lost to gaps, which became silence in the file.
private struct MeminaRecordingSourceChip: View {
    let source: AudioCaptureSource
    let live: Bool
    let bars: Int
    let lostPackets: Int
    private var lostSeconds: Double { Double(lostPackets) * 472 / 16_000 }
    /// A single lost packet is about 0.03 s, so short losses keep two decimals instead of reading as zero.
    private var lostText: String { String(format: lostSeconds < 1 ? "%.2f s lost" : "%.1f s lost", lostSeconds) }

    var body: some View {
        HStack(spacing: 8) {
            MeminaPieceIcon(source == .band ? "device-watch" : "device-mobile", size: 16)
            Text(source.title).font(MeminaPieceFont.footnote.weight(.semibold))
            if source == .band && live {
                MeminaSignalBars(bars: bars)
                if lostPackets > 0 {
                    Text(lostText).font(MeminaPieceFont.caption)
                        .monospacedDigit().foregroundStyle(MeminaPieceTheme.warning)
                        .accessibilityIdentifier("library-recording-lost")
                }
            }
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .meminaPanel()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording with \(source.title)")
        .accessibilityValue(accessibilityValue)
        .accessibilityIdentifier("library-recording-source")
    }

    private var accessibilityValue: String {
        guard source == .band && live else { return "" }
        let signal = ["No signal", "Weak signal", "Fair signal", "Good signal"][min(3, max(0, bars))]
        return lostPackets > 0 ? String(format: lostSeconds < 1 ? "%@, %.2f seconds of audio lost" : "%@, %.1f seconds of audio lost", signal, lostSeconds) : signal
    }
}

/// Three small bars for the share of recent band packets that arrived.
private struct MeminaSignalBars: View {
    let bars: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(index < bars ? MeminaPieceTheme.text : MeminaPieceTheme.control)
                    .frame(width: 3, height: CGFloat(5 + index * 3))
            }
        }.accessibilityHidden(true)
    }
}
