import SwiftUI

struct MeminaTaskWeek: Identifiable {
    let interval: DateInterval?
    let tasks: [ProfilePlan]
    var id: Date? { interval?.start }
}

enum MeminaPendingTasks {
    static func today(_ plans: [ProfilePlan], now: Date, calendar: Calendar = .current, limit: Int = 2,
                      importance: PlanImportanceIndex? = nil)
        -> (visible: [ProfilePlan], total: Int) {
        let start = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? now
        return plans.lazy.filter { $0.isPendingTask && ($0.date ?? .distantPast) < tomorrow }
            .map { rated($0, importance: importance) }
            .reduce(into: (visible: [], total: 0)) { page, plan in
                page.total += 1
                let index = page.visible.firstIndex { ranksBefore(plan, $0) } ?? page.visible.endIndex
                guard index < limit else { return }
                page.visible.insert(plan, at: index)
                if page.visible.count > limit { page.visible.removeLast() }
            }
    }

    static func all(_ plans: [ProfilePlan], importance: PlanImportanceIndex? = nil) -> [ProfilePlan] {
        plans.lazy.filter(\.isPendingTask).map { rated($0, importance: importance) }.sorted(by: ranksBefore)
    }

    static func weeks(_ plans: [ProfilePlan], calendar: Calendar, importance: PlanImportanceIndex? = nil,
                      completed: Bool = false) -> [MeminaTaskWeek] {
        let tasks = completed
            ? plans.filter { $0.kind == .task && $0.isConfirmed && $0.isDone && $0.dismissedAt == nil }
                .map { rated($0, importance: importance) }.sorted(by: ranksBefore)
            : all(plans, importance: importance)
        let groups = Dictionary(grouping: tasks) { task in
            task.date.flatMap { calendar.dateInterval(of: .weekOfYear, for: $0) }
        }
        return groups.map { MeminaTaskWeek(interval: $0.key, tasks: $0.value) }.sorted { left, right in
            guard let start = left.id else { return false }
            return right.id.map { completed ? start > $0 : start < $0 } ?? true
        }
    }

    static func rated(_ plan: ProfilePlan, importance: PlanImportanceIndex?) -> ProfilePlan {
        guard let score = importance?.score(talkID: plan.sourceTalkID, resultID: plan.id, scheduledAt: plan.date) else { return plan }
        var result = plan
        result.taskImportanceTenths = score.tenths
        return result
    }

    private static func ranksBefore(_ left: ProfilePlan, _ right: ProfilePlan) -> Bool {
        let leftScore = left.ratedTaskImportanceTenths ?? 0
        let rightScore = right.ratedTaskImportanceTenths ?? 0
        if leftScore != rightScore { return leftScore > rightScore }
        return (left.date ?? .distantFuture) < (right.date ?? .distantFuture)
    }

    /// The plans can identify a requester directly. An older plan may use a single verified
    /// person named by the current request's evidence. Participants and assignees are separate roles.
    static func requester(for task: ProfilePlan, in store: PeopleStore) -> PersonProfile? {
        if let id = task.requestedByPersonID { return store.person(id) }
        guard let talk = store.profileTalks.first(where: { $0.id == task.sourceTalkID }),
              let request = MeminaTalkContent(talk: talk).analysis?.tasks?.first(where: { $0.id == task.id }),
              request.conversationStatus == "requested", !request.currentEvidence.isEmpty else { return nil }
        let voices = TalkVoicesContent(talk: talk, people: store.people, includePortraits: false)
        var requesterID: UUID?
        for evidence in request.currentEvidence {
            guard let line = talk.transcript.first(where: { $0.id == evidence.segmentID }),
                  line.needsReview != true,
                  line.confirmedPersonID != nil || line.identityStatus == "confirmed",
                  let voice = voices.voice(for: line), voice.kind == .person,
                  let id = UUID(uuidString: voice.id), requesterID == nil || requesterID == id else { return nil }
            requesterID = id
        }
        return requesterID.flatMap { store.person($0) }
    }
}

