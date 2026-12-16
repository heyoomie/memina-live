#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

/// Local, interactive examples for review. Debug builds open it with -memina-component-lab
struct MeminaPiecesLibrary: View {
    enum Piece: String, CaseIterable, Identifiable {
        case studio, buttons, reaction, thought, field, dates, reply, hold, commit, outcome, segments, status, swipe, dock, toast
        #if DEBUG
        case selectedMotion
        #endif
        var id: String { rawValue }
        var title: String {
            switch self {
            #if DEBUG
            case .selectedMotion: "Selected motion"
            #endif
            case .studio: "Component studio"
            case .buttons: "Button studio"
            case .reaction: "Reaction Toggle"
            case .thought: "Thought Orb"
            case .field: "Form Field"
            case .dates: "Date Range Picker"
            case .reply: "Streaming Reply"
            case .hold: "Hold to Confirm"
            case .commit: "Commit Button"
            case .outcome: "Outcome Screen"
            case .segments: "Glass Segments"
            case .status: "Status Morph"
            case .swipe: "Swipe Action Row"
            case .dock: "Floating Dock"
            case .toast: "Toast"
            }
        }
        var detail: String {
            switch self {
            #if DEBUG
            case .selectedMotion: "18 transferred native components"
            #endif
            case .studio: "Everyday controls and complete working flows"
            case .buttons: "Three directions and every button family"
            case .reaction: "Save, like and confirm"
            case .thought: "Thinking with our Ice particles"
            case .field: "Focus, validation and character limits"
            case .dates: "Choose a range across months"
            case .reply: "Stream, copy and regenerate"
            case .hold: "Hold to complete or release to cancel"
            case .commit: "Loading, success and retry"
            case .outcome: "Success, failure and empty states"
            case .segments: "Tap or drag the glass indicator"
            case .status: "A continuous arc becomes a result"
            case .swipe: "Reveal actions or swipe all the way"
            case .dock: "Tap or scrub between destinations"
            case .toast: "Feedback with a reversible action"
            }
        }
    }

    @State private var selected: MeminaLibraryEntry?
    @State private var libraryScroll = MeminaLibraryScroll()
    @State private var studioNotices = MeminaStudioNotices()
    @State private var still = false
    @State private var largeText = false
    @State private var studioKeyboardVisible = false
    @State private var settings = false
    @State private var query = ""
    @State private var group: MeminaLibraryEntry.Group = .all
    @State private var favoritesOnly = false
    @State private var catalogLimit = 12
    @State private var catalogAtTop = true
    @State private var catalogRecents: [String] = []
    @State private var resetApplied = false
    @AppStorage("memina.componentLibrary.favorites.v1") private var favoriteIDs = "[]"
    @AppStorage("memina.componentLibrary.recent.v1") private var recentIDs = "[]"
    @Environment(\.meminaPieceReduceMotion) private var systemStill
    @Environment(\.dynamicTypeSize) private var systemText
    private var favorites: Set<String> { Set(MeminaLibraryCatalog.decode(favoriteIDs)) }

