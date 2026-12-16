import SwiftUI
import UIKit

/// Screen-edge navigation with one persistent assistant across every layout.
struct MeminaBottomBar: View {
    @Binding var selection: AppTab
    var openAssistant: () -> Void
    var assistantArtwork: String?
    var reduceMotionOverride = false
    var assistantIsThinking = false
    var identifierPrefix = "new-tab"
    @Environment(\.meminaPieceReduceMotion) private var inheritedReduceMotion
    @Environment(\.meminaOnboardingHidesDockOrb) private var onboardingHidesDockOrb
    private var reduceMotion: Bool { inheritedReduceMotion || reduceMotionOverride }

    var body: some View {
        T3BottomBar(selection: $selection, identifierPrefix: identifierPrefix) { assistant }
            .environment(\.meminaPieceReduceMotion, reduceMotion)
    }

    private var assistant: some View {
        Button(action: openAssistant) {
            Group {
                if let assistantArtwork {
                    Image(decorative: assistantArtwork).resizable().scaledToFit()
                } else {
                    MeminaMiLiveMark(clip: assistantIsThinking ? .thinking : .idle, playing: !onboardingHidesDockOrb)
                }
            }
            .frame(width: MeminaDockLayout.assistantSize, height: MeminaDockLayout.assistantSize)
            .contentShape(Rectangle())
        }
        .anchorPreference(key: MeminaOnboardingAgentAnchor.self, value: .bounds) { $0 }
        .opacity(onboardingHidesDockOrb ? 0 : 1)
        .animation(nil, value: onboardingHidesDockOrb)
        .allowsHitTesting(!onboardingHidesDockOrb)
        .accessibilityHidden(onboardingHidesDockOrb)
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.control))
        .accessibilityLabel("Chat with Mi")
        .accessibilityValue(assistantIsThinking ? "Thinking" : "")
        .accessibilityIdentifier("new-open-memina")
    }
}

/// Shared dock geometry. Label widths are measured once per text size, not on every body pass.
@MainActor enum MeminaDockLayout {
    static let assistantSize: CGFloat = 44
    static let assistantGap: CGFloat = 8
    static let labelBaseSize = MeminaTextRole.navigation.size
    static let glyphSize: CGFloat = 18
    static let inlineLabelGap: CGFloat = 8
    static let inlineContentInsets: CGFloat = 20
    nonisolated static let rowHeight: CGFloat = 48
    static let tabTarget: CGFloat = 44
    static let minimumTabGap: CGFloat = 2
    static let selectionInset: CGFloat = 6
    static let selectionHeight = rowHeight - 2 * selectionInset
    static let selectionRadius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: selectionInset)
    /// Keyed by language and label size: the titles follow the app language.
    private static var widths: [String: [AppTab: CGFloat]] = [:]
    private static var titleWidths: [String: CGFloat] = [:]

    /// The selected capsule's width for each tab at one label size: glyph, gap, title and insets.
    static func itemWidths(labelPointSize: CGFloat) -> [AppTab: CGFloat] {
        let key = "\(MeminaLanguage.shared.current.code)|\(labelPointSize)"
        if let cached = widths[key] { return cached }
        let font = UIFont(name: MDSFont.name(.medium), size: labelPointSize) ?? .systemFont(ofSize: labelPointSize, weight: .medium)
        let measured = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { tab in
            let titleWidth = (tab.title as NSString).size(withAttributes: [.font: font]).width
            return (tab, ceil(glyphSize + inlineLabelGap + titleWidth + inlineContentInsets))
        })
        widths[key] = measured
        return measured
    }

    /// Home and the dock share these edges, including when the inline tab label needs more space.
    static func fit(availableWidth: CGFloat, widths: [AppTab: CGFloat]) -> (sideInset: CGFloat, titleAbove: Bool) {
        guard availableWidth > 0 else { return (16, false) }
        let minimumDockWidth = width(selectedWidth: widths.values.max() ?? tabTarget)
        let assistantWidth = assistantSize + assistantGap
        let inset = max(4, min(16, (availableWidth - minimumDockWidth - assistantWidth) / 2))
        return (inset, availableWidth - inset * 2 - assistantWidth < minimumDockWidth)
    }

    static func width(selectedWidth: CGFloat) -> CGFloat {
        selectedWidth + CGFloat(AppTab.allCases.count - 1) * (tabTarget + minimumTabGap) + 2 * selectionInset
    }

    /// Measured width of the streak counter in the header.
    static func titleWidth(_ title: String, pointSize: CGFloat) -> CGFloat {
        let key = "\(pointSize)|\(title)"
        if let cached = titleWidths[key] { return cached }
        let font = UIFont(name: MDSFont.name(MeminaTextRole.selectedSegment.weight), size: pointSize)
            ?? .systemFont(ofSize: pointSize, weight: .semibold)
        let width = (title as NSString).size(withAttributes: [.font: font]).width
        titleWidths[key] = width
        return width
    }
}

