#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Observation

// Reviewed prototype reconstruction: references 6, 13, 24, 25, 29 and 80.
// Durations describe the supplied lab mechanism, not extracted author curves.

/// Owns one real async save. Changed resource/value, cancellation and late
/// completions cannot report an older snapshot as the current saved value.
@MainActor @Observable final class MeminaControlSaveOperation<Value: Equatable & Sendable, ResourceID: Hashable & Sendable> {
    private(set) var phase: MeminaControlOperationPhase = .idle
    private(set) var savedValue: Value?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()

    isolated deinit { task?.cancel() }

    func save(value: Value, resourceID: ResourceID,
        operation: @escaping @MainActor (ResourceID, Value) async throws -> Value,
        onSaved: @escaping @MainActor (Value) -> Void) {
        guard !phase.isRunning else { return }
        let token = UUID()
        generation = token
        phase = .running
        task = Task { @MainActor [weak self] in
            do {
                let result = try await operation(resourceID, value)
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.savedValue = result
                self.phase = .succeeded
                self.task = nil
                onSaved(result)
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.phase = .failed(error.localizedDescription)
                self.task = nil
            }
        }
    }

    func invalidate() {
        generation = UUID()
        task?.cancel()
        task = nil
        phase = .idle
    }

    func reset() { invalidate(); savedValue = nil }
}

/// Reference 6: physically connected status circle and measured text width.
/// No default save callback exists; success always follows the caller's result.
struct MeminaSaveStatus<Value: Equatable & Sendable, ResourceID: Hashable & Sendable>: View {
    let value: Value
    let resourceID: ResourceID
    let save: @MainActor (ResourceID, Value) async throws -> Value
    var onSaved: @MainActor (Value) -> Void = { _ in }
    var onRetry: @MainActor () -> Void = {}
    @State private var operation = MeminaControlSaveOperation<Value, ResourceID>()
    @State private var labelWidth: CGFloat = 52
    @State private var visible = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene

    private var title: String {
        switch operation.phase {
        case .idle: "Save"
        case .running: "Saving"
        case .succeeded: "Saved"
        case .failed: "Try again"
        }
    }
    private var showsCircle: Bool { operation.phase == .running || operation.phase == .succeeded }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if operation.phase.error != nil { onRetry() }
                operation.save(value: value, resourceID: resourceID, operation: save, onSaved: onSaved)
            } label: {
                HStack(spacing: showsCircle ? 12 : 0) {
                    ZStack {
                        Text(title).meminaText(.button)
                            .fixedSize().opacity(0).accessibilityHidden(true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                        Text(title).meminaText(.button)
                            .fixedSize(horizontal: false, vertical: true)
                            .id(title).transition(.asymmetric(
                                insertion: .offset(y: 10).combined(with: .opacity),
                                removal: .offset(y: -10).combined(with: .opacity)))
                    }.clipped().frame(maxWidth: .infinity, alignment: .leading)
                    ZStack {
                        Circle().fill(MeminaPieceTheme.text)
                        if operation.phase == .running {
                            MeminaControlActivity(size: 13, active: visible && scene == .active)
                                .foregroundStyle(MeminaPieceTheme.ink)
                        }
                        MeminaControlCheck().trim(from: 0, to: operation.phase == .succeeded ? 1 : 0)
                            .stroke(MeminaPieceTheme.ink, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                            .padding(6)
                            .animation(reduced ? nil : .easeOut(duration: 0.48), value: operation.phase)
                    }
                    .frame(width: showsCircle ? 24 : 0, height: 24)
                    .opacity(showsCircle ? 1 : 0).scaleEffect(showsCircle ? 1 : 0.72)
                    .offset(x: showsCircle ? 0 : 10).accessibilityHidden(true)
                }
                .padding(.horizontal, 21).padding(.vertical, 13)
                .frame(width: min(320, max(94, labelWidth + 42 + (showsCircle ? 36 : 0))))
                .frame(minHeight: 52)
                .background(operation.phase.error == nil ? MeminaPieceTheme.raised : MeminaPieceTheme.error.opacity(0.2), in: Capsule())
                .foregroundStyle(MeminaPieceTheme.text)
                .contentShape(Capsule())
            }
            .buttonStyle(MeminaSoftPressStyle()).disabled(operation.phase.isRunning)
            .accessibilityIdentifier("selected-save-status")
            .accessibilityLabel(title)
            if let error = operation.phase.error {
                Text(error).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .offset(y: 5)))
            }
        }
        .animation(reduced ? nil : MeminaSelectedControlMotion.soft, value: operation.phase)
        .animation(reduced ? nil : MeminaSelectedControlMotion.soft, value: labelWidth)
        .transaction { if reduced { $0.animation = nil; $0.disablesAnimations = true } }
        .onChange(of: value) { _, next in
            if operation.phase != .succeeded || operation.savedValue != next { operation.invalidate() }
        }
        .onChange(of: resourceID) { _, _ in operation.reset() }
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onChange(of: scene) { _, next in if next != .active { operation.invalidate() } }
        .onDisappear { operation.invalidate() }
    }
}

