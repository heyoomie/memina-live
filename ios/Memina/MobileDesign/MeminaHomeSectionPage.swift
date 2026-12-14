import SwiftUI

enum MeminaHomeSectionRoute: Int, CaseIterable, Identifiable {
    case decisions, tasks, meetings

    var id: Self { self }

    var title: String {
        switch self {
        case .decisions: String(memina: "Decisions")
        case .tasks: String(memina: "Tasks")
        case .meetings: String(memina: "Meetings")
        }
    }
}

@Observable private final class MeminaHomeSectionPosition {
    var progress: CGFloat

    init(_ section: MeminaHomeSectionRoute) { progress = CGFloat(section.rawValue) }
}

struct MeminaHomeSectionPage: View {
    private let initialSection: MeminaHomeSectionRoute
    let store: PeopleStore
    let meetingReminders: MeminaMeetingReminders
    let previewTask: (ProfilePlan) -> Void
    let previewMeeting: (MeminaMeetingConversationSource) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var capsuleHeight: CGFloat = 26
    @State private var positionedAtStart = false
    @State private var position: MeminaHomeSectionPosition
    @State private var selection: MeminaHomeSectionRoute

    private let sections = MeminaHomeSectionRoute.allCases
    private var direction: CGFloat { layoutDirection == .leftToRight ? 1 : -1 }

    init(section: MeminaHomeSectionRoute, store: PeopleStore, meetingReminders: MeminaMeetingReminders,
         previewTask: @escaping (ProfilePlan) -> Void,
         previewMeeting: @escaping (MeminaMeetingConversationSource) -> Void) {
        initialSection = section
        self.store = store
        self.meetingReminders = meetingReminders
        self.previewTask = previewTask
        self.previewMeeting = previewMeeting
        _position = State(initialValue: MeminaHomeSectionPosition(section))
        _selection = State(initialValue: section)
    }

    var body: some View {
        ScrollViewReader { scroll in
            GeometryReader { viewport in
                let railWidth = min(272, max(0, viewport.size.width - 120))
                let titleWidth = railWidth * (typeSize.isAccessibilitySize ? 0.64 : 0.42)
                let headerHeight = max(44, capsuleHeight + 8)

                pager(scroll, pageHeight: viewport.size.height, headerInset: headerHeight + 8)
                    .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                        let offset = (tap.location.x - viewport.size.width / 2) * direction
                        guard tap.location.y <= headerHeight + 4,
                              abs(offset) > titleWidth / 2, abs(offset) <= railWidth / 2 else { return }
                        move(offset < 0 ? -1 : 1, using: scroll)
                    })
                    .overlay(alignment: .top) {
                        MeminaHomeTitleRail(position: position, width: railWidth, titleWidth: titleWidth,
                                            capsuleHeight: capsuleHeight)
                            .frame(height: headerHeight)
                            .accessibilityHidden(true)
                            .overlay {
                                Color.clear.frame(width: titleWidth, height: capsuleHeight)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(Text(verbatim: selection.title))
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityIdentifier("home-section-title")
                                    .accessibilityAdjustableAction { adjustment in
                                        switch adjustment {
                                        case .increment: move(1, using: scroll)
                                        case .decrement: move(-1, using: scroll)
                                        @unknown default: break
                                        }
                                    }
                            }
                            .padding(.top, 4)
                            // Keep the pager's pan active even when the swipe starts on a title.
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .topLeading) {
                        backButton.padding(.leading, 16).padding(.top, 4)
                    }
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .background(T3LoginTheme.background.ignoresSafeArea())
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-section-page")
    }

    private func pager(_ scroll: ScrollViewProxy, pageHeight: CGFloat, headerInset: CGFloat) -> some View {
        let last = CGFloat(sections.count - 1)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(sections) { section in
                    VStack(spacing: 0) {
                        Color.clear.frame(height: headerInset)
                            .accessibilityHidden(true)

                        switch section {
                        case .decisions:
                            MeminaDecisionsPage(store: store, previewSource: previewMeeting)
                                .clipped()
                        case .tasks:
                            MeminaTasksPage(store: store, preview: previewTask)
                                .clipped()
                        case .meetings:
                            MeminaHomeMeetingsSection(reminders: meetingReminders, showsFullSchedule: true,
                                                      previewSource: previewMeeting)
                                .clipped()
                        }
                    }
                    .accessibilityHidden(selection != section)
                    .frame(height: pageHeight)
                    .containerRelativeFrame(.horizontal)
                    .id(section)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat?.self) { geometry in
            let width = geometry.containerSize.width
            guard width > 0, geometry.contentSize.width > width else { return nil }
            let inset = direction > 0 ? geometry.contentInsets.leading : geometry.contentInsets.trailing
            let offset = (geometry.contentOffset.x + inset) / width
            let page = direction > 0 ? offset : last - offset
            return min(last, max(0, page))
        } action: { _, page in
            guard let page else { return }
            if !positionedAtStart {
                positionedAtStart = true
                if page.rounded() != CGFloat(initialSection.rawValue) {
                    // The initial target can only be scrolled to once the pager has been laid out.
                    withTransaction(Transaction(animation: nil)) {
                        scroll.scrollTo(initialSection, anchor: .center)
                    }
                    return
                }
            }
            position.progress = page
            let nearest = sections[Int(page.rounded())]
            if selection != nearest { selection = nearest }
        }
    }

