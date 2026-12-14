import SwiftUI

/// The same expanding message field serves the Mi chat and contextual questions.
struct MeminaMiComposer: View {
    enum Context {
        case chat, question, person

        var questionIdentifier: String? {
            switch self {
            case .chat: nil
            case .question: "talk-question"
            case .person: "person-question"
            }
        }
    }
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let prompt: String
    let context: Context
    let voice: MeminaAgentVoiceCapture
    let microphoneBusy: Bool
    let tooLong: Bool
    let canSend: Bool
    var isResponding = false
    let startDictation: () -> Void
    let submit: () -> Void

    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var ripples = MeminaGlyphRipples()
    private var expanded: Bool {
        isResponding || (!voice.isActive && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    private var sendEnabled: Bool { isResponding || canSend }
    private var shape: RoundedRectangle { .init(cornerRadius: 22, style: .circular) }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            field
                .padding(.leading, 14)
                .padding(.trailing, expanded ? 44 : 14)
                .frame(maxWidth: .infinity)
                .background {
                    MeminaQuestionGlass()
                    if voice.isActive && !reduceMotion {
                        MeminaGlyphSurface(ripples: ripples, ambient: false)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    Group {
                        if tooLong {
                            shape.strokeBorder(T3LoginTheme.error)
                        } else if context != .chat && focus.wrappedValue {
                            MeminaHomeNoticeRim(shape: shape, finish: .blue).opacity(0.86)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .overlay(alignment: .bottomTrailing) {
                    if expanded {
                        sendControl.transition(reduceMotion ? .identity : .scale(scale: 0.65).combined(with: .opacity))
                    }
                }
                .clipShape(shape)
                .geometryGroup()
                .padding(.trailing, expanded ? 0 : 46)

            if !expanded {
                microphoneButton
                    .transition(reduceMotion ? .identity : .offset(x: 48).combined(with: .opacity))
            }
        }
        .clipped()
        .animation(reduceMotion ? nil : .timingCurve(0.37, 0.20, 0.18, 1, duration: 0.33), value: expanded)
        .task(id: voice.phase == .listening && !reduceMotion) {
            guard voice.phase == .listening && !reduceMotion else { ripples.quiet(); return }
            while !Task.isCancelled {
                ripples.listen(voice.level)
                do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
            }
        }
    }

    private var field: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(T3LoginTheme.muted), axis: .vertical)
            .textFieldStyle(.plain)
            .foregroundStyle(voice.isActive ? Color.clear : T3LoginTheme.text)
            .focused(focus)
            .disabled(voice.isActive)
            .overlay(alignment: .leading) {
                if voice.isActive {
                    MeminaDictationEcho(text: text)
                        .foregroundStyle(T3LoginTheme.text)
                        .allowsHitTesting(false)
                }
            }
            .meminaText(.secondary)
            .lineLimit(1...3)
            .tint(T3LoginTheme.link)
            .padding(.vertical, 5)
            .frame(minHeight: 44)
            .accessibilityLabel(context == .chat ? String(memina: "Message to Mi") : prompt)
            .accessibilityIdentifier(context.questionIdentifier.map { "\($0)-field" } ?? "chat-draft")
    }

    private func dictate() {
        switch voice.phase {
        case .listening: voice.finish()
        case .paused: voice.resume()
        case .idle, .failed:
            focus.wrappedValue = false
            startDictation()
        case .processing: break
        }
    }

    private var microphoneButton: some View {
        Button(action: dictate) {
            Group {
                if voice.isActive && voice.phase != .paused {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(T3LoginTheme.primary, in: .circle)
                        .accessibilityHidden(true)
                } else {
                    T3ChatIcon("mic", size: 20, scales: false)
                        .foregroundStyle(voice.isActive ? T3LoginTheme.link : T3LoginTheme.text)
                        .frame(width: 40, height: 40)
                        .background { MeminaQuestionGlass() }
                }
            }
            .frame(width: 40, height: 40)
            .onGeometryChange(for: CGPoint.self) {
                let frame = $0.frame(in: .global)
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { ripples.voiceOrigin = $0 }
            .frame(width: 44, height: 44, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .disabled(voice.isStarting || voice.phase == .processing || (!voice.isActive && microphoneBusy))
        .accessibilityLabel(microphoneLabel)
        .accessibilityValue(voice.composerStatus)
        .accessibilityHint(microphoneHint)
        .accessibilityIdentifier(microphoneID)
    }

    private var microphoneID: String {
        if let identifier = context.questionIdentifier { return "\(identifier)-mic" }
        return voice.phase == .listening || voice.phase == .processing ? "chat-finish-voice" : "chat-record-voice"
    }

    @ViewBuilder private var sendControl: some View {
        if context == .chat && !isResponding {
            sendButton.contextMenu {
                Button(action: dictate) {
                    Label(String(memina: "Dictate message"), systemImage: "mic")
                }
                .disabled(microphoneBusy)
                .accessibilityIdentifier("chat-dictate-into-draft")
            }
        } else {
            sendButton
        }
    }

    private var sendButton: some View {
        Button(action: submit) {
            ZStack {
                if isResponding {
                    Circle().fill(Color(hex: 0xE43B45))
                    RoundedRectangle(cornerRadius: 1.5, style: .circular)
                        .fill(.white)
                        .frame(width: 8, height: 8)
                } else {
                    Circle().fill(sendEnabled ? T3LoginTheme.primary : T3LoginTheme.control)
                    T3ChatArrow()
                        .foregroundStyle(sendEnabled ? Color.white : T3LoginTheme.muted)
                }
            }
            .frame(width: 32, height: 32)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .disabled(!sendEnabled)
        .accessibilityLabel(isResponding ? Text(memina: "Stop response") : Text(memina: "Send message"))
        .accessibilityIdentifier(context.questionIdentifier.map { "\($0)-send" } ?? (isResponding ? "chat-stop" : "chat-send"))
    }

    private var microphoneLabel: String {
        if voice.isStarting { return String(memina: "Microphone access") }
        return switch voice.phase {
        case .listening: String(memina: "Finish dictation")
        case .paused: String(memina: "Resume dictation")
        case .processing: String(memina: "Finishing dictation")
        case .idle, .failed: String(memina: "Dictate message")
        }
    }

    private var microphoneHint: String {
        if voice.isStarting || voice.phase == .processing { return String(memina: "The captured text remains in the message field") }
        if voice.phase == .listening { return String(memina: "Text appears in the message field. Tap again to finish") }
        if voice.phase == .paused { return String(memina: "Continue dictating into the message field") }
        return String(memina: "Dictate into the message field, then review and send")
    }
}

extension MeminaAgentVoiceCapture {
    var composerStatus: String {
        if isStarting { return String(memina: "Waiting for microphone access") }
        return switch phase {
        case .listening: String(memina: "Listening")
        case .paused: String(memina: "Paused")
        case .processing: String(memina: "Waiting for the final transcript")
        case .failed: String(memina: "Voice input unavailable")
        case .idle: ""
        }
    }
}

/// The translucent wash sits above the refractive material so it shades the whole field.
private struct MeminaQuestionGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .circular)
        ZStack {
            if reduceTransparency {
                shape.fill(Color(hex: 0x242223))
            } else {
                Color.clear.glassEffect(.clear.interactive(!reduceMotion), in: shape)
                shape.fill(Color(hex: 0x2F2B2C).opacity(0.60))
            }
            shape.fill(.linearGradient(
                stops: [.init(color: .white.opacity(0.082), location: 0),
                        .init(color: Color(hex: 0xA48A8F).opacity(0.042), location: 0.14),
                        .init(color: .clear, location: 0.53),
                        .init(color: .white.opacity(0.015), location: 0.87),
                        .init(color: .white.opacity(0.073), location: 1)],
                startPoint: .top, endPoint: .bottom
            ))
            shape.strokeBorder(.linearGradient(colors: [.white.opacity(0.028), .clear, .white.opacity(0.025)],
                                               startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
