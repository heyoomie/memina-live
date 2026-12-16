import SwiftUI

struct MeminaPersonMemoryPage: View {
    let person: PersonProfile
    let store: PeopleStore
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var memory = MeminaPersonMemory()
    @State private var confirmation = MeminaMemoryExpansion(expanded: true)
    @State private var openActions: AnyHashable?
    @State private var adding = false
    @State private var editingFact: MeminaMemoryFact?
    @State private var deletingFact: MeminaMemoryFact?
    /// Where the latest Load more started, so the new details settle out of glyphs as they arrive.
    @State private var arrival: (from: Int, at: Date)?
    private var context: String { "\(person.id)-\(session.demoEnabled)-\(session.serverPairing.baseURLText)-\(session.serverPairing.token)-\(scenePhase == .active)" }
    var body: some View {
        MeminaPersonDetailsPage(title: "Details", backLabel: "Back to person", contextTitle: store.person(person.id)?.fullName ?? person.fullName) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if memory.needsPairing {
                        MeminaEmptyCard(title: Text(memina: "Connect your server to see saved details."))
                            .accessibilityIdentifier("memory-empty")
                        NavigationLink { LocalServerConnectionView(pairing: session.serverPairing) } label: {
                            Text("Connect server")
                        }.buttonStyle(MDSActionStyle(role: .secondary, expands: true))
                    } else {
                        if let notice = memory.notice {
                            Text(notice).meminaText(.caption).foregroundStyle(MeminaPieceTheme.warning).fixedSize(horizontal: false, vertical: true)
                        }
                        if let error = memory.error {
                            Text(error).meminaText(.caption).foregroundStyle(MeminaPieceTheme.error).fixedSize(horizontal: false, vertical: true)
                            Button { Task { await memory.refresh() } } label: { smallAction("Try again", icon: "refresh") }
                                .buttonStyle(MDSActionStyle(role: .secondary, expands: true)).disabled(memory.loading).accessibilityIdentifier("memory-retry")
                        }
                        if memory.loading && !memory.loaded { skeleton }
                        else if memory.loaded && memory.error == nil && memory.facts.isEmpty && memory.uncertain.isEmpty && memory.uncertainCursor == nil {
                            MeminaEmptyCard(title: Text(memina: "No details saved yet"))
                                .accessibilityIdentifier("memory-empty")
                        }
                        rows(memory.facts, unverified: false)
                        if memory.nextCursor != nil {
                            Button {
                                Task {
                                    let before = memory.facts.count
                                    await memory.more()
                                    if memory.facts.count > before { arrival = (before, .now) }
                                }
                            } label: { smallAction(memory.loading ? "Loading" : "Load more", icon: "arrow-down") }
                                .buttonStyle(MDSActionStyle(role: .secondary, expands: true)).disabled(memory.loading).accessibilityIdentifier("memory-load-more")
                        }
                        if memory.loaded { confirmationSection }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.accessibilityIdentifier("person-memory-scroll")
                .task(id: memory.confirmationListRevision) {
                    if memory.loaded && !memory.needsPairing { await memory.loadUncertain() }
                }
        }.task(id: context) {
            guard scenePhase == .active else { return }
            var examples: [String: [MeminaMemorySource]] = [:]
            #if DEBUG
            if session.isDesignCanvas, session.demoEnabled, !session.usesOwnLibrary, store === session.livePeople {
                examples = PersonProfileFixtures.memorySources(person: person, store: store)
            }
            #endif
            await memory.connect(person: person.id, pairing: session.serverPairing, demo: session.demoEnabled, exampleSources: examples)
        }.safeAreaInset(edge: .bottom) {
            if memory.loaded && !memory.needsPairing {
                VStack(spacing: 8) {
                    MeminaMemoryConfirmationToast(memory: memory)
                        .accessibilityHidden(deletingFact != nil)
                    MeminaDetailsAction(title: "Add detail", icon: "plus", identifier: "memory-add", disabled: memory.busy) {
                        openActions = nil
                        adding = true
                    }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityHidden(deletingFact != nil)
                }.accessibilityElement(children: .contain)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(MeminaPieceTheme.background)
            }
        }.navigationDestination(isPresented: $adding) { MeminaMemoryEditor(memory: memory) }
            .navigationDestination(item: $editingFact) { MeminaMemoryEditor(memory: memory, existing: $0) }
            .accessibilityElement(children: .contain).accessibilityHidden(deletingFact != nil)
            .overlay {
                if let fact = deletingFact {
                    MeminaDetailDeletionOverlay(detail: "\(fact.title): \(fact.value)", cancel: { deletingFact = nil }) {
                        deletingFact = nil
                        Task { _ = await memory.mutate(fact, operation: "delete") }
                    }
                }
            }
    }
    @ViewBuilder private var confirmationSection: some View {
        if !memory.uncertain.isEmpty || memory.uncertainCursor != nil {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    openActions = nil
                    MeminaMemoryExpansion.toggle($confirmation, reduced: reduceMotion)
                } label: {
                    HStack(spacing: 8) {
                        MeminaHomeSectionTitle(
                            text: Text(memina: LocalizedStringResource("Needs confirmation", table: "Talks")), fillsWidth: false)
                        if !memory.uncertain.isEmpty {
                            MeminaHomeCountBadge(count: memory.uncertain.count, hasMore: memory.uncertainCursor != nil)
                                .accessibilityIdentifier("memory-unverified-count")
                        }
                        Spacer(minLength: 8)
                        T3LoginIcon(name: "chevron-down", size: 14)
                            .foregroundStyle(MeminaT3.muted)
                            .rotationEffect(.degrees(confirmation.expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityValue(confirmation.expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("memory-additional-details")
                MeminaMemoryDisclosure(expansion: confirmation) {
                    VStack(alignment: .leading, spacing: 6) {
                        rows(memory.uncertain, unverified: true)
                        if memory.uncertainCursor != nil {
                            Button { Task { await memory.loadUncertain(more: true) } } label: {
                                smallAction("Load more details", icon: "arrow-down")
                            }
                            .buttonStyle(MDSActionStyle(role: .secondary, expands: true))
                            .disabled(memory.busy)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    private func rows(_ facts: [MeminaMemoryFact], unverified: Bool) -> some View {
        VStack(spacing: 0) {
            let fresh = unverified ? nil : arrival.flatMap { Date.now.timeIntervalSince($0.at) < 1.2 ? $0.from : nil }
            ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
                if index > 0 {
                    Rectangle().fill(MeminaT3.border).frame(height: 1 / displayScale)
                        .padding(.horizontal, 8).accessibilityHidden(true)
                }
                MeminaMemoryFactRow(initial: fact, memory: memory, store: store, unverified: unverified,
                    openActions: $openActions,
                    edit: { prepare(fact, deleting: false) }, delete: { prepare(fact, deleting: true) })
                    .meminaGlyphArrival(fresh.flatMap { index >= $0 ? index - $0 : nil })
                    .id(fact.id)
            }
        }
    }
    private func prepare(_ fact: MeminaMemoryFact, deleting: Bool) {
        openActions = nil
        guard !memory.busy, !memory.isConfirming(fact) else { return }
        Task {
            do {
                let fresh = try await memory.detail(fact.id)
                guard fresh.status != "deleted", memory.allows(fresh) else { return }
                if deleting { deletingFact = fresh } else { editingFact = fresh }
            } catch { memory.error = String(memina: "Could not reload this detail, try again") }
        }
    }
    private var skeleton: some View {
        VStack(spacing: 1) {
            ForEach(0..<3) { _ in RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous).fill(MeminaPieceTheme.surface).frame(height: 56).accessibilityHidden(true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading saved details").accessibilityIdentifier("memory-loading")
    }
}

struct MeminaMemoryFactRow: View {
    let initial: MeminaMemoryFact
    let memory: MeminaPersonMemory
    let store: PeopleStore
    var unverified = false
    @Binding var openActions: AnyHashable?
    let edit: () -> Void
    let delete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var expansion = MeminaMemoryExpansion()
    @State private var current: MeminaMemoryFact?
    @State private var sources: [MeminaMemorySource] = []
    @State private var history: [MeminaMemoryHistory] = []
    @State private var sourceCursor: String?
    @State private var historyCursor: Int?
    @State private var detailRequest: UUID?
    @State private var loadedDetails = false
    @State private var detailError: String?
    @ScaledMetric(relativeTo: .subheadline) private var titleWidth = 110.0
    private var fact: MeminaMemoryFact { memory.confirmationPreview(for: current ?? initial) }
    private var reading: Bool { detailRequest != nil }
    private var expanded: Bool { expansion.expanded }

    var body: some View {
        VStack(spacing: 0) {
            let canEdit = !memory.busy && !reading && !memory.isConfirming(fact)
            MeminaSwipeActionRow(id: fact.id, trailing: canEdit ? [
                .init(String(memina: "Delete"), systemImage: "trash-2", tint: MeminaT3.error,
                      role: .destructive, filled: true, accessibilityTitle: String(memina: "Delete \(fact.title)"),
                      id: "memory-delete-" + fact.key, handler: delete),
                .init(String(memina: "Edit"), systemImage: "pencil", tint: MeminaT3.text,
                      accessibilityTitle: String(memina: "Edit \(fact.title)"),
                      id: "memory-correct-" + fact.key, handler: edit)
            ] : [], open: $openActions, style: .t3ListRow) {
                disclosure
            }
            MeminaMemoryDisclosure(expansion: expansion) {
                details.padding(.horizontal, 8).padding(.bottom, 16)
            }
        }
            .accessibilityElement(children: .contain).accessibilityIdentifier("memory-row-" + fact.key)
            .onChange(of: initial.version) { _, _ in current = initial }
            .task(id: expanded) { if expanded { await readDetails() } }
    }

    private var disclosure: some View {
        Button {
            openActions = nil
            MeminaMemoryExpansion.toggle($expansion, reduced: reduceMotion)
        } label: {
            HStack(spacing: 12) {
                fields
                MeminaMemoryConfidenceDot(level: fact.confidenceLevel)
                    .accessibilityHidden(true)
                T3LoginIcon(name: "chevron-down", size: 14)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .foregroundStyle(MeminaT3.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel(Text(verbatim: "\(fact.title), \(fact.value), \(MeminaMemoryConfidenceDot.label(for: fact.confidenceLevel))"))
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier((unverified ? "memory-unverified-" : "memory-fact-") + fact.key)
    }

    private var fields: some View {
        let label = fact.customTitle == nil && ["favorite_flowers", "flowers"].contains(fact.key)
            ? String(memina: "Flowers") : fact.title
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(verbatim: label)
                .meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: typeSize.isAccessibilitySize ? nil : titleWidth, alignment: .leading)
            Text(verbatim: fact.value)
                .meminaText(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The value line sits right under the divider, its status line right under it.
            VStack(alignment: .leading, spacing: 10) {
                MeminaPieceTheme.control.frame(height: 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    // Value, confidence and Confirm share a line while they fit; a longer value takes
                    // its own lines above the other two, so none of them is ever cut off.
                    if typeSize.isAccessibilitySize {
                        stackedSummary
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                fullValue.fixedSize()
                                confidence.fixedSize()
                                Spacer(minLength: 0)
                                confirm
                            }
                            stackedSummary
                        }
                    }
                    if detailError == nil && sources.isEmpty {
                        if loadedDetails {
                            MeminaEmptyCard(title: Text(memina: "No talk linked to this detail"))
                        } else {
                            MeminaProgressMessage(title: String(memina: "Loading sources and changes"))
                        }
                    }
                }
            }
            if let detailError {
                Text(detailError).meminaText(.caption).foregroundStyle(MeminaPieceTheme.error)
                Button { Task { await readDetails() } } label: { smallAction("Try again", icon: "refresh") }.buttonStyle(MDSActionStyle(role: .secondary, expands: true))
            }
            if !sources.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(sources.count == 1 ? "Source" : "Sources")
                        .meminaText(.navigation).foregroundStyle(MeminaPieceTheme.muted)
                        .accessibilityIdentifier("memory-sources-title-" + fact.key).padding(.bottom, 8)
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 {
                            MeminaPieceTheme.text.opacity(0.08).frame(height: 1)
                                .padding(.vertical, 12).accessibilityHidden(true)
                        }
                        sourceEntry(source)
                    }
                }
            }
            if sourceCursor != nil {
                Button { Task { await readDetails(moreSources: true) } } label: { smallAction("More sources", icon: "arrow-down") }.buttonStyle(MDSActionStyle(role: .secondary, expands: true)).disabled(reading)
            }
            ForEach(history) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(operationTitle(item.operation)).meminaText(.counter)
                    if let before = item.before, before.value != item.after.value { Text(before.value).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted) }
                    Text(item.after.value).meminaText(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if historyCursor != nil {
                Button { Task { await readDetails(moreHistory: true) } } label: { smallAction("More changes", icon: "arrow-down") }.buttonStyle(MDSActionStyle(role: .secondary, expands: true)).disabled(reading)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain).accessibilityIdentifier("memory-inline-" + fact.key)
    }
    @ViewBuilder private func sourceEntry(_ source: MeminaMemorySource) -> some View {
        if let route = verifiedRoute(source) {
            NavigationLink {
                MeminaTalkDetailView(talkID: route.id, store: store, opensTranscript: true,
                    initialSourceLine: route.lineID, backAccessibilityLabel: String(memina: "Back to details"))
            } label: { sourceContent(source, linked: true) }
                .buttonStyle(MeminaSoftPressStyle())
                .accessibilityLabel(String(memina: "Open \(sourceTitle(source)) at \(sourceTime(source.startSeconds)). \(source.quote)"))
                .accessibilityHint("Opens the original quote in the conversation")
                .accessibilityIdentifier("memory-source-" + fact.key + "-" + source.id)
        } else {
            sourceContent(source, linked: false)
        }
    }
    private func sourceContent(_ source: MeminaMemorySource, linked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sourceHeading(source, linked: linked)
            Text("“" + source.quote + "”").meminaText(.secondary)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if !linked {
                MeminaEmptyCard(title: Text(memina: "This talk isn’t on this iPhone"))
            }
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
    }
    @ScaledMetric(relativeTo: .caption2) private var sourceMetadataHeight = 16.0
    private func sourceHeading(_ source: MeminaMemorySource, linked: Bool) -> some View {
        HStack(spacing: 8) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if typeSize.isAccessibilitySize {
                    Text(sourceTitle(source)).meminaText(.counter)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(sourceTitle(source).replacingOccurrences(of: "\n", with: " "))
                        .meminaText(.counter).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: sourceMetadataHeight)
                }
                if let date = sourceDate(source.occurredAt) {
                    Text(ProfileCopy.date(date, format: "MMM d, HH:mm")).fixedSize()
                }
                Text(sourceTime(source.startSeconds)).monospacedDigit().fixedSize()
            }.meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if linked { MeminaPieceIcon("chevron-right", size: 12).foregroundStyle(MeminaPieceTheme.muted) }
        }
    }
    private func sourceTitle(_ source: MeminaMemorySource) -> String {
        guard let id = UUID(uuidString: source.talkId),
              let talk = store.profileTalks.first(where: { $0.id == id }),
              !talk.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return String(memina: "Conversation") }
        return talk.title
    }
    private var stackedSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            fullValue.fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                confidence
                Spacer(minLength: 0)
                confirm
            }
        }
    }
    private var fullValue: some View {
        Text(fact.value).meminaText(.label).textSelection(.enabled)
            .accessibilityIdentifier("memory-full-value-" + fact.key)
    }
    private var confidence: some View {
        MeminaMemoryConfidence(level: fact.confidenceLevel)
            .accessibilityIdentifier("memory-full-confidence-" + fact.key)
    }
    @ViewBuilder private var confirm: some View {
        if fact.confidenceLevel != "high" {
            Button {
                memory.confirmWithUndo(fact)
            } label: {
                Text("Confirm").fixedSize().frame(minWidth: 44)
            }.buttonStyle(MDSActionStyle(role: .text))
                .disabled(memory.busy || reading)
                .accessibilityLabel("Confirm detail")
                .accessibilityIdentifier("memory-confirm-" + fact.key)
                // Keeps the 44 pt target without making the line taller than its text.
                .padding(.vertical, -11)
        }
    }
    /// The server names a change by its operation; the known ones read in the app language.
    private func operationTitle(_ operation: String) -> String {
        switch operation {
        case "recorded": String(memina: "Recorded")
        case "confirmed": String(memina: "Confirmed")
        case "corrected": String(memina: "Corrected")
        case "deleted": String(memina: "Deleted")
        case "evidence_updated": String(memina: "Evidence Updated")
        case "conflict_detected": String(memina: "Conflict Detected")
        case "superseded_by_confirmation": String(memina: "Superseded By Confirmation")
        case "migration_baseline": String(memina: "Migration Baseline")
        case "person_deleted": String(memina: "Person Deleted")
        case "dispute": String(memina: "Dispute")
        case "obsolete": String(memina: "Obsolete")
        default: operation.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
    private func sourceDate(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: value) { return date }
        parser.formatOptions.insert(.withFractionalSeconds)
        return parser.date(from: value)
    }
    private func sourceTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
    private func readDetails(moreSources: Bool = false, moreHistory: Bool = false) async {
        guard !Task.isCancelled, memory.allows(fact), !reading || (!moreSources && !moreHistory) else { return }
        let request = UUID()
        detailRequest = request
        defer { if detailRequest == request { detailRequest = nil } }
        detailError = nil
        do {
            if moreSources {
                let page = try await memory.sources(fact.id, after: sourceCursor)
                guard !Task.isCancelled, detailRequest == request else { return }
                sources += page.sources
                sourceCursor = page.nextCursor
            } else if moreHistory {
                let page = try await memory.history(fact.id, after: historyCursor)
                guard !Task.isCancelled, detailRequest == request else { return }
                history += page.history
                historyCursor = page.nextCursor
            } else {
                async let latest = memory.detail(initial.id)
                async let sourcePage = memory.sources(initial.id)
                async let historyPage = memory.history(initial.id)
                let (fact, source, changes) = try await (latest, sourcePage, historyPage)
                guard !Task.isCancelled, detailRequest == request else { return }
                current = fact
                sources = source.sources
                history = changes.history
                sourceCursor = source.nextCursor
                historyCursor = changes.nextCursor
                loadedDetails = true
            }
        } catch is CancellationError { }
        catch {
            if !Task.isCancelled, detailRequest == request {
                detailError = String(memina: "Could not load sources and changes, try again")
            }
        }
    }
    private func verifiedRoute(_ source: MeminaMemorySource) -> TalkRoute? {
        source.verifiedPassage(in: store.profileTalks)?.route
    }
}
private struct MeminaMemoryExpansion {
    var expanded = false
    var closing: UUID?

    static func toggle(_ state: Binding<Self>, reduced: Bool) {
        let opening = !state.wrappedValue.expanded
        let animation: Animation? = reduced ? nil : .smooth(duration: opening ? 0.30 : 0.22)
        let closing = !reduced && !opening ? UUID() : nil
        withAnimation(animation, completionCriteria: .removed) {
            state.wrappedValue = Self(expanded: opening, closing: closing)
        } completion: {
            if let closing, state.wrappedValue.closing == closing {
                state.wrappedValue.closing = nil
            }
        }
    }
}

/// Keeps the detail at its resting position and clips it at the same edge that moves the following row.
private struct MeminaMemoryDisclosure<Content: View>: View {
    let expansion: MeminaMemoryExpansion
    @ViewBuilder let content: () -> Content

    var body: some View {
        RevealLayout(progress: expansion.expanded ? 1 : 0) {
            if expansion.expanded || expansion.closing != nil {
                content().transition(.identity)
            }
        }
        .clipped()
        .contentShape(.rect)
        .allowsHitTesting(expansion.expanded)
        .accessibilityHidden(!expansion.expanded)
    }

    private struct RevealLayout: Layout {
        var progress: CGFloat
        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            var size = subviews.first?.sizeThatFits(.init(width: proposal.width, height: nil)) ?? .zero
            size.height *= min(max(progress, 0), 1)
            return size
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                                  proposal: .init(width: bounds.width, height: nil))
        }
    }
}

