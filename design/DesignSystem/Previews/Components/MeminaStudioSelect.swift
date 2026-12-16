#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

nonisolated struct MeminaComponentOption: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    var detail = ""
    var keywords = ""
    func matches(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || "\(title) \(detail) \(keywords)".localizedStandardContains(query.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    static let people: [Self] = [
        .init(id: "mira", title: "Mira", detail: "Design", keywords: "мира"),
        .init(id: "anton", title: "Anton", detail: "Engineering", keywords: "антон"),
        .init(id: "leah", title: "Leah", detail: "Research", keywords: "лия"),
        .init(id: "sam", title: "Sam", detail: "Product"),
        .init(id: "noah", title: "Noah", detail: "Operations"),
        .init(id: "alex", title: "Alex", detail: "Design"),
        .init(id: "jules", title: "Jules", detail: "Engineering"),
        .init(id: "robin", title: "Robin", detail: "Research")
    ]
    static let categories: [Self] = [
        .init(id: "task", title: "Task", detail: "Something to do", keywords: "задача"),
        .init(id: "decision", title: "Decision", detail: "Something you agreed on", keywords: "решение"),
        .init(id: "meeting", title: "Meeting", detail: "Time together", keywords: "встреча")
    ]
}

nonisolated struct MeminaComponentSelectionRule: Equatable, Sendable {
    var minimum = 0
    var maximum: Int? = nil
    func accepts(_ candidate: Set<String>, known: Set<String>) -> Bool {
        candidate.isSubset(of: known) && candidate.count >= minimum && (maximum == nil || candidate.count <= maximum!)
    }
}

struct MeminaStudioSelect: View {
    let title: String
    let options: [MeminaComponentOption]
    @Binding var selection: Set<String>
    var multiple = false
    var minimum = 0
    var maximum: Int? = nil
    var enabled = true
    let id: String
    @State private var presented = false
    @State private var pending: Set<String> = []
    @State private var query = ""
    @State private var limit = 6
    @State private var selectionPulse = 0
    @State private var confirming = false
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @FocusState private var focused: Bool
    @Environment(\.meminaButtonAccent) private var accent
    private var selectedTitles: String { options.filter { selection.contains($0.id) }.map(\.title).joined(separator: ", ") }
    private var matches: [MeminaComponentOption] { options.filter { $0.matches(query) } }
    private var rule: MeminaComponentSelectionRule { .init(minimum: minimum, maximum: multiple ? maximum : 1) }
    private var valid: Bool { rule.accepts(pending, known: Set(options.map(\.id))) }
    var body: some View {
        Button {
            pending = selection.intersection(Set(options.map(\.id))); query = ""; limit = 6; presented = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    Text(selectedTitles.isEmpty ? "Choose \(title.lowercased())" : selectedTitles)
                        .font(MeminaPieceFont.body).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(enabled ? (selection.isEmpty ? MeminaPieceTheme.muted : MeminaPieceTheme.text) : MeminaPieceTheme.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                MeminaPieceIcon("chevron-down", size: 18).foregroundStyle(enabled ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
            }.padding(14).frame(minHeight: 64).background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(selection.isEmpty ? Color(hex: 0x343434) : accent.tint.opacity(0.45), lineWidth: 0.8) }
        }.buttonStyle(MeminaButtonFeedbackStyle()).disabled(!enabled)
            .accessibilityLabel(title).accessibilityValue(enabled ? (selectedTitles.isEmpty ? "Not selected" : selectedTitles) : "Unavailable")
            .accessibilityIdentifier(id)
            .scaleEffect(confirming && !reduced ? 1.02 : 1)
            .sensoryFeedback(.selection, trigger: selection)
            .onChange(of: selection) { _, _ in selectionPulse += 1 }
            .task(id: selectionPulse) {
                guard selectionPulse > 0 else { return }
                withAnimation(reduced ? nil : .easeOut(duration: 0.1)) { confirming = true }
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                withAnimation(reduced ? nil : .spring(duration: 0.23, bounce: 0)) { confirming = false }
            }
            .onDisappear { confirming = false }
            .sheet(isPresented: $presented) { picker }
    }
    private var picker: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Choose \(title.lowercased())").font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                MeminaStudioIconButton("Cancel selection", icon: "xmark", id: "select-close") { focused = false; presented = false }
            }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            HStack(spacing: 10) {
                MeminaPieceIcon("search", size: 18).foregroundStyle(MeminaPieceTheme.muted)
                TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(MeminaPieceTheme.muted)).font(MeminaPieceFont.body).focused($focused)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                    .onSubmit { focused = false }.accessibilityIdentifier("select-search")
                if !query.isEmpty { MeminaStudioIconButton("Clear search", icon: "xmark", id: "select-search-clear") { query = ""; focused = false } }
            }.padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 4).frame(minHeight: 48)
                .background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 14)).padding(.horizontal, 20)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if matches.isEmpty {
                        MeminaStudioResult(title: "No matches", detail: "Try another name", icon: "search", color: MeminaPieceTheme.muted, id: "select-empty")
                    }
                    ForEach(Array(matches.prefix(limit))) { option in
                        let checked = pending.contains(option.id)
                        let unavailable = multiple && !checked && maximum != nil && pending.count >= maximum!
                        Button {
                            focused = false; MeminaStudioKeyboard.dismiss()
                            if multiple {
                                if !pending.insert(option.id).inserted { pending.remove(option.id) }
                            } else {
                                selection = [option.id]; focused = false; presented = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.title).font(MeminaPieceFont.headline)
                                    if !option.detail.isEmpty { Text(option.detail).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted) }
                                }.fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if checked { MeminaPieceIcon("checkmark", size: 20).foregroundStyle(accent.tint) }
                            }.padding(14).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .background(checked ? MeminaPieceTheme.raised : .clear, in: .rect(cornerRadius: 12))
                        }.buttonStyle(MeminaButtonFeedbackStyle()).disabled(unavailable)
                            .accessibilityIdentifier("select-option-\(option.id)").accessibilityValue(checked ? "Selected" : "Not selected")
                            .accessibilityAddTraits(checked ? .isSelected : [])
                    }
                    if matches.count > limit {
                        MeminaStudioAction(title: "Show more", icon: "plus", id: "select-more", role: .secondary, compact: true, inline: true) { limit += 6 }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollDismissesKeyboard(.interactively)
            if multiple {
                VStack(spacing: 8) {
                    HStack {
                        Text("\(pending.count) selected\(maximum.map { " of \($0)" } ?? "")")
                            .font(MeminaPieceFont.footnote).foregroundStyle(valid ? MeminaPieceTheme.muted : MeminaPieceTheme.warning)
                            .accessibilityIdentifier("select-count")
                        Spacer(minLength: 0)
                        MeminaStudioAction(title: "Clear", id: "select-clear", role: .secondary, compact: true, inline: true) { pending.removeAll() }
                            .fixedSize(horizontal: true, vertical: false).disabled(pending.isEmpty)
                    }
                    if !valid { Text("Choose at least \(minimum) \(minimum == 1 ? "person" : "people")").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.warning) }
                    MeminaStudioAction(title: "Apply selection", icon: "checkmark", id: "select-apply") {
                        guard valid else { return }; selection = pending; focused = false; presented = false
                    }.disabled(!valid)
                }.padding(.horizontal, 20).padding(.bottom, 16)
            }
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .presentationBackground(MeminaPieceTheme.background).presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible).presentationCornerRadius(24).preferredColorScheme(.dark)
            .onChange(of: query) { _, _ in limit = 6 }
    }
}

struct MeminaStudioSelects: View {
    @State private var category: Set<String> = ["task"]
    @State private var people: Set<String> = ["mira"]
    @State private var workspace: Set<String> = []
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MeminaStudioSelect(title: "Category", options: MeminaComponentOption.categories, selection: $category, minimum: 1, id: "studio-select-category")
            MeminaStudioSelect(title: "Participants", options: MeminaComponentOption.people, selection: $people, multiple: true, minimum: 1, maximum: 3, id: "studio-select-people")
            MeminaStudioSelect(title: "Workspace", options: [], selection: $workspace, enabled: false, id: "studio-select-disabled")
            MeminaStudioResult(title: "\(categoryTitle) with \(people.count) \(people.count == 1 ? "person" : "people")",
                detail: "Selections stay here when you open and close the picker", id: "studio-select-result")
        }
    }
    private var categoryTitle: String { MeminaComponentOption.categories.first { category.contains($0.id) }?.title ?? "Choose a category" }
}
#endif
