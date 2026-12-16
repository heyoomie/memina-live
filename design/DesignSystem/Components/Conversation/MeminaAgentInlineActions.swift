import SwiftUI

/// Structured proposals stay separate from resource navigation. Disclosure never
/// executes a proposal or changes an existing plan.
struct MeminaAgentInlineActions: View {
    enum Selection: Hashable {
        case draft
        case talk(UUID)
        case allSources
    }

    let response: PersonalAgentResponse
    let confirmation: MeminaChatModel.Confirmation
    var isPreview = false
    var actionsEnabled = true
    @Binding var selection: Selection?
    var onExpand: () -> Void = {}
    var onOpenSource: ((PersonalAgentResponse.Source) -> Void)?
    let sources: [MeminaChatResource]
    var onOpenResource: ((MeminaChatResource) -> Void)?
    /// The saved time of the plan a meeting change would move, so both times show before confirming.
    var currentPlanDate: Date? = nil
    var people: [PersonProfile] = []
    var onConfirm: () -> Void

    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var accessibilityFocus: Focus?

    private enum Focus: Hashable {
        case token(Selection)
    }

    private var resourcesExpanded: Bool {
        if case .allSources = selection { true } else { false }
    }
    private var proposal: PersonalAgentResponse.Draft? {
        response.mode == "draft" && response.confirmationRequired ? response.draft : nil
    }

