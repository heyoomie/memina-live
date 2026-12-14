import SwiftUI

struct MeminaEnrollmentView: View {
    @Bindable var workspace: MeminaLibraryWorkspace
    @Bindable var pairing: LocalServerPairing
    let personID: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var selectedID: UUID?
    @State private var paragraphIndex = 0
    @State private var startAttempt = 0
    @State private var saveAttempt = 0
    @State private var scriptAttempt = 0
    @State private var confirmsRetake = false
    @State private var showsConnection = false
    private var model: VoiceEnrollmentModel { workspace.enrollment }
    private var recording: Bool { model.audio.state != .idle }
    private var person: PersonProfile? { (model.pending?.personID ?? selectedID).flatMap { workspace.store.person($0) } }
    private var position: VoiceCapturePosition {
        model.pending?.capturePosition ?? (person?.id == model.capturePlan?.personID ? model.capturePosition : .nearPhone)
    }
    private var validName: Bool {
        !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && firstName.count + lastName.count + 1 <= 80
    }
    private var status: String {
        if model.isBusy { return model.processingTitle }
        if model.audio.state == .paused { return "Paused" }
        if model.audio.state == .recording { return "Recording" }
        return model.pending == nil ? "Ready" : "Sample saved"
    }
    private var issue: String? { model.errorMessage ?? model.audio.errorMessage ?? model.player.errorMessage ?? workspace.store.errorMessage }

    var body: some View {
        MeminaSubpage(title: model.phase == .complete ? "Voice saved" : "Voice profile", backLabel: "Back to People") {
            ScrollView {
                VStack(spacing: 24) {
                    identity
                    VStack(spacing: 6) {
                            Text(model.phase == .complete ? (model.needsSecondSample ? "First sample saved" : model.capturePlan?.completed == true ? "Both samples saved" : "Voice saved") : position.step)
                                .meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
                            if model.phase != .complete {
                                Text(position.title).meminaText(.section)
                                Text(position.instruction).meminaText(.caption)
                                    .foregroundStyle(MeminaPieceTheme.muted)
                            }
                        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("voice-capture-position")
                    if person != nil {
                        VStack(spacing: 6) {
                            Text(TalkVoicesContent.timestamp(model.elapsed))
                                .meminaText(.metric).monospacedDigit()
                                .accessibilityIdentifier("library-voice-time")
                            Text(model.phase == .complete ? "Saved" : status).meminaText(.secondary)
                                .foregroundStyle(MeminaPieceTheme.muted).multilineTextAlignment(.center)
                                .accessibilityIdentifier("library-voice-state")
                        }
                        if model.phase != .complete {
                            MeminaCaptureWaveform(audio: model.audio).frame(height: 140).padding(.horizontal, -24)
                        }
                    }
                    if model.pending == nil, !model.isBusy, model.phase != .complete { readingText }
                }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
            }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("library-voice-scroll")
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomControls }
        }
        .buttonStyle(MeminaSoftPressStyle())
        .navigationDestination(isPresented: $showsConnection) {
            MeminaSubpage(title: "Server connection") { LocalServerConnectionView(pairing: pairing, showsHeader: false) }
        }
        .overlay {
            if confirmsRetake {
                BandConfirmationOverlay(title: "Replace this sample", message: "Delete this take from your iPhone", confirmTitle: "Delete take", identifier: "library-voice-retake", cancel: { confirmsRetake = false }) {
                    if model.recordAgain() { paragraphIndex = 0 }
                    confirmsRetake = false
                }
            }
        }
        .onAppear {
            _ = model.discardRemovedPerson(in: workspace.store)
            selectedID = model.pending?.personID ?? personID ?? model.resumePersonID
            if let person, model.pending == nil, model.phase != .complete { _ = model.prepareCapture(for: person.id) }
        }
        .task(id: scriptAttempt) { if let client = pairing.client { await model.loadScript(using: client) } }
        .task(id: startAttempt) { if startAttempt > 0, let person { await model.start(person: person) } }
        .task(id: saveAttempt) {
            if saveAttempt > 0, let client = pairing.client {
                await model.save(using: client, serverURL: pairing.baseURLText, store: workspace.store)
                if model.phase == .complete { await workspace.refreshProfiles(using: client) }
            }
        }
        .onChange(of: model.audio.elapsed) { _, seconds in if seconds >= 115, recording { finish() } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { model.suspend() } }
        .onDisappear {
            model.suspend(); startAttempt = 0; saveAttempt = 0
            if model.phase == .complete {
                if model.needsSecondSample { _ = model.continueWithSecondSample() }
                else { _ = model.finishCapturePlan() }
            }
        }
    }

