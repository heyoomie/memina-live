#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import UIKit

/// The study field keeps the clear target stationary and exposes the real native text input.
struct MeminaStudioInput: View {
    let title: String
    @Binding var text: String
    let id: String
    var prompt = ""
    var help: String? = nil
    var error: String? = nil
    var limit: Int? = nil
    var multiline = false
    var keyboard: UIKeyboardType = .default
    var enabled = true
    @FocusState private var focused: Bool
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: multiline ? .top : .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(MeminaPieceFont.caption)
                        .foregroundStyle(error != nil ? MeminaPieceTheme.error : focused ? accent.tint : MeminaPieceTheme.muted)
                    TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(MeminaPieceTheme.muted), axis: multiline ? .vertical : .horizontal)
                        .font(MeminaPieceFont.body).lineLimit(multiline ? 2...6 : 1...1)
                        .foregroundStyle(MeminaPieceTheme.text).tint(accent.tint).focused($focused)
                        .keyboardType(keyboard).textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
                        .autocorrectionDisabled(keyboard == .emailAddress).submitLabel(.done)
                        .onSubmit { if !multiline { focused = false } }
                        .accessibilityLabel(title).accessibilityIdentifier(id)
                        .accessibilityHint(error ?? help ?? "")
                }.padding(.vertical, 12)
                if !text.isEmpty {
                    MeminaStudioIconButton("Clear \(title)", icon: "xmark", id: "\(id)-clear") {
                        text = ""; focused = true
                    }.padding(.top, multiline ? 4 : 0)
                }
            }.padding(.leading, 16).padding(.trailing, text.isEmpty ? 16 : 6)
                .frame(minHeight: 68).background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(error != nil ? MeminaPieceTheme.error : focused ? accent.tint : Color(hex: 0x343434), lineWidth: error != nil || focused ? 1.5 : 0.7) }
            HStack(alignment: .top, spacing: 8) {
                if let error {
                    MeminaPieceIcon("exclamation-mark", size: 14).foregroundStyle(MeminaPieceTheme.error)
                    Text(error).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.error)
                        .accessibilityIdentifier("\(id)-error")
                } else if let help { Text(help).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted) }
                Spacer(minLength: 0)
                if let limit {
                    Text("\(text.count)/\(limit)").font(MeminaPieceFont.caption).monospacedDigit()
                        .foregroundStyle(text.count == limit ? MeminaPieceTheme.warning : MeminaPieceTheme.muted)
                        .accessibilityIdentifier("\(id)-counter")
                }
            }.fixedSize(horizontal: false, vertical: true)
        }.disabled(!enabled).opacity(enabled ? 1 : 0.55)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: focused)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: error)
            .onChange(of: text) { _, next in
                if let limit, next.count > limit { text = String(next.prefix(limit)) }
            }
    }
}