/// Reference 29: the existing value stays in place while the field and measured
/// error height respond. Validation comes from the caller, never a hidden rule.
struct MeminaFieldFeedback: View {
    @Binding var value: String
    let placeholder: String
    let validationError: String?
    var saved = false
    let validate: (String) -> String?
    let onSubmit: (String) -> Void
    var onChange: (String) -> Void = { _ in }
    @State private var localError: String?
    @State private var lastError = ""
    @State private var offset: CGFloat = 0
    @State private var nudge: Task<Void, Never>?
    @FocusState private var focused: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    private var error: String? { validationError ?? localError }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                TextField(placeholder, text: $value, axis: .vertical)
                    .meminaText(.secondary).lineLimit(1...3)
                    .focused($focused).tint(MeminaPieceTheme.ice)
                    .accessibilityLabel(placeholder)
                    .accessibilityHint(error ?? "")
                    .accessibilityIdentifier("selected-feedback-input")
                    .onSubmit(submit)
                Button(action: submit) {
                    MeminaPieceIcon(saved ? "check" : "arrow-right", size: 20)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Submit")
            }
            .padding(.leading, 17).padding(.trailing, 4).padding(.vertical, 5)
            .frame(minHeight: 54)
            .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(
                error == nil ? .white.opacity(0.2) : MeminaPieceTheme.error, lineWidth: error == nil ? 0.7 : 1.2))
            .offset(x: reduced ? 0 : offset)
            MeminaControlDisclosure(shown: error != nil) {
                HStack(alignment: .top, spacing: 8) {
                    MeminaPieceIcon("exclamation-mark", size: 16)
                    Text(error ?? lastError).font(MeminaPieceFont.caption).fixedSize(horizontal: false, vertical: true)
                }.foregroundStyle(MeminaPieceTheme.error).padding(.top, 12)
            }
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .onAppear { lastError = error ?? "" }
        .onChange(of: value) { _, next in localError = nil; stopNudge(); onChange(next) }
        .onChange(of: validationError) { _, next in if let next { lastError = next; acknowledgeError() } }
        .onChange(of: reduced) { _, next in if next { stopNudge() } }
        .onChange(of: scene) { _, next in if next != .active { stopNudge(); focused = false } }
        .onDisappear { stopNudge() }
    }
    private func submit() {
        if let reason = validate(value) { lastError = reason; localError = reason; focused = true; acknowledgeError() }
        else { localError = nil; stopNudge(); onSubmit(value) }
    }
    private func acknowledgeError() {
        nudge?.cancel()
        guard !reduced else { offset = 0; return }
        withAnimation(.spring(duration: 0.13, bounce: 0)) { offset = -7 }
        nudge = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(85)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.44, bounce: 0.3)) { offset = 0 }
        }
    }
    private func stopNudge() { nudge?.cancel(); nudge = nil; var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { offset = 0 } }
}

nonisolated struct MeminaControlEntity: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var detail: String = ""
}
nonisolated struct MeminaEntityAction: Identifiable, Hashable, Sendable {
    nonisolated enum Kind: Hashable, Sendable { case ordinary, editing, destructive }
    let id: String
    var title: String
    var icon: String
    var kind: Kind = .ordinary
}

/// Reference 13. One measured surface morphs from a capsule into its menu and
/// optional caller-owned editor. Reversals retarget the same native spring.
struct MeminaMorphActions<Editor: View>: View {
    let entity: MeminaControlEntity
    let actions: [MeminaEntityAction]
    let onSelect: (MeminaControlEntity, MeminaEntityAction) -> Void
    @ViewBuilder var editor: (MeminaEntityAction) -> Editor
    @State private var expanded = false
    @State private var editing: MeminaEntityAction?
    @State private var progress: CGFloat = 0
    @State private var contentHeight: CGFloat = 208
    @State private var triggerWidth: CGFloat = 68
    @State private var visible = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @AccessibilityFocusState private var focusTrigger: Bool
    private var pose: CGFloat { reduced || !visible ? (expanded ? 1 : 0) : progress }