    @ViewBuilder private var identity: some View {
        if let person {
            HStack(alignment: .top, spacing: 12) {
                PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: 44)
                Text(person.fullName).meminaText(.section)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 12) {
                EnrollmentField(title: "First name", text: $firstName).accessibilityIdentifier("library-voice-first")
                EnrollmentField(title: "Last name", text: $lastName).accessibilityIdentifier("library-voice-last")
            }.disabled(model.audio.isStarting || recording || model.isBusy)
        }
    }

    @ViewBuilder private var readingText: some View {
        if let script = model.script, !script.paragraphs.isEmpty {
            let index = min(paragraphIndex, script.paragraphs.count - 1)
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Read aloud").meminaText(.secondary).fixedSize()
                        Spacer(minLength: 8)
                        Text("\(index + 1) / \(script.paragraphs.count)").meminaText(.caption)
                            .foregroundStyle(MeminaPieceTheme.muted).monospacedDigit().fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                    Text("Read aloud").meminaText(.secondary)
                    Text("\(index + 1) / \(script.paragraphs.count)").meminaText(.caption)
                        .foregroundStyle(MeminaPieceTheme.muted).monospacedDigit()
                    }
                }
                Text(script.paragraphs[index]).meminaText(.body)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("library-voice-reading")
                HStack(spacing: 8) {
                    paragraphButton("chevron-left", label: "Previous paragraph", disabled: index == 0) { paragraphIndex = index - 1 }
                    Spacer(minLength: 0)
                    paragraphButton("chevron-right", label: "Next paragraph", disabled: index == script.paragraphs.count - 1) { paragraphIndex = index + 1 }
                }
            }.padding(20).meminaPanel()
        } else {
            VStack(spacing: 8) {
                Text(model.isLoadingScript ? "Loading reading text" : "Connect to the server to load the reading text")
                    .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                if pairing.isConfigured {
                    Button("Load text") { scriptAttempt += 1 }.meminaText(.button).frame(minHeight: 44).disabled(model.isLoadingScript)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 24)
        }
    }

    private func paragraphButton(_ icon: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MeminaPieceIcon(icon, size: 20, scales: false).frame(width: 44, height: 44)
                .background(MeminaPieceTheme.control, in: Circle()).contentShape(Circle())
        }.accessibilityLabel(label).disabled(disabled).opacity(disabled ? 0.3 : 1)
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            if let issue {
                Text(Copy.clean(issue)).meminaText(.caption).foregroundStyle(MeminaPieceTheme.error)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("library-voice-error")
            }
            if model.phase == .complete {
                if model.needsSecondSample {
                    primary("Record at arm’s length", icon: "microphone", identifier: "library-voice-second-sample") {
                        if model.continueWithSecondSample() { paragraphIndex = 0 }
                    }
                    Button("Finish later") { dismiss() }.meminaText(.button).frame(minHeight: 44)
                } else {
                    primary("Done", icon: "check", identifier: "library-voice-done") {
                        if model.finishCapturePlan() { dismiss() }
                    }
                }
            } else if recording {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        primary("Finish", icon: "check", identifier: "library-voice-finish") { finish() }
                        pauseButton
                    }
                } else {
                    HStack(spacing: 12) {
                        pauseButton
                        primary("Finish", icon: "check", identifier: "library-voice-finish") { finish() }
                    }
                }
            } else if !model.isBusy {
                primary(model.pending == nil ? "Record" : "Save voice", icon: "microphone", identifier: "library-voice-primary") {
                    if model.pending != nil {
                        if pairing.isConfigured { saveAttempt += 1 } else { showsConnection = true }
                    } else {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        if person == nil { selectedID = workspace.store.createEnrollmentPerson(firstName: firstName, lastName: lastName)?.id }
                        if let person, model.prepareCapture(for: person.id) { startAttempt += 1 }
                    }
                }.disabled(model.audio.isStarting || (model.pending == nil && (model.script == nil || (person == nil && !validName))))
                if let sample = model.pending {
                    HStack(spacing: 24) {
                        Button(model.player.isPlaying ? "Pause audio" : "Listen") { model.player.toggle(filename: sample.filename) }
                        Button("Record again") { confirmsRetake = true }.accessibilityIdentifier("library-voice-record-again")
                    }.meminaText(.button).frame(minHeight: 44)
                } else if !pairing.isConfigured || issue != nil {
                    Button("Connect to server") { showsConnection = true }.meminaText(.button)
                        .frame(minHeight: 44).accessibilityIdentifier("library-voice-connection")
                }
            }
        }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
            .frame(maxWidth: .infinity).background(MeminaPieceTheme.background)
    }

    private var pauseButton: some View {
        Button {
            if model.audio.state == .paused { model.audio.resume() } else { model.audio.pause() }
        } label: {
            HStack(spacing: 10) {
                MeminaPieceIcon(model.audio.state == .paused ? "player-play" : "player-pause", size: 24, scales: false)
                if dynamicTypeSize.isAccessibilitySize {
                    Text(model.audio.state == .paused ? "Resume" : "Pause").meminaText(.button)
                }
            }.frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 56, minHeight: 44)
        }.buttonStyle(T3LoginButtonStyle(variant: .outline, expands: false)).accessibilityLabel(model.audio.state == .paused ? "Resume" : "Pause")
            .accessibilityIdentifier("library-voice-pause")
    }

    private func primary(_ title: String, icon: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MeminaPieceIcon(icon, size: 22, scales: false)
                Text(title).fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 4)
        }.buttonStyle(T3LoginButtonStyle()).accessibilityIdentifier(identifier)
    }

    private func finish() {
        model.finish()
        if model.pending != nil, pairing.isConfigured { saveAttempt += 1 }
    }
}

/// Name field of the voice profile form, with its visible title above the input.
private struct EnrollmentField: View {
    let title: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).bandFont(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(title).foregroundStyle(Palette.muted))
                .bandFont(.body).foregroundStyle(Palette.ink)
                .textInputAutocapitalization(.words)
                .focused($focused)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control))
        .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(focused ? Palette.accent : Palette.line, lineWidth: focused ? 1.5 : 0.5) }
    }
}
