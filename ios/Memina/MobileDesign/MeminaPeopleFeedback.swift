import SwiftUI

/// One compact feedback surface, regardless of how many reversible changes are pending.
struct MeminaPeopleFeedback: View {
    @Bindable var store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(MeminaGlyphCrumbles.self) private var crumbles: MeminaGlyphCrumbles?
    var bottomInset: CGFloat = 0
    @State private var reverted = false
    private var motion: Animation? { reduceMotion ? nil : MeminaMotion.notice }
    private var transition: AnyTransition { MeminaMotion.noticeTransition(reduced: reduceMotion) }
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        VStack(spacing: 8) {
            // The edit countdown starts once the person editor closes
            if let undo = store.editUndo, let start = undo.startedAt {
                editUndo(undo, start: start)
            } else if reverted {
                HStack(spacing: 10) {
                    MeminaPieceIcon("arrow-left", size: 19).foregroundStyle(MeminaPieceTheme.ice).accessibilityHidden(true)
                    Text("Changes reverted").font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.horizontal, 16).frame(minHeight: 56)
                    .feedbackSurface()
                    .accessibilityIdentifier("person-undo-complete")
                    .transition(transition)
                    .task {
                        do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                        withAnimation(motion) { reverted = false }
                    }
            }
            if !store.pendingActions.isEmpty {
                TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30)) { tick in
                    let actions = store.pendingActions.filter { tick.date < $0.deadline }
                    if let latest = actions.last {
                        let multiple = actions.count > 1
                        let remaining = max(0, (actions.map(\.deadline).min() ?? tick.date).timeIntervalSince(tick.date))
                        layout {
                            HStack(spacing: 10) {
                                MeminaPieceIcon(multiple ? "arrow-left" : latest.icon, size: 19)
                                    .foregroundStyle(!multiple && latest.icon.hasPrefix("heart") ? MeminaLikeStyle.color : MeminaPieceTheme.ice).accessibilityHidden(true)
                                Text(multiple ? String(memina: "\(actions.count) changes") : latest.title)
                                    .font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button {
                                // A restored person's card settles back out of the glyphs.
                                for action in multiple ? actions : [latest] {
                                    if case .deletion(let id) = action.kind { crumbles?.restore(id) }
                                }
                                withAnimation(motion) {
                                    if multiple { _ = store.undoPendingPersonActions() }
                                    else { _ = store.undoPersonAction(latest.id) }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(multiple ? "Undo all" : "Undo")
                                    countdown(remaining, of: PersonActionUndo.duration)
                                }
                            }.buttonStyle(MDSActionStyle(role: .text))
                                .disabled(!multiple && !store.canUndoPersonAction(latest.id, now: tick.date))
                                .accessibilityLabel(multiple ? "Undo all \(actions.count) changes" : "Undo \(latest.title.lowercased()) for \(latest.name)")
                                .accessibilityHint("Each change can be undone for five seconds")
                                .accessibilityIdentifier(multiple ? "person-actions-undo-all" : "person-action-undo-\(latest.personID)")
                        }.padding(.horizontal, 16).padding(.vertical, 6)
                            .feedbackSurface()
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("people-action-feedback")
                    }
                }.transition(transition)
            }
            if let error = store.deletionErrorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Text(Copy.clean(error)).font(MeminaPieceFont.body)
                    Button { store.deletionErrorMessage = nil } label: {
                        MeminaPieceIcon("xmark", size: 17).frame(width: 44, height: 44)
                    }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Dismiss deletion error")
                }.padding(.horizontal, 16).padding(.vertical, 6).meminaPanel(fill: MeminaT3.raised)
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                    .accessibilityIdentifier("person-deletion-error")
            }
        }.foregroundStyle(MeminaPieceTheme.text)
            .padding(.horizontal, 20).padding(.bottom, bottomInset + 12)
            .animation(motion, value: store.pendingActions.isEmpty)
            .animation(motion, value: store.editUndo?.startedAt)
            .onChange(of: store.editUndo?.id) { _, id in if id != nil { reverted = false } }
            .sensoryFeedback(.success, trigger: reverted) { _, now in now }
            .task(id: store.pendingActions.map(\.id)) {
                guard let deadline = store.pendingActions.map(\.deadline).min() else { return }
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
                withAnimation(motion) {
                    _ = store.expirePersonActions { id in await session.deletePerson(id, from: store) }
                }
            }
    }

    private func editUndo(_ undo: PersonEditUndo, start: Date) -> some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30)) { tick in
            let remaining = max(0, PersonEditUndo.duration - tick.date.timeIntervalSince(start))
            layout {
                HStack(spacing: 10) {
                    MeminaPieceIcon("checkmark", size: 19).foregroundStyle(MeminaPieceTheme.ice).accessibilityHidden(true)
                    Text("Changes saved").font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    withAnimation(motion) { if store.revertPersonEdits(undo.id) { reverted = true } }
                } label: {
                    HStack(spacing: 8) {
                        Text("Revert changes")
                        countdown(remaining, of: PersonEditUndo.duration)
                    }
                }.buttonStyle(MDSActionStyle(role: .text))
                    .accessibilityLabel("Revert changes")
                    .accessibilityHint("Available for five seconds after saving")
                    .accessibilityIdentifier("person-undo")
            }.padding(.horizontal, 16).padding(.vertical, 6)
                .feedbackSurface()
                .accessibilityElement(children: .contain)
        }
        .id(undo.id)
        .task(id: undo.id) {
            let remaining = max(0, (undo.expiresAt ?? .now).timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            withAnimation(motion) { store.expireEditUndo(undo.id) }
        }
        .onAppear { UIAccessibility.post(notification: .announcement, argument: String(memina: "Changes saved, Revert changes available for five seconds")) }
        .transition(transition)
    }

    private func countdown(_ remaining: TimeInterval, of duration: TimeInterval) -> some View {
        ZStack {
            Circle().stroke(MeminaPieceTheme.control, lineWidth: 2)
            Circle().trim(from: 0, to: min(1, remaining / duration))
                .stroke(MeminaPieceTheme.ice, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(max(1, Int(remaining.rounded(.up))))")
                .font(MeminaPieceFont.caption).monospacedDigit()
        }.frame(width: 24, height: 24).accessibilityHidden(true)
    }

}

private extension View {
    func feedbackSurface() -> some View {
        meminaPanel(fill: MeminaT3.raised)
            .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }
}