    init(initial: Piece? = nil) {
        var entry: MeminaLibraryEntry?
        if initial == .studio {
            let key = MeminaLaunchOptions.current.value(after: .study) ?? "fields"
            entry = MeminaLibraryCatalog.entries.first { $0.kind == .study && $0.key == key }
        } else if initial == .buttons {
            entry = MeminaLibraryCatalog.entries.first { $0.kind == .button && $0.key == "actions" }
        } else if let initial {
            entry = MeminaLibraryCatalog.entries.first { $0.kind == .piece && $0.key == initial.rawValue }
                ?? .init(kind: .piece, key: initial.rawValue, title: initial.title, detail: initial.detail, group: .motion, icon: "wave-sine")
        }
        _selected = State(initialValue: entry)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if selected != nil {
                    MeminaStudioIconButton("All components", icon: "chevron-left", id: "pieces-back") {
                        MeminaStudioKeyboard.dismiss(); studioNotices.dismiss(); selected = nil
                    }
                }
                Text("Components").font(MeminaPieceFont.title3).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("library-title")
                Spacer(minLength: 0)
                if let selected {
                    MeminaStudioIconButton(favorites.contains(selected.id) ? "Remove from favorites" : "Save component",
                        icon: favorites.contains(selected.id) ? "bookmark.fill" : "bookmark", id: "library-save-current", selected: favorites.contains(selected.id)) { toggleFavorite(selected.id) }
                } else {
                    MeminaStudioIconButton(favoritesOnly ? "Show all components" : "Show favorites",
                        icon: favoritesOnly ? "bookmark.fill" : "bookmark", id: "library-favorites", selected: favoritesOnly) { favoritesOnly.toggle() }
                }
                MeminaStudioIconButton("Preview settings", icon: "settings", id: "pieces-settings") { MeminaStudioKeyboard.dismiss(); settings = true }
            }.padding(.horizontal, 12).padding(.vertical, 8)
            GeometryReader { geometry in
                ZStack {
                    // Keep this scroll view alive while inspecting a component.
                    ScrollView {
                        MeminaLibraryBrowser(query: $query, group: $group, favoritesOnly: $favoritesOnly,
                            limit: $catalogLimit, favorites: favorites, recent: catalogRecents,
                            open: open, toggleFavorite: toggleFavorite)
                            .frame(width: max(1, geometry.size.width - 40), alignment: .leading)
                            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
                    }
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        geometry.contentOffset.y + geometry.contentInsets.top <= 1
                    } action: { _, atTop in
                        catalogAtTop = atTop
                        if atTop && selected == nil { catalogRecents = MeminaLibraryCatalog.decode(recentIDs) }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("library-scroll")
                    .opacity(selected == nil ? 1 : 0)
                    .allowsHitTesting(selected == nil)
                    .accessibilityHidden(selected != nil)

                    if let selected {
                        ScrollViewReader { proxy in
                            ScrollView {
                                destination(selected).id(selected.kind.rawValue)
                                    .frame(width: max(1, geometry.size.width - 40), alignment: .leading)
                                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24).id("pieces-top")
                            }
                            .onChange(of: libraryScroll.topRequest) { _, _ in proxy.scrollTo("pieces-top", anchor: .top) }
                            .scrollDismissesKeyboard(.interactively)
                            .accessibilityIdentifier("pieces-content")
                        }
                    }
                }.overlay(alignment: .bottom) { MeminaStudioNoticeHost(model: studioNotices) }
            }
            if selected != nil && studioKeyboardVisible {
                Button { MeminaStudioKeyboard.dismiss() } label: {
                    MeminaPieceLabel("Done editing", icon: "checkmark").font(MeminaPieceFont.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("studio-keyboard-done")
                    .padding(.horizontal, 20).background(MeminaPieceTheme.background)
            }
        }
        .sheet(isPresented: $settings) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Preview settings").font(MeminaPieceFont.title3)
                    Spacer(minLength: 0)
                    MeminaStudioIconButton("Close settings", icon: "xmark", id: "pieces-settings-close") { settings = false }
                }.padding(.bottom, 8)
                MeminaStudioToggle(title: "Reduce motion", detail: "Keep changes visible with gentler movement", value: $still, id: "pieces-motion")
                MeminaStudioToggle(title: "Large text", detail: "Text also follows your phone settings", value: $largeText, id: "pieces-type")
                Spacer(minLength: 0)
            }.padding(20).foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
                .presentationBackground(MeminaPieceTheme.background).presentationDetents([.height(300), .large])
                .presentationDragIndicator(.visible).presentationCornerRadius(24).preferredColorScheme(.dark)
        }
        .onAppear {
            if !resetApplied {
                resetApplied = true
                if MeminaLaunchOptions.current.contains(.libraryCleanStart) { favoriteIDs = "[]"; recentIDs = "[]" }
                catalogRecents = MeminaLibraryCatalog.decode(recentIDs)
                if let selected { remember(selected.id) }
            }
        }
        // Updating offscreen recents would move the rows the user is returning to.
        .onChange(of: selected?.id) { _, current in
            if current == nil && catalogAtTop { catalogRecents = MeminaLibraryCatalog.decode(recentIDs) }
        }
        .onChange(of: recentIDs) { _, _ in
            if selected == nil && catalogAtTop { catalogRecents = MeminaLibraryCatalog.decode(recentIDs) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in studioKeyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in studioKeyboardVisible = false }
        .environment(studioNotices).environment(libraryScroll).environment(\.meminaStudioActive, true)
        .buttonStyle(MeminaButtonFeedbackStyle()).font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.text)
        .background(MeminaPieceTheme.background.ignoresSafeArea()).tint(MeminaButtonAccent.memina.tint)
        .environment(\.colorScheme, .dark).environment(\.meminaPieceReduceMotion, still || systemStill)
        .environment(\.dynamicTypeSize, largeText ? .accessibility3 : systemText)
    }

    @ViewBuilder private func destination(_ entry: MeminaLibraryEntry) -> some View {
        switch entry.kind {
        case .study:
            MeminaComponentStudio(initialStudy: MeminaComponentStudio.Study(rawValue: entry.key), onSelection: { study in
                if let value = MeminaLibraryCatalog.entries.first(where: { $0.kind == .study && $0.key == study.rawValue }) { selected = value; remember(value.id) }
            })
        case .button:
            MeminaButtonGallery(initialFamily: MeminaButtonGallery.Family(rawValue: entry.key), onFamilySelection: { family in
                if let value = MeminaLibraryCatalog.entries.first(where: { $0.kind == .button && $0.key == family.rawValue }) { selected = value; remember(value.id) }
            })
        case .piece:
            if let piece = Piece(rawValue: entry.key) { MeminaPieceDemo(piece: piece) }
        case .reference:
            #if DEBUG
            if let number = Int(entry.key) { MeminaSelectedComponentLibrary.study(number) }
            #endif
        }
    }
    private func open(_ entry: MeminaLibraryEntry) { MeminaStudioKeyboard.dismiss(); selected = entry; remember(entry.id) }
    private func remember(_ id: String) {
        var list = MeminaLibraryCatalog.decode(recentIDs); list.removeAll { $0 == id }; list.insert(id, at: 0)
        recentIDs = MeminaLibraryCatalog.encode(Array(list.prefix(6)))
    }
    private func toggleFavorite(_ id: String) {
        var ids = favorites
        if !ids.insert(id).inserted { ids.remove(id) }
        favoriteIDs = MeminaLibraryCatalog.encode(ids.sorted())
    }
}