struct MeminaHomeTasksSection: View {
    let store: PeopleStore
    let actions: MeminaTaskActions
    let preview: (ProfilePlan) -> Void
    @State private var page = MeminaPageWindow(size: 2)
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.calendar) private var calendar
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date, calendar: calendar)
            let tasks = MeminaPendingTasks.today(store.profilePlans, now: now, calendar: calendar, limit: page.limit,
                                                importance: store.importanceIndex(at: now))
            VStack(alignment: .leading, spacing: 8) {
                heading.meminaHomeArrival(.label)
                if tasks.visible.isEmpty {
                    MeminaHomeEmptyState(title: Text(memina: LocalizedStringResource("No tasks today", table: "HomeTasks")))
                        .accessibilityIdentifier("home-tasks-empty")
                        .meminaHomeArrival(.row, order: 1)
                } else {
                    ForEach(Array(tasks.visible.enumerated()), id: \.element.id) { index, task in
                        MeminaTaskCard(task: task, store: store, actions: actions, now: now, preview: { preview(task) })
                            .meminaHomeArrival(.row, order: index + 1)
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    }
                    MeminaPageFooter(page: page, total: tasks.total, identifier: "home-tasks-load-more",
                                     actionTitle: Text(memina: LocalizedStringResource("Load more tasks", table: "HomeTasks")),
                                     actionAlignment: .top)
                        .meminaHomeArrival(.label, order: 2)
                }
            }
            .padding(.top, 4)
            .foregroundStyle(T3LoginTheme.text)
            .animation(appReduced ? nil : T3HomeMotion.transition, value: tasks.visible.map(\.id))
            .onChange(of: calendar.startOfDay(for: now)) { page.reset(); actions.openID = nil }
        }
        .onChange(of: ObjectIdentifier(store)) { page.reset() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-tasks")
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            MeminaHomeSectionTitle(text: Text(memina: LocalizedStringResource("Today's tasks", table: "HomePlaceholders")))
                .accessibilityIdentifier("home-tasks-heading")
            NavigationLink(value: MeminaHomeSectionRoute.tasks) {
                MeminaHomeSectionAction(title: Text(memina: LocalizedStringResource("All tasks", table: "HomePlaceholders")))
            }
            .buttonStyle(T3HomeControlStyle())
            .frame(height: typeSize.isAccessibilitySize ? nil : MeminaHomeSectionLayout.headerHeight, alignment: .bottom)
            .accessibilityIdentifier("home-tasks-view-all")
            .layoutPriority(1)
        }
        .padding(.horizontal, MeminaHomeSectionLayout.layerInset * 3)
    }
}

struct MeminaTasksPage: View {
    let store: PeopleStore
    let preview: (ProfilePlan) -> Void
    @State private var collapsed: Set<MeminaTaskWeek.ID> = []
    @State private var collapsedHistory: Set<MeminaTaskWeek.ID> = []
    @State private var showsHistory = false
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date, calendar: calendar)
            let importance = store.importanceIndex(at: now)
            let weeks = MeminaPendingTasks.weeks(store.profilePlans, calendar: calendar, importance: importance)
            let history = MeminaPendingTasks.weeks(store.profilePlans, calendar: calendar, importance: importance, completed: true)
            MeminaHomeSectionList(section: .tasks, revealsHistory: showsHistory && !history.isEmpty) {
                if weeks.isEmpty {
                    MeminaHomeEmptyState(title: Text(memina: LocalizedStringResource("No pending tasks", table: "HomeTasks")))
                } else {
                    ForEach(weeks) { week in weekGroup(week, now: now, collapsed: $collapsed) }
                }
                if !history.isEmpty {
                    MeminaHomeHistory(section: .tasks, expanded: $showsHistory) {
                        ForEach(history) { week in weekGroup(week, now: now, collapsed: $collapsedHistory) }
                    }
                }
            }
        }
        .onChange(of: ObjectIdentifier(store)) {
            collapsed.removeAll()
            collapsedHistory.removeAll()
            showsHistory = false
        }
    }

    private func weekGroup(_ week: MeminaTaskWeek, now: Date, collapsed: Binding<Set<MeminaTaskWeek.ID>>) -> some View {
        let id = week.id.map { ProfileCopy.date($0, format: "yyyyMMdd") } ?? "undated"
        let title = weekTitle(week.interval, now: now)
        let expanded = !collapsed.wrappedValue.contains(week.id)
        let state = expanded ? String(memina: "Expanded") : String(memina: "Collapsed")
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                    if expanded { collapsed.wrappedValue.insert(week.id) } else { collapsed.wrappedValue.remove(week.id) }
                }
            } label: {
                MeminaLibraryGroupHeading(title: Text(verbatim: title), count: week.tasks.count, expanded: expanded)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: "\(week.tasks.count.formatted()), \(state)"))
            .accessibilityIdentifier("tasks-toggle-\(id)")

            if expanded {
                LazyVStack(spacing: 6) {
                    MeminaPagedRows(week.tasks, pageSize: 12, resetsOnFirstChange: false, identifier: "tasks-load-more-\(id)") { task in
                        MeminaTaskCard(task: task, store: store, now: now, preview: { preview(task) })
                    }
                }
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasks-week-\(id)")
    }

    private func weekTitle(_ week: DateInterval?, now: Date) -> String {
        guard let week else { return String(memina: "No date") }
        let end = calendar.date(byAdding: .day, value: -1, to: week.end) ?? week.start
        let sameYear = calendar.isDate(week.start, equalTo: now, toGranularity: .year)
            && calendar.isDate(end, equalTo: now, toGranularity: .year)
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateTemplate = sameYear ? "MMMd" : "yMMMd"
        return formatter.string(from: week.start, to: end)
    }
}