    var body: some View {
        VStack(spacing: 0) {
            Button { toggle(!expanded) } label: {
                HStack(spacing: 10) {
                    MeminaPieceIcon("dots", size: 18)
                    Text(editing == nil ? "Actions" : "Editing").meminaText(.button)
                        .fixedSize(horizontal: false, vertical: true)
                        .background {
                            Text(editing == nil ? "Actions" : "Editing").meminaText(.button)
                                .fixedSize().opacity(0).accessibilityHidden(true)
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { triggerWidth = $0 }
                        }
                    if expanded { Spacer(minLength: 0); MeminaPieceIcon("x", size: 16) }
                }.padding(.horizontal, 18).frame(minHeight: 52)
            }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel(expanded ? "Close actions" : "Open actions")
                .accessibilityIdentifier("selected-morph-actions-trigger").accessibilityFocused($focusTrigger)
            VStack(spacing: 0) {
                if let editing {
                    editor(editing).padding(14)
                    Button("Back to actions") { self.editing = nil }.meminaText(.button)
                        .frame(minHeight: 44).buttonStyle(MeminaSoftPressStyle())
                } else {
                    ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                        Button {
                            onSelect(entity, action)
                            if action.kind == .editing { editing = action }
                            else { toggle(false) }
                        } label: {
                            HStack(spacing: 12) {
                                MeminaPieceIcon(action.icon, size: 18)
                                Text(action.title).meminaText(.button)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if action.kind != .destructive { MeminaPieceIcon("arrow-right", size: 14) }
                            }.padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 48)
                                .foregroundStyle(action.kind == .destructive ? MeminaPieceTheme.error : MeminaPieceTheme.text)
                        }.buttonStyle(MeminaSoftPressStyle())
                            .opacity(Double(max(0, min(1, (pose - CGFloat(index) * 0.07) / 0.8))))
                            .offset(y: (1 - pose) * CGFloat(12 + index * 3))
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .frame(height: max(0, contentHeight * pose), alignment: .top)
            .opacity(Double(max(0, min(1, (pose - 0.18) / 0.82))))
            .blur(radius: max(0, 1 - pose) * 3).clipped()
            .allowsHitTesting(expanded).accessibilityHidden(!expanded)
        }
        .frame(width: min(320, max(152, triggerWidth + 64)) + max(0, 280 - max(152, triggerWidth + 64)) * pose)
        .background(MeminaPieceTheme.raised, in: RoundedRectangle(cornerRadius: 25 - 9 * pose))
        .foregroundStyle(MeminaPieceTheme.text)
        .animation(reduced ? nil : MeminaSelectedControlMotion.shape, value: contentHeight)
        .onChange(of: reduced) { _, next in if next { settle() } }
        .onScrollVisibilityChange(threshold: 0.01) { next in
            visible = next
            if !next { expanded = false; editing = nil; settle() }
        }
        .onChange(of: scene) { _, next in if next != .active { expanded = false; editing = nil; settle() } }
        .onDisappear { expanded = false; editing = nil; settle() }
        .onKeyPress(.escape) { guard expanded else { return .ignored }; toggle(false); return .handled }
        .onKeyPress(.downArrow) { toggle(true, keyboard: true); return .handled }
        .transaction { if reduced { $0.animation = nil; $0.disablesAnimations = true } }
    }
    private func toggle(_ next: Bool, keyboard: Bool = false) {
        expanded = next
        if !next { editing = nil; focusTrigger = true }
        withAnimation(reduced ? nil : keyboard ? .spring(duration: 0.2, bounce: 0) : MeminaSelectedControlMotion.shape) {
            progress = next ? 1 : 0
        }
    }
    private func settle() { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { progress = expanded ? 1 : 0 } }
}

extension MeminaMorphActions where Editor == EmptyView {
    init(entity: MeminaControlEntity, actions: [MeminaEntityAction],
        onSelect: @escaping (MeminaControlEntity, MeminaEntityAction) -> Void) {
        self.entity = entity
        self.actions = actions
        self.onSelect = onSelect
        editor = { _ in EmptyView() }
    }
}

nonisolated struct MeminaFindingProposal: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var detail: String
    var icon: String = "file-text"
}

