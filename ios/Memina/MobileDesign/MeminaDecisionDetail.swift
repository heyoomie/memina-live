import SwiftUI

struct MeminaDecisionDetail: View {
    let id: MeminaDecision.ID
    let store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var source: MeminaMeetingConversationSource?
    @State private var editing: MeminaDecision?
    @State private var draft = ""
    @State private var issue: String?
    @FocusState private var titleFocused: Bool

    var body: some View {
        MeminaSubpage(title: String(memina: "Decision")) {
            if let talk = store.profileTalks.first(where: { $0.id == id.talkID }),
               let decision = MeminaDecisions.items(in: talk).first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if decision.needsReview {
                            Text("Needs clarification")
                                .meminaText(.counter)
                                .foregroundStyle(T3LoginTheme.muted)
                        }
                        if editing != nil {
                            TextField(String(memina: "Decision"), text: $draft, axis: .vertical)
                                .meminaText(.body)
                                .focused($titleFocused)
                                .padding(12).meminaPanel()
                                .accessibilityIdentifier("decision-title-field")
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                MeminaDecisionTopic(decision: decision)
                                Text(decision.title)
                                    .meminaText(.screenTitle)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityIdentifier("decision-title")
                            }
                        }
                        evidence(decision, in: talk)
                        actions(for: decision)
                        if let issue {
                            Text(issue).meminaText(.secondary)
                                .foregroundStyle(T3LoginTheme.muted)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            } else {
                MeminaEmptyCard(title: Text(memina: "No source available for this decision"))
                    .padding(16)
            }
        }
        .fullScreenCover(item: $source) { source in
            MeminaMeetingConversationSheet(source: source, store: store, owner: session.account.profile)
                .transaction { $0.disablesAnimations = false }
        }
        .transaction(value: source?.id) { transaction in
            transaction.disablesAnimations = true
            transaction.animation = nil
        }
    }

    private func evidence(_ decision: MeminaDecision, in talk: ProfileTalk) -> some View {
        let voices = TalkVoicesContent(talk: talk, people: store.people, owner: session.account.profile, includePortraits: false)
        let voice = talk.transcript.first { $0.id == decision.anchor.lineID }.flatMap { voices.voice(for: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                T3LoginIcon(name: "message-circle", size: 16)
                Text("Source").meminaText(.badge)
            }
            .foregroundStyle(T3LoginTheme.muted)
            .accessibilityAddTraits(.isHeader)
            Text(decision.anchor.quote)
                .meminaText(.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("decision-quote")
            if let voice, voice.kind != .unknown, !voice.suggested {
                Text(voice.name).meminaText(.caption)
                    .foregroundStyle(T3LoginTheme.muted)
            }
            Button { source = .init(talk: talk, kind: .decision(decision)) } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(decision.talkTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(TalkVoicesContent.timestamp(decision.offset)).monospacedDigit()
                        T3LoginIcon(name: "arrow-up-right", size: 14)
                            .accessibilityHidden(true)
                    }
                }
                .meminaText(.navigation)
                .foregroundStyle(T3LoginTheme.link)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityHint(Text("Open conversation"))
            .accessibilityIdentifier("decision-source")
        }
        .padding(14)
        .meminaPanel()
    }

    @ViewBuilder
    private func actions(for decision: MeminaDecision) -> some View {
        if let editing {
            let saveTitle = editing.needsReview
                ? String(memina: LocalizedStringResource("Save and confirm", table: "HomePlaceholders"))
                : String(memina: "Save")
            action(saveTitle, variant: .primary, id: "decision-save") {
                save(editing, title: draft)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            action(String(memina: "Cancel"), variant: .ghost, id: "decision-cancel") {
                self.editing = nil
                issue = nil
            }
        } else {
            if decision.needsReview {
                action(String(memina: "Confirm"), variant: .primary, id: "decision-confirm") {
                    save(decision, title: decision.title)
                }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    editAction(decision)
                    action(String(memina: "Dismiss"), variant: .ghost, id: "decision-dismiss") {
                        save(decision, title: nil)
                    }
                }
            } else {
                editAction(decision).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func editAction(_ decision: MeminaDecision) -> some View {
        Button {
            draft = decision.title
            editing = decision
            issue = nil
            titleFocused = true
        } label: {
            HStack(spacing: 7) {
                T3LoginIcon(name: "pencil", size: 15).accessibilityHidden(true)
                Text("Edit").meminaText(.button)
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityIdentifier("decision-edit")
    }

    private func action(_ title: String, variant: T3LoginButtonStyle.Variant, id: String,
                        perform: @escaping () -> Void) -> some View {
        Button(title, action: perform)
            .buttonStyle(T3LoginButtonStyle(variant: variant))
            .accessibilityIdentifier(id)
    }

    private func save(_ decision: MeminaDecision, title: String?) {
        guard store.reviewDecision(decision, confirmedTitle: title) else {
            issue = store.errorMessage ?? String(memina: "This result changed or its sources are unavailable")
            return
        }
        titleFocused = false
        editing = nil
        issue = nil
        if title == nil { dismiss() }
    }
}
