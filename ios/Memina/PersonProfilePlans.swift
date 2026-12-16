import SwiftUI

struct PersonProfilePlans: View {
    let personID: UUID
    let talks: [ProfileTalk]
    let store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.calendar) private var calendar
    @Environment(\.displayScale) private var displayScale
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Binding var selectedDraft: MeminaMeetingConversationSource?
    @State private var confirmationExpanded = false

    var body: some View {
        let plans = PersonPlanIndex(store.profilePlans, includesDrafts: true).plans(for: personID, talks: talks)
        let drafts = MeminaHomeDraft.load(from: store, plans: plans, conversations: talks)
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date, calendar: calendar)
            let meeting = plans.first { plan in
                plan.isConfirmed && plan.kind == .meeting && (plan.date ?? .distantPast) >= now
            }
            let task = plans.first(where: \.isPendingTask)

            VStack(alignment: .leading, spacing: 12) {
                if let next = meeting ?? task {
                    MeminaHomeSectionTitle(text: Text(memina: "Next up"))
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("profile-next-up")
                    if let task, meeting != nil {
                        NavigationLink {
                            ProfilePlanDetailView(store: store, planID: task.id)
                        } label: {
                            row(title: task.title, kind: .task, task: task, now: now)
                        }
                        .buttonStyle(T3HomeControlStyle.disclosure)
                        .accessibilityIdentifier("profile-next-task")
                    }
                    nextCard(next, now: now)
                }
                if !drafts.isEmpty { confirmationSection(drafts) }
            }
            .padding(.bottom, meeting != nil || task != nil || !drafts.isEmpty ? 16 : 0)
        }

    }

    private func nextCard(_ plan: ProfilePlan, now: Date) -> some View {
        let participants = plan.personIDs.compactMap { store.person($0) }
        let talk = store.profileTalks.first { $0.id == plan.sourceTalkID }
        let requester = plan.kind == .task ? MeminaPendingTasks.requester(for: plan, in: store) : nil
        let owner = requester == nil ? ownerOfPromise(plan, in: talk) : nil
        let summary = talk.map { MeminaTalkContent(talk: $0).summaryForPlanCard(plan) }
            ?? plan.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let importance = store.importanceIndex(at: now).score(talkID: plan.sourceTalkID, resultID: plan.id,
                                                             scheduledAt: plan.date)?.tenths
            ?? plan.ratedTaskImportanceTenths

        return PersonNextPlanCard(plan: plan, participants: participants, requester: requester, owner: owner,
                                  summary: summary.isEmpty ? nil : summary,
                                  importance: importance, now: now) {
            ProfilePlanDetailView(store: store, planID: plan.id)
        }
    }

    private func ownerOfPromise(_ plan: ProfilePlan, in talk: ProfileTalk?) -> AccountProfile? {
        guard plan.kind == .task, plan.requestedByPersonID == nil, let talk,
              let task = MeminaTalkContent(talk: talk).analysis?.tasks?.first(where: { $0.id == plan.id }),
              task.conversationStatus == "promised", !task.currentEvidence.isEmpty,
              task.currentEvidence.allSatisfy({ evidence in
                  talk.transcript.contains { line in
                      line.id == evidence.segmentID && line.voiceID == nil && line.confirmedPersonID == nil
                          && line.identityStatus != "candidate" && line.needsReview != true
                          && !TalkVoicesContent.isUnresolvedOverlap(line)
                  }
              }) else { return nil }
        return session.account.profile
    }

    private func confirmationSection(_ drafts: [MeminaHomeDraft]) -> some View {
        let title = String(memina: LocalizedStringResource("Needs confirmation", table: "Talks"))
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(reduceMotion ? nil : T3HomeMotion.transition) { confirmationExpanded.toggle() }
            } label: {
                MeminaLibraryGroupHeading(title: Text(verbatim: title), count: drafts.count, expanded: confirmationExpanded)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(Text(verbatim: "\(title), \(drafts.count.formatted())"))
            .accessibilityValue(Text(memina: confirmationExpanded ? "Expanded" : "Collapsed"))
            .accessibilityIdentifier("profile-needs-confirmation")

            if confirmationExpanded {
                confirmationRows(drafts)
                    .transition(.opacity)
            }
        }
    }

    private func confirmationRows(_ drafts: [MeminaHomeDraft]) -> some View {
        LazyVStack(spacing: 0) {
            MeminaPagedRows(drafts, pageSize: 8, identifier: "profile-confirmation-more") { draft in
                let schedule = draft.kind == .task || draft.hasKnownDate ? draft.schedule : nil
                if draft.id != drafts.first?.id {
                    Rectangle().fill(MeminaT3.border).frame(height: 1 / displayScale)
                        .padding(.horizontal, 12).accessibilityHidden(true)
                }
                Button {
                    let talk = store.profileTalks.first { $0.id == draft.talkID }
                    selectedDraft = .forDraft(draft, in: talk, store: store)
                } label: {
                    row(title: draft.title, kind: draft.kind, detail: schedule)
                }
                .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.control))
                .accessibilityLabel(Text(verbatim: draft.title))
                .accessibilityValue(Text(verbatim: schedule.map { "\(draft.kind.title), \($0)" } ?? draft.kind.title))
                .accessibilityIdentifier("profile-confirmation-plan-\(draft.id)")
            }
        }
    }

    private func row(title: String, kind: ProfilePlanKind, detail: String? = nil,
                     task: ProfilePlan? = nil, now: Date = .now) -> some View {
        HStack(spacing: 12) {
            MeminaTalkResultIcon(kind: kind == .meeting ? .meeting : .task, role: .planTitle)
                .foregroundStyle(MeminaT3.muted)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).meminaText(.planTitle).meminaBalancedLines()
                if let task {
                    MeminaTaskDueLabel(task: task, now: now)
                } else if let detail {
                    HStack(spacing: 5) {
                        if kind == .task { T3LoginIcon(name: "clock", size: 12).accessibilityHidden(true) }
                        Text(verbatim: detail).meminaText(.caption)
                    }
                    .foregroundStyle(MeminaT3.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            T3LoginIcon(name: "chevron-right", size: 14)
                .foregroundStyle(MeminaT3.muted)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}
