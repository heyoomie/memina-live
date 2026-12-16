#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI

/// A self-contained workbench. No Store, server, microphone or user data is accessed.
struct MeminaComponentStudio: View {
    enum Study: String, CaseIterable, Identifiable {
        case fields, switches, sheets, dialogs, cards, rows, search, calendar, toasts, loading, composer, navigation, selects, actionCards, timeline, processing, journey
        var id: String { rawValue }
        var title: String {
            switch self {
            case .fields: "Fields"
            case .switches: "Switches and choices"
            case .sheets: "Bottom panels"
            case .dialogs: "Confirmations"
            case .cards: "Conversation cards"
            case .rows: "List rows"
            case .search: "Search and filters"
            case .calendar: "Date and time"
            case .toasts: "Notifications"
            case .loading: "Loading and recovery"
            case .composer: "Assistant composer"
            case .navigation: "Navigation"
            case .selects: "Selects"
            case .actionCards: "Tasks, meetings and decisions"
            case .timeline: "Conversation timeline"
            case .processing: "Processing and recovery"
            case .journey: "Conversation to day summary"
            }
        }
        var detail: String {
            switch self {
            case .fields: "Focus, clear, validation and a growing note"
            case .switches: "A choice you can see and feel"
            case .sheets: "Lift, drag and return to the same place"
            case .dialogs: "A clear decision with a safe way back"
            case .cards: "Read, keep and listen without losing context"
            case .rows: "Open, swipe, archive and undo"
            case .search: "Narrow the list and keep your query"
            case .calendar: "One day, a range and an exact time"
            case .toasts: "A result with a reachable next action"
            case .loading: "Wait, interrupt, retry and continue"
            case .composer: "Write or record, then send when ready"
            case .navigation: "Move between places and keep your position"
            case .selects: "Search, choose and keep only the changes you accept"
            case .actionCards: "Edit the details, confirm and mark work done"
            case .timeline: "Read a fragment and return to its moment in the recording"
            case .processing: "Keep the source while waiting, retrying or cancelling"
            case .journey: "Keep a conversation, review its suggestions and build your day"
            }
        }
        var icon: String {
            switch self {
            case .fields: "pencil"
            case .switches: "list-check"
            case .sheets: "chevron-down"
            case .dialogs: "shield-lock"
            case .cards: "message-circle"
            case .rows: "inbox"
            case .search: "search"
            case .calendar: "calendar-event"
            case .toasts: "info-circle"
            case .loading: "refresh"
            case .composer: "microphone"
            case .navigation: "home"
            case .selects: "list-check"
            case .actionCards: "calendar-event"
            case .timeline: "wave-sine"
            case .processing: "refresh"
            case .journey: "arrow-right"
            }
        }
    }

    @Environment(MeminaLibraryScroll.self) private var libraryScroll: MeminaLibraryScroll?
    @State private var study: Study
    @State private var accent: MeminaButtonAccent = .memina
    @State private var catalog = false
    @Environment(MeminaStudioNotices.self) private var notices
    @Environment(\.meminaPieceReduceMotion) private var reduced

    private let onSelection: ((Study) -> Void)?

    init(initialStudy: Study? = nil, onSelection: ((Study) -> Void)? = nil) {
        let value = MeminaLaunchOptions.current.value(after: .study).flatMap(Study.init(rawValue:))
        _study = State(initialValue: initialStudy ?? value ?? .fields)
        self.onSelection = onSelection
    }

