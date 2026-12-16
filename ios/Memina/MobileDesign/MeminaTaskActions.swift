import Observation
import SwiftUI

struct MeminaTaskDeadline {
    enum Urgency: Equatable { case overdue, today, tomorrow, later }

    let text: String
    let urgency: Urgency?

    var color: Color {
        switch urgency {
        case .overdue: T3LoginTheme.error
        case .today: T3LoginTheme.warning
        default: T3LoginTheme.muted
        }
    }

    /// Only live tasks count down. Drafts and completed tasks keep an absolute date.
    init(_ task: ProfilePlan, now: Date? = nil, calendar: Calendar = .current) {
        self.init(date: task.date, dateOnly: task.taskDueDateOnly == true,
                  isDone: task.isDone, now: now, calendar: calendar)
    }

    init(date: Date?, dateOnly: Bool, isDone: Bool = false, now: Date? = nil, calendar: Calendar = .current) {
        guard let date else {
            text = String(memina: "Due date not set")
            urgency = nil
            return
        }
        urgency = isDone ? nil : now.map { Self.urgency(for: date, dateOnly: dateOnly, now: $0, calendar: calendar) }
        let sameYear = calendar.isDate(date, equalTo: now ?? .now, toGranularity: .year)
        let day = ProfileCopy.date(date, format: sameYear ? "MMM d" : "MMM d, yyyy", calendar: calendar)
        let title: String = switch urgency {
        case .overdue: String(memina: LocalizedStringResource("Overdue, \(day)", table: "HomeTasks"))
        case .today: String(memina: LocalizedStringResource("Due today", table: "HomeTasks"))
        case .tomorrow: String(memina: LocalizedStringResource("Due tomorrow", table: "HomeTasks"))
        default: String(memina: LocalizedStringResource("Due \(day)", table: "HomeTasks"))
        }
        text = Self.withTime(title, date: date, dateOnly: dateOnly, calendar: calendar)
    }

    /// The last minute is a display convention, never a saved time or a reminder.
    static func withTime(_ title: String, date: Date, dateOnly: Bool, calendar: Calendar = .current) -> String {
        let time = dateOnly ? "23:59" : ProfileCopy.date(date, format: "HH:mm", calendar: calendar)
        return String(memina: "\(title) at \(time)")
    }

    static func urgency(for date: Date, dateOnly: Bool, now: Date, calendar: Calendar) -> Urgency {
        let deadline = dateOnly ? calendar.dateInterval(of: .day, for: date)?.end ?? date : date
        if deadline <= now { return .overdue }
        if calendar.isDate(now, inSameDayAs: date) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(tomorrow, inSameDayAs: date) { return .tomorrow }
        return .later
    }
}

@Observable final class MeminaTaskActions {
    struct MoveTarget {
        let task: ProfilePlan
        let frame: CGRect
    }

    var openID: AnyHashable?
    var moving: MoveTarget?
    var deleting: ProfilePlan?
    var errorMessage: String?

    func complete(_ task: ProfilePlan, in store: PeopleStore) {
        guard store.setPlanCompleted(task.id, completed: true) else { return reportError(from: store) }
        errorMessage = nil
    }

    func reportError(from store: PeopleStore) {
        errorMessage = store.errorMessage ?? String(memina: "Could not save these changes")
    }

    func dismiss() {
        openID = nil
        moving = nil
        deleting = nil
        errorMessage = nil
    }
}

