#if DEBUG
import SwiftUI

/// Stable numbers let design discussions refer to an example even when the list is filtered.
enum MeminaCardExample: Int, CaseIterable, Identifiable {
    enum Screen: String, CaseIterable { case all = "All", talks = "Talks", home = "Home", people = "People" }

    case conversation = 1, saved, analysis = 4, participants = 6, results, decisions
    case latest, tasks, drafts, meeting, schedule, meetingList, decision, notices
    case contact, ongoing, newVoice, nextTask, nextMeeting, profileTalk

    var id: Int { rawValue }
    var number: String { String(format: "%02d", id) }

    var screen: Screen {
        switch self {
        case .conversation, .saved, .analysis, .participants, .results, .decisions: .talks
        case .latest, .tasks, .drafts, .meeting, .schedule, .meetingList, .decision, .notices: .home
        case .contact, .ongoing, .newVoice, .nextTask, .nextMeeting, .profileTalk: .people
        }
    }

    var title: String {
        switch self {
        case .conversation: "New conversation"
        case .saved: "Saved conversation"
        case .analysis: "Analysis states"
        case .participants: "Participants"
        case .results: "Tasks and meetings"
        case .decisions: "Conversation decisions"
        case .latest: "Latest talks"
        case .tasks: "Task deadlines"
        case .drafts: "Unconfirmed plans"
        case .meeting: "Upcoming meeting"
        case .schedule: "Expanded schedule"
        case .meetingList: "All meetings"
        case .decision: "Latest decision"
        case .notices: "Notices"
        case .contact: "Known person"
        case .ongoing: "Favorite with plans"
        case .newVoice: "New voice"
        case .nextTask: "Next task"
        case .nextMeeting: "Next meeting"
        case .profileTalk: "Earlier talk in profile"
        }
    }

    static func examples(for screen: Screen) -> [Self] {
        screen == .all ? allCases : allCases.filter { $0.screen == screen }
    }
}

struct MeminaCardGallery: View {
    let samples: MeminaCardSamples
    @State private var screen: MeminaCardExample.Screen = .all
    @State private var focused: MeminaCardExample?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var examples: [MeminaCardExample] { MeminaCardExample.examples(for: screen) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    // This small, fixed catalog has very different row heights. Measure them
                    // once up front to avoid a lazy layout feedback loop while scrolling.
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(examples) { example in
                            row(example)
                        }
                    }
                    .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
                    .padding(.bottom, 32)
                }
                .id(screen)
                .accessibilityIdentifier("card-gallery-list")
            }
            .allowsHitTesting(focused == nil)
            .accessibilityHidden(focused != nil)
            .overlay {
                if let focused {
                    inspector(focused)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            // NavigationLink labels retain their normal appearance inside the read-only previews.
            .navigationDestination(for: PersonRoute.self) { _ in EmptyView() }
            .navigationDestination(for: MeminaHomeSectionRoute.self) { _ in EmptyView() }
            .background(MeminaT3.background.ignoresSafeArea())
        }
        .foregroundStyle(MeminaT3.text)
        .environment(samples.session)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(verbatim: "Cards")
                    .meminaText(.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                MeminaHomeCountBadge(count: examples.count)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: typeSize.isAccessibilitySize ? 2 : 4)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(MeminaCardExample.Screen.allCases, id: \.self) { item in
                    Button { screen = item } label: {
                        Text(verbatim: item.rawValue)
                            .meminaText(.label)
                            .foregroundStyle(screen == item ? MeminaT3.text : MeminaT3.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(T3HomeControlStyle(selected: screen == item, radius: T3TalkSegmentGeometry.selectionRadius))
                    .accessibilityAddTraits(screen == item ? .isSelected : [])
                    .accessibilityIdentifier("card-filter-\(item.rawValue)")
                }
            }
            .padding(T3TalkSegmentGeometry.inset)
            .background(MeminaT3.control, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.control))
        }
        .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
        .padding(.vertical, 8)
    }

    private func row(_ example: MeminaCardExample) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: example.number).monospacedDigit().foregroundStyle(MeminaT3.link)
                Text(verbatim: example.title)
                Spacer(minLength: 4)
                Text(verbatim: example.screen.rawValue)
                T3LoginIcon(name: "chevron-right", size: 13)
            }
            .meminaText(.navigation)
            .foregroundStyle(MeminaT3.muted)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            preview(example)
        }
        .overlay {
            Button { focused = example } label: {
                Color.clear.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(example.number), \(example.screen.rawValue), \(example.title)"))
            .accessibilityHint("Show this example on its own")
            .accessibilityIdentifier("card-example-\(example.id)")
        }
    }

    private func inspector(_ example: MeminaCardExample) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { focused = nil } label: {
                    T3LoginIcon(name: "x", size: 18).frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel("Back to cards")
                .accessibilityIdentifier("card-gallery-close")
                Text(verbatim: "\(example.number)  \(example.title)")
                    .meminaText(.rowTitle)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                preview(example)
                    .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .id(example)
            HStack(spacing: 16) {
                stepButton(to: examples.last { $0.id < example.id }, forward: false)
                Text(verbatim: example.screen.rawValue)
                    .meminaText(.navigation)
                    .foregroundStyle(MeminaT3.muted)
                stepButton(to: examples.first { $0.id > example.id }, forward: true)
            }
            .padding(.bottom, 8)
        }
        .buttonStyle(T3HomeControlStyle())
        .background(MeminaT3.background.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }

    private func stepButton(to next: MeminaCardExample?, forward: Bool) -> some View {
        Button { focused = next } label: {
            T3LoginIcon(name: forward ? "chevron-right" : "chevron-left", size: 18)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .disabled(next == nil)
        .opacity(next == nil ? 0.3 : 1)
        .accessibilityLabel(forward ? "Next example" : "Previous example")
        .accessibilityIdentifier(forward ? "card-gallery-next" : "card-gallery-previous")
    }

    private func preview(_ example: MeminaCardExample) -> some View {
        MeminaCardPreview(example: example, samples: samples)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
    }
}
#endif