    private var index: Int { Study.allCases.firstIndex(of: study) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                MeminaStudioIconButton("Previous component", icon: "chevron-left", id: "studio-previous") {
                    choose(Study.allCases[max(0, index - 1)])
                }.disabled(index == 0)
                Button { catalog = true } label: {
                    HStack(spacing: 8) {
                        Text("\(index + 1) of \(Study.allCases.count)").monospacedDigit()
                        Spacer(minLength: 0)
                        Text("All components")
                        MeminaPieceIcon("chevron-down", size: 15)
                    }.font(MeminaPieceFont.footnote).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(MeminaPieceTheme.raised, in: .rect(cornerRadius: 12))
                }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("studio-catalog")
                MeminaStudioIconButton("Next component", icon: "chevron-right", id: "studio-next") {
                    choose(Study.allCases[min(Study.allCases.count - 1, index + 1)])
                }.disabled(index == Study.allCases.count - 1)
            }
            MeminaStudioSegments(values: MeminaButtonAccent.allCases.map(\.title), selection: Binding(
                get: { MeminaButtonAccent.allCases.firstIndex(of: accent) ?? 0 },
                set: { accent = MeminaButtonAccent.allCases[$0] }), id: "studio-accent")
            VStack(alignment: .leading, spacing: 6) {
                Text(study.title).font(MeminaPieceFont.title3).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("studio-title")
                Text(study.detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Self.example(study).id(study)
        }
        .environment(\.meminaButtonAccent, accent)
        .environment(\.meminaButtonMaterial, .soft)
        .environment(\.meminaStudioActive, true)
        .tint(accent.tint)
        .onChange(of: study) { _, _ in notices.dismiss() }
        .onDisappear { notices.dismiss() }
        .sheet(isPresented: $catalog) {
            VStack(spacing: 0) {
                MeminaStudioSheetHeader("Choose a component") { catalog = false }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Study.allCases) { item in
                            Button { choose(item); catalog = false } label: {
                                HStack(spacing: 14) {
                                    MeminaPieceIcon(item.icon).foregroundStyle(item == study ? accent.tint : MeminaPieceTheme.muted)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title).font(MeminaPieceFont.headline)
                                        Text(item.detail).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                                    }.fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    if item == study { MeminaPieceIcon("checkmark", size: 18).foregroundStyle(accent.tint) }
                                }.padding(16).frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                                    .background(item == study ? MeminaPieceTheme.raised : .clear, in: .rect(cornerRadius: 16))
                            }.buttonStyle(MeminaButtonFeedbackStyle())
                                .accessibilityIdentifier("studio-category-\(item.rawValue)")
                                .accessibilityAddTraits(item == study ? .isSelected : [])
                        }
                    }.padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .foregroundStyle(MeminaPieceTheme.text)
            .background(MeminaPieceTheme.background)
            .environment(\.meminaButtonAccent, accent)
            .environment(\.meminaPieceReduceMotion, reduced)
            .presentationDetents([.large]).presentationDragIndicator(.visible)
            .presentationCornerRadius(28).preferredColorScheme(.dark)
        }
    }

    @ViewBuilder static func example(_ study: Study) -> some View {
        switch study {
        case .fields: MeminaStudioFields()
        case .switches: MeminaStudioSwitches()
        case .sheets: MeminaStudioSheets()
        case .dialogs: MeminaStudioDialogs()
        case .cards: MeminaStudioCards()
        case .rows: MeminaStudioRows()
        case .search: MeminaStudioSearch()
        case .calendar: MeminaStudioCalendar()
        case .toasts: MeminaStudioToasts()
        case .loading: MeminaStudioLoading()
        case .composer: MeminaStudioComposer()
        case .navigation: MeminaStudioNavigation()
        case .selects: MeminaStudioSelects()
        case .actionCards: MeminaStudioActionCards()
        case .timeline: MeminaStudioTimeline()
        case .processing: MeminaStudioProcessing()
        case .journey: MeminaStudioJourney()
        }
    }

    private func choose(_ value: Study) {
        // Navigation takes effect immediately. Individual controls own their motion.
        study = value
        onSelection?(value)
        libraryScroll?.showTop()
    }
}