/// Reference 24. Embed in an overlay host: this custom modal's single measured
/// plate grows from its bottom capsule. Confirmation is a real caller operation.
struct MeminaFindingSheet: View {
    let source: MeminaControlEntity
    let proposals: [MeminaFindingProposal]
    @Binding var selection: Set<UUID>
    @Binding var isOpen: Bool
    let confirm: @MainActor (UUID, Set<UUID>) async throws -> Set<UUID>
    var onConfirmed: @MainActor (Set<UUID>) -> Void = { _ in }
    @State private var operation = MeminaControlSaveOperation<Set<UUID>, UUID>()
    @State private var progress: CGFloat = 0
    @State private var contentHeight: CGFloat = 420
    @State private var availableSize = CGSize(width: 344, height: 600)
    @State private var visible = true
    @State private var localError: String?
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @AccessibilityFocusState private var focusTitle: Bool
    private var pose: CGFloat { reduced || !visible ? (isOpen ? 1 : 0) : progress }
    private var validSelection: Set<UUID> { selection.intersection(Set(proposals.map(\.id))) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(Double(pose) * 0.4).allowsHitTesting(isOpen)
                .onTapGesture { close() }.accessibilityHidden(true)
            VStack(spacing: 0) {
                ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Button(action: close) { MeminaPieceIcon("x", size: 18).frame(width: 44, height: 44) }
                            .buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Close proposals")
                        Spacer(minLength: 0)
                        Text("From this conversation").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    }
                    Text("Keep what matters").font(MeminaPieceFont.title3)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($focusTitle)
                    Text(source.title).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 0) {
                        ForEach(proposals) { proposal in
                            Button {
                                if selection.contains(proposal.id) { selection.remove(proposal.id) }
                                else { selection.insert(proposal.id) }
                                localError = nil
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(selection.contains(proposal.id) ? MeminaPieceTheme.ice : .clear)
                                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.2), lineWidth: 0.7))
                                        if selection.contains(proposal.id) { MeminaPieceIcon("check", size: 15).foregroundStyle(MeminaPieceTheme.ink) }
                                    }.frame(width: 22, height: 22)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(proposal.title).meminaText(.secondary)
                                        Text(proposal.detail).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    MeminaPieceIcon(proposal.icon, size: 18).foregroundStyle(MeminaPieceTheme.muted)
                                }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 17)
                                    .frame(minHeight: 44).contentShape(.rect)
                            }.buttonStyle(MeminaSoftPressStyle())
                                .accessibilityAddTraits(selection.contains(proposal.id) ? .isSelected : [])
                            Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5)
                        }
                    }.disabled(operation.phase.isRunning)
                    Button {
                        guard !validSelection.isEmpty else { localError = "Choose something to keep"; return }
                        localError = nil
                        operation.save(value: validSelection, resourceID: source.id, operation: confirm) { ids in
                            onConfirmed(ids)
                            close()
                        }
                    } label: {
                        HStack(spacing: 9) {
                            if operation.phase.isRunning { MeminaControlActivity(size: 16, active: scene == .active) }
                            else { MeminaPieceIcon("check", size: 18) }
                            Text(operation.phase.isRunning ? "Keeping selected" : "Keep selected").meminaText(.button)
                        }.padding(14).frame(maxWidth: .infinity, minHeight: 48)
                            .background(MeminaPieceTheme.ice, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(MeminaPieceTheme.ink)
                    }.buttonStyle(MeminaSoftPressStyle()).disabled(operation.phase.isRunning)
                        .accessibilityIdentifier("selected-findings-confirm")
                    MeminaControlDisclosure(shown: localError != nil || operation.phase.error != nil) {
                        Text(localError ?? operation.phase.error ?? "").font(MeminaPieceFont.caption)
                            .foregroundStyle(MeminaPieceTheme.error).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
                .frame(height: max(0, min(contentHeight, max(0, availableSize.height - 24)) * pose), alignment: .bottom)
                .opacity(Double(max(0, min(1, (pose - 0.23) / 0.77))))
                .offset(y: (1 - pose) * 18).blur(radius: max(0, 1 - pose) * 3)
                .allowsHitTesting(isOpen).accessibilityHidden(!isOpen).clipped()
                Button { open() } label: {
                        HStack(spacing: 10) {
                            MeminaPieceIcon("check", size: 18)
                            Text(operation.savedValue.map { "\($0.count) things kept" } ?? "\(proposals.count) things to keep")
                                .font(MeminaPieceFont.subheadline).fixedSize(horizontal: false, vertical: true)
                            MeminaPieceIcon("chevron-down", size: 17).rotationEffect(.degrees(180))
                        }.padding(.horizontal, 18).padding(.vertical, 14).frame(minHeight: 52)
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier("selected-findings-open")
                    .frame(height: max(0, 52 * (1 - pose))).opacity(Double(1 - pose))
                    .allowsHitTesting(!isOpen).accessibilityHidden(isOpen).clipped()
            }
            .frame(width: max(1, min(availableSize.width - 24, 224 + 96 * pose)))
            .background(MeminaPieceTheme.raised, in: RoundedRectangle(cornerRadius: 26 - 2 * pose))
            .foregroundStyle(MeminaPieceTheme.text).padding(12)
            .accessibilityAddTraits(isOpen ? .isModal : [])
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { availableSize = $0 }
        .animation(reduced ? nil : MeminaSelectedControlMotion.panel, value: contentHeight)
        .onAppear { progress = isOpen ? 1 : 0 }
        .onChange(of: isOpen) { _, _ in animatePose(); focusTitle = isOpen }
        .onChange(of: source.id) { _, _ in operation.reset(); localError = nil }
        .onChange(of: proposals.map(\.id)) { _, _ in operation.invalidate() }
        .onChange(of: reduced) { _, next in if next { settle() } }
        .onScrollVisibilityChange(threshold: 0.01) { next in
            visible = next
            if !next { operation.invalidate(); isOpen = false; settle() }
        }
        .onChange(of: scene) { _, next in if next != .active { operation.invalidate(); isOpen = false; settle() } }
        .onDisappear { operation.invalidate(); isOpen = false; settle() }
        .onKeyPress(.escape) { guard isOpen else { return .ignored }; close(); return .handled }
        .transaction { if reduced { $0.animation = nil; $0.disablesAnimations = true } }
    }
    private func open() { isOpen = true; animatePose(); focusTitle = true }
    private func close() { if operation.phase.isRunning { operation.invalidate() }; isOpen = false; animatePose(); focusTitle = false }
    private func animatePose() { withAnimation(reduced ? nil : MeminaSelectedControlMotion.panel) { progress = isOpen ? 1 : 0 } }
    private func settle() { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { progress = isOpen ? 1 : 0 } }
}

