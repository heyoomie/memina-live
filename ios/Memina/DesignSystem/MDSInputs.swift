import SwiftUI

struct MDSField<Content: View>: View {
    var label: String
    var help: String? = nil
    var error: String? = nil
    @ViewBuilder var content: Content
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The field itself carries the label, so VoiceOver reads it once.
            Text(label).meminaText(.item).accessibilityHidden(true)
            content.accessibilityLabel(label).accessibilityHint(error ?? help ?? "")
            if help != nil || error != nil {
                Text(error ?? help ?? "").font(MDSFont.caption())
                    .foregroundStyle(error == nil ? theme.secondary : theme.danger)
                    .frame(minHeight: 21, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity).animation(motion.animation(0.16), value: error)
            }
        }
    }
}

/// Shared input chrome; product forms keep ownership of focus, validation and submission.
struct MDSInputSurface: ViewModifier {
    var focused: Bool
    var invalid = false
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    @Environment(\.isEnabled) private var enabled
    @ScaledMetric(relativeTo: .body) private var height = 40.0
    func body(content: Content) -> some View {
        content.font(MDSFont.body()).foregroundStyle(theme.text)
            .padding(.horizontal, 12).padding(.vertical, 4).frame(minHeight: max(40, height))
            .background(theme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
            .overlay {
                RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(invalid ? theme.danger : focused ? theme.accentText : theme.control, lineWidth: focused ? 2 : 1)
                    .animation(motion.animation(0.16), value: invalid).animation(motion.animation(0.16), value: focused)
                    .allowsHitTesting(false)
            }
            .frame(minHeight: 44).opacity(enabled ? 1 : 0.5)
    }
}

struct MDSInput: View {
    var placeholder: String
    @Binding var text: String
    var invalid = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = nil
    var focusOnAppear = false
    var onSubmit: () -> Void = {}
    @Environment(\.mdsTheme) private var theme
    @FocusState private var focused: Bool
    var body: some View {
        TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(theme.muted))
            .textFieldStyle(.plain).keyboardType(keyboard).textContentType(contentType)
            .focused($focused).onSubmit(onSubmit)
            .modifier(MDSInputSurface(focused: focused, invalid: invalid))
            .onAppear { if focusOnAppear { focused = true } }
            .onChange(of: invalid) { _, invalid in if invalid { focused = true } }
            .transaction { $0.animation = nil }
    }
}

struct MDSTextarea: View {
    var label: String
    @Binding var text: String
    var limit: Int? = nil
    var body: some View {
        MDSField(label: label, help: limit.map { "\(text.count) / \($0)" }, error: limit.flatMap { text.count > $0 ? String(memina: "Keep this note within \($0) characters.") : nil }) {
            MDSTextareaEditor(label: label, text: $text)
        }
    }
}
private struct MDSTextareaEditor: View {
    var label: String
    @Binding var text: String
    @Environment(\.mdsTheme) private var theme
    @FocusState private var focused: Bool
    var body: some View {
        TextEditor(text: $text).font(MDSFont.body()).scrollContentBackground(.hidden)
            .padding(8).frame(minHeight: 128, maxHeight: 240).background(theme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
            .overlay(RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(focused ? theme.accentText : theme.control, lineWidth: focused ? 2 : 1))
            .focused($focused).accessibilityLabel(label).transaction { $0.animation = nil }
    }
}

struct MDSSearch: View {
    @Binding var query: String
    var placeholder: LocalizedStringResource = "Search conversations"
    @Environment(\.mdsTheme) private var theme
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            MDSIcon("search", size: 20).foregroundStyle(theme.secondary)
            TextField(String(memina: placeholder), text: $query, prompt: Text(memina: placeholder).foregroundStyle(theme.muted))
                .textFieldStyle(.plain).autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($focused).accessibilityLabel(placeholder)
            if !query.isEmpty { MDSIconButton(icon: "x", label: "Clear search") { query = ""; focused = true } }
        }.padding(.leading, 12).padding(.trailing, query.isEmpty ? 12 : 0).frame(minHeight: 44)
            .background(theme.surface, in: .rect(cornerRadius: MeminaMobileCorners.control))
            .overlay(RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(focused ? theme.accentText : theme.control, lineWidth: focused ? 2 : 1))
            .transaction { $0.animation = nil }
    }
}

struct MDSHighlightedText: View {
    var text: String
    var query: String
    @Environment(\.mdsTheme) private var theme
    var body: some View { Text(highlighted).transaction { $0.animation = nil } }
    private var highlighted: AttributedString {
        var result = AttributedString(text)
        guard !query.isEmpty else { return result }
        var start = text.startIndex
        while start < text.endIndex, let range = text.range(of: query, options: [.caseInsensitive], range: start..<text.endIndex) {
            if let a = AttributedString.Index(range.lowerBound, within: result), let b = AttributedString.Index(range.upperBound, within: result) {
                result[a..<b].foregroundColor = theme.accentText
            }
            start = range.upperBound
        }
        return result
    }
}

/// Kept deliberately selective: draft state belongs to this short independent detail.
struct MDSInlineEdit: View {
    var label: String
    @Binding var value: String
    @State private var draft = ""
    @State private var editing = false
    @State private var invalid = false
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if editing {
                MDSField(label: label, error: invalid ? String(memina: "Enter a value before saving.") : nil) {
                    MDSInput(placeholder: label, text: $draft, invalid: invalid, focusOnAppear: true, onSubmit: save)
                }
                MDSButtonGroup {
                    MDSButton(title: String(memina: "Save"), action: save)
                    MDSButton(title: String(memina: "Cancel"), role: .quiet) { editing = false; invalid = false }
                }
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) { Text(label).font(MDSFont.caption()); Text(value) }
                    Spacer(minLength: 0)
                    MDSIconButton(icon: "pencil", label: "Edit \(label)") { draft = value; editing = true }
                }
            }
        }.animation(motion.animation(0.16), value: editing)
            .onKeyPress(.escape) { guard editing else { return .ignored }; editing = false; invalid = false; return .handled }
    }
    private func save() {
        let result = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { invalid = true; return }
        value = result; invalid = false; editing = false
    }
}

/// Keyboard avoidance belongs to SwiftUI's safe-area system; never animate the caret or entered text.
struct MDSComposer<Reading: View>: View {
    @Binding var text: String
    @ViewBuilder var reading: Reading
    var send: () -> Void
    var body: some View {
        ScrollView { reading.frame(maxWidth: .infinity, alignment: .leading).padding(16) }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    MDSInput(placeholder: String(memina: "Write a note"), text: $text, onSubmit: send)
                    MDSIconButton(icon: "arrow-up", label: "Send note", action: send).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(12)
            }
    }
}