    var body: some View {
        if proposal != nil || !sources.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if let proposal {
                    MeminaInlineFlow(horizontalSpacing: 6, verticalSpacing: 0) {
                        continuation(draftLead)
                            .accessibilityIdentifier(confirmation == .saved ? "chat-draft-saved" : confirmation == .dismissed ? "chat-draft-dismissed" : "chat-draft-review")
                        token(draftTitle(proposal), icon: draftIcon(proposal), color: T3LoginTheme.primary,
                              target: .draft, identifier: "chat-inline-draft")
                    }
                    if selection == .draft, confirmation == .pending {
                        draftConfirmation(proposal)
                            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
                    }
                }
                if let first = sources.first {
                    // The pill stays on one line and moves under the word when it does not fit.
                    MeminaChatSourceRow(count: sources.count, identifier: "chat-reply-source-label") {
                        HStack(spacing: 4) {
                            resourceButton(first, placement: sources.count > 1 ? .firstSource : .inline)
                            if !resourcesExpanded, sources.count > 1 {
                                sourcesToggle(count: sources.count)
                            }
                        }
                    }
                    if resourcesExpanded, sources.count > 1 {
                        MeminaInlineFlow(horizontalSpacing: 7, verticalSpacing: 0) {
                            ForEach(sources.dropFirst()) { resource in
                                resourceButton(resource, placement: .additionalSource)
                            }
                            sourcesToggle(count: sources.count)
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("chat-resource-list")
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat-inline-actions")
            .onChange(of: response.clientRequestID) { _, _ in selection = nil }
            .onChange(of: confirmation) { _, value in
                guard value != .pending, selection == .draft else { return }
                withAnimation(reduceMotion ? nil : T3LoginTheme.transition) { selection = nil }
            }
        }
    }

    private func sourcesToggle(count: Int) -> some View {
        Button { toggle(.allSources) } label: {
            HStack(spacing: 5) {
                if resourcesExpanded {
                    Text(memina: "Show less").meminaText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("+\(count - 1)").meminaText(.counter).fixedSize()
                }
                T3ChatIcon("chevron.down", size: 12)
                    .rotationEffect(.degrees(resourcesExpanded ? 180 : 0))
            }
            .foregroundStyle(T3LoginTheme.muted)
            .padding(.vertical, 6)
            .frame(minWidth: 44, minHeight: 44, alignment: resourcesExpanded ? .top : .center)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(scalesOnPress: false))
        .accessibilityLabel(resourcesExpanded ? Text(memina: "Show less") : Text(verbatim: "\(String(memina: "Sources")), \(count)"))
        .accessibilityValue(resourcesExpanded ? "Expanded" : "Collapsed")
        .accessibilityHint(Text(memina: resourcesExpanded ? "Sources" : "More sources"))
        .accessibilityFocused($accessibilityFocus, equals: .token(.allSources))
        .accessibilityIdentifier("chat-resources-toggle")
    }

    private func resourceButton(_ resource: MeminaChatResource, placement: MeminaChatResourceButton.Placement) -> some View {
        MeminaChatResourceButton(resource: resource, placement: placement) { resource in
            if let onOpenResource { onOpenResource(resource) }
            else if case .talk(let source) = resource.target { onOpenSource?(source) }
        }
    }

    private var draftLead: String {
        switch confirmation {
        case .pending: String(memina: "Review")
        case .saved: String(memina: "Saved")
        case .dismissed: String(memina: "Dismissed")
        }
    }

    private func continuation(_ text: String) -> some View {
        Text(text).meminaText(.secondary)
            .foregroundStyle(T3LoginTheme.muted)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 44)
    }

    @ViewBuilder private func token(_ title: String, icon: String, color: Color, target: Selection,
                       identifier: String) -> some View {
        let canExpand = confirmation == .pending
        let label = HStack(spacing: 5) {
            T3ChatIcon(icon, size: 16)
            Text(title).meminaText(.label)
                .fixedSize(horizontal: false, vertical: true)
            if canExpand {
                T3ChatIcon("chevron.down", size: 11)
                    .rotationEffect(.degrees(selection == target ? 180 : 0))
            }
        }
        .modifier(MeminaChatPillStyle(color: color, emphasized: selection == target && canExpand))
        .frame(minHeight: 44)
        .contentShape(.rect)
        if canExpand {
            Button { toggle(target) } label: { label }
                .buttonStyle(T3HomeControlStyle(scalesOnPress: false))
                .accessibilityLabel(title)
                .accessibilityValue(selection == target ? "Expanded" : "Collapsed")
                .accessibilityHint("Review the proposal before confirming")
                .accessibilityFocused($accessibilityFocus, equals: .token(target))
                .accessibilityIdentifier(identifier)
        } else {
            label.accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    /// Only actionable review content appears before confirmation. There is no
    /// duplicate title card or post-save detail panel beneath the reply.
    private func draftConfirmation(_ draft: PersonalAgentResponse.Draft) -> some View {
        // Show the exact links that would be saved, including any no longer resolvable.
        let linked = draft.personIDs.map { id in people.first { $0.id == id } }
        let canConfirm = actionsEnabled && !linked.contains(nil)
        return VStack(alignment: .leading, spacing: 8) {
            if let date = draft.date {
                let proposed = Self.date(from: date).map(Self.format) ?? date
                if draft.operation == "move_meeting", let current = currentDate(of: draft) {
                    timeChange(from: Self.format(current), to: proposed)
                } else {
                    Text(proposed)
                        .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let notes = draft.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(notes).meminaText(.secondary)
                    .foregroundStyle(T3LoginTheme.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !linked.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("People").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    ForEach(linked.indices, id: \.self) { index in
                        if let person = linked[index] {
                            HStack(spacing: 8) {
                                PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: 22)
                                    .accessibilityHidden(true)
                                Text(verbatim: person.fullName).meminaText(.label)
                                    .foregroundStyle(T3LoginTheme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            MeminaErrorMessage(title: String(memina: "Person unavailable"))
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("chat-draft-people")
            }
            if Self.supports(draft.operation) {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 0) { draftButtons(draft, canConfirm: canConfirm) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { draftButtons(draft, canConfirm: canConfirm) }
                        VStack(spacing: 0) { draftButtons(draft, canConfirm: canConfirm) }
                    }
                }
            } else {
                Text("This action is not supported yet")
                    .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-inline-draft-confirmation")
    }

    /// The saved time on this device, or the time the server saw when it proposed the change.
    private func currentDate(of draft: PersonalAgentResponse.Draft) -> Date? {
        if let currentPlanDate { return currentPlanDate }
        guard let id = draft.planID, let saved = response.plans?.first(where: { $0.id == id })?.date else { return nil }
        return Self.date(from: saved)
    }

    private func timeChange(from current: String, to proposed: String) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Now").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                Text(current).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GridRow {
                Text("New").meminaText(.counter).foregroundStyle(MeminaT3.link)
                Text(proposed).meminaText(.label).foregroundStyle(T3LoginTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Moves from \(current) to \(proposed)")
        .accessibilityIdentifier("chat-draft-time-change")
    }

    @ViewBuilder private func draftButtons(_ draft: PersonalAgentResponse.Draft, canConfirm: Bool) -> some View {
        Button {
            guard canConfirm, confirmation == .pending, Self.supports(draft.operation) else { return }
            onConfirm()
        } label: {
            Text(isPreview ? "Try confirmation" : draft.operation == "move_meeting" ? "Confirm change" : "Add to plans")
                .meminaText(.button)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3LoginButtonStyle()).disabled(!canConfirm)
        .accessibilityIdentifier("chat-confirm")
        Button {
            guard actionsEnabled, confirmation == .pending else { return }
            collapse(.draft)
        } label: {
            Text("Not now").meminaText(.button)
                .foregroundStyle(T3LoginTheme.muted)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle()).disabled(!actionsEnabled)
        .accessibilityIdentifier("chat-dismiss-draft")
    }

    private func toggle(_ target: Selection) {
        if selection == target { collapse(target); return }
        onExpand()
        withAnimation(reduceMotion ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: 0.22)) {
            selection = target
        }
    }

    private func collapse(_ target: Selection) {
        withAnimation(reduceMotion ? nil : T3LoginTheme.transition) { selection = nil }
        accessibilityFocus = .token(target)
    }

    private func draftTitle(_ draft: PersonalAgentResponse.Draft) -> String {
        if let title = draft.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
        if let id = draft.planID, let title = response.plans?.first(where: { $0.id == id })?.title { return title }
        return draft.operation == "move_meeting" ? String(memina: "Meeting change") : String(memina: "Draft to review")
    }

    private func draftIcon(_ draft: PersonalAgentResponse.Draft) -> String {
        switch draft.operation {
        case "move_meeting": "calendar-event"
        case "create_task": "list-check"
        default: "file-text"
        }
    }

    static func supports(_ operation: String) -> Bool {
        ["create_task", "move_meeting"].contains(operation)
    }

    private static let internetDate = ISO8601DateFormatter()
    private static let fractionalDate: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func date(from value: String) -> Date? {
        internetDate.date(from: value) ?? fractionalDate.date(from: value)
    }

    /// In the app language, as the rest of the chat; the iPhone may be set to another.
    static func format(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(MeminaLanguage.shared.locale))
    }

    struct SourceGroup: Identifiable {
        let id: UUID
        let title: String
        var sources: [PersonalAgentResponse.Source]
    }

    /// Preserve the returned order and exact quotes, including their two-part source identity.
    static func groupedSources(_ sources: [PersonalAgentResponse.Source]) -> [SourceGroup] {
        var groups: [SourceGroup] = []
        for source in sources {
            if let index = groups.firstIndex(where: { $0.id == source.talkID }) {
                groups[index].sources.append(source)
            } else {
                let title = source.talkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? String(memina: "Source talk") : source.talkTitle
                groups.append(SourceGroup(id: source.talkID, title: title, sources: [source]))
            }
        }
        return groups
    }
}

/// Wrap native text and controls without baking widths or truncating action titles.
/// Every control receives a finite proposal, so long names reflow on narrow/AX layouts.
struct MeminaInlineFlow: Layout {
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: finiteWidth(proposal.width, subviews: subviews), subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangement(width: max(1, bounds.width), subviews: subviews)
        for (index, placement) in result.placements.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
                                 anchor: .topLeading, proposal: ProposedViewSize(placement.size))
        }
    }

    private struct Placement {
        var origin: CGPoint
        let size: CGSize
    }

    private func finiteWidth(_ proposed: CGFloat?, subviews: Subviews) -> CGFloat {
        if let proposed, proposed.isFinite { return max(1, proposed) }
        return max(1, subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width } +
                   CGFloat(max(0, subviews.count - 1)) * horizontalSpacing)
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> (size: CGSize, placements: [Placement]) {
        var placements: [Placement] = []
        var rowIndices: [Int] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        func finishRow() {
            for index in rowIndices {
                placements[index].origin.y = y + (rowHeight - placements[index].size.height) / 2
            }
        }

        for subview in subviews {
            let intrinsic = subview.sizeThatFits(.unspecified)
            let size = subview.sizeThatFits(ProposedViewSize(width: min(width, intrinsic.width), height: nil))
            if !rowIndices.isEmpty, x + size.width > width {
                finishRow()
                y += rowHeight + verticalSpacing
                rowIndices.removeAll(keepingCapacity: true)
                x = 0
                rowHeight = 0
            }
            placements.append(Placement(origin: CGPoint(x: x, y: y), size: size))
            rowIndices.append(placements.count - 1)
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + horizontalSpacing
        }
        finishRow()
        return (CGSize(width: min(width, usedWidth), height: y + rowHeight), placements)
    }
}