struct MeminaPieceDemo: View {
    let piece: MeminaPiecesLibrary.Piece
    @ViewBuilder var body: some View {
        switch piece {
        #if DEBUG
        case .selectedMotion: MeminaSelectedComponentLibrary()
        #endif
        case .studio: MeminaComponentStudio()
        case .buttons: MeminaButtonGallery()
        case .reaction: ReactionDemo()
        case .thought: ThoughtDemo()
        case .field: FieldDemo()
        case .dates: DatesDemo()
        case .reply: ReplyDemo()
        case .hold: HoldDemo()
        case .commit: CommitDemo()
        case .outcome: OutcomeDemo()
        case .segments: SegmentsDemo()
        case .status: StatusDemo()
        case .swipe: SwipeDemo()
        case .dock: DockDemo()
        case .toast: ToastDemo()
        }
    }
}

private struct DemoNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true) }
}

private struct DemoButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(title, action: action)
            .buttonStyle(MDSActionStyle(role: .secondary, expands: true))
    }
}

private struct DemoChoices: View {
    @ScaledMetric(relativeTo: .body) private var minimumWidth: CGFloat = 110
    let values: [String]
    @Binding var selection: Int
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 8)], spacing: 8) {
            ForEach(values.indices, id: \.self) { index in
                Button { selection = index } label: {
                    Text(values[index]).font(MeminaPieceFont.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8).padding(.vertical, 4)
                        .foregroundStyle(selection == index ? MeminaPieceTheme.ink : MeminaPieceTheme.text)
                        .background(selection == index ? MeminaPieceTheme.ice : MeminaPieceTheme.raised, in: .rect(cornerRadius: 12))
                }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
    }
}

private struct ReactionDemo: View {
    @State private var saved = false
    @State private var liked = false
    @State private var bare = false
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("A conversation worth keeping").font(MeminaPieceFont.headline)
            MeminaReactionToggle(isOn: $saved, systemImage: "bookmark", count: 12, confirmation: "Saved")
                .accessibilityIdentifier("reaction-save")
            MeminaReactionToggle(isOn: $liked, count: 24, confirmation: "Liked", tint: MeminaPieceTheme.error)
                .accessibilityIdentifier("reaction-like")
            MeminaReactionToggle(isOn: $bare, systemImage: "bookmark", confirmation: "Saved", style: .init(fill: MeminaPieceTheme.ice, isContained: false))
                .accessibilityIdentifier("reaction-bare")
            DemoNote("Tap again to undo\nThe count and confirmation follow the same bound value")
        }.padding(.vertical, 24)
    }
}

