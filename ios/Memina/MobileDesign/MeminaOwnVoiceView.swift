import SwiftUI

struct MeminaOwnVoiceView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaLaunchOptions) private var launchOptions
    @State private var settingUp = false
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    @State private var introductionHeight: CGFloat = 0
    #if DEBUG
    @State private var previewPaused = false
    #endif
    @State private var confirmsDelete = false
    @State private var confirmsDiscard = false
    @State private var startAttempt = 0
    @State private var saveAttempt = 0
    @State private var deleteAttempt = 0
    @State private var refreshAttempt = 0
    private var model: MeminaOwnVoiceStore { session.ownVoice }
    private var pairing: LocalServerPairing { session.serverPairing }
    private var recording: Bool { model.audio.state != .idle }
    private var issue: String? { model.errorMessage ?? model.audio.errorMessage ?? model.player.errorMessage }
    private var reviewing: Bool { model.pending != nil }
    private var canDiscard: Bool { model.canDiscard }
    private var captureActive: Bool { recording || (ribbonPreview && settingUp) }
    private var capturePaused: Bool {
        #if DEBUG
        if ribbonPreview { return previewPaused }
        #endif
        return model.audio.state == .paused
    }

    var body: some View {
        VStack(spacing: 0) {
            TalkPageHeader(title: String(memina: "Voice profile"), identifier: "own-voice-back") { dismiss() }
            GeometryReader { viewport in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if model.activity == .saving { processing }
                        else if reviewing { review.frame(minHeight: max(0, viewport.size.height - 32)) }
                        else if model.hasProfile && !settingUp && !recording { savedProfile }
                        else { captureStage(minHeight: viewport.size.height - 32) }
                    }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
                        .frame(minHeight: viewport.size.height, alignment: .top)
                }.accessibilityIdentifier("own-voice-scroll")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
        .background(MeminaPieceTheme.background).foregroundStyle(MeminaPieceTheme.text)
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .buttonStyle(MeminaSoftPressStyle())
        .overlay {
            if confirmsDelete {
                BandConfirmationOverlay(title: String(memina: "Delete your voice profile"), message: String(memina: "Removes your saved voice from the server and this sample from your iPhone\nYour conversations stay"),
                                        confirmTitle: String(memina: "Delete voice"), identifier: "own-voice-delete", cancel: { confirmsDelete = false }) {
                    confirmsDelete = false; deleteAttempt += 1
                }
            } else if confirmsDiscard {
                BandConfirmationOverlay(title: String(memina: "Discard this sample"), message: String(memina: "Record a new take instead"),
                                        confirmTitle: String(memina: "Discard"), identifier: "own-voice-discard", cancel: { confirmsDiscard = false }) {
                    if model.discardTake() { settingUp = true; startAttempt += 1 }
                    confirmsDiscard = false
                }
            }
        }
        .task(id: startAttempt) {
            if startAttempt > 0 && !ribbonPreview { await model.start(name: session.account.profile.fullName) }
        }
        .task(id: saveAttempt) {
            guard saveAttempt > 0, let client = pairing.client else { return }
            await model.save(using: client, address: pairing.baseURLText)
            if model.pending == nil, model.hasProfile {
                session.synchronizeOwnVoice()
                dismiss()
            }
        }
        .task(id: deleteAttempt) {
            guard deleteAttempt > 0, let client = pairing.client else { return }
            await model.remove(using: client)
        }
        .task(id: refreshAttempt) {
            if let client = pairing.client {
                await model.refresh(using: client)
                session.synchronizeOwnVoice()
            }
        }
        .onChange(of: model.audio.elapsed) { _, elapsed in if elapsed >= 115, recording { model.finish() } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { model.suspend() } }
        .onDisappear { model.suspend() }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("Make your voice known", detail: "A short sample helps Memina tell your voice apart in conversations")
            HStack(alignment: .top, spacing: 12) {
                MeminaPieceIcon("microphone", size: 22).foregroundStyle(MeminaPieceTheme.ice)
                VStack(alignment: .leading, spacing: 5) {
                    Text("About 30 seconds").meminaText(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 4)
        }.accessibilityIdentifier("own-voice-intro")
    }

    private var savedProfile: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Your voice, saved", detail: "Used to help identify your voice in new conversations")
            VStack(spacing: 0) {
                detailRow("Voice samples", value: "\(model.sampleCount)")
                detailRow("Speech captured", value: String(memina: "\(Int(model.speechSeconds.rounded())) sec"))
                if let date = model.record.updatedAt {
                    detailRow("Last saved", value: date.formatted(.dateTime.day().month(.abbreviated).locale(PersonMetricFormat.locale)))
                }
            }
            if model.playableSample != nil { listenButton }
            if pairing.isConfigured {
                HStack(spacing: 20) {
                    Button(model.isChecking ? "Checking" : "Check status") { refreshAttempt += 1 }
                        .buttonStyle(MDSActionStyle(role: .quiet)).disabled(model.isBusy || model.isChecking)
                    Spacer(minLength: 0)
                    MDSIconButton(icon: "trash", label: "Delete voice profile") { confirmsDelete = true }
                        .accessibilityIdentifier("own-voice-delete")
                        .disabled(model.isBusy)
                }.meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
            }
        }
    }

    private func captureStage(minHeight: CGFloat) -> some View {
        let ribbonHeight: CGFloat = typeSize.isAccessibilitySize ? 180 : 260
        let height = max(minHeight, introductionHeight + ribbonHeight + 48)
        let ribbonTop = max((height - ribbonHeight) / 2, introductionHeight + 24)
        let transition: Animation = .easeOut(duration: 0.22)
        return ZStack(alignment: .top) {
            // Keep the introduction's layout slot while fading it. The ribbon
            // retains one renderer and one position across the start transition.
            introduction
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { introductionHeight = $0 }
                .opacity(captureActive ? 0 : 1)
                .offset(y: captureActive && !reduceMotion && !appReduceMotion ? -8 : 0)
                .accessibilityHidden(captureActive)
                .animation(transition, value: captureActive)
            VStack(spacing: 12) {
                Text(TalkVoicesContent.timestamp(model.audio.elapsed))
                    .meminaText(.metric).monospacedDigit()
                Text(capturePaused ? "Paused" : "Recording")
                    .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
            }
            .frame(maxWidth: .infinity)
            .opacity(captureActive ? 1 : 0)
            .accessibilityHidden(!captureActive)
            .animation(transition, value: captureActive)
            MeminaVoiceRibbon(seed: session.account.profile.avatar.seed,
                              level: ribbonPreview && captureActive ? ribbonPreviewLevel : recording ? max(model.audio.level, model.audio.peakLevel * 0.8) : 0,
                              recording: captureActive && !capturePaused)
                .frame(height: ribbonHeight)
                .padding(.horizontal, -24)
                .padding(.top, ribbonTop)
                .accessibilityIdentifier("own-voice-ribbon")
        }
        .frame(height: max(height, ribbonTop + ribbonHeight + 24), alignment: .top)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("own-voice-capture-stage")
    }

    private var ribbonPreview: Bool {
        #if DEBUG
        launchOptions.contains(.ownVoiceRibbon)
        #else
        false
        #endif
    }

    private var ribbonPreviewLevel: Double {
        #if DEBUG
        if let value = launchOptions.number(after: .silkLevel), value.isFinite { return min(1, max(0, value)) }
        #endif
        return 0.55
    }

    private var review: some View {
        VStack(spacing: 22) {
            Text("Sample ready").meminaText(.section)
                .accessibilityValue(TalkVoicesContent.timestamp(model.pending?.sample.duration ?? 0))
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if canDiscard {
                    Button { confirmsDiscard = true } label: {
                        Text("Record again")
                            .fixedSize(horizontal: false, vertical: true)
                    }.buttonStyle(MDSActionStyle(role: .secondary, expands: true))
                        .accessibilityIdentifier("own-voice-retake")
                }
                primary(model.pending?.attemptedUpload == true && model.pending?.failed == false ? "Continue" : "Send", icon: "arrow-up") {
                    if pairing.isConfigured { saveAttempt += 1 }
                    else { model.errorMessage = String(memina: "Connect to the server in Settings → Connections to send your sample") }
                }.disabled(model.isBusy)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var processing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.processingTitle).meminaText(.section)
        }
    }

    private var listenButton: some View {
        Button {
            if let sample = model.playableSample { model.player.toggle(filename: sample.filename) }
        } label: {
            HStack(spacing: 14) {
                MeminaPieceIcon(model.player.isPlaying ? "player-pause" : "player-play", size: 21)
                    .frame(width: 48, height: 48).background(MeminaPieceTheme.ice, in: Circle())
                    .foregroundStyle(MeminaPieceTheme.ink)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.player.isPlaying ? "Pause sample" : "Listen to your sample").meminaText(.button)
                    GeometryReader { geometry in
                        Capsule().fill(MeminaPieceTheme.control)
                            .overlay(alignment: .leading) {
                                Capsule().fill(T3LoginTheme.primary).frame(width: geometry.size.width * model.player.progress)
                            }
                    }.frame(height: 5).accessibilityHidden(true)
                }
            }.padding(16).meminaPanel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.player.isPlaying ? "Pause sample" : "Listen to your sample")
        .accessibilityIdentifier("own-voice-listen")
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if let issue {
                Text(Copy.clean(issue)).meminaText(.secondary)
                    .foregroundStyle(MeminaPieceTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("own-voice-error")
            }
            if captureActive {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Button(capturePaused ? "Resume" : "Pause", action: toggleCapturePause)
                        .buttonStyle(MDSActionStyle(role: .quiet)).frame(minWidth: 76)
                    primary("Finish sample", icon: "check", action: finishCapture)
                }
            } else if model.activity == .saving {
                primary("Check later", icon: "arrow-left") { dismiss() }
            } else if model.record.deletion != nil {
                primary(model.isBusy ? "Deleting voice" : "Retry deletion", icon: "trash") {
                    deleteAttempt += 1
                }.disabled(model.isBusy || pairing.client == nil)
            } else if !reviewing {
                primary(primaryTitle, icon: "microphone") {
                    settingUp = true; startAttempt += 1
                }.disabled(model.isBusy || model.audio.isStarting)
            }
        }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 12)
            .background(MeminaPieceTheme.background)
    }

    private var primaryTitle: LocalizedStringResource {
        if model.audio.isStarting { return "Opening microphone" }
        return model.hasProfile && !settingUp ? "Add a voice sample" : "Start recording"
    }

    private func toggleCapturePause() {
        #if DEBUG
        if ribbonPreview { previewPaused.toggle(); return }
        #endif
        if model.audio.state == .paused { model.audio.resume() } else { model.audio.pause() }
    }

    private func finishCapture() {
        #if DEBUG
        if ribbonPreview { previewPaused = false; settingUp = false; return }
        #endif
        model.finish()
    }
    private func primary(_ title: LocalizedStringResource, icon: String, action: @escaping () -> Void) -> some View {
        MDSButton(title: String(memina: title), icon: icon, expands: true, action: action)
            .accessibilityIdentifier("own-voice-primary")
    }
    private func heading(_ title: LocalizedStringResource, detail: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(memina: title).meminaText(.screenTitle)
            Text(memina: detail).meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func detailRow(_ title: LocalizedStringResource, value: String) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(memina: title).foregroundStyle(MeminaPieceTheme.muted)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value)
        }.meminaText(.secondary).padding(.vertical, 10)
            .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}