struct MeminaMemoryConfidence: View {
    let level: String
    var body: some View {
        HStack(spacing: 7) {
            MeminaMemoryConfidenceDot(level: level).accessibilityHidden(true)
            Text(MeminaMemoryConfidenceDot.label(for: level)).meminaText(.caption)
                .foregroundStyle(MeminaPieceTheme.muted)
        }.fixedSize(horizontal: false, vertical: true)
    }
}

/// Full green, full amber, then a hollow amber ring: low confidence asks for a look, it is not an error
private struct MeminaMemoryConfidenceDot: View {
    let level: String
    static func label(for level: String) -> String {
        level == "high" ? String(memina: "High confidence") : level == "medium" ? String(memina: "Medium confidence") : String(memina: "Low confidence")
    }
    var body: some View {
        Group {
            if level == "high" || level == "medium" {
                Circle().fill(level == "high" ? MeminaPieceTheme.success : MeminaPieceTheme.warning)
            } else {
                Circle().strokeBorder(MeminaPieceTheme.warning, lineWidth: 1.5)
            }
        }.frame(width: 8, height: 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.label(for: level))
    }
}

struct MeminaMemoryEditor: View {
    let memory: MeminaPersonMemory
    var existing: MeminaMemoryFact?
    var saved: (MeminaMemoryFact) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var name = ""
    @State private var value = ""
    @FocusState private var focusedField: Field?
    @ScaledMetric(relativeTo: .body) private var fieldHeight = 44.0
    private enum Field: Hashable { case name, value }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanValue: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        MeminaPersonDetailsPage(title: existing == nil ? "Add detail" : "Correct detail", backLabel: "Cancel") {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    input("Detail name", placeholder: "Favorite coffee", text: $name, field: .name)
                    input("Value", placeholder: "Cappuccino", text: $value, field: .value)
                    if let error = memory.error {
                        Text(error).meminaText(.caption).foregroundStyle(MeminaPieceTheme.error)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("memory-editor-error")
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("memory-editor-scroll")
        }.tint(MeminaPieceTheme.ice)
            .onAppear { name = existing?.title ?? ""; value = existing?.value ?? ""; memory.error = nil }
            .task { await Task.yield(); focusedField = existing == nil ? .name : .value }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                MeminaDetailsAction(title: memory.busy ? "Saving" : "Save detail", icon: "check", identifier: "memory-save",
                    disabled: memory.busy || cleanName.isEmpty || cleanValue.isEmpty, fillsWidth: true, action: save)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(MeminaPieceTheme.background)
            }
    }

    private func input(_ title: LocalizedStringResource, placeholder: LocalizedStringResource, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(memina: title).meminaText(.label)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                // Both fields grow downward instead of scrolling sideways: a value can run to 4000 characters,
                // and one field type keeps the name and value rows the same height; Return in the name moves on
                TextField(String(memina: placeholder), text: text, prompt: Text(memina: placeholder).foregroundStyle(MeminaPieceTheme.muted),
                          axis: .vertical)
                    .textFieldStyle(.plain).meminaText(.body).lineLimit(field == .value ? 1...8 : 1...3)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focused($focusedField, equals: field).accessibilityLabel(Text(memina: title))
                    .accessibilityIdentifier(field == .name ? "memory-name-input" : "memory-value-input")
                    .submitLabel(field == .name ? .next : .done)
                    .onSubmit { focusedField = field == .name ? .value : nil }
                    .onChange(of: text.wrappedValue) { _, updated in
                        let limit = field == .name ? 128 : 4000
                        if updated.count > limit { text.wrappedValue = String(updated.prefix(limit)) }
                        if field == .name, updated.contains(where: \.isNewline) {
                            text.wrappedValue = updated.filter { !$0.isNewline }
                            focusedField = .value
                        }
                    }
                Button { text.wrappedValue = ""; focusedField = field } label: {
                    MeminaPieceIcon("xmark", size: 16).foregroundStyle(MeminaPieceTheme.muted)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }.buttonStyle(MeminaSoftPressStyle()).opacity(text.wrappedValue.isEmpty ? 0 : 1)
                    .disabled(text.wrappedValue.isEmpty).accessibilityHidden(text.wrappedValue.isEmpty)
                    .accessibilityLabel(field == .name ? "Clear name" : "Clear value")
                    .accessibilityIdentifier(field == .name ? "memory-clear-name" : "memory-clear-value")
            }.padding(.leading, 14).padding(.trailing, 4).frame(minHeight: fieldHeight)
                .background(MeminaPieceTheme.raised, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous).strokeBorder(focusedField == field ? MeminaT3.primary : MeminaT3.input, lineWidth: focusedField == field ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: focusedField == field)
                .disabled(memory.busy)
        }
    }

    private func save() {
        let title = cleanName, text = cleanValue
        guard !memory.busy, !title.isEmpty, !text.isEmpty else { return }
        Task {
            if let existing {
                let changedTitle = title == existing.title ? nil : title
                if let result = await memory.mutate(existing, operation: "correct", value: text, title: changedTitle) { saved(result); dismiss() }
            } else if await memory.add(title: title, value: text) { dismiss() }
        }
    }
}

private func smallAction(_ title: LocalizedStringResource, icon: String) -> some View {
    HStack(spacing: 10) {
        MeminaPieceIcon(icon, size: 17).accessibilityHidden(true)
        Text(memina: title).fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading)
}