/// Swift Pieces thinking-pill behavior on the selected independent Metal particle renderer
struct MeminaParticleThought: View {
    enum Step: String, CaseIterable { case thinking = "Thinking", searching = "Searching", reading = "Reading", writing = "Writing", done = "Ready" }
    var step: Step = .thinking
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 48
    var body: some View {
        HStack(spacing: 10) {
            MeminaAssistantOrb(size: markSize, palette: .ice, style: .particles, reduceMotionOverride: reduceMotion)
            Text(step.rawValue).font(MeminaPieceFont.body).contentTransition(.opacity)
            if step != .done {
                MeminaThinkingDots(size: 4, spacing: 4, reduceMotion: reduceMotion)
            } else { MeminaPieceIcon("checkmark", size: 18).foregroundStyle(MeminaPieceTheme.success) }
        }.padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 6)
            .background(MeminaPieceTheme.surface, in: .capsule)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: step)
            .accessibilityElement(children: .ignore).accessibilityLabel("Memina assistant").accessibilityValue(step.rawValue)
    }
}

private struct ThoughtDemo: View {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var choice = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            MeminaAssistantOrb(size: 160, palette: .ice, style: .particles, reduceMotionOverride: reduceMotion)
                .frame(maxWidth: .infinity).padding(.vertical, 24)
            MeminaParticleThought(step: MeminaParticleThought.Step.allCases[choice]).frame(maxWidth: .infinity)
            DemoChoices(values: MeminaParticleThought.Step.allCases.map(\.rawValue), selection: $choice)
            DemoNote("Demo states\nThe particle orb keeps the selected Ice palette")
        }
    }
}

private struct FieldDemo: View {
    @State private var email = ""
    @State private var note = ""
    @State private var reveals = false
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MeminaFormField("Email", text: $email, prompt: "name@example.com", help: "Where a draft could be sent", leading: Image(MeminaPieceIcon.asset("envelope")), validate: {
                $0.contains("@") && $0.contains(".") ? nil : "Enter a valid email address"
            }, textContentType: .emailAddress, keyboardType: .emailAddress, submitLabel: .done)
            MeminaFormField("Details", text: $note, help: "Up to 80 characters", limit: 80, axis: .vertical)
            MeminaFormField("Read only", text: .constant("A saved conversation"), axis: .vertical).disabled(true)
            DemoButton("Validate") { reveals = true; dismissKeyboard() }
            DemoButton("Fill valid example") { email = "alex@example.com"; note = "Send the meeting summary"; dismissKeyboard() }
            DemoButton("Reset fields") { email = ""; note = ""; reveals = false; dismissKeyboard() }
        }.meminaFormFieldRevealsErrors(reveals)
    }
    private func dismissKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

private struct DatesDemo: View {
    @State private var selection: ClosedRange<Date>?
    var body: some View {
        MeminaDateRangePicker(selection: $selection)
    }
}

private struct ReplyDemo: View {
    @State private var text = ""
    @State private var phase: MeminaStreamingReply.Phase = .thinking
    @State private var generation = 0
    @State private var running = false
    @State private var copied = false
    private var replyStyle: MeminaStreamingReply.Style {
        var style = MeminaStreamingReply.Style(); style.assistantName = "Memina"; return style
    }
    private let sample = "You agreed to review the **prototype** on Friday\n\nPrepare the updated screens and send Alex a short summary before the meeting"
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MeminaStreamingReply(text: .constant("What did we decide?"), role: .user)
            MeminaStreamingReply(text: $text, phase: phase, style: replyStyle) { action in
                if action == .regenerate { restart() } else { copied = true }
            }.frame(minHeight: 140, alignment: .top)
            DemoButton(running ? "Stop stream" : "Start stream") {
                if running { running = false; phase = .done } else { restart() }
            }
            DemoButton("Simulate interruption") { running = false; phase = .error("Reply interrupted"); generation += 1 }
            DemoButton(copied ? "Copied" : "Copy reply") { UIPasteboard.general.string = text; copied = true }
                .disabled(text.isEmpty)
            DemoNote("Local sample text\nLong press the reply for Copy and Regenerate")
        }
        .task(id: "\(generation)-\(running)") {
            guard running else { return }
            text = ""; phase = .thinking; copied = false
            do {
                try await Task.sleep(for: .milliseconds(650))
                phase = .streaming
                for word in sample.components(separatedBy: " ") {
                    try await Task.sleep(for: .milliseconds(100))
                    text += (text.isEmpty ? "" : " ") + word
                }
                phase = .done; running = false
            } catch { /* Leaving the page or stopping cancels the demo stream */ }
        }
    }
    private func restart() { generation += 1; running = true }
}

