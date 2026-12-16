#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

nonisolated struct MeminaStudioOutcome: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case task, decision, meeting
        var title: String { rawValue.capitalized }
        var icon: String { switch self { case .task: "list-check"; case .decision: "check"; case .meeting: "calendar-event" } }
    }
    let id: String
    var kind: Kind
    var title: String
    var body: String
    var date: Date? = nil
    var people: [String] = []
    var confirmed = false
    var completed = false
    var validationError: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give this a title" }
        if kind == .meeting && date == nil { return "Choose a meeting time" }
        return nil
    }
    static func examples(now: Date = .now) -> [Self] {
        let day = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        let taskDate = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day) ?? day
        let meetingDate = Calendar.current.date(bySettingHour: 11, minute: 0, second: 0, of: day) ?? day
        return [
            .init(id: "task", kind: .task, title: "Send the revised sketch", body: "Anton will send the updated sketch to Mira before the review.", date: taskDate, people: ["anton"]),
            .init(id: "decision", kind: .decision, title: "Keep the first version simple", body: "Start with one drawing. Leave room to review the first step together.", people: ["mira", "anton"]),
            .init(id: "meeting", kind: .meeting, title: "Review the first drawing", body: "Look at the updated sketch together and agree on the next step.", date: meetingDate, people: ["mira", "anton", "leah"])
        ]
    }
}

nonisolated struct MeminaStudioDay: Equatable, Sendable {
    private(set) var items: [MeminaStudioOutcome] = []
    @discardableResult mutating func confirm(_ drafts: [MeminaStudioOutcome], selected: Set<String>) -> Bool {
        let known = Set(drafts.map(\.id))
        guard !selected.isEmpty, selected.isSubset(of: known), known.count == drafts.count,
              drafts.filter({ selected.contains($0.id) }).allSatisfy({ $0.validationError == nil }),
              selected.isDisjoint(with: Set(items.map(\.id))) else { return false }
        items += drafts.filter { selected.contains($0.id) }.map { draft in var value = draft; value.confirmed = true; return value }
        return true
    }
    var completedTasks: Int { items.filter { $0.kind == .task && $0.completed }.count }
    var plannedTasks: Int { items.filter { $0.kind == .task && !$0.completed }.count }
}

struct MeminaStudioOutcomeCard: View {
    @Binding var outcome: MeminaStudioOutcome
    let id: String
    var inclusion: Binding<Bool>? = nil
    var editable = true
    @State private var expanded = false
    @State private var editor = false
    @Environment(\.meminaButtonAccent) private var accent
    var body: some View {
        MeminaStudioCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    MeminaPieceIcon(outcome.kind.icon, size: 17).foregroundStyle(accent.tint)
                    Text(outcome.kind.title).font(MeminaPieceFont.caption).foregroundStyle(accent.tint)
                    if outcome.confirmed { Text("Confirmed").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.success) }
                    if outcome.completed { Text("Done").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.success) }
                    Spacer(minLength: 0)
                    if let inclusion {
                        Button { inclusion.wrappedValue.toggle() } label: {
                            RoundedRectangle(cornerRadius: 7).fill(inclusion.wrappedValue ? accent.fill : MeminaPieceTheme.control)
                                .frame(width: 26, height: 26).overlay {
                                    if inclusion.wrappedValue { MeminaPieceIcon("checkmark", size: 17).foregroundStyle(accent.ink) }
                                }.frame(width: 44, height: 44)
                        }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityLabel("Include \(outcome.kind.title.lowercased())")
                            .accessibilityValue(inclusion.wrappedValue ? "Included" : "Not included").accessibilityIdentifier("\(id)-include")
                    }
                }
                Text(outcome.title).font(MeminaPieceFont.headline).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("\(id)-title")
                if let date = outcome.date {
                    HStack(spacing: 8) {
                        MeminaPieceIcon("calendar-event", size: 16)
                        Text(date.formatted(date: .abbreviated, time: .shortened)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("\(id)-date")
                    }.font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                }
                if !outcome.people.isEmpty {
                    Text(MeminaComponentOption.people.filter { outcome.people.contains($0.id) }.map(\.title).joined(separator: ", "))
                        .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
                }
                MeminaStudioReveal(open: expanded) {
                    Text(outcome.body).font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8).accessibilityIdentifier("\(id)-body")
                }
                HStack(spacing: 0) {
                    MeminaStudioAction(title: expanded ? "Less" : "Details", icon: expanded ? "chevron-up" : "chevron-down", id: "\(id)-details", role: .secondary, compact: true, inline: true) { expanded.toggle() }
                    if editable {
                        MeminaStudioAction(title: "Edit", icon: "pencil", id: "\(id)-edit", role: .secondary, compact: true, inline: true) { MeminaStudioKeyboard.dismiss(); editor = true }
                    }
                }
                if outcome.kind == .task && inclusion == nil && editable {
                    MeminaStudioAction(title: outcome.completed ? "Mark unfinished" : "Mark done", icon: "checkmark", id: "\(id)-complete", role: outcome.completed ? .success : .secondary, compact: true, inline: true) { outcome.completed.toggle() }
                        .accessibilityValue(outcome.completed ? "Done" : "Planned")
                }
            }
        }.accessibilityElement(children: .contain)
            .sheet(isPresented: $editor) {
                MeminaStudioOutcomeEditor(value: outcome) { edited in outcome = edited; editor = false } cancel: { editor = false }
            }
    }
}