    private var backButton: some View {
        Button { dismiss() } label: {
            T3LoginIcon(name: "arrow-left")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel(Text(memina: "Back to Home"))
        .accessibilityIdentifier("home-section-back")
    }

    private func move(_ step: Int, using scroll: ScrollViewProxy) {
        guard let section = MeminaHomeSectionRoute(rawValue: selection.rawValue + step) else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            scroll.scrollTo(section, anchor: .center)
        }
    }
}

/// Only the rail reads continuous scroll progress. The surrounding pages update when the selected section changes.
private struct MeminaHomeTitleRail: View {
    let position: MeminaHomeSectionPosition
    let width: CGFloat
    let titleWidth: CGFloat
    let capsuleHeight: CGFloat
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        let radius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.control, inset: 2)
        let capsule = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let titles = titleTrack(progress: position.progress, stride: (width + titleWidth) * 0.23)
        let edgeFade = min(12, width / 2)
        ZStack {
            titles.blur(radius: reduceMotion ? 0 : 1)

            // The highlight covers the rear track. The same titles travel through it in front.
            capsule.fill(T3LoginTheme.background)
                .overlay { capsule.fill(T3LoginTheme.input.opacity(0.72)) }
                .frame(width: titleWidth, height: capsuleHeight)
            titles.mask { capsule.frame(width: titleWidth, height: capsuleHeight) }
        }
        .frame(width: width)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edgeFade)
                Color.white
                LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: edgeFade)
            }
        }
    }

    private func titleTrack(progress: CGFloat, stride: CGFloat) -> some View {
        let direction: CGFloat = layoutDirection == .leftToRight ? 1 : -1
        return ZStack {
            ForEach(MeminaHomeSectionRoute.allCases) { section in
                let delta = CGFloat(section.rawValue) - progress
                let distance = abs(delta)
                let emphasis = ease(1 - distance)
                let visibility = ease(2 - distance)
                Text(verbatim: section.title)
                    .meminaText(.selectedSegment)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 6)
                    .frame(width: titleWidth)
                    .opacity(Double((0.55 + 0.45 * emphasis) * visibility))
                    .scaleEffect(reduceMotion ? 1 : 0.84 + 0.16 * emphasis)
                    .offset(x: delta * stride * direction)
                    .zIndex(Double(emphasis))
            }
        }
    }

    private func ease(_ value: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, value))
        return fraction * fraction * (3 - 2 * fraction)
    }
}

struct MeminaHomeHistory<Content: View>: View {
    let section: MeminaHomeSectionRoute
    @Binding var expanded: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : T3HomeMotion.transition) { expanded.toggle() }
        } label: {
            Text(memina: expanded
                 ? LocalizedStringResource("Hide history", table: "HomePlaceholders")
                 : LocalizedStringResource("Show history", table: "HomePlaceholders"))
                .meminaText(.navigation)
                .foregroundStyle(T3LoginTheme.link)
                .contentTransition(reduceMotion ? .identity : .opacity)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .id("home-\(section)-history")
        .accessibilityIdentifier("home-\(section)-history")

        if expanded {
            LazyVStack(alignment: .leading, spacing: 12, content: content)
                .transition(reduceMotion ? .identity : .opacity)
        }
    }
}

struct MeminaHomeSectionList<Content: View>: View {
    let section: MeminaHomeSectionRoute
    let revealsHistory: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 12, content: content)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .accessibilityIdentifier("\(section)-list")
            .onChange(of: revealsHistory) { _, shown in
                if shown {
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                        scroll.scrollTo("home-\(section)-history", anchor: .top)
                    }
                }
            }
        }
    }
}

struct MeminaHomeSectionCardTitle: View {
    let title: String

    var body: some View {
        MeminaHomeCardDisclosure {
            Text(verbatim: title)
                .meminaText(.planTitle).meminaBalancedLines()
                .foregroundStyle(T3LoginTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MeminaHomeCardDisclosure<Title: View>: View {
    @ViewBuilder let title: () -> Title
    @ScaledMetric(relativeTo: .subheadline) private var chevronSize: CGFloat = 12

    var body: some View {
        HStack(spacing: 5) {
            title()
            T3LoginIcon(name: "chevron-right", size: chevronSize)
                .foregroundStyle(T3LoginTheme.muted)
                .flipsForRightToLeftLayoutDirection(true)
        }
    }
}

extension T3HomeControlStyle {
    static var sectionCard: Self {
        Self(radius: MeminaMobileCorners.container, scalesOnPress: false)
    }
}
