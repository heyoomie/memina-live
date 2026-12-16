#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

/// Isolated native studies. Only the save study writes a private temporary text
/// file; recording, deletion and navigation studies cannot mutate product data.
struct MeminaButtonGallery: View {
    nonisolated enum Family: String, CaseIterable, Identifiable {
        case actions, icons, selection, recording, saving, menus, rows, hold
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var detail: String {
            switch self {
            case .actions: "One main action and a quieter way back"
            case .icons: "Clear shapes with room for your finger"
            case .selection: "A choice that stays visibly selected"
            case .recording: "Start, pause, resume and finish"
            case .saving: "A result the button can actually confirm"
            case .menus: "A clear way to open and close actions"
            case .rows: "The whole row belongs to the action"
            case .hold: "A deliberate action with a way to cancel"
            }
        }
    }
    @State private var accent: MeminaButtonAccent = .memina
    @Namespace private var choiceSpace
    @Namespace private var familySpace
    @Namespace private var accentSpace
    @State private var menuHeight: CGFloat = 0
    @State private var recordingFinished = false
    @State private var material: MeminaButtonMaterial = .inset
    @State private var family: Family = .actions
    @State private var taps = 0
    @State private var changesSaved = false
    @State private var studyRemoved = false
    @State private var disabled = false
    @State private var bookmarked = false
    @State private var liked = false
    @State private var selected = "Today"
    @State private var recording = false
    @State private var paused = false
    @State private var menuOpen = false
    @State private var draft = "A good idea to remember"
    @State private var failNext = false
    @State private var save = MeminaControlSaveOperation<String, UUID>()
    @State private var savedText: String?
    @State private var resource = UUID()
    @State private var confirms = 0
    @State private var lastAction = "Try a button"
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene

