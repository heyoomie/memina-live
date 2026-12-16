#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import AVFoundation

nonisolated struct MeminaStudioConversation: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let summary: String
    let when: String
    let saved: Bool
    let recent: Bool
    static let examples: [Self] = [
        .init(id: "plan", title: "Next week's plan", summary: "Three ideas to return to on Thursday", when: "Today, 09:30", saved: true, recent: true),
        .init(id: "walk", title: "A walk after work", summary: "A quieter route and a place for dinner", when: "Yesterday, 18:10", saved: false, recent: true),
        .init(id: "chapter", title: "The next chapter", summary: "Making room for a new project", when: "Tuesday, 11:20", saved: true, recent: true),
        .init(id: "weekend", title: "Weekend away", summary: "A train, a small bag and two free days", when: "Last week", saved: false, recent: false),
        .init(id: "design", title: "The first drawings", summary: "Keep the conversation at the center", when: "Last week", saved: true, recent: false),
        .init(id: "lunch", title: "Lunch together", summary: "A place close enough to walk", when: "Last month", saved: false, recent: false),
        .init(id: "book", title: "A book to remember", summary: "One recommendation for the next trip", when: "Last month", saved: true, recent: false),
        .init(id: "idea", title: "A small idea", summary: "Try a simpler version first", when: "Last month", saved: false, recent: false),
        .init(id: "morning", title: "A slower morning", summary: "Leave enough time before the meeting", when: "Last month", saved: false, recent: false)
    ]
}

struct MeminaStudioConversationRow: View {
    let item: MeminaStudioConversation
    let id: String
    var usesSwipeGesture = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.title).font(MeminaPieceFont.headline)
                    Text(item.when).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if item.saved { MeminaPieceIcon("bookmark.fill", size: 17).foregroundStyle(MeminaPieceTheme.muted) }
                MeminaPieceIcon("chevron-right", size: 17).foregroundStyle(MeminaPieceTheme.muted)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                .background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 16))
        }.modifier(MeminaStudioRowFeedback(swipe: usesSwipeGesture)).accessibilityIdentifier(id)
    }
}

struct MeminaStudioDetail: View {
    let item: MeminaStudioConversation
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioSheetHeader("Conversation", close: close)
            VStack(alignment: .leading, spacing: 14) {
                Text(item.title).font(MeminaPieceFont.largeTitle).accessibilityIdentifier("studio-detail-title")
                Text(item.when).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                Text(item.summary).font(MeminaPieceFont.body)
            }.padding(.horizontal, 20).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            .presentationCornerRadius(28).preferredColorScheme(.dark)
    }
}

struct MeminaStudioSheets: View {
    @State private var presented = false
    @State private var saved = "Plan next week together"
    @State private var draft = ""
    @State private var askDiscard = false
    @State private var detent: PresentationDetent = .medium
    @State private var operation = MeminaControlSaveOperation<String, UUID>()
    @State private var key = UUID()
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var dirty: Bool { draft != saved }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MeminaStudioCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A thought for later").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                    Text(saved).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("studio-sheet-saved-text")
                }
            }
            MeminaStudioAction(title: "Open note", icon: "pencil", id: "studio-sheet-open") {
                draft = saved; askDiscard = false; operation.invalidate(); detent = .medium; presented = true
            }
            if operation.phase == .succeeded { MeminaStudioResult(title: "Changes saved", id: "studio-sheet-saved") }
            Text("Drag the handle to expand or close the panel").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $presented, onDismiss: { if operation.phase.isRunning { operation.invalidate() } }) {
            VStack(spacing: 0) {
                MeminaStudioSheetHeader("Edit thought") { close() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        MeminaStudioInput(title: "Thought", text: $draft, id: "studio-sheet-draft", help: "Your changes stay here until you save", limit: 160, multiline: true, enabled: !operation.phase.isRunning)
                        if dirty { Text("Save or discard changes before closing").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.warning) }
                        if askDiscard {
                            MeminaStudioResult(title: "Discard your changes?", detail: "The saved thought will stay as it was", icon: "exclamation-mark", color: MeminaPieceTheme.warning, id: "studio-sheet-discard-question")
                            HStack(spacing: 10) {
                                MeminaStudioAction(title: "Keep editing", id: "studio-sheet-keep", role: .secondary, compact: true) { askDiscard = false }
                                MeminaStudioAction(title: "Discard", icon: "trash", id: "studio-sheet-discard", role: .destructive, compact: true) { draft = saved; presented = false }
                            }
                        }
                        MeminaStudioAction(title: detent == .large ? "Make panel smaller" : "Expand panel", icon: "chevron-down", id: "studio-sheet-expand", role: .secondary, compact: true, inline: true) {
                            withAnimation(reduced ? nil : .spring(duration: 0.28, bounce: 0)) { detent = detent == .large ? .medium : .large }
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 24)
                }.scrollDismissesKeyboard(.interactively)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                MeminaStudioAction(title: "Save changes", icon: "checkmark", id: "studio-sheet-save", phase: operation.phase) {
                    MeminaStudioKeyboard.dismiss(); askDiscard = false
                    operation.save(value: draft, resourceID: key, operation: { key, text in try await MeminaStudioStorage.write(text, key: key) }, onSaved: { value in saved = value; presented = false })
                }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !dirty)
                    .padding(20).background(MeminaPieceTheme.background)
            }
            .foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .environment(\.meminaButtonAccent, accent).environment(\.meminaPieceReduceMotion, reduced)
            .presentationDetents([.medium, .large], selection: $detent).presentationDragIndicator(.visible)
            .presentationCornerRadius(28).interactiveDismissDisabled(dirty || operation.phase.isRunning)
            .preferredColorScheme(.dark)
        }.onDisappear { operation.invalidate() }
    }
    private func close() {
        guard !operation.phase.isRunning else { return }
        MeminaStudioKeyboard.dismiss()
        if dirty { askDiscard = true; detent = .large } else { presented = false }
    }
}