struct MeminaTaskCard: View {
    let task: ProfilePlan
    let store: PeopleStore
    var actions: MeminaTaskActions? = nil
    let now: Date
    let preview: () -> Void
    @State private var rowFrame = MeminaTalkFrameBox()

    var body: some View {
        if let actions { swipeCard(actions) } else { card.meminaPanel() }
    }

    private func swipeCard(_ actions: MeminaTaskActions) -> some View {
        @Bindable var actions = actions
        return MeminaSwipeActionRow(id: task.id, trailing: [
            .init(String(memina: "Done"), systemImage: "check", tint: T3LoginTheme.success, filled: true,
                  id: "task-done-\(task.id)") { actions.openID = nil; actions.complete(task, in: store) },
            .init(String(memina: LocalizedStringResource("Move", table: "HomeTasks")), systemImage: "calendar-days",
                  tint: T3LoginTheme.text, id: "task-move-\(task.id)") {
                actions.openID = nil
                actions.moving = .init(task: task, frame: rowFrame.rect)
            },
            .init(String(memina: "Delete"), systemImage: "trash-2", tint: T3LoginTheme.error, role: .destructive, filled: true,
                  id: "task-delete-\(task.id)") { actions.openID = nil; actions.deleting = task }
        ], open: $actions.openID, style: .t3Separated) {
            card
        }
        .meminaTrackFrame(rowFrame)
    }

    private var card: some View {
        Button(action: preview) {
            MeminaTaskCardContent(task: task, store: store, now: now)
        }
        .buttonStyle(actions == nil ? T3HomeControlStyle.sectionCard : T3HomeControlStyle(radius: MeminaMobileCorners.container))
        .accessibilityIdentifier("task-row-\(task.id)")
    }
}

struct MeminaTaskCardContent: View {
    let task: ProfilePlan
    let store: PeopleStore
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeminaHomeSectionCardTitle(title: task.title)
            requesterLine
            deadlineRow
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }

    @ViewBuilder private var deadlineRow: some View {
        let label = MeminaTaskDueLabel(task: task, now: now)
            .meminaHomeArrival(.label, order: 2)
        let importance = PlanImportanceMeter(tenths: task.ratedTaskImportanceTenths)
        let stacked = VStack(alignment: .leading, spacing: 6) {
            label
            importance
        }
        if typeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    label
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    importance.fixedSize()
                }
                stacked
            }
        }
    }

    private var requesterLine: some View {
        HStack(spacing: 6) {
            if let requester = MeminaPendingTasks.requester(for: task, in: store) {
                PersonAvatar(recipe: requester.avatar, photoData: requester.photoData, size: 18)
                Text(memina: LocalizedStringResource("Asked by \(requester.fullName)", table: "HomeTasks"))
            } else {
                MeminaInlineIcon("user-round", beside: .caption)
                Text(memina: LocalizedStringResource("Requester unknown", table: "HomeTasks"))
            }
        }
        .meminaText(.caption)
        .foregroundStyle(T3LoginTheme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct MeminaTaskDueLabel: View {
    let task: ProfilePlan
    let now: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        let deadline = MeminaTaskDeadline(task, now: now, calendar: calendar)
        HStack(spacing: 5) {
            T3LoginIcon(name: "clock", size: 12).accessibilityHidden(true)
            Text(verbatim: deadline.text).meminaText(.counter)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(deadline.color)
    }
}