struct MeminaStudioAction: View {
    let title: String
    var icon: String? = nil
    let id: String
    var role: MeminaButtonRole = .primary
    var compact = false
    var inline = false
    var phase: MeminaControlOperationPhase = .idle
    var loadingTitle = "Saving"
    var contact: ((Bool) -> Void)? = nil
    let action: () -> Void
    var body: some View {
        MeminaActionButton(title: title, icon: icon, role: role,
                           material: .soft, size: compact ? .compact : .regular, inline: inline, phase: phase,
                           loadingTitle: loadingTitle, successTitle: title, onPressChanged: contact, action: action)
            .accessibilityIdentifier(id)
            .sensoryFeedback(trigger: phase) { _, value in
                if value == .succeeded { return .success }
                if value.error != nil { return .error }
                return nil
            }
    }
}

struct MeminaStudioIconButton: View {
    let title: String
    let icon: String
    let id: String
    var selected = false
    var contact: ((Bool) -> Void)? = nil
    let action: () -> Void
    init(_ title: String, icon: String, id: String, selected: Bool = false, contact: ((Bool) -> Void)? = nil, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.id = id; self.selected = selected; self.contact = contact; self.action = action
    }
    var body: some View {
        MeminaButtonIcon(icon: icon, label: title, selected: selected, material: .soft, onPressChanged: contact, action: action)
            .accessibilityIdentifier(id)
            .sensoryFeedback(.selection, trigger: selected)
    }
}

struct MeminaStudioSegments: View {
    let values: [String]
    @Binding var selection: Int
    let id: String
    @Namespace private var highlight
    @Environment(\.meminaButtonAccent) private var accent
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(values.indices, id: \.self) { index in
                Button { selection = index } label: {
                    Text(values[index]).font(MeminaPieceFont.subheadline)
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 4)
                        .foregroundStyle(selection == index ? accent.ink : MeminaPieceTheme.text)
                        .background {
                            if selection == index {
                                RoundedRectangle(cornerRadius: 12).fill(accent.fill)
                                    .matchedGeometryEffect(id: "choice", in: highlight)
                            }
                        }
                }.buttonStyle(MeminaButtonFeedbackStyle())
                    .accessibilityIdentifier("\(id)-\(index)")
                    .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }.padding(4).background(MeminaPieceTheme.raised, in: .rect(cornerRadius: 16))
            .animation(reduced ? .easeInOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0.05), value: selection)
            .sensoryFeedback(.selection, trigger: selection)
    }
}

struct MeminaStudioCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 20))
    }
}

struct MeminaStudioResult: View {
    let title: String
    var detail: String? = nil
    var icon = "checkmark"
    var color = MeminaPieceTheme.success
    var id = "studio-result"
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MeminaPieceIcon(icon, size: 20).foregroundStyle(color).frame(minWidth: 24, minHeight: 24)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(MeminaPieceFont.headline).foregroundStyle(color).accessibilityIdentifier(id)
                if let detail { Text(detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("\(id)-detail") }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(.vertical, 4).accessibilityElement(children: .contain)
    }
}

struct MeminaStudioSheetHeader: View {
    let title: String
    let close: () -> Void
    init(_ title: String, close: @escaping () -> Void) { self.title = title; self.close = close }
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            MeminaStudioIconButton("Close", icon: "xmark", id: "studio-sheet-close", action: close)
        }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
    }
}

/// The menu remains attached to its panel through entrance, reversal and exit.
struct MeminaStudioReveal<Content: View>: View {
    let open: Bool
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        content.fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .opacity(open ? 1 : 0).offset(y: reduced || open ? 0 : -20)
            .frame(height: open ? height : 0, alignment: .bottom).clipped()
            .allowsHitTesting(open).accessibilityHidden(!open)
            .animation(reduced ? .easeOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0), value: open)
    }
}

struct MeminaStudioRowFeedback: ViewModifier {
    let swipe: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if swipe { content.buttonStyle(MeminaStudioGestureFeedbackStyle()) }
        else { content.buttonStyle(MeminaButtonFeedbackStyle()) }
    }
}
#endif