    private let onFamilySelection: ((Family) -> Void)?
    init(initialFamily: Family? = nil, onFamilySelection: ((Family) -> Void)? = nil) {
        _family = State(initialValue: initialFamily ?? .actions)
        self.onFamilySelection = onFamilySelection
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            materials
            accentPicker
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(Family.allCases) { item in
                        Button {
                            withAnimation(reduced ? nil : .spring(duration: 0.25, bounce: 0.15)) { family = item }
                        } label: {
                            Text(item.title).font(.custom("Sora-SemiBold", size: 15, relativeTo: .body))
                                .padding(.horizontal, 16).frame(minHeight: 48)
                                .foregroundStyle(family == item ? accent.ink : MeminaPieceTheme.muted)
                                .background {
                                    if family == item {
                                        RoundedRectangle(cornerRadius: 13).fill(accent.fill)
                                            .matchedGeometryEffect(id: "family", in: familySpace)
                                    }
                                }
                        }.buttonStyle(MeminaButtonFeedbackStyle())
                        .accessibilityAddTraits(family == item ? .isSelected : [])
                        .accessibilityIdentifier("button-family-\(item.id)")
                    }
                }.padding(4).background(Color(hex: 0x1B1B1B), in: RoundedRectangle(cornerRadius: 17))
            }.scrollIndicators(.hidden).accessibilityIdentifier("button-family-picker")

            VStack(alignment: .leading, spacing: 8) {
                Text(family.title).font(.custom("Sora-SemiBold", size: 24, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                Text(family.detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                feedback.padding(.top, 6)
            }
            studies
        }
        .environment(\.meminaButtonAccent, accent)
        .environment(\.meminaButtonMaterial, material)
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: material)
        .onChange(of: family) { _, value in save.invalidate(); menuOpen = false; changesSaved = false; studyRemoved = false; onFamilySelection?(value) }
        .onChange(of: accent) { _, _ in changesSaved = false; studyRemoved = false }
        .onChange(of: draft) { _, _ in save.invalidate() }
        .onChange(of: scene) { _, value in if value != .active { save.invalidate(); recording = false; paused = false } }
        .onDisappear { save.invalidate() }
    }

    private var feedback: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(lastAction).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("button-study-result")
                .accessibilityValue(String(taps))
            Spacer(minLength: 12)
            Text(String(taps)).font(MeminaPieceFont.footnote).monospacedDigit()
                .foregroundStyle(MeminaPieceTheme.muted).accessibilityLabel("\(taps) button activations")
        }
    }

    private var accentPicker: some View {
        HStack(spacing: 4) {
            ForEach(MeminaButtonAccent.allCases) { value in
                Button {
                    withAnimation(reduced ? nil : .spring(duration: 0.25, bounce: 0.15)) { accent = value }
                } label: {
                    HStack(spacing: 7) {
                        Circle().fill(value.tint).frame(width: 7, height: 7)
                        Text(value.title).font(MeminaPieceFont.subheadline)
                    }.frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(accent == value ? value.ink : MeminaPieceTheme.muted)
                        .background {
                            if accent == value {
                                RoundedRectangle(cornerRadius: 12).fill(value.fill)
                                    .matchedGeometryEffect(id: "accent", in: accentSpace)
                            }
                        }
                }.buttonStyle(MeminaButtonFeedbackStyle())
                    .accessibilityAddTraits(accent == value ? .isSelected : [])
                    .accessibilityIdentifier("button-accent-\(value.id)")
            }
        }.padding(4).background(Color(hex: 0x1B1B1B), in: RoundedRectangle(cornerRadius: 16))
    }

    private var materials: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(MeminaButtonMaterial.allCases) { item in
                    Button { material = item } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                MeminaButtonMaterialSample(material: item)
                                Spacer(minLength: 0)
                                if material == item {
                                    MeminaPieceIcon("checkmark", size: 14, scales: false).foregroundStyle(accent.tint)
                                }
                            }.accessibilityHidden(true)
                            Text(item.title).font(MeminaPieceFont.headline)
                        }
                        .frame(width: type.isAccessibilitySize ? 130 : 82, alignment: .leading)
                        .padding(14)
                        .background(Color(hex: material == item ? 0x252525 : 0x191919),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(material == item ? accent.tint : .clear, lineWidth: 1)
                        }
                    }.buttonStyle(MeminaButtonFeedbackStyle())
                        .accessibilityLabel(item.title)
                        .accessibilityValue(item.detail)
                        .accessibilityAddTraits(material == item ? .isSelected : [])
                        .accessibilityIdentifier("button-material-\(item.id)")
                }
            }.padding(.vertical, 5)
        }.scrollIndicators(.hidden).accessibilityIdentifier("button-material-picker")
    }

    @ViewBuilder private var studies: some View {
        switch family {
        case .actions: actions
        case .icons: icons
        case .selection: selection
        case .recording: recordingControls
        case .saving: saving
        case .menus: menu
        case .rows: rows
        case .hold:
            MeminaHoldToConfirm(title: "Hold to remove", icon: "trash", committedTitle: "Removed",
                                material: material, tint: MeminaPieceTheme.error) {
                confirms += 1; report("Confirmed \(confirms) times")
            }.accessibilityIdentifier("button-hold-confirm")
            Text("Release before the fill reaches the end to cancel")
                .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        VStack(spacing: 16) {
            MeminaActionButton(title: "Save changes", icon: "checkmark", material: material,
                               phase: changesSaved ? .succeeded : .idle, successTitle: "Changes saved") {
                changesSaved.toggle(); report("Save changes")
            }
                .disabled(disabled).accessibilityIdentifier("button-primary")
            actionPair {
                MeminaActionButton(title: "Cancel", role: .secondary, material: material) { changesSaved = false; studyRemoved = false; report("Cancel") }
                    .disabled(disabled).accessibilityIdentifier("button-secondary")
                MeminaActionButton(title: "Delete", icon: "trash", role: .destructive, material: material,
                                   phase: studyRemoved ? .succeeded : .idle, successTitle: "Removed") {
                    studyRemoved.toggle(); report("Delete study")
                }
                    .disabled(disabled).accessibilityIdentifier("button-destructive")
            }
            MeminaActionButton(title: "Save this thought for our next conversation", icon: "bookmark", role: .secondary,
                               material: material) { report("Long label") }
                .disabled(disabled).accessibilityIdentifier("button-long-label")
            actionPair {
                MeminaActionButton(title: "Back", icon: "arrow-left", role: .quiet, material: material,
                                   size: .compact) { report("Back") }.disabled(disabled)
                MeminaActionButton(title: "Disabled", role: .secondary, material: material,
                                   size: .compact) {}.disabled(true).accessibilityIdentifier("button-always-disabled")
            }
            MeminaActionButton(title: disabled ? "Enable buttons" : "Disable buttons", role: disabled ? .success : .quiet,
                               material: material, size: .compact) { disabled.toggle() }
                .accessibilityIdentifier("button-toggle-disabled")
        }
    }

    private var icons: some View {
        VStack(alignment: .leading, spacing: 22) {
            iconRow {
                MeminaButtonIcon(icon: "arrow-left", label: "Back", bare: true, material: material) { report("Back") }
                MeminaButtonIcon(icon: "x", label: "Close", bare: true, material: material) { report("Close") }
                MeminaButtonIcon(icon: "pencil", label: "Edit", bare: true, material: material) { report("Edit") }
            }
            iconRow {
                MeminaButtonIcon(icon: bookmarked ? "bookmark.fill" : "bookmark", label: bookmarked ? "Remove bookmark" : "Bookmark",
                                 selected: bookmarked, material: material) { bookmarked.toggle(); report(bookmarked ? "Bookmarked" : "Bookmark removed") }
                    .accessibilityIdentifier("button-bookmark")
                MeminaButtonIcon(icon: liked ? "heart.fill" : "heart", label: liked ? "Remove favorite" : "Favorite",
                                 selected: liked, material: material) { liked.toggle(); report(liked ? "Favorited" : "Favorite removed") }
                    .accessibilityIdentifier("button-favorite")
                MeminaButtonIcon(icon: "search", label: "Search", material: material) { report("Search") }
                MeminaButtonIcon(icon: "plus", label: "Add", material: material) { report("Add") }
            }
            Text("Back, close and edit stay bare\nSaved choices retain their state")
                .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 18) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                ForEach(["Today", "Week", "All"], id: \.self) { item in
                    Button {
                        withAnimation(reduced ? nil : .spring(duration: 0.25, bounce: 0.15)) {
                            selected = item; report("Selected \(item.lowercased())")
                        }
                    } label: {
                        Text(item).font(.custom("Sora-SemiBold", size: 16, relativeTo: .body))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(selected == item ? accent.ink : MeminaPieceTheme.muted)
                            .background {
                                if selected == item {
                                    RoundedRectangle(cornerRadius: 14).fill(accent.fill)
                                        .matchedGeometryEffect(id: "period", in: choiceSpace)
                                }
                            }
                    }.buttonStyle(MeminaButtonFeedbackStyle())
                        .accessibilityAddTraits(selected == item ? .isSelected : [])
                        .accessibilityIdentifier("button-choice-\(item.lowercased())")
                }
            }.padding(5).background(Color(hex: 0x1B1B1B), in: RoundedRectangle(cornerRadius: 19))
            HStack {
                MeminaPieceIcon("checkmark", size: 18)
                Text("\(selected) selected").font(MeminaPieceFont.subheadline)
            }.foregroundStyle(accent.tint)
        }
    }

    private var recordingControls: some View {
        VStack(spacing: 16) {
            Text(!recording ? (recordingFinished ? "Recording finished" : "Ready to record") : paused ? "Recording paused" : "Recording")
                .font(MeminaPieceFont.headline).padding(14).frame(maxWidth: .infinity)
                .foregroundStyle(!recording ? (recordingFinished ? MeminaPieceTheme.success : MeminaPieceTheme.muted) : paused ? MeminaPieceTheme.warning : MeminaPieceTheme.error)
                .background(Color(hex: 0x1B1B1B), in: RoundedRectangle(cornerRadius: 15))
                .accessibilityIdentifier("button-recording-state")
            MeminaActionButton(title: !recording ? "Record talk" : paused ? "Resume" : "Pause",
                               icon: !recording ? "microphone" : paused ? "player-play" : "player-pause",
                               role: recording ? (paused ? .secondary : .destructive) : .primary, material: material) {
                if recording { paused.toggle() } else { recording = true; recordingFinished = false }
                report(paused ? "Paused study" : "Recording study")
            }.accessibilityIdentifier("button-record")
            actionPair {
                MeminaActionButton(title: "Finish", icon: "checkmark", role: .secondary, material: material) {
                    recording = false; paused = false; recordingFinished = true; report("Finished study")
                }.disabled(!recording).accessibilityIdentifier("button-finish")
                MeminaActionButton(title: "Cancel", role: .quiet, material: material) {
                    recording = false; paused = false; recordingFinished = false; report("Canceled study")
                }.disabled(!recording)
            }
            Text("This interaction study does not turn on the microphone")
                .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var saving: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("Thought", text: $draft, axis: .vertical)
                .font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.text)
                .padding(16).frame(minHeight: 56)
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                .disabled(save.phase.isRunning)
                .accessibilityLabel("Thought").accessibilityIdentifier("button-save-draft")
            MeminaActionButton(title: "Save thought", icon: "bookmark", material: material, phase: save.phase) { saveDraft() }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("button-save")
            if let error = save.phase.error {
                Text(error).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.error)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("button-save-error")
            }
            if let savedText {
                Text("Saved thought\n\(savedText)").font(MeminaPieceFont.subheadline)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("button-saved-value")
            }
            MeminaActionButton(title: failNext ? "Next save will fail" : "Try an error on the next save", role: failNext ? .destructive : .quiet,
                               material: material, size: .compact) { failNext.toggle(); save.invalidate() }
                .disabled(save.phase.isRunning).accessibilityIdentifier("button-save-failure")
            Text("This study saves only its own temporary text file")
                .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setMenu(_ value: Bool) {
        withAnimation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.28, bounce: 0)) { menuOpen = value }
    }
    private var menu: some View {
        VStack(spacing: 0) {
            MeminaActionButton(title: menuOpen ? "Close actions" : "More actions", icon: menuOpen ? "x" : "dots",
                               role: .secondary, material: material, inline: true) { setMenu(!menuOpen) }
                .accessibilityIdentifier("button-menu")
                .accessibilityValue(menuOpen ? "Expanded" : "Collapsed")
            VStack(spacing: 8) {
                MeminaActionButton(title: "Edit thought", icon: "pencil", role: .secondary, material: material, inline: true) {
                    report("Edit thought"); setMenu(false)
                }.accessibilityIdentifier("button-menu-edit")
                MeminaActionButton(title: "Copy", icon: "copy", role: .secondary, material: material, inline: true) {
                    report("Copy study"); setMenu(false)
                }
                MeminaActionButton(title: "Remove", icon: "trash", role: .destructive, material: material, inline: true) {
                    report("Remove study"); setMenu(false)
                }
            }.padding(10).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { menuHeight = $0 }
                .opacity(menuOpen ? 1 : 0)
                .offset(y: !menuOpen && !reduced ? -24 : 0)
                .frame(height: menuOpen ? menuHeight : 0, alignment: .top)
                .clipped().allowsHitTesting(menuOpen).accessibilityHidden(!menuOpen)
        }.background(Color(hex: 0x1B1B1B), in: RoundedRectangle(cornerRadius: 18))
    }

    private var rows: some View {
        VStack(spacing: 12) {
            Button { report("Opened a thought") } label: {
                HStack(alignment: .center, spacing: 14) {
                    MeminaPieceIcon("file-text", size: 24)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("A thought worth keeping").font(MeminaPieceFont.headline)
                        Text("Open the original conversation").font(MeminaPieceFont.subheadline)
                            .foregroundStyle(MeminaPieceTheme.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    MeminaPieceIcon("chevron-right", size: 18)
                }.fixedSize(horizontal: false, vertical: true)
            }.buttonStyle(MeminaButtonStyle(material: material, role: .secondary))
                .accessibilityIdentifier("button-action-row")
            MeminaActionButton(title: "Load more", role: .quiet, material: material, size: .compact) {
                report("Requested the next page")
            }.accessibilityIdentifier("button-load-more")
        }
    }

    @ViewBuilder private func actionPair<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if type.isAccessibilitySize { VStack(spacing: 12, content: content) }
        else { HStack(spacing: 12, content: content) }
    }
    private func iconRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 18, content: content).frame(maxWidth: .infinity)
    }
    private func report(_ value: String) { taps += 1; lastAction = value }

    private func saveDraft() {
        let shouldFail = failNext
        failNext = false
        save.save(value: draft, resourceID: resource, operation: { id, value in
            // Authored study latency only. Production callers supply their operation.
            try await Task.sleep(for: .milliseconds(900))
            try Task.checkCancellation()
            if shouldFail { throw StudyFailure.requested }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("memina-button-study-\(id).txt")
            try Data(value.utf8).write(to: url, options: .atomic)
            return try String(contentsOf: url, encoding: .utf8)
        }, onSaved: { value in savedText = value; report("Thought saved") })
    }
    nonisolated private enum StudyFailure: LocalizedError {
        case requested
        var errorDescription: String? { "The thought was not saved\nYour text is still here" }
    }
}

#Preview("Button studio") {
    MeminaPiecesLibrary(initial: .buttons)
}
#Preview("Button studio reduced motion") {
    ScrollView { MeminaButtonGallery().padding(20) }
        .environment(\.meminaPieceReduceMotion, true)
        .background(MeminaPieceTheme.background).preferredColorScheme(.dark)
}

/// Selection belongs to the surrounding gallery control, never the sample fill.
private struct MeminaButtonMaterialSample: View {
    let material: MeminaButtonMaterial
    var body: some View {
        MeminaButtonFace(material: material, role: .primary, size: .regular,
                         pressed: false, enabled: true, highContrast: false) {
            Capsule().fill(.foreground).frame(width: 30, height: 4)
                .frame(width: 95, height: 53)
        }
        .scaleEffect(0.4)
        .frame(width: 38, height: 22)
        .accessibilityHidden(true)
    }
}

#Preview("Memina button materials") {
    VStack(spacing: 28) {
        ForEach(MeminaButtonMaterial.allCases) { material in
            MeminaActionButton(title: "Save changes", icon: "checkmark", material: material) {}
        }
    }.padding(24).background(MeminaPieceTheme.background).preferredColorScheme(.dark)
}
#endif