/// T3 segmented surface with shared geometry for the sliding capsule, caption and buttons.
struct T3BottomBar<Assistant: View>: View {
    @Binding var selection: AppTab
    var identifierPrefix: String
    @ViewBuilder var assistant: () -> Assistant
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @ScaledMetric(relativeTo: .subheadline) private var labelPointSize = MeminaDockLayout.labelBaseSize
    @State private var availableWidth: CGFloat = 0
    private let tabs = AppTab.allCases

    var body: some View {
        let widths = MeminaDockLayout.itemWidths(labelPointSize: labelPointSize)
        let fit = MeminaDockLayout.fit(availableWidth: availableWidth, widths: widths)
        let selectedWidth = fit.titleAbove ? MeminaDockLayout.tabTarget : widths.values.max() ?? MeminaDockLayout.tabTarget
        MeminaNavigationLayout(preferredDockWidth: MeminaDockLayout.width(selectedWidth: selectedWidth),
                               assistantSize: MeminaDockLayout.assistantSize, gap: MeminaDockLayout.assistantGap) {
            VStack(spacing: 4) {
                if fit.titleAbove {
                    Text(selection.title)
                        .meminaText(.navigation)
                        .foregroundStyle(T3LoginTheme.text)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .accessibilityIdentifier("\(identifierPrefix)-selected-label")
                }
                dock(selectedWidth: widths[selection] ?? MeminaDockLayout.tabTarget, titleAbove: fit.titleAbove)
            }
            assistant()
        }
        .padding(.horizontal, fit.sideInset)
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .environment(\.meminaPieceReduceMotion, reduceMotion)
    }