nonisolated struct MeminaPage<Row: Identifiable & Sendable>: Sendable where Row.ID: Sendable {
    var rows: [Row]
    var hasMore: Bool
}
nonisolated struct MeminaPageRequest<ID: Hashable & Sendable>: Sendable {
    var after: ID?
    var visibleCount: Int
}

/// Existing row identities are retained on append and on every failed load.
@MainActor @Observable final class MeminaPagedOperation<Row: Identifiable & Sendable> where Row.ID: Sendable {
    private(set) var rows: [Row]
    private(set) var hasMore: Bool
    private(set) var phase: MeminaControlOperationPhase = .idle
    private(set) var newIDs: [Row.ID] = []
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var task: Task<Void, Never>?

    init(rows: [Row], hasMore: Bool) {
        var ids = Set<Row.ID>()
        self.rows = rows.filter { ids.insert($0.id).inserted }
        self.hasMore = hasMore
    }
    isolated deinit { task?.cancel() }

    func load(_ operation: @escaping @MainActor (MeminaPageRequest<Row.ID>) async throws -> MeminaPage<Row>,
        onAppend: @escaping @MainActor ([Row]) -> Void = { _ in }) {
        guard hasMore, !phase.isRunning else { return }
        let token = UUID(), request = MeminaPageRequest(after: rows.last?.id, visibleCount: rows.count)
        generation = token
        phase = .running
        task = Task { @MainActor [weak self] in
            do {
                let page = try await operation(request)
                guard let self, !Task.isCancelled, self.generation == token else { return }
                guard page.rows.count <= 100 else { self.phase = .failed("The result is too large\nTry again"); self.task = nil; return }
                var known = Set(self.rows.map(\.id))
                let additions = page.rows.filter { known.insert($0.id).inserted }
                guard !additions.isEmpty || !page.hasMore else {
                    self.phase = .failed("No new results arrived\nTry again"); self.task = nil; return
                }
                self.rows.append(contentsOf: additions)
                self.newIDs = additions.map(\.id)
                self.hasMore = page.hasMore
                self.phase = .succeeded
                self.task = nil
                onAppend(additions)
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.phase = .failed(error.localizedDescription)
                self.task = nil
            }
        }
    }
    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        if phase.isRunning { phase = .idle }
    }
}