struct MeminaStudioDialogs: View {
    enum Decision: String, Identifiable { case save, delete; var id: String { rawValue } }
    @State private var decision: Decision?
    @State private var deleted = false
    @State private var saved = false
    @State private var key = UUID()
    @State private var save = MeminaControlSaveOperation<String, UUID>()
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(deleted ? "Conversation removed" : "Next week's plan").font(MeminaPieceFont.title3)
                        .foregroundStyle(deleted ? MeminaPieceTheme.muted : MeminaPieceTheme.text)
                        .accessibilityIdentifier("studio-dialog-item")
                    Text(deleted ? "Restore it to try again" : "A decision before a change becomes final").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                }
            }
            MeminaStudioAction(title: saved ? "Changes saved" : "Review changes", icon: "checkmark", id: "studio-dialog-save", phase: saved ? .succeeded : .idle) { decision = .save; save.invalidate() }.disabled(deleted)
            MeminaStudioAction(title: "Delete conversation", icon: "trash", id: "studio-dialog-delete", role: .destructive) { decision = .delete }.disabled(deleted)
            if deleted {
                MeminaStudioAction(title: "Restore conversation", icon: "refresh", id: "studio-dialog-restore", role: .secondary) { deleted = false }
            }
            if saved { MeminaStudioResult(title: "Changes saved", id: "studio-dialog-result") }
        }.sheet(item: $decision) { choice in
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    MeminaPieceIcon(choice == .delete ? "trash" : "checkmark", size: 28)
                        .foregroundStyle(choice == .delete ? MeminaPieceTheme.error : accent.tint)
                    Spacer()
                    MeminaStudioIconButton("Close confirmation", icon: "xmark", id: "studio-dialog-close") { decision = nil }
                        .disabled(save.phase.isRunning)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(choice == .delete ? "Delete this conversation?" : "Save these changes?").font(MeminaPieceFont.largeTitle)
                    Text(choice == .delete ? "The conversation will leave this list. You can restore it here." : "Your updated note will replace the earlier version.").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
                }.fixedSize(horizontal: false, vertical: true)
                if let error = save.phase.error { MeminaStudioResult(title: "Couldn't save", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error) }
                VStack(spacing: 10) {
                    MeminaStudioAction(title: choice == .delete ? "Delete conversation" : "Save changes", icon: choice == .delete ? "trash" : "checkmark", id: "studio-dialog-confirm", role: choice == .delete ? .destructive : .primary, phase: save.phase) {
                        if choice == .delete { deleted = true; decision = nil }
                        else { save.save(value: "Next week's plan", resourceID: key, operation: { key, text in try await MeminaStudioStorage.write(text, key: key) }, onSaved: { _ in saved = true; decision = nil }) }
                    }
                    MeminaStudioAction(title: "Cancel", id: "studio-dialog-cancel", role: .secondary) { decision = nil }.disabled(save.phase.isRunning)
                }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
                .environment(\.meminaButtonAccent, accent).environment(\.meminaPieceReduceMotion, reduced)
                .presentationDetents([.height(460), .large]).presentationDragIndicator(.visible)
                .presentationBackground(MeminaPieceTheme.background)
                .presentationCornerRadius(28).interactiveDismissDisabled(save.phase.isRunning).preferredColorScheme(.dark)
        }.onDisappear { save.invalidate() }
    }
}