    private func dock(selectedWidth: CGFloat, titleAbove: Bool) -> some View {
        let container = RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous)
        return GeometryReader { geometry in
            let dockWidth = geometry.size.width
            let tabWidth = MeminaDockLayout.tabTarget
            let activeWidth = titleAbove ? tabWidth : selectedWidth
            let inset = MeminaDockLayout.selectionInset
            let otherTabCount = CGFloat(tabs.count - 1)
            let gap = max(MeminaDockLayout.minimumTabGap,
                          (dockWidth - 2 * inset - activeWidth - otherTabCount * tabWidth) / otherTabCount)
            let selectedIndex = tabs.firstIndex(of: selection) ?? 0
            let middleY = geometry.size.height / 2
            let selectionX = inset + CGFloat(selectedIndex) * (tabWidth + gap) + activeWidth / 2
            let selectionCenter = physicalX(selectionX, in: dockWidth)

            ZStack {
                RoundedRectangle(cornerRadius: MeminaDockLayout.selectionRadius, style: .continuous)
                    .fill(T3LoginTheme.input.opacity(0.72))
                    .frame(width: activeWidth, height: MeminaDockLayout.selectionHeight)
                    .position(x: selectionCenter, y: middleY)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                ForEach(tabs.indices, id: \.self) { index in
                    let width = index == selectedIndex ? activeWidth : tabWidth
                    let precedingExtra = index > selectedIndex ? activeWidth - tabWidth : 0
                    let center = inset + CGFloat(index) * (tabWidth + gap) + precedingExtra + width / 2
                    tabButton(tabs[index], width: width, titleAbove: titleAbove)
                        .position(x: physicalX(center, in: dockWidth), y: middleY)
                }

                // Move the title with the capsule outside the button's press animation.
                if !titleAbove {
                    ZStack {
                        ForEach(tabs) { tab in
                            Text(tab.title)
                                .meminaText(.navigation)
                                .foregroundStyle(T3LoginTheme.text)
                                .fixedSize()
                                .opacity(tab == selection ? 1 : 0)
                                .accessibilityRepresentation { EmptyView() }
                        }
                    }
                    .offset(x: trailingDirection * (MeminaDockLayout.glyphSize + MeminaDockLayout.inlineLabelGap) / 2)
                    .frame(width: activeWidth, height: MeminaDockLayout.selectionHeight)
                    .position(x: selectionCenter, y: middleY)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: MeminaDockLayout.rowHeight)
        .glassEffect(.regular, in: container)
        .animation(reduceMotion ? nil : MeminaMotion.tab, value: selection)
    }

    private var trailingDirection: CGFloat { layoutDirection == .leftToRight ? 1 : -1 }

    private func physicalX(_ leadingX: CGFloat, in width: CGFloat) -> CGFloat {
        layoutDirection == .leftToRight ? leadingX : width - leadingX
    }

    private func tabButton(_ tab: AppTab, width: CGFloat, titleAbove: Bool) -> some View {
        let selected = selection == tab
        let showsInlineTitle = selected && !titleAbove
        let titleAndGap = width - MeminaDockLayout.glyphSize - MeminaDockLayout.inlineContentInsets
        return Button { selection = tab } label: {
            T3LoginIcon(name: icon(for: tab), size: MeminaDockLayout.glyphSize)
                .foregroundStyle(selected ? T3LoginTheme.primary : T3LoginTheme.muted)
                .offset(x: showsInlineTitle ? -trailingDirection * titleAndGap / 2 : 0)
                .frame(width: width, height: MeminaDockLayout.tabTarget)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: MeminaDockLayout.selectionRadius,
                                       visualHeight: MeminaDockLayout.selectionHeight))
        .accessibilityLabel(Text(verbatim: tab.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix)-\(tab.rawValue)")
    }

    private func icon(for tab: AppTab) -> String {
        switch tab {
        case .home: "house"
        case .conversations: "audio-lines"
        case .people: "users"
        case .more: "settings"
        }
    }
}

/// Only placement changes at compact widths; the assistant's view identity never changes.
private struct MeminaNavigationLayout: Layout {
    var preferredDockWidth: CGFloat
    var assistantSize: CGFloat
    var gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let preferredWidth = preferredDockWidth + gap + assistantSize
        let width = min(proposal.width ?? preferredWidth, preferredWidth)
        let dockWidth = max(0, width - gap - assistantSize)
        let dock = subviews[0].sizeThatFits(.init(width: dockWidth, height: nil))
        return CGSize(width: width, height: max(MeminaDockLayout.rowHeight, dock.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let dockWidth = max(0, bounds.width - gap - assistantSize)
        let dockProposal = ProposedViewSize(width: dockWidth, height: nil)
        let dock = subviews[0].sizeThatFits(dockProposal)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.maxY - dock.height),
                          proposal: dockProposal)
        subviews[1].place(at: CGPoint(x: bounds.maxX - assistantSize, y: bounds.maxY - (MeminaDockLayout.rowHeight + assistantSize) / 2),
                          proposal: .init(width: assistantSize, height: assistantSize))
    }
}