struct MeminaTaskActionHost: ViewModifier {
    let store: PeopleStore
    let actions: MeminaTaskActions
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(actions.deleting != nil || actions.moving != nil)
            .overlay {
                moveOverlay
            }
            .overlay {
                ZStack {
                    if let task = actions.deleting {
                        BandConfirmationOverlay(title: String(memina: LocalizedStringResource("Delete task", table: "HomeTasks")),
                            message: String(memina: LocalizedStringResource("This removes the task from your lists", table: "HomeTasks")),
                            subject: task.title, identifier: "delete-task", cancel: { actions.deleting = nil }) {
                            actions.deleting = nil
                            if !store.deleteTask(task.id) { actions.reportError(from: store) }
                        }
                        .transition(.opacity)
                    }
                }
                .animation(appReduced ? nil : T3HomeMotion.transition, value: actions.deleting?.id)
            }
            .meminaToast(isPresented: Binding(get: { actions.errorMessage != nil }, set: { if !$0 { actions.errorMessage = nil } }),
                         message: actions.errorMessage ?? "", style: .error,
                         duration: 5, appearance: toastAppearance)
            .environment(\.meminaPieceReduceMotion, appReduced)
            .onChange(of: ObjectIdentifier(store)) { actions.dismiss() }
            .onChange(of: scenePhase) { if scenePhase != .active { actions.moving = nil } }
            .onDisappear { actions.dismiss() }
    }

    private var moveOverlay: some View {
        MeminaAnchoredPanel(source: actions.moving?.frame, topInset: topInset, bottomInset: bottomInset,
                            placement: .beside, close: { actions.moving = nil }) {
            if let target = actions.moving {
                MeminaTaskCalendar(task: target.task, store: store, close: { actions.moving = nil })
                    .id(target.task.id)
            }
        }
    }

    private var toastAppearance: MeminaToast.Appearance {
        .init(surface: T3LoginTheme.raised, label: T3LoginTheme.text, secondaryLabel: T3LoginTheme.muted,
              ink: T3LoginTheme.background, success: T3LoginTheme.success, error: T3LoginTheme.error,
              action: T3LoginTheme.success, cornerRadius: MeminaMobileCorners.container)
    }
}

nonisolated enum MeminaAnchoredPanelPlacement { case beside, over }

struct MeminaAnchoredPanel<Panel: View>: View {
    let source: CGRect?
    let topInset: CGFloat
    let bottomInset: CGFloat
    let placement: MeminaAnchoredPanelPlacement
    var maxWidth: CGFloat? = nil
    let close: () -> Void
    @ViewBuilder let panel: () -> Panel
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                if let source {
                    let stage = geometry.frame(in: .global)
                    let layout = MeminaAnchoredPanelLayout(
                        stage: geometry.size, anchor: source.offsetBy(dx: -stage.minX, dy: -stage.minY),
                        topInset: topInset, bottomInset: bottomInset, placement: placement,
                        maxWidth: maxWidth ?? 324
                    )
                    Button(action: close) { Color.clear.contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                        .transition(.identity)
                    layout { panel() }
                        .transition(reveal(from: layout))
                        .zIndex(1)
                }
            }
            .animation(appReduced ? T3HomeMotion.transition : MeminaDockMotion.selection,
                       value: source != nil)
        }
    }

    private func reveal(from layout: MeminaAnchoredPanelLayout) -> AnyTransition {
        guard !appReduced, !layout.anchor.isEmpty else { return .opacity }
        let transition = AnyTransition.scale(scale: 0.90, anchor: layout.origin).combined(with: .opacity)
        return .asymmetric(insertion: transition, removal: transition.animation(T3HomeMotion.transition))
    }
}

private struct MeminaAnchoredPanelLayout: Layout {
    let stage: CGSize
    let anchor: CGRect
    let topInset: CGFloat
    let bottomInset: CGFloat
    let placement: MeminaAnchoredPanelPlacement
    let maxWidth: CGFloat
    private let sideInset: CGFloat = 16
    private let gap: CGFloat = 8

    private var width: CGFloat { max(0, min(maxWidth, stage.width - 2 * sideInset)) }
    private var availableHeight: CGFloat { max(0, bottomEdge - topEdge) }
    private var left: CGFloat {
        let ideal = placement == .over ? anchor.minX : anchor.maxX - width
        return max(sideInset, min(stage.width - width - sideInset, ideal))
    }
    private var topEdge: CGFloat { topInset + gap }
    private var bottomEdge: CGFloat { stage.height - bottomInset - gap }