@MainActor enum MeminaStudioKeyboard {
    static func dismiss() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

/// Private, disposable storage makes save/send completion come from an operation.
@MainActor enum MeminaStudioStorage {
    static var delay: Duration { MeminaLaunchOptions.current.contains(.studySlowOperations) ? .seconds(2) : .milliseconds(550) }
    static func write(_ value: String, key: UUID) async throws -> String {
        try await Task.sleep(for: delay)
        try Task.checkCancellation()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("memina-component-\(key.uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try value.write(to: url, atomically: true, encoding: .utf8)
        return try String(contentsOf: url, encoding: .utf8)
    }
}

struct MeminaStudioFields: View {
    @State private var name = ""
    @State private var email = ""
    @State private var note = ""
    @State private var submitted = false
    @State private var save = MeminaControlSaveOperation<String, UUID>()
    @State private var key = UUID()
    private var emailError: String? {
        guard submitted else { return nil }
        let value = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) == nil ? "Enter an email such as hello@example.com" : nil
    }
    private var nameError: String? { submitted && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a name to save this note" : nil }
    var body: some View {
        VStack(spacing: 20) {
            MeminaStudioInput(title: "Name", text: $name, id: "studio-field-name", prompt: "Your name", error: nameError, limit: 40)
            MeminaStudioInput(title: "Email", text: $email, id: "studio-field-email", prompt: "hello@example.com", error: emailError, keyboard: .emailAddress)
            MeminaStudioInput(title: "Details", text: $note, id: "studio-field-note", prompt: "Add details", help: "Return adds a new line", limit: 160, multiline: true)
            MeminaStudioAction(title: "Save note", icon: "bookmark", id: "studio-field-save", phase: save.phase) {
                submitted = true; MeminaStudioKeyboard.dismiss()
                guard nameError == nil, emailError == nil else { return }
                let value = "\(name)\n\(email)\n\(note)"
                save.save(value: value, resourceID: key, operation: { key, text in try await MeminaStudioStorage.write(text, key: key) }, onSaved: { _ in })
            }
            if save.phase == .succeeded { MeminaStudioResult(title: "Note saved", detail: "Your text stays here for another edit", id: "studio-field-saved") }
            if let error = save.phase.error { MeminaStudioResult(title: "Couldn't save", detail: error, icon: "exclamation-mark", color: MeminaPieceTheme.error) }
        }.onChange(of: name) { _, _ in save.invalidate() }.onChange(of: email) { _, _ in save.invalidate() }
            .onChange(of: note) { _, _ in save.invalidate() }.onDisappear { save.invalidate() }
    }
}

struct MeminaStudioToggle: View {
    enum Kind { case toggle, check }
    let title: String
    var detail: String? = nil
    @Binding var value: Bool
    let id: String
    var kind: Kind = .toggle
    var enabled = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        Button { value.toggle() } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(MeminaPieceFont.body)
                    if let detail { Text(detail).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if kind == .toggle {
                    MDSSwitchTrack(isOn: value)
                } else {
                    MDSChoiceGlyph(selected: value)
                }
            }.padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .foregroundStyle(MeminaPieceTheme.text).contentShape(.rect)
        }.buttonStyle(MeminaButtonFeedbackStyle()).disabled(!enabled).opacity(enabled ? 1 : 0.45)
            .accessibilityIdentifier(id).accessibilityLabel(title)
            .accessibilityValue(value ? "On" : "Off")
            .accessibilityHint(detail ?? "").accessibilityAddTraits(kind == .toggle ? .isToggle : value ? .isSelected : [])
            .animation(reduced ? .easeInOut(duration: 0.15) : .spring(duration: 0.22, bounce: 0.05), value: value)
            .sensoryFeedback(.selection, trigger: value)
    }
}

struct MeminaStudioSwitches: View {
    @State private var reminders = true
    @State private var quiet = false
    @State private var accepted = false
    @State private var unavailable = false
    @State private var frequency = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MeminaStudioCard {
                VStack(spacing: 0) {
                    MeminaStudioToggle(title: "Reminders", detail: reminders ? "We'll keep the next action in view" : "Reminders are paused", value: $reminders, id: "studio-toggle-reminders")
                    Divider().overlay(Color(hex: 0x343434))
                    MeminaStudioToggle(title: "Quiet hours", detail: !reminders ? "Paused with reminders" : quiet ? "Evenings stay quiet" : "Use the normal schedule", value: $quiet, id: "studio-toggle-quiet", enabled: reminders)
                    Divider().overlay(Color(hex: 0x343434))
                    MeminaStudioToggle(title: "Device sync", detail: "Connect a device to enable", value: $unavailable, id: "studio-toggle-disabled", enabled: false)
                }
            }
            Text("How often").font(MeminaPieceFont.headline)
            MeminaStudioSegments(values: ["Daily", "Weekly", "Manual"], selection: $frequency, id: "studio-frequency")
            MeminaStudioToggle(title: "Keep a copy", detail: "You can change this at any time", value: $accepted, id: "studio-checkbox", kind: .check)
            MeminaStudioResult(title: reminders ? "Reminders on" : "Reminders paused", detail: accepted ? "A copy will be kept" : "No extra copy", icon: reminders ? "checkmark" : "moon", color: reminders ? MeminaPieceTheme.success : MeminaPieceTheme.warning, id: "studio-switch-state")
        }
    }
}