/// Reference 80: real paging, a soft edge while busy, and persistent rows whose
/// measured heights spring in sequentially. Pass stable IDs from the data store.
struct MeminaPagedFooter<Row: Identifiable & Sendable, RowContent: View>: View where Row.ID: Sendable {
    @Bindable var operation: MeminaPagedOperation<Row>
    let load: @MainActor (MeminaPageRequest<Row.ID>) async throws -> MeminaPage<Row>
    var onAppend: @MainActor ([Row]) -> Void = { _ in }
    var onRetry: () -> Void = {}
    @ViewBuilder var rowContent: (Row) -> RowContent
    @State private var visible = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(operation.rows) { row in
                MeminaPagedRowReveal(isNew: operation.newIDs.contains(row.id),
                    index: operation.newIDs.firstIndex(of: row.id) ?? 0,
                    active: visible && scene == .active) { rowContent(row) }
            }
            VStack(spacing: 10) {
                if operation.phase.isRunning {
                    MeminaPagedEdge(active: visible && scene == .active && !reduced)
                        .frame(height: 14).accessibilityHidden(true)
                    Text("Loading more results").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                } else if operation.hasMore {
                    Button {
                        if operation.phase.error != nil { onRetry() }
                        operation.load(load, onAppend: onAppend)
                    } label: {
                        Text(operation.phase.error == nil ? "Load more" : "Try again")
                            .meminaText(.button).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.ice)
                        .accessibilityIdentifier("selected-page-load")
                } else {
                    Text("All results loaded").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                        .frame(minHeight: 44)
                }
                MeminaControlDisclosure(shown: operation.phase.error != nil) {
                    Text(operation.phase.error ?? "").font(MeminaPieceFont.caption)
                        .foregroundStyle(MeminaPieceTheme.error).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.top, 12).frame(minHeight: 74)
                .animation(reduced ? nil : .spring(duration: 0.46, bounce: 0), value: operation.phase)
        }
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onChange(of: scene) { _, next in if next != .active { operation.cancel() } }
        .onDisappear { operation.cancel() }
    }
}

// MARK: Bounded local rendering helpers

private enum MeminaSelectedControlMotion {
    static let soft = Animation.spring(duration: 0.5, bounce: 0.2)
    static let shape = Animation.spring(duration: 0.62, bounce: 0.12)
    static let panel = Animation.spring(duration: 0.68, bounce: 0.1)
}

private struct MeminaControlDisclosure<Content: View>: View {
    let shown: Bool
    @ViewBuilder var content: () -> Content
    @State private var height: CGFloat = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        content().fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(height: shown ? height : 0, alignment: .top)
            .opacity(shown ? 1 : 0).offset(y: reduced || shown ? 0 : -5)
            .blur(radius: reduced || shown ? 0 : 2).clipped()
            .accessibilityHidden(!shown)
            .animation(reduced ? nil : MeminaSelectedControlMotion.soft, value: shown)
            .animation(reduced ? nil : MeminaSelectedControlMotion.soft, value: height)
            .transaction { if reduced { $0.animation = nil; $0.disablesAnimations = true } }
    }
}

nonisolated private struct MeminaControlCheck: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.1, y: rect.height * 0.51))
            path.addLine(to: CGPoint(x: rect.width * 0.4, y: rect.height * 0.79))
            path.addLine(to: CGPoint(x: rect.width * 0.9, y: rect.height * 0.18))
        }
    }
}

private struct MeminaControlActivity: View {
    let size: CGFloat
    let active: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active || reduced)) { context in
            Circle().trim(from: 0.1, to: 0.82).stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(active && !reduced ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8 * 360 : 0))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct MeminaPagedEdge: View {
    let active: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { timeline in
            let phase = active ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.9) / 1.9 : 0.5
            let pulse = 0.45 + sin(phase * .pi * 2) * 0.3
            Capsule().fill(LinearGradient(colors: [.clear, MeminaPieceTheme.ice.opacity(pulse), .clear],
                startPoint: .leading, endPoint: .trailing))
                .frame(height: 2).blur(radius: 2)
                .overlay(Capsule().fill(MeminaPieceTheme.ice.opacity(pulse * 0.45)).frame(height: 0.7))
        }
    }
}

private struct MeminaPagedRowReveal<Content: View>: View {
    let isNew: Bool
    let index: Int
    let active: Bool
    @ViewBuilder var content: () -> Content
    @State private var shown = false
    @State private var height: CGFloat = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var settled: Bool { reduced || !active || !isNew || shown }
    var body: some View {
        content().fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(height: settled ? height : 0, alignment: .top)
            .opacity(settled ? 1 : 0).offset(y: reduced || settled ? 0 : 15)
            .blur(radius: reduced || settled ? 0 : 2).clipped()
            .animation(reduced || !active ? nil : .spring(duration: 0.62, bounce: 0.06).delay(Double(min(index, 7)) * 0.065), value: shown)
            .animation(reduced || !active || !isNew ? nil : .spring(duration: 0.62, bounce: 0.06).delay(Double(min(index, 7)) * 0.065), value: height)
            .onAppear { shown = true }
            .onChange(of: reduced) { _, next in if next { shown = true } }
            .onChange(of: active) { _, next in if !next { shown = true } }
            .transaction { if reduced || !active { $0.animation = nil; $0.disablesAnimations = true } }
    }
}