struct MeminaStudioOutcomeEditor: View {
    @State private var value: MeminaStudioOutcome
    @State private var people: Set<String>
    @State private var datePicker = false
    let save: (MeminaStudioOutcome) -> Void
    let cancel: () -> Void
    init(value: MeminaStudioOutcome, save: @escaping (MeminaStudioOutcome) -> Void, cancel: @escaping () -> Void) {
        _value = State(initialValue: value); _people = State(initialValue: Set(value.people)); self.save = save; self.cancel = cancel
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Edit \(value.kind.title.lowercased())").font(MeminaPieceFont.title3)
                Spacer(minLength: 0)
                MeminaStudioIconButton("Cancel editing", icon: "xmark", id: "outcome-editor-close", action: cancel)
            }.padding(20)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MeminaStudioInput(title: "Title", text: $value.title, id: "outcome-editor-title", prompt: "A clear next step", error: value.title.isEmpty ? "Give this a title" : nil, limit: 120)
                    MeminaStudioInput(title: "Details", text: $value.body, id: "outcome-editor-body", prompt: "Keep the useful context", limit: 500, multiline: true)
                    MeminaStudioSelect(title: "Participants", options: MeminaComponentOption.people, selection: $people, multiple: true, maximum: 3, id: "outcome-editor-people")
                    MeminaStudioAction(title: value.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Add a date",
                        icon: "calendar-event", id: "outcome-editor-date", role: .secondary, compact: true, inline: true) { MeminaStudioKeyboard.dismiss(); datePicker = true }
                    if let error = value.validationError { Text(error).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.error).accessibilityIdentifier("outcome-editor-error") }
                }.padding(.horizontal, 20).padding(.bottom, 16)
            }.scrollDismissesKeyboard(.interactively)
            MeminaStudioAction(title: "Save changes", icon: "checkmark", id: "outcome-editor-save") {
                guard value.validationError == nil else { return }
                value.people = MeminaComponentOption.people.filter { people.contains($0.id) }.map(\.id)
                MeminaStudioKeyboard.dismiss(); save(value)
            }.disabled(value.validationError != nil).padding(.horizontal, 20).padding(.bottom, 16)
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .presentationBackground(MeminaPieceTheme.background).presentationDetents([.large]).presentationDragIndicator(.visible)
            .presentationCornerRadius(24).preferredColorScheme(.dark)
            .sheet(isPresented: $datePicker) {
                MeminaStudioSchedulePicker(value: value.date ?? .now) { date in value.date = date; datePicker = false } cancel: { datePicker = false }
            }
    }
}

