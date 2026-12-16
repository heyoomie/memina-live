#if DEBUG
import SwiftUI

/// Preview the response stages without sending a request.
struct MeminaAgentComponentStudies: View {
    @State private var stage: MeminaAgentWaitingStage = .scanning
    @Environment(\.meminaLaunchOptions) private var launchOptions

    var body: some View {
        if launchOptions.contains(.agentMotionPreview) {
            MeminaAgentMotionStudy()
                .environment(\.meminaPieceReduceMotion, launchOptions.contains(.agentMotionStill))
        } else {
            stageStudies
        }
    }

    private var stageStudies: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Response stages").font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text)
                HStack(spacing: 8) {
                    ForEach([MeminaAgentWaitingStage.scanning, .building, .refining], id: \.self) { item in
                        Button { stage = item } label: {
                            Text(item.rawValue.capitalized).font(MeminaPieceFont.caption)
                                .foregroundStyle(stage == item ? MeminaPieceTheme.ink : MeminaPieceTheme.text)
                                .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 4)
                                .background(stage == item ? MeminaAppearance.accent : MeminaPieceTheme.control,
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }.buttonStyle(MeminaButtonGestureFeedbackStyle()).accessibilityIdentifier("agent-study-stage-" + item.rawValue)
                            .accessibilityAddTraits(stage == item ? .isSelected : [])
                    }
                }
                MeminaAgentWaitingIndicator(stage: stage).padding(.vertical, 12)
            }.padding(24)
        }.background(MeminaPieceTheme.background).preferredColorScheme(.dark)
    }
}

/// A single native canvas for recording both repaired renderers in motion.
/// It uses isolated input and does not start a request, microphone, or server operation.
private struct MeminaAgentMotionStudy: View {
    @State private var voice = MeminaAgentVoiceCapture(input: MeminaAgentVoiceFixture())
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            Text("Can you summarize my day?")
                .font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text)
            MeminaAgentWaitingIndicator(stage: .waiting)
            Spacer(minLength: 36)
            MeminaAgentVoiceIndicator(phase: voice.phase, level: voice.level, waveform: voice.waveform)
                .frame(maxWidth: .infinity)
            Button {
                if voice.phase == .paused { voice.resume() } else { voice.pause() }
            } label: {
                Text(voice.phase == .paused ? "Resume" : "Pause")
                    .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.text)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(MeminaButtonGestureFeedbackStyle()).accessibilityIdentifier("agent-motion-pause")
            Spacer(minLength: 36)
        }.padding(28).background(MeminaPieceTheme.background)
            .task { await voice.start() }
            .onDisappear { voice.cancel() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { voice.pause() }
            }
    }
}

#Preview("Agent component studies") { MeminaAgentComponentStudies() }

private struct MeminaAgentInlineActionsPreview: View {
    @State private var selection: MeminaAgentInlineActions.Selection? = .draft
    @State private var confirmation = MeminaChatModel.Confirmation.pending
    let response = PersonalAgentResponse(
        clientRequestID: UUID(), mode: "draft",
        message: "The release checklist is the next thing to prepare. Review it before adding it to your plans.",
        claims: nil,
        sources: [.init(talkID: UUID(), talkTitle: "Release review", talkStartedAt: "2026-10-08T09:00:00Z",
                        lineID: UUID(), quote: "I will prepare the release checklist", speakerName: nil, identityStatus: "unknown")],
        plans: nil, metrics: [],
        draft: .init(operation: "create_task", planID: nil, expectedVersion: nil, title: "Prepare the release checklist",
                     date: nil, personIDs: [], notes: "Review the checklist before the next release"),
        confirmationRequired: true, usage: nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(response.message).meminaText(.body).foregroundStyle(T3LoginTheme.text)
            MeminaAgentInlineActions(response: response, confirmation: confirmation, isPreview: true,
                                     selection: $selection, sources: MeminaChatResource.catalog(response: response, people: []),
                                     onConfirm: { confirmation = .saved })
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(T3LoginTheme.background)
        .preferredColorScheme(.dark)
    }
}

#Preview("Agent inline actions") { MeminaAgentInlineActionsPreview() }
#endif