// MARK: Isolated interactive library studies

struct MeminaSelectedControlsStudy: View {
    let number: Int
    var body: some View {
        Group {
            switch number {
            case 6: MeminaSaveStatusStudy()
            case 25: MeminaSearchUnitStudy()
            case 29: MeminaFieldFeedbackStudy()
            case 13: MeminaMorphActionsStudy()
            case 24: MeminaFindingSheetStudy()
            case 80: MeminaPagedFooterStudy()
            default: Text("Choose a control").font(MeminaPieceFont.body)
            }
        }.foregroundStyle(MeminaPieceTheme.text).frame(maxWidth: .infinity)
    }
}

private nonisolated enum MeminaControlStudyFailure: LocalizedError {
    case requested
    var errorDescription: String? { "Could not complete this example\nYour changes are still here" }
}

private struct MeminaSaveStatusStudy: View {
    @State private var title = "Planning the next chapter"
    @State private var stored = "Planning the next chapter"
    @State private var fail = false
    @State private var resourceID = UUID()
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(stored).font(MeminaPieceFont.title3)
            TextField("Conversation title", text: $title).font(MeminaPieceFont.subheadline)
                .padding(16).background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            MeminaSaveStatus(value: title, resourceID: resourceID, save: { _, value in
                try await Task.sleep(for: .milliseconds(1100))
                if fail { throw MeminaControlStudyFailure.requested }
                return value
            }, onSaved: { stored = $0 })
            Button(fail ? "Restore saving" : "Test save error") { fail.toggle() }
                .font(MeminaPieceFont.caption).frame(minHeight: 44).buttonStyle(MeminaSoftPressStyle())
        }.padding(20)
    }
}

private struct MeminaSearchUnitStudy: View {
    @State private var query = ""
    @State private var open = false
    @State private var filter: MeminaSearchUnit.Filter = .all
    @State private var selected = ""
    @State private var rows = [
        MeminaSearchResult(id: UUID(), title: "Designing Memina", detail: "Today, 10:24"),
        MeminaSearchResult(id: UUID(), title: "A quieter morning", detail: "Today, 08:42", isFavorite: true),
        MeminaSearchResult(id: UUID(), title: "Tomorrow at eleven", detail: "Tomorrow, 11:00", icon: "calendar-event"),
        MeminaSearchResult(id: UUID(), title: "The next chapter", detail: "Yesterday, 17:10", isFavorite: true)
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Talks").font(MeminaPieceFont.title3)
            MeminaSearchUnit(query: $query, isOpen: $open, filter: $filter, results: rows, onSelect: { selected = $0.title })
            Text(selected).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
        }.padding(20)
    }
}

private struct MeminaFieldFeedbackStudy: View {
    @State private var value = ""
    @State private var stored: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("A name worth remembering").font(MeminaPieceFont.title3)
            Text("Give this conversation a short title").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            MeminaFieldFeedback(value: $value, placeholder: "Conversation title", validationError: nil,
                saved: stored == value && stored != nil,
                validate: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a title before saving" : nil },
                onSubmit: { stored = $0 })
            if let stored { Text("Saved as \(stored)").font(MeminaPieceFont.caption) }
        }.padding(20)
    }
}

private struct MeminaMorphActionsStudy: View {
    @State private var entity = MeminaControlEntity(id: UUID(), title: "Planning the next chapter", detail: "A conversation with Maya")
    @State private var edited = "Planning the next chapter"
    @State private var picked = ""
    private let actions = [
        MeminaEntityAction(id: "rename", title: "Rename", icon: "pencil", kind: .editing),
        MeminaEntityAction(id: "share", title: "Share", icon: "share-2"),
        MeminaEntityAction(id: "export", title: "Export", icon: "arrow-up-right"),
        MeminaEntityAction(id: "delete", title: "Delete", icon: "trash", kind: .destructive)
    ]
    var body: some View {
        VStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entity.title).font(MeminaPieceFont.title3)
                Text(entity.detail).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            MeminaMorphActions(entity: entity, actions: actions, onSelect: { _, action in picked = action.title }) { _ in
                VStack(spacing: 14) {
                    TextField("Conversation title", text: $edited).font(MeminaPieceFont.subheadline)
                    MeminaSaveStatus(value: edited, resourceID: entity.id, save: { _, value in
                        try await Task.sleep(for: .milliseconds(700)); return value
                    }, onSaved: { entity.title = $0 })
                }
            }
            Text(picked).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
        }.padding(20)
    }
}