/// Author-generated audio, independent of all recordings. The AVAudioPlayer clock drives the card.
@MainActor enum MeminaStudioAudio {
    static let data: MeminaConversationAudio = make()
    private static func make() -> MeminaConversationAudio {
        let duration = 12.0, rate = 16_000.0
        let id = UUID(uuidString: "C0AFC0AF-1234-4567-8901-C0AFC0AFC0AF")!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("memina-component-card-tone.wav")
        var peaks = Array(repeating: 0.0, count: 72)
        if let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
           let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * duration)),
           let samples = buffer.floatChannelData?[0] {
            buffer.frameLength = buffer.frameCapacity
            for index in 0..<Int(buffer.frameLength) {
                let t = Double(index) / rate
                let envelope = pow(sin(t * 1.7) * cos(t * 0.63), 2)
                let value = Float(sin(t * .pi * 440) * 0.012 * envelope)
                samples[index] = value
                let bucket = min(peaks.count - 1, index * peaks.count / Int(buffer.frameLength))
                peaks[bucket] = max(peaks[bucket], min(1, Double(abs(value)) / 0.012))
            }
            do { let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: buffer) }
            catch { /* The transport presents its real unavailable-file state. */ }
        }
        return .init(recordingID: id, revision: id, title: "Playback sample", audioURL: url, duration: duration, peaks: peaks,
                     speakers: [.init(id: "sample", name: "Sample", colorHex: MeminaReferenceColors.blue)], segments: [])
    }
}

struct MeminaStudioCards: View {
    @State private var bookmarked = false
    @State private var expanded = false
    @State private var menu = false
    @State private var copied = false
    @State private var transport = MeminaConversationTransport(data: MeminaStudioAudio.data)
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioCard {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Next week's plan").font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                            Text("Today, 09:30").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                        }
                        Spacer(minLength: 0)
                        MeminaStudioIconButton(bookmarked ? "Remove bookmark" : "Bookmark", icon: bookmarked ? "bookmark.fill" : "bookmark", id: "studio-card-bookmark", selected: bookmarked) { bookmarked.toggle() }
                    }
                    Text("Three ideas to return to on Thursday. A little less noise, a clearer first step, and time to look at it together.")
                        .font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Text("Playback sample").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                            Spacer()
                            Text("\(clock(transport.time)) / 00:12").font(MeminaPieceFont.caption).monospacedDigit().foregroundStyle(MeminaPieceTheme.muted)
                                .accessibilityIdentifier("studio-card-time").accessibilityValue(String(Int(transport.time)))
                        }
                        MeminaStudioScrubber(value: Binding(get: { transport.time }, set: { transport.seek($0) }), total: transport.data.duration, id: "studio-card-seek")
                        HStack(spacing: 10) {
                            MeminaStudioAction(title: transport.phase == .playing ? "Pause" : transport.phase == .ended ? "Play again" : "Play", icon: transport.phase == .playing ? "player-pause" : "player-play", id: "studio-card-play", role: transport.phase == .playing ? .pending : .primary, compact: true, inline: true) {
                                if transport.phase == .playing { transport.pause() } else { transport.play() }
                            }
                            MeminaStudioIconButton("More actions", icon: "dots", id: "studio-card-menu", selected: menu) { menu.toggle() }
                        }
                    }
                    MeminaStudioReveal(open: menu) {
                        VStack(spacing: 8) {
                            MeminaStudioAction(title: expanded ? "Hide summary" : "Read summary", icon: "file-text", id: "studio-card-summary", role: .secondary, compact: true, inline: true) { expanded.toggle(); menu = false }
                            MeminaStudioAction(title: copied ? "Copied" : "Copy title", icon: "copy", id: "studio-card-copy", role: copied ? .success : .secondary, compact: true, inline: true) {
                                UIPasteboard.general.string = "Next week's plan"; copied = true; menu = false
                            }
                        }
                    }
                    if expanded { Text("Start with one drawing. Bring it to Thursday's conversation. Keep the next decision small.").font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("studio-card-expanded") }
                }
            }
            if bookmarked { MeminaStudioResult(title: "Bookmarked", detail: "Tap the bookmark again to remove it", id: "studio-card-saved") }
            if copied { MeminaStudioResult(title: "Title copied", id: "studio-card-copied") }
            if let error = transport.error { MeminaStudioResult(title: "Playback unavailable", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error, id: "studio-card-error") }
        }.animation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0), value: menu)
            .animation(reduced ? nil : .easeOut(duration: 0.2), value: expanded)
            .onChange(of: scene) { _, phase in if phase != .active { transport.pause() } }
            .onDisappear { transport.stop() }
    }
    private func clock(_ seconds: Double) -> String { String(format: "%02d:%02d", Int(seconds) / 60, Int(seconds) % 60) }
}