private struct HoldDemo: View {
    @State private var count = 0
    var body: some View {
        VStack(spacing: 24) {
            MeminaHoldToConfirm(title: "Hold to confirm") { count += 1 }
                .accessibilityIdentifier("hold-confirm")
            MeminaHoldToConfirm(title: "Hold to delete", icon: "trash", committedTitle: "Deleted", tint: MeminaPieceTheme.error) { count += 1 }
                .accessibilityIdentifier("hold-delete")
            MeminaHoldToConfirm(title: "Unavailable") {}
                .disabled(true)
            Text("\(count) confirmations").font(MeminaPieceFont.body).accessibilityIdentifier("hold-count")
            DemoNote("Hold until the fill completes\nRelease early or move outside to cancel\nThese examples only update the counter")
        }.padding(.vertical, 16)
    }
}

private struct CommitDemo: View {
    @State private var phase: MeminaCommitButton.Phase = .idle
    @State private var result = 0
    @State private var running = false
    var body: some View {
        VStack(spacing: 28) {
            MeminaCommitButton("Save note", phase: $phase, successHold: .seconds(2), successTitle: "Saved") { phase = .loading; running = true }
                .accessibilityIdentifier("commit-action")
            DemoChoices(values: ["Success", "Error", "Disabled"], selection: $result)
            DemoButton("Reset") { running = false; phase = result == 2 ? .disabled : .idle }
            DemoNote("A local 1 second action\nErrors keep the button available for retry")
        }.padding(.vertical, 24)
            .onChange(of: result) { _, new in running = false; phase = new == 2 ? .disabled : .idle }
            .task(id: running) {
                guard running else { return }
                do { try await Task.sleep(for: .seconds(1)); phase = result == 1 ? .error("Try again") : .success; running = false } catch {}
            }
    }
}

private struct OutcomeDemo: View {
    private var retry: (() async -> Void)? {
        guard choice == 1 else { return nil }
        return {
            do { try await Task.sleep(for: .seconds(1)); choice = 0 } catch {}
        }
    }
    @State private var choice = 0
    @State private var completed = false
    var body: some View {
        VStack(spacing: 24) {
            DemoChoices(values: ["Success", "Failure", "Empty"], selection: $choice)
            MeminaOutcomeScreen(outcome: choice == 0 ? .success : choice == 1 ? .failure : .empty,
                title: choice == 0 ? "Note saved" : choice == 1 ? "Could not sync" : "No notes yet",
                message: choice == 0 ? "Your demo note is ready" : choice == 1 ? "Your note is safe on this device" : "Keep an idea from your next conversation",
                primaryTitle: choice == 2 ? "Create demo note" : "Continue", primaryAction: { completed = true },
                retry: retry,
                secondary: .init("Back to examples") { completed = false; choice = 2 },
                details: choice == 1 ? "Demo connection interrupted\nNo network request was sent" : nil)
                .id(choice)
            if completed { Text("Demo action completed").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.success) }
        }.onChange(of: choice) { _, _ in completed = false }
    }
}

private struct SegmentsDemo: View {
    @State private var value = "Day"
    @State private var disabled = false
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            MeminaGlassSegments(options: ["Day", "Week", "Month"], selection: $value, label: { $0 }).disabled(disabled)
            Text("Selected: \(value)").accessibilityIdentifier("segments-value")
            DemoButton(disabled ? "Enable control" : "Disable control") { disabled.toggle() }
            DemoNote("Grab the selected glass segment and drag\nTap any label to select directly")
        }.padding(.vertical, 24)
    }
}

private struct StatusDemo: View {
    @State private var choice = 0
    private let states: [MeminaStatusMorph.State] = [.idle, .loading, .success, .failure]
    var body: some View {
        VStack(spacing: 28) {
            MeminaStatusMorph(state: states[choice], captions: .init(idle: "Ready", loading: "Saving", success: "Saved", failure: "Failed"), size: 72)
                .frame(maxWidth: .infinity, minHeight: 170)
            DemoChoices(values: ["Idle", "Loading", "Success", "Failure"], selection: $choice)
            DemoNote("Choose Loading before a result to see the complete transition")
        }
    }
}

