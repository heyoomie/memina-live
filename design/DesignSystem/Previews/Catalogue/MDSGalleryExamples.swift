#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

struct MDSGalleryExamples: View {
    var slug: String
    @State private var title = "Planning the next release"
    @State private var note = "Review the release notes with Maya on Thursday."
    @State private var query = ""
    @State private var validation = false
    @State private var checks = [false, false, false]
    @State private var choice = 0
    @State private var toggle = true
    @State private var selected: Set<String> = ["Alex Morgan"]
    @State private var multiple: Set<String> = ["Maya Chen", "Sam Rivera"]
    @State private var value = 1.0
    @State private var date = Date.now
    @State private var hour = 15
    @State private var minute = 0
    @State private var attachment: URL?
    @State private var status = ""
    @State private var sheetOwner = UUID()
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsOverlays) private var overlays
    private let people = ["Maya Chen", "Alex Morgan", "Sam Rivera", "Nina Park"]
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            switch slug {
            case "button": buttons
            case "icon-button": icons
            case "text-action":
                MDSExample(title: "Inline") { VStack(alignment: .leading, spacing: 12) { Text("Keep the original conversation close."); MDSTextAction(title: "Open conversation", underlined: true) { status = "Conversation selected" } } }
                MDSExample(title: "Actions") { MDSButtonGroup { MDSTextAction(title: "Edit") { status = "Edit selected" }; MDSTextAction(title: "Cancel") { status = "Cancelled" } } }
            case "button-group":
                MDSExample(title: "Decision") { MDSButtonGroup { MDSButton(title: "Approve") { status = "Approved" }; MDSButton(title: "Edit first", role: .secondary) { status = "Edit selected" }; MDSButton(title: "Decline", role: .quiet) { status = "Declined" } } }
            case "field":
                MDSExample(title: "Validation") {
                    VStack(alignment: .leading, spacing: 16) {
                        MDSField(label: "Reminder title", help: "A short name for this reminder.", error: validation ? "Enter a title before saving." : nil) { MDSInput(placeholder: "Reminder title", text: $query, invalid: validation) }
                            .onChange(of: query) { if validation && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { validation = false } }
                        MDSButton(title: "Save reminder") { validation = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty; if !validation { status = "Reminder saved" } }
                    }
                }
                MDSExample(title: "Optional") { MDSField(label: "Location", help: "Optional") { MDSInput(placeholder: "Add a place", text: $title) } }
            case "input":
                MDSExample(title: "Text") { MDSField(label: "Title") { MDSInput(placeholder: "Name this conversation", text: $title) } }
                MDSExample(title: "With context") { MDSField(label: "Email") { MDSInput(placeholder: "name@example.com", text: $query, keyboard: .emailAddress, contentType: .emailAddress) } }
                MDSExample(title: "Unavailable") { MDSField(label: "Account email", help: "Managed by your account.") { MDSInput(placeholder: "Email", text: .constant("alex@example.com")).disabled(true) } }
            case "textarea":
                MDSExample(title: "Details") { MDSTextarea(label: "Details", text: $query, limit: 500) }
                MDSExample(title: "Filled") { MDSTextarea(label: "Meeting notes", text: $note) }
            case "search": search
            case "inline-edit": MDSExample(title: "Editable detail") { MDSInlineEdit(label: "Location", value: $title) }
            case "checkbox": checkboxes
            case "radio":
                MDSExample(title: "Reminder") { MDSRadioGroup(title: "Remind me", options: ["At the start", "5 minutes before", "15 minutes before"], selection: $choice) }
                MDSExample(title: "Unavailable") { MDSRadioGroup(title: "Delivery", options: ["On this device", "On another device"], selection: .constant(0)).disabled(true) }
            case "switch":
                MDSExample(title: "Settings") { VStack(spacing: 24) { MDSSwitch(title: "Reminders", detail: "Tell me before the next meeting.", isOn: $toggle); MDSSwitch(title: "Daily summary", isOn: $checks[0]) } }
                MDSExample(title: "Unavailable") { MDSSwitch(title: "Sync with band", detail: "Connect your band first.", isOn: .constant(false)).disabled(true) }
            case "segmented": MDSExample(title: "Conversations") { MDSSegmented(options: ["All", "Saved", "Recent"], selection: $choice) }
            case "select":
                MDSExample(title: "Single") { MDSSelect(label: "Person", options: people, selected: $selected) }
                MDSExample(title: "Search") { MDSSelect(label: "Find a person", options: people, selected: $selected, searchable: true) }
                MDSExample(title: "Multiple") { MDSSelect(label: "Participants", options: people, selected: $multiple, multiple: true, searchable: true) }
            case "slider":
                MDSExample(title: "Playback speed") { MDSSlider(label: "Playback speed", value: $value) }
                MDSExample(title: "Unavailable") { MDSSlider(label: "Playback speed", value: .constant(1.4)).disabled(true) }
            case "date-picker": MDSExample(title: "Calendar") { MDSDatePicker(label: "Reminder date", date: $date) }
            case "time-picker": MDSExample(title: "24-hour time") { MDSTimePicker(hour: $hour, minute: $minute) }
            case "date-navigation": MDSExample(title: "Browse days") { MDSDateNavigation(date: $date) }
            case "tab-bar":
                VStack(alignment: .leading, spacing: 24) {
                    Text(["Your day, in one place.", "The conversations that matter.", "Keep your people close.", "Your next steps.", "Make Memina yours."][choice]).frame(height: 100, alignment: .topLeading)
                    MDSDock(selection: $choice) { status = "Hello, Mi" }
                }
            case "tabs":
                MDSExample(title: "Conversation sections") {
                    MDSTabs(options: ["Overview", "Transcript", "Decisions"], selection: $choice) { index in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(["Planning the next release", "Maya Chen", "Review on Thursday"][index]).font(MDSFont.body(weight: .medium))
                            Text(["Maya and you agreed to review the release notes on Thursday.", "We can review the new version on Thursday.", "Bring the research questions and the release notes."][index]).foregroundStyle(theme.secondary)
                        }
                    }
                }
            case "step-indicator":
                MDSExample(title: "Setup") { VStack(alignment: .leading, spacing: 24) { MDSStepIndicator(labels: ["Account", "Band", "Ready"], current: choice); MDSButtonGroup { MDSButton(title: "Back", role: .secondary) { choice = max(0, choice - 1) }; MDSButton(title: choice == 2 ? "Restart" : "Continue") { choice = (choice + 1) % 3 } } } }
            case "menu":
                MDSExample(title: "Actions") { MDSMenu(items: [
                    .init(id: "favorite", title: toggle ? "Remove from favorites" : "Add to favorites", icon: "star", action: { toggle.toggle(); status = toggle ? "Saved to favorites" : "Removed from favorites" }),
                    .init(id: "copy", title: "Copy title", icon: "copy", action: { UIPasteboard.general.string = title; status = "Title copied" }),
                    .init(id: "delete", title: "Delete note", icon: "trash", destructive: true, action: { status = "Note removed from this example" })]) }
            case "popover": MDSExample(title: "Context") { MDSPopover(title: "Conversation context", detail: "This reminder came from your conversation with Maya on Thursday.") }
            case "help-hint": MDSExample(title: "Context") { HStack { Text("Private to you"); MDSPopover(title: "Who can see this?", detail: "Only you can see this note. Sharing always requires your confirmation.", hint: true) } }
            case "sheet": MDSExample(title: "Edit a reminder") { MDSButton(title: "Edit reminder", role: .secondary) { overlays?.show(owner: sheetOwner, anchor: .zero, width: 400, sheet: true) { MDSReminderSheet() } }.mdsOverlayTrigger(owner: sheetOwner) }
            case "toast": MDSToastExamples()
            case "loader": MDSAsyncExamples(kind: "loader")
            case "progress": MDSAsyncExamples(kind: "progress")
            case "skeleton": MDSAsyncExamples(kind: "skeleton")
            case "rich-text": MDSExample(title: "Answer") { MDSRichText(markdown: "**Your Thursday review**\n\nYou and Maya agreed to review the next release at **15:00**.\n\n• Bring the research questions\n• Review the release notes\n• Confirm the next steps\n\n[Open the source conversation](memina://conversation/review)") }
            case "attachment": MDSExample(title: "Choose a file") { MDSAttachment(url: $attachment) }
            default: EmptyView()
            }
            if !status.isEmpty { Text(status).font(MDSFont.caption()).foregroundStyle(theme.secondary).accessibilityIdentifier("mds-example-status") }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var buttons: some View {
        VStack(spacing: 28) {
            MDSExample(title: "Primary Glow") { MDSButton(title: "Approve", expands: true) { status = "Approved" } }
            MDSExample(title: "Glow action") { MDSButton(title: "Save reminder", icon: "plus") { status = "Reminder saved" } }
            MDSExample(title: "Variants") { VStack(alignment: .leading, spacing: 12) { MDSButton(title: "Edit first", role: .secondary) { status = "Edit selected" }; MDSButton(title: "Decline", role: .quiet) { status = "Declined" }; MDSButton(title: "Delete", role: .destructive) { status = "Deleted" } } }
            MDSExample(title: "States") { VStack(alignment: .leading, spacing: 12) { MDSButton(title: "Approve") {}.disabled(true); MDSButton(title: "Saving reminder", busy: true) {} } }
        }
    }
    private var icons: some View {
        VStack(spacing: 28) {
            MDSExample(title: "Actions") { HStack { MDSIconButton(icon: "plus", label: "Add") { status = "Add selected" }; MDSIconButton(icon: "pencil", label: "Edit") { status = "Edit selected" }; MDSIconButton(icon: "bookmark", label: "Save conversation", selected: checks[0]) { checks[0].toggle() }; MDSIconButton(icon: "trash", label: "Delete") { status = "Delete selected" } } }
            MDSExample(title: "More actions") { HStack { MDSIconButton(icon: "copy", label: "Copy") { status = "Copy selected" }; MDSIconButton(icon: "share-2", label: "Share") { status = "Share selected" }; MDSIconButton(icon: "download", label: "Download") { status = "Download selected" }; MDSIconButton(icon: "refresh", label: "Refresh") { status = "Refresh selected" } } }
            MDSExample(title: "Media and favorites") { HStack { MDSIconButton(icon: "player-play", label: "Play") { status = "Play selected" }; MDSIconButton(icon: "microphone", label: "Record") { status = "Record selected" }; MDSIconButton(icon: "heart", label: "Favorite", selected: checks[1]) { checks[1].toggle() }; MDSIconButton(icon: "star", label: "Star", selected: checks[2]) { checks[2].toggle() } } }
            MDSExample(title: "Unavailable") { MDSIconButton(icon: "download", label: "Download") {}.disabled(true) }
        }
    }
    private var checkboxes: some View {
        VStack(spacing: 28) {
            MDSExample(title: "Independent") { VStack(spacing: 4) { MDSCheckbox(title: "Prepare release notes", isOn: $checks[0]); MDSCheckbox(title: "Ask Maya about Thursday", isOn: $checks[1]); MDSCheckbox(title: "Review the recording", isOn: $checks[2]) } }
            MDSExample(title: "Mixed group") { VStack(alignment: .leading, spacing: 4) {
                MDSCheckbox(title: "All tasks", isOn: Binding(get: { checks.allSatisfy { $0 } }, set: { checks = Array(repeating: $0, count: 3) }), mixed: checks.contains(true) && checks.contains(false))
                ForEach(checks.indices, id: \.self) { index in MDSCheckbox(title: ["Release notes", "Research questions", "Review recording"][index], isOn: $checks[index]).padding(.leading, 20) }
            } }
            MDSExample(title: "Unavailable") { MDSCheckbox(title: "Already completed", isOn: .constant(true)).disabled(true) }
        }
    }
    private var search: some View {
        MDSExample(title: "Live results") {
            VStack(alignment: .leading, spacing: 16) {
                MDSSearch(query: $query)
                let names = ["Planning the next release", "A walk after work", "Research questions with Maya"]
                ForEach(names.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }, id: \.self) { name in MDSHighlightedText(text: name, query: query).padding(.vertical, 8) }
                if !query.isEmpty && !names.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { Text("No conversations found").foregroundStyle(theme.secondary) }
            }
        }
    }
}

private struct MDSReminderSheet: View {
    @State private var title = "Review release notes"
    @State private var date = Date.now
    @Environment(\.mdsOverlays) private var overlays
    var body: some View {
        MDSSheet(title: "Edit reminder", dismiss: { overlays?.dismiss() }) {
            VStack(spacing: 20) { MDSField(label: "Title") { MDSInput(placeholder: "Reminder title", text: $title) }; MDSDateNavigation(date: $date) }
        } actions: {
            MDSButtonGroup { MDSButton(title: "Save", expands: true) { overlays?.dismiss() }; MDSButton(title: "Cancel", role: .quiet) { overlays?.dismiss() } }
        }
    }
}
#endif