struct MeminaStudioScrubber: View {
    @Binding var value: Double
    let total: Double
    let id: String
    @Environment(\.meminaButtonAccent) private var accent
    var body: some View {
        GeometryReader { geometry in
            let progress = max(0, min(1, value / max(total, 0.001)))
            ZStack(alignment: .leading) {
                Capsule().fill(MeminaPieceTheme.control).frame(height: 5)
                Capsule().fill(accent.tint).frame(width: geometry.size.width * progress, height: 5)
                Circle().fill(accent.tint).frame(width: 14, height: 14).offset(x: max(0, min(geometry.size.width - 14, geometry.size.width * progress - 7)))
            }.frame(maxHeight: .infinity).contentShape(.rect)
                .onTapGesture(coordinateSpace: .local) { point in value = min(total, max(0, point.x / max(1, geometry.size.width) * total)) }
                .gesture(DragGesture(minimumDistance: 8).onChanged { event in
                    guard abs(event.translation.width) > abs(event.translation.height) else { return }
                    value = min(total, max(0, event.location.x / max(1, geometry.size.width) * total))
                })
        }.frame(height: 44).accessibilityElement(children: .ignore).accessibilityLabel("Playback position")
            .accessibilityValue("\(Int(value)) of \(Int(total)) seconds").accessibilityIdentifier(id)
            .accessibilityAdjustableAction { direction in
                if direction == .increment { value = min(total, value + 1) }
                if direction == .decrement { value = max(0, value - 1) }
            }
    }
}

struct MeminaStudioRows: View {
    @State private var items = MeminaStudioConversation.examples
    @State private var count = 3
    @State private var open: AnyHashable?
    @State private var archived: (item: MeminaStudioConversation, index: Int)?
    @State private var detail: MeminaStudioConversation?
    @State private var loading = MeminaControlSaveOperation<Int, String>()
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Swipe left for Archive, or tap to open").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
            if let archived {
                HStack(alignment: .center, spacing: 10) {
                    MeminaStudioResult(title: "Archived", detail: archived.item.title, icon: "archive", color: MeminaPieceTheme.warning, id: "studio-row-archived")
                    MeminaStudioAction(title: "Undo", id: "studio-row-undo", role: .secondary, compact: true, inline: true) {
                        if !items.contains(where: { $0.id == archived.item.id }) { items.insert(archived.item, at: min(items.count, archived.index)) }
                        self.archived = nil
                    }.frame(maxWidth: 100)
                }
            }
            ForEach(items.prefix(count)) { item in
                MeminaSwipeActionRow(id: item.id,
                    trailing: [.init("Archive", systemImage: "archive", tint: Color(hex: MeminaReferenceColors.coral)) { archive(item) }],
                    open: $open, style: .standard) {
                        MeminaStudioConversationRow(item: item, id: "studio-row-\(item.id)", usesSwipeGesture: true) {
                            if open != nil { open = nil } else { detail = item }
                        }
                    }.accessibilityIdentifier("studio-swipe-\(item.id)")
            }
            if count < items.count {
                MeminaStudioAction(title: "Load more", icon: "plus", id: "studio-row-more", role: .secondary, phase: loading.phase.isRunning ? .running : .idle) {
                    open = nil
                    loading.save(value: count, resourceID: "rows", operation: { _, count in try await Task.sleep(for: .milliseconds(500)); return count + 3 }, onSaved: { value in count = min(items.count, value) })
                }
            } else { Text("All conversations shown").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("studio-row-end") }
            Text("\(min(count, items.count)) of \(items.count)").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("studio-row-count")
        }.animation(reduced ? nil : .easeOut(duration: 0.2), value: items)
            .sheet(item: $detail) { item in MeminaStudioDetail(item: item) { detail = nil } }
            .onDisappear { loading.invalidate() }
    }
    private func archive(_ item: MeminaStudioConversation) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        archived = (item, index); items.remove(at: index); open = nil
    }
}
#endif