private struct SwipeDemo: View {
    @State private var open: AnyHashable?
    @State private var archived: Set<Int> = []
    @State private var pinned: Set<Int> = []
    @State private var status = "2 demo conversations"
    var body: some View {
        VStack(spacing: 14) {
            ForEach([0, 1].filter { !archived.contains($0) }, id: \.self) { index in
                MeminaSwipeActionRow(id: index,
                    leading: [.init("Pin", systemImage: "pin", tint: MeminaPieceTheme.ice) { pinned.insert(index); status = "Conversation pinned" }],
                    trailing: [.init("Archive", systemImage: "archivebox", tint: MeminaPieceTheme.text) { archived.insert(index); status = "Conversation archived" }],
                    open: $open) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(index == 0 ? "Friday review" : "Ideas with Alex").font(MeminaPieceFont.headline)
                            Text(pinned.contains(index) ? "Pinned" : "Demo conversation").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }
            }
            Text(status).font(MeminaPieceFont.footnote).accessibilityIdentifier("swipe-result")
            DemoButton("Reveal first row actions") { open = 0 }
            DemoButton("Reveal second row actions") { open = 1 }
            DemoButton("Restore demo rows") { archived = []; pinned = []; open = nil; status = "2 demo conversations" }
            DemoNote("Swipe either direction\nA full swipe performs the action at that edge")
        }
    }
}

private struct DockDemo: View {
    @State private var selection = 0
    @State private var hidden = false
    private let titles = ["Home", "Talks", "Inbox"]
    var body: some View {
        VStack(spacing: 30) {
            Text(titles[selection]).font(MeminaPieceFont.largeTitle).frame(maxWidth: .infinity, minHeight: 130).accessibilityIdentifier("dock-value")
            ScrollView(.horizontal) {
                MeminaFloatingDock(items: [.init("Home", systemImage: "house"), .init("Talks", systemImage: "waveform"), .init("Inbox", systemImage: "tray", badge: 3)], selection: $selection, scrollProgress: hidden ? 1 : 0)
                    .padding(.vertical, 35)
            }.scrollIndicators(.hidden)
            DemoButton(hidden ? "Show dock" : "Hide dock") { hidden.toggle() }
            DemoNote("Demo navigation only\nThe main 64 pt bottom panel stays as selected")
        }
    }
}

private struct ToastDemo: View {
    @State private var show = false
    @State private var kind = 0
    @State private var position = 0
    @State private var undone = false
    private let kinds: [MeminaToast.Style] = [.info, .success, .warning, .error]
    private var message: String { ["Note moved", "Note saved", "Sync paused", "Could not sync"][kind] }
    var body: some View {
        VStack(spacing: 24) {
            DemoChoices(values: ["Info", "Success", "Warning", "Error"], selection: $kind)
            DemoChoices(values: ["Top", "Bottom"], selection: $position)
            Button("Show toast") { undone = false; show = true }.buttonStyle(MDSActionStyle(role: .primary, expands: true)).disabled(show)
            Text(undone ? "Demo action undone" : "Ready to test").font(MeminaPieceFont.subheadline).accessibilityIdentifier("toast-result")
            DemoButton("Dismiss toast") { show = false }
            DemoNote("Touch to pause the timer\nSwipe toward the edge to dismiss or choose Undo")
            Color.clear.frame(height: 130)
        }.frame(maxWidth: .infinity, minHeight: 480, alignment: .top)
            .meminaToast(isPresented: $show, message: message, detail: "Local demo", style: kinds[kind], duration: 5,
                position: position == 0 ? .top : .bottom, action: .init("Undo") { undone = true })
            .onChange(of: kind) { _, _ in show = false }
            .onChange(of: position) { _, _ in show = false }
    }
}

#Preview("Component library") { MeminaPiecesLibrary() }
#Preview("Particle thinking") { MeminaPiecesLibrary(initial: .thought) }
#Preview("Commit states") { MeminaPiecesLibrary(initial: .commit) }

#Preview("Hold to confirm") { MeminaPiecesLibrary(initial: .hold) }
#endif