struct MeminaStudioSchedulePicker: View {
    @State private var range: ClosedRange<Date>?
    @State private var hour: Int
    @State private var minute: Int
    let save: (Date) -> Void
    let cancel: () -> Void
    @Environment(\.meminaButtonAccent) private var accent
    init(value: Date, save: @escaping (Date) -> Void, cancel: @escaping () -> Void) {
        let day = Calendar.current.startOfDay(for: value)
        _range = State(initialValue: day...day)
        _hour = State(initialValue: Calendar.current.component(.hour, from: value))
        _minute = State(initialValue: Calendar.current.component(.minute, from: value))
        self.save = save; self.cancel = cancel
    }
    private var today: Date { Calendar.current.startOfDay(for: .now) }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Date and time").font(MeminaPieceFont.title3)
                Spacer(minLength: 0)
                MeminaStudioIconButton("Cancel date", icon: "xmark", id: "outcome-date-close", action: cancel)
            }.padding(20)
            ScrollView {
                VStack(spacing: 16) {
                    MeminaDateRangePicker(selection: $range, in: today...(Calendar.current.date(byAdding: .day, value: 365, to: today) ?? today), singleDay: true,
                        style: .init(band: accent.fill.opacity(0.3), endpoint: accent.fill, ink: accent.ink, today: accent.tint, control: .clear))
                    HStack(spacing: 20) {
                        timeColumn("Hour", value: $hour, maximum: 23)
                        Text(":").font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.muted)
                        timeColumn("Minute", value: $minute, maximum: 59)
                    }
                }.padding(.horizontal, 20)
            }
            MeminaStudioAction(title: "Use this time", icon: "checkmark", id: "outcome-date-use") {
                guard let day = range?.lowerBound, let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return }; save(date)
            }.disabled(range == nil).padding(20)
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .presentationBackground(MeminaPieceTheme.background).presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(24)
            .environment(\.meminaStudioActive, true).preferredColorScheme(.dark)
    }
    private func timeColumn(_ title: String, value: Binding<Int>, maximum: Int) -> some View {
        HStack(spacing: 4) {
            MeminaStudioIconButton("Decrease \(title.lowercased())", icon: "chevron-down", id: "outcome-\(title.lowercased())-minus") { value.wrappedValue = (value.wrappedValue + maximum) % (maximum + 1) }
            VStack(spacing: 4) {
                Text(title).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                Text(String(format: "%02d", value.wrappedValue)).font(MeminaPieceFont.title3).monospacedDigit().accessibilityIdentifier("outcome-\(title.lowercased())")
            }.frame(maxWidth: .infinity)
            MeminaStudioIconButton("Increase \(title.lowercased())", icon: "plus", id: "outcome-\(title.lowercased())-plus") { value.wrappedValue = (value.wrappedValue + 1) % (maximum + 1) }
        }
    }
}

struct MeminaStudioActionCards: View {
    @State private var values = MeminaStudioOutcome.examples()
    @State private var filter = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MeminaStudioSegments(values: ["All", "Tasks", "Decisions", "Meetings"], selection: $filter, id: "outcome-filter")
            ForEach($values) { $value in
                if filter == 0 || value.kind == MeminaStudioOutcome.Kind.allCases[filter - 1] {
                    MeminaStudioOutcomeCard(outcome: $value, id: "outcome-\(value.id)")
                }
            }
            Text("\(values.filter { $0.kind == .task && $0.completed }.count) completed \(values.filter { $0.kind == .task && $0.completed }.count == 1 ? "task" : "tasks")")
                .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("outcome-completed-count")
        }
    }
}
#endif
