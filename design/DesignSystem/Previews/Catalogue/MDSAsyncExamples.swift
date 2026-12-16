#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

struct MDSAsyncExamples: View {
    var kind: String
    @State private var pending = false
    @State private var progress = 0.0
    @State private var paused = false
    @State private var result = ""
    @State private var failed = false
    @State private var generation = UUID()
    @State private var task: Task<Void, Never>?
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.scenePhase) private var scene
    var body: some View {
        MDSExample(title: kind == "progress" ? "Upload preview" : kind == "skeleton" ? "Content placeholder" : kind == "recovery" ? "Retry without losing your place" : "One operation") {
            VStack(alignment: .leading, spacing: 20) {
                if kind == "progress" { MDSProgress(value: progress, label: paused ? "Paused" : "Upload preview") }
                else if kind == "skeleton" {
                    ZStack(alignment: .topLeading) {
                        Text("Planning the next release\nMaya and you agreed to review the notes on Thursday.")
                            .opacity(result.isEmpty || result == "Cancelled" || pending ? 0 : 1)
                            .accessibilityHidden(result.isEmpty || result == "Cancelled" || pending)
                        MDSSkeleton().opacity(pending ? 1 : 0).accessibilityHidden(!pending)
                    }.frame(minHeight: 84, alignment: .topLeading)
                }
                else if kind == "loader" && pending { HStack(spacing: 12) { MDSLoader().foregroundStyle(theme.accentText); Text("Preparing your content") } }
                if failed { Text("Could not save. Your note is still here.").foregroundStyle(theme.danger) }
                if !result.isEmpty && kind != "skeleton" { Text(result).transition(motion.reduced ? .identity : .opacity) }
                if kind == "skeleton" && result == "Cancelled" { Text(result) }
                MDSButtonGroup {
                    MDSButton(title: failed ? "Retry" : kind == "busy-action" ? "Save reminder" : "Load content", busy: pending, action: start)
                    if kind == "progress" && pending { MDSButton(title: paused ? "Resume" : "Pause", role: .secondary) { paused.toggle() } }
                    if pending { MDSButton(title: "Cancel", role: .quiet, action: cancel) }
                }
                if kind == "recovery" { MDSTextAction(title: "Try a failed request") { failed = false; start(forceFailure: true) } }
            }.animation(motion.animation(0.16), value: result)
        }.onDisappear { cancel() }
    }
    private func start() { start(forceFailure: false) }
    private func start(forceFailure: Bool) {
        guard !pending else { return }
        pending = true; paused = false; failed = false; result = ""; progress = 0
        generation = UUID(); let token = generation
        task = Task {
            var completed = 0
            while completed < 20 {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                guard token == generation && !Task.isCancelled else { return }
                if scene == .active && !paused { completed += 1; progress = Double(completed) / 20 }
            }
            guard token == generation && !Task.isCancelled else { return }
            pending = false; failed = forceFailure
            if !forceFailure { result = kind == "busy-action" ? "Reminder saved" : "Planning the next release\nMaya and you agreed to review the notes on Thursday." }
        }
    }
    private func cancel() { task?.cancel(); generation = UUID(); pending = false; paused = false; if result.isEmpty { result = "Cancelled" } }
}

struct MDSToastExamples: View {
    var body: some View {
        VStack(spacing: 28) {
            MDSToastPreview(kind: "Success")
            MDSToastPreview(kind: "Undo")
            MDSToastPreview(kind: "Error")
            MDSToastPreview(kind: "Pending to complete")
        }
    }
}

struct MDSToastPreview: View {
    var kind: String
    @State private var store = MDSToastStore()
    @State private var deleted = false
    @State private var task: Task<Void, Never>?
    var body: some View {
        MDSExample(title: kind) {
            VStack(alignment: .leading, spacing: 20) {
                MDSToast(store: store)
                if kind == "Undo" && !deleted { Text("Review the release notes") }
                MDSButton(title: kind == "Undo" ? "Delete note" : kind == "Error" ? "Show error" : "Show notification", role: .secondary, action: show)
            }
        }.onDisappear { task?.cancel() }
    }
    private func show() {
        task?.cancel()
        switch kind {
        case "Undo": deleted = true; store.show("Note deleted", actionTitle: "Undo") { deleted = false }
        case "Error": store.show("Could not save", detail: "Your note is still here.", kind: .error, actionTitle: "Retry") { store.show("Reminder saved") }
        case "Pending to complete":
            store.show("Saving reminder", kind: .pending)
            let id = store.notice?.id
            task = Task {
                do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                guard !Task.isCancelled, store.notice?.id == id else { return }
                store.show("Reminder saved", detail: "Thursday at 15:00")
            }
        default: store.show("Reminder saved", detail: "Thursday at 15:00")
        }
    }
}
#endif