    var origin: UnitPoint {
        let x = placement == .over ? anchor.midX : anchor.maxX - anchor.width / 4
        return UnitPoint(x: min(1, max(0, x / max(1, stage.width))),
                         y: min(1, max(0, anchor.midY / max(1, stage.height))))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        stage
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let panel = subviews.first else { return }
        let constraints = ProposedViewSize(width: width, height: availableHeight)
        let height = panel.sizeThatFits(constraints).height
        panel.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY + top(height: height)),
                    anchor: .topLeading, proposal: constraints)
    }

    private func top(height: CGFloat) -> CGFloat {
        if placement == .over {
            return max(topEdge, min(bottomEdge - height, anchor.maxY - height))
        }
        let below = min(bottomEdge, max(topEdge, anchor.maxY + gap))
        let above = max(topEdge, min(bottomEdge, anchor.minY - gap))
        let fitsBelow = bottomEdge - below >= height
        let fitsAbove = above - topEdge >= height
        let preferBelow = fitsBelow || (!fitsAbove && bottomEdge - below >= above - topEdge)
        let start = preferBelow ? below : above - height
        return max(topEdge, min(bottomEdge - height, start))
    }
}

private struct MeminaTaskCalendar: View {
    let task: ProfilePlan
    let store: PeopleStore
    let close: () -> Void
    @State private var selection: MeminaTalkDateFilter
    @State private var error: String?
    @AccessibilityFocusState private var headingFocused: Bool
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    private let now = MeminaTestClock.fixtureNow()
    private var canSave: Bool {
        guard let day = selection.range?.lowerBound else { return false }
        return task.date.map { !calendar.isDate($0, inSameDayAs: day) } ?? true
    }

    init(task: ProfilePlan, store: PeopleStore, close: @escaping () -> Void) {
        self.task = task
        self.store = store
        self.close = close
        _selection = State(initialValue: .init(range: task.date.map { $0...$0 }))
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            fields.fixedSize(horizontal: false, vertical: true)
            ScrollView { fields }
        }
        .background(T3HomeCalendar.popoverColor, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .overlay {
            MeminaSquircle(cornerRadius: MeminaMobileCorners.container)
                .strokeBorder(T3LoginTheme.border)
                .allowsHitTesting(false)
        }
        .background {
            MeminaSquircle(cornerRadius: MeminaMobileCorners.container)
                .fill(.black.opacity(0.8)).padding(18).blur(radius: 22).offset(y: 18)
                .allowsHitTesting(false)
        }
        .environment(\.meminaHomeArrivalEnabled, true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("move-task-calendar")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear { headingFocused = true }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(memina: LocalizedStringResource("Move task", table: "HomeTasks"))
                    .meminaText(.rowTitle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocused)
                    .meminaHomeArrival(.label, on: .mount)
                Text(verbatim: task.title)
                    .meminaText(.secondary)
                    .foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .meminaHomeArrival(.label, order: 2, on: .mount)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            T3HomeCalendar(filter: $selection, firstDate: nil, talkDays: [],
                           selectionBounds: Date.distantPast...Date.distantFuture, referenceDate: now,
                           embedded: true, close: {})
                .frame(maxWidth: .infinity)
            if let error {
                Text(error)
                    .meminaText(.secondary)
                    .foregroundStyle(T3LoginTheme.error)
                    .padding(.horizontal, 8)
            }
            footer
                .padding(8)
                .meminaHomeArrival(.label, order: 3, on: .mount)
        }
        .foregroundStyle(T3LoginTheme.text)
    }

    private var footer: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button(action: close) {
                Text(memina: "Cancel")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(radius: buttonRadius))
            .accessibilityIdentifier("cancel-task-date")

            Button(action: save) {
                Text(memina: LocalizedStringResource("Save date", table: "HomeTasks"))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(canSave ? T3LoginTheme.primary : T3LoginTheme.raised, in: MeminaSquircle(cornerRadius: buttonRadius))
                    .foregroundStyle(canSave ? T3LoginTheme.text : T3LoginTheme.muted)
            }
            .buttonStyle(T3HomeControlStyle(radius: buttonRadius))
            .disabled(!canSave)
            .accessibilityIdentifier("save-task-date")
        }
        .meminaText(.button)
        .multilineTextAlignment(.center)
    }

    private var buttonRadius: CGFloat {
        MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 8)
    }

    private func save() {
        guard canSave, let date = selection.range?.lowerBound else { return }
        if store.moveTask(task.id, to: date, calendar: calendar) { close() }
        else { error = store.errorMessage ?? String(memina: "Could not save these changes") }
    }
}