private struct MeminaFindingSheetStudy: View {
    @State private var open = false
    @State private var selection: Set<UUID> = []
    @State private var fail = false
    @State private var source = MeminaControlEntity(id: UUID(), title: "Something to look forward to")
    @State private var proposals = [
        MeminaFindingProposal(id: UUID(), title: "Meet next Thursday", detail: "11:00, studio", icon: "calendar-event"),
        MeminaFindingProposal(id: UUID(), title: "Bring the first drawings", detail: "Before the meeting", icon: "check"),
        MeminaFindingProposal(id: UUID(), title: "Try a quieter direction", detail: "A note for the project")
    ]
    var body: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(source.title).font(MeminaPieceFont.title3)
                    Text("Let's meet next Thursday at eleven and bring the first drawings")
                        .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                }.padding(20).accessibilityHidden(open)
                MeminaFindingSheet(source: source, proposals: proposals, selection: $selection, isOpen: $open,
                    confirm: { _, ids in
                        try await Task.sleep(for: .milliseconds(800))
                        if fail { throw MeminaControlStudyFailure.requested }
                        return ids
                    })
            }.frame(minHeight: 600)
            Button(fail ? "Restore confirmation" : "Test confirmation error") { fail.toggle() }
                .font(MeminaPieceFont.caption).frame(minHeight: 44).buttonStyle(MeminaSoftPressStyle())
        }.onAppear { if selection.isEmpty { selection = Set(proposals.prefix(2).map(\.id)) } }
    }
}

private nonisolated struct MeminaControlStudyRow: Identifiable, Sendable {
    let id: Int
    let title: String
}

private struct MeminaPagedFooterStudy: View {
    @State private var operation = MeminaPagedOperation(rows: [
        MeminaControlStudyRow(id: 0, title: "A calmer direction"),
        MeminaControlStudyRow(id: 1, title: "Something to look forward to"),
        MeminaControlStudyRow(id: 2, title: "The next chapter"),
        MeminaControlStudyRow(id: 3, title: "A quieter morning")
    ], hasMore: true)
    @State private var fail = false
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Conversations").font(MeminaPieceFont.title3)
                Spacer()
                Text("\(operation.rows.count)").font(MeminaPieceFont.caption).monospacedDigit()
            }
            MeminaPagedFooter(operation: operation, load: { request in
                try await Task.sleep(for: .milliseconds(1250))
                if fail { throw MeminaControlStudyFailure.requested }
                let names = ["The first drawings", "A name worth remembering", "Dinner on Thursday", "Little things to keep", "The shape of a good day", "One more thought"]
                let start = request.visibleCount
                let end = min(10, start + 3)
                return MeminaPage(rows: (start..<end).map { MeminaControlStudyRow(id: $0, title: names[$0 - 4]) }, hasMore: end < 10)
            }) { row in
                HStack(spacing: 12) {
                    MeminaPieceIcon("file-text", size: 18)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.title).font(MeminaPieceFont.subheadline)
                        Text(row.id < 2 ? "Today" : "Yesterday").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.id.isMultiple(of: 2) ? "A" : "M").font(MeminaPieceFont.caption2)
                        .frame(width: 26, height: 26).background(row.id.isMultiple(of: 2) ? MeminaPieceTheme.ice : Color(hex: 0xECA587), in: Circle())
                        .foregroundStyle(MeminaPieceTheme.ink)
                }.padding(.vertical, 15).frame(minHeight: 66)
                    .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5) }
            }
            Button(fail ? "Restore loading" : "Test loading error") { fail.toggle() }
                .font(MeminaPieceFont.caption).frame(minHeight: 44).buttonStyle(MeminaSoftPressStyle())
        }.padding(20)
    }
}

#Preview("6 Saving into saved") { MeminaSelectedControlsStudy(number: 6).background(MeminaPieceTheme.background) }
#Preview("25 Circle into search") { MeminaSelectedControlsStudy(number: 25).background(MeminaPieceTheme.background) }
#Preview("29 Field feedback") { MeminaSelectedControlsStudy(number: 29).background(MeminaPieceTheme.background) }
#Preview("13 Capsule into menu") { MeminaSelectedControlsStudy(number: 13).background(MeminaPieceTheme.background) }
#Preview("24 Capsule into findings") { MeminaSelectedControlsStudy(number: 24).background(MeminaPieceTheme.background) }
#Preview("80 Paging at the edge") { MeminaSelectedControlsStudy(number: 80).background(MeminaPieceTheme.background) }
#endif
