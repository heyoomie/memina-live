#if DEBUG
import SwiftUI

/// The gallery owns navigation. The samples use the same views and closed swipe surfaces as the app.
struct MeminaCardPreview: View {
    let example: MeminaCardExample
    let samples: MeminaCardSamples

    var body: some View {
        switch example {
        case .conversation:
            conversation(samples.talk, new: true)
        case .saved:
            conversation(samples.saved)
        case .analysis:
            VStack(spacing: 6) {
                conversation(samples.unanalyzed)
                conversation(samples.waiting)
                conversation(samples.failed)
            }
            .environment(\.meminaPieceReduceMotion, true)
        case .participants:
            participants
        case .results:
            results
        case .decisions:
            MeminaTalkOverviewResultSection(kind: .decision, items: samples.decisions) { decision in
                MeminaDecisionCard(decision: decision, score: decision.needsReview ? nil : 85, inConversation: true)
            }
        case .latest:
            VStack(spacing: MeminaHomeSectionLayout.spacing) {
                ForEach([samples.waiting, samples.talk, samples.saved]) { talk in
                    MeminaHomeLatestTalkRow(talk: talk, people: samples.store.people, owner: samples.session.account.profile,
                        badgeWidth: 68, unviewed: talk.id == samples.talk.id, menuOpen: false, open: {}, showActions: { _ in })
                }
            }
        case .tasks:
            VStack(spacing: 8) {
                ForEach(samples.tasks) { task in
                    MeminaTaskCard(task: task, store: samples.store, actions: task.isDone ? nil : samples.taskActions,
                                   now: samples.now, preview: {})
                }
            }
        case .drafts:
            VStack(spacing: 8) {
                ForEach([samples.task, samples.meeting]) { plan in
                    MeminaHomeDraftCard(draft: .storedPlan(plan, in: samples.talk), showsActions: true,
                        actionsAnimation: nil, preview: {}, openSource: {}, accept: {}, decline: {}, remind: { _ in })
                }
            }
        case .meeting:
            meetingDay(.home)
        case .schedule:
            meetingDay(.expandedPreview)
        case .meetingList:
            meetingDay(.cardsPreview)
        case .decision:
            ForEach(samples.decisions.filter { !$0.needsReview }) { decision in
                MeminaDecisionLink(decision: decision, store: samples.store, score: 85, previewSource: { _ in })
            }
        case .notices:
            VStack(spacing: 6) {
                ForEach(samples.notices) { notice in
                    MeminaHomeNoticeCard(notice: notice, open: {}, dismiss: {})
                        // The Home deck normally proposes the intrinsic height of its front card.
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .contact:
            person(samples.maya, plans: [])
        case .ongoing:
            person(samples.alex, plans: [samples.task] + samples.meetings)
        case .newVoice:
            NewVoiceCard(voice: samples.voice, talkCount: 2, sourceTitle: samples.saved.title, open: {})
        case .nextTask:
            nextPlan(samples.task)
        case .nextMeeting:
            nextPlan(samples.meeting)
        case .profileTalk:
            MeminaTalkCard(talk: samples.saved, people: samples.store.people, open: {}, showsDate: true)
                .meminaPanel(radius: MeminaMobileCorners.largeContainer, fill: MeminaT3.control)
        }
    }

    private func conversation(_ talk: ProfileTalk, new: Bool = false) -> some View {
        MeminaSwipeActionRow(background: MeminaT3.control, style: .t3LibraryCard) {
            MeminaTalkCard(talk: talk, people: samples.store.people, unviewed: new)
        }
    }

    private var participants: some View {
        let talk = samples.saved
        let content = TalkVoicesContent(talk: talk, people: samples.store.people,
                                        owner: samples.session.account.profile, includePortraits: false)
        return VStack(spacing: 0) {
            ForEach(content.voices) { voice in
                MeminaTalkParticipantCard(voice: voice,
                    stats: MeminaTalkParticipantStats(voice: voice, lines: content.lines, duration: talk.duration),
                    openSettings: { _ in })
            }
        }
    }

    private var results: some View {
        let groups = MeminaTalkResultGroup.planGroups(for: samples.talk, plans: [samples.task, samples.meeting])
        return VStack(spacing: 20) {
            ForEach(groups) { group in
                MeminaTalkOverviewResultSection(kind: group.kind, items: group.items) { item in
                    MeminaTalkOverviewPlanCard(item: item, kind: group.kind, store: samples.store)
                }
            }
        }
    }

    private func meetingDay(_ layout: MeminaMeetingDay.Layout) -> some View {
        MeminaMeetingDay(entries: MeminaAgendaEntry.schedule(plans: samples.meetings, connection: nil, now: samples.now),
            hasLaterMeetings: false, plans: Dictionary(uniqueKeysWithValues: samples.meetings.map { ($0.id, $0) }),
            store: samples.store, now: samples.now, reminders: samples.reminders, scope: .preview, layout: layout,
            previewSource: { _ in })
    }

    private func person(_ person: PersonProfile, plans: [ProfilePlan]) -> some View {
        MeminaSwipeActionRow(background: MeminaT3.control, style: .t3LibraryCard) {
            PersonCard(person: person, totalTalks: 12, lastTalkAt: samples.talk.startedAt, plans: plans)
        }
    }

    private func nextPlan(_ plan: ProfilePlan) -> some View {
        let score = samples.store.importanceIndex(at: samples.now)
            .score(talkID: plan.sourceTalkID, resultID: plan.id, scheduledAt: plan.date)
        return PersonNextPlanCard(plan: plan, participants: plan.personIDs.compactMap { samples.store.person($0) },
            requester: MeminaPendingTasks.requester(for: plan, in: samples.store), owner: nil,
            summary: plan.notes, importance: score?.tenths ?? plan.ratedTaskImportanceTenths, now: samples.now) { EmptyView() }
    }
}
#endif