struct MeminaStudioSearch: View {
    @State private var query = ""
    @State private var savedOnly = false
    @State private var period = 0
    @State private var opened: MeminaStudioConversation?
    @State private var visibleCount = 6
    private var matches: [MeminaStudioConversation] {
        MeminaStudioConversation.examples.filter { item in
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return (term.isEmpty || item.title.localizedCaseInsensitiveContains(term) || item.summary.localizedCaseInsensitiveContains(term))
                && (!savedOnly || item.saved) && (period == 0 || item.recent)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioInput(title: "Search conversations", text: $query, id: "studio-search-input", prompt: "A topic or a phrase")
            MeminaStudioSegments(values: ["Any time", "This week"], selection: $period, id: "studio-search-period")
            MeminaStudioToggle(title: "Bookmarked", value: $savedOnly, id: "studio-search-saved", kind: .check)
            HStack {
                Text("\(matches.count) \(matches.count == 1 ? "conversation" : "conversations")").font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                    .accessibilityIdentifier("studio-search-count")
                Spacer(minLength: 0)
                MeminaStudioAction(title: "Reset", id: "studio-search-reset", role: .secondary, compact: true, inline: true) {
                    query = ""; savedOnly = false; period = 0; visibleCount = 6; MeminaStudioKeyboard.dismiss()
                }.frame(maxWidth: 110).disabled(query.isEmpty && !savedOnly && period == 0)
            }
            if matches.isEmpty {
                MeminaStudioResult(title: "No conversations found", detail: "Try a shorter phrase or reset your filters", icon: "search", color: MeminaPieceTheme.muted, id: "studio-search-empty")
            } else {
                ForEach(matches.prefix(visibleCount)) { item in
                    MeminaStudioConversationRow(item: item, id: "studio-search-row-\(item.id)") { opened = item; MeminaStudioKeyboard.dismiss() }
                }
                if matches.count > visibleCount {
                    MeminaStudioAction(title: "Show more results", icon: "plus", id: "studio-search-more", role: .secondary) { visibleCount += 6 }
                }
            }
        }.onChange(of: query) { _, _ in visibleCount = 6 }
            .onChange(of: period) { _, _ in visibleCount = 6 }.onChange(of: savedOnly) { _, _ in visibleCount = 6 }
            .sheet(item: $opened) { item in
            MeminaStudioDetail(item: item) { opened = nil }
        }
    }
}

struct MeminaStudioCalendar: View {
    @State private var range: ClosedRange<Date>?
    @State private var mode = 0
    @State private var hour = 9
    @State private var minute = 30
    @State private var confirmed = false
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var lastDay: Date { Calendar.current.date(byAdding: .day, value: 90, to: today) ?? today }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaStudioSegments(values: ["One day", "Date range"], selection: $mode, id: "studio-date-mode")
            MeminaDateRangePicker(selection: $range, in: today...lastDay, maximumLength: 7,
                singleDay: mode == 0, style: .init(band: accent.fill.opacity(0.3), endpoint: accent.fill, ink: accent.ink, today: accent.tint, control: .clear))
                .id(mode).accessibilityIdentifier("studio-calendar")
            Text("Time").font(MeminaPieceFont.headline)
            HStack(spacing: 20) {
                timeColumn("Hours", value: $hour, maximum: 23, id: "hour")
                Text(":").font(MeminaPieceFont.largeTitle).foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
                timeColumn("Minutes", value: $minute, maximum: 59, id: "minute")
            }.frame(maxWidth: .infinity)
            MeminaStudioAction(title: confirmed ? "Time selected" : "Use this time", icon: "checkmark", id: "studio-date-confirm", phase: confirmed ? .succeeded : .idle) {
                confirmed = true
            }.disabled(range == nil)
            if confirmed, let range {
                MeminaStudioResult(title: String(format: "%02d:%02d", hour, minute), detail: interval(range), id: "studio-date-result")
            }
        }.onChange(of: mode) { _, _ in range = nil; confirmed = false }
            .onChange(of: range) { _, _ in confirmed = false }
            .onChange(of: hour) { _, _ in confirmed = false }.onChange(of: minute) { _, _ in confirmed = false }
    }
    private func interval(_ range: ClosedRange<Date>) -> String {
        let start = range.lowerBound.formatted(date: .abbreviated, time: .omitted)
        return range.lowerBound == range.upperBound ? start : start + " to " + range.upperBound.formatted(date: .abbreviated, time: .omitted)
    }
    private func timeColumn(_ title: String, value: Binding<Int>, maximum: Int, id: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            MeminaStudioIconButton("Increase \(title.lowercased())", icon: "plus", id: "studio-time-\(id)-plus") { value.wrappedValue = (value.wrappedValue + 1) % (maximum + 1) }
            Text(String(format: "%02d", value.wrappedValue)).font(MeminaPieceFont.largeTitle).monospacedDigit()
                .contentTransition(.numericText(value: Double(value.wrappedValue)))
                .animation(reduced ? nil : .easeOut(duration: 0.18), value: value.wrappedValue)
                .frame(minWidth: 70).accessibilityIdentifier("studio-time-\(id)")
                .accessibilityLabel(title).accessibilityValue(String(value.wrappedValue))
                .accessibilityAdjustableAction { direction in
                    if direction == .increment { value.wrappedValue = (value.wrappedValue + 1) % (maximum + 1) }
                    if direction == .decrement { value.wrappedValue = (value.wrappedValue + maximum) % (maximum + 1) }
                }
            MeminaStudioIconButton("Decrease \(title.lowercased())", icon: "chevron-down", id: "studio-time-\(id)-minus") { value.wrappedValue = (value.wrappedValue + maximum) % (maximum + 1) }
        }.frame(maxWidth: .infinity)
    }
}
#endif
