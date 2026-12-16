import SwiftUI

#if DEBUG
// Fileless fixtures use the same presentation as the profile.
typealias MeminaMilestoneGallery = MeminaMilestonesView
#endif

struct MeminaMilestonesView: View {
    let people: PeopleStore
    @State private var filter = 1
    @State private var selected: MeminaMilestone?
    /// A milestone reached sends one wave of glyphs from its medal across the collection.
    @State private var ripples = MeminaGlyphRipples()
    @State private var waving = false
    @State private var medals = MeminaMedalCenters()
    /// The panel rises only as far as the page needs, the collection stays in view above it.
    @State private var pageHeight: CGFloat = 520
    @Namespace private var filterSpace
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    private var motion: Animation? { reduceMotion ? nil : T3LoginTheme.transition }

    init(people: PeopleStore) {
        self.people = people
        #if DEBUG
        if MeminaLaunchOptions.current.contains(.openMilestone) {
            _selected = State(initialValue: people.achievementHistory.standings().last(where: \.isEarned)?.milestone
                ?? MeminaMilestone.all[0])
        }
        #endif
    }

    var body: some View {
        let history = people.achievementHistory
        let standings = history.standings()
        let shown = filter == 0 ? standings.filter(\.isEarned) : standings
        VStack(alignment: .leading, spacing: 14) {
            header(earned: standings.count(where: \.isEarned))
            if shown.isEmpty {
                MeminaEmptyCard(title: Text(memina: "Unlock your first milestone with a talk"))
            } else {
                let tiers = shown.filter { !$0.milestone.isSingle }
                let specials = shown.filter { $0.milestone.isSingle }
                let fresh = history.unseen
                if !tiers.isEmpty { grid(tiers, fresh: fresh) }
                if !specials.isEmpty { grid(specials, fresh: fresh) }
            }
        }
        .padding(.bottom, 6)
        .foregroundStyle(T3LoginTheme.text)
        .background {
            // The field exists only while a wave crosses it.
            if waving {
                // Soft edges, so the wave fades out around the grid instead of meeting a box.
                MeminaGlyphSurface(ripples: ripples, ambient: false).padding(-40)
                    .mask { Ellipse().padding(10).blur(radius: 22) }
            }
        }
        .task(id: ripples.lastTap) {
            guard ripples.lastTap != nil else { return }
            try? await Task.sleep(for: .seconds(MeminaGlyphRipples.lifetime))
            if !Task.isCancelled { waving = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("milestones-collection")
        .bandSheet(item: $selected, compactHeight: pageHeight, attached: true) { milestone in
            MeminaMilestoneDetail(people: people, milestone: milestone, pageHeight: $pageHeight, filtered: filter == 0) {
                selected = nil
                withAnimation(motion) { filter = 1 }
            }
        }
    }

    private func header(earned: Int) -> some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("Milestones").meminaProfileSectionHeading()
                    .accessibilityIdentifier("milestones-heading")
                Text("\(earned) of \(MeminaMilestone.all.count) earned")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted).monospacedDigit()
                    .accessibilityIdentifier("milestones-earned")
            }
            if typeSize < .xxLarge { Spacer(minLength: 0) }
            HStack(spacing: 2) {
                filterButton("Earned", value: 0)
                filterButton("All", value: 1)
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(T3LoginTheme.control, in: .rect(cornerRadius: MeminaMobileCorners.container))
            .accessibilityIdentifier("milestones-filter")
        }
    }

    private func filterButton(_ title: LocalizedStringResource, value: Int) -> some View {
        Button { withAnimation(motion) { filter = value } } label: {
            Text(memina: title).meminaText(.button)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                .foregroundStyle(filter == value ? T3LoginTheme.text : T3LoginTheme.muted)
                .padding(.horizontal, 12).frame(minWidth: 56, minHeight: 44)
                .contentShape(.rect)
                .background {
                    if filter == value {
                        RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 6)).fill(T3LoginTheme.input)
                            .padding(.vertical, 4).matchedGeometryEffect(id: "milestones-filter", in: filterSpace)
                    }
                }
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: MeminaMobileCorners.control, visualInsets: EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)))
        .accessibilityAddTraits(filter == value ? .isSelected : [])
    }

    private func grid(_ shown: [MeminaMilestoneStanding], fresh: Set<String>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : (typeSize >= .xxLarge ? 3 : 4)),
                  alignment: .leading, spacing: 16) {
            ForEach(shown) { standing in
                Button { selected = standing.milestone } label: {
                    MeminaMilestoneTile(standing: standing, isFresh: fresh.contains(standing.id)) {
                        people.markMilestonesSeen([standing.id])
                        spreadWave(from: standing.id)
                    }
                    .onGeometryChange(for: CGPoint.self) { proxy in
                        let frame = proxy.frame(in: .global)
                        return CGPoint(x: frame.midX, y: frame.minY + 40)
                    } action: { medals.centers[standing.id] = $0 }
                }
                .buttonStyle(T3HomeControlStyle(opensPopup: true))
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        // Filtering uses the same short opacity transition as the T3 segmented control.
        .animation(motion, value: shown.map(\.id))
    }

    private func spreadWave(from id: String) {
        guard !reduceMotion, let center = medals.centers[id] else { return }
        ripples.add(center, wake: false)
        waving = true
    }
}

/// Where each medal sits on screen, kept without redrawing the grid.
private final class MeminaMedalCenters {
    var centers: [String: CGPoint] = [:]
}

private struct MeminaMilestoneTile: View {
    let standing: MeminaMilestoneStanding
    var isFresh: Bool
    var onLit: () -> Void
    @State private var light: Double?
    @State private var lit = 0
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        MeminaMilestoneMedal(milestone: standing.milestone, isLit: standing.isEarned,
                                             size: proxy.size.width, light: light)
                            .opacity(standing.isEarned ? 1 : 0.53)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !standing.isEarned { MeminaMilestoneLock() }
                }
                .padding(.horizontal, 2)
            Text(standing.milestone.title).meminaText(.counter)
                .padding(.horizontal, -3)
                .foregroundStyle(standing.state == .locked ? T3LoginTheme.muted : T3LoginTheme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .overlay(alignment: .bottom) {
                    if standing.state == .next {
                        MeminaMilestoneBar(fraction: standing.fraction).frame(width: 44).offset(y: 7)
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(standing.milestone.title)
        .accessibilityValue(accessibilityState)
        .accessibilityHint("Opens this milestone")
        .accessibilityIdentifier("milestone-\(standing.id)")
        .sensoryFeedback(.success, trigger: lit)
        .onChange(of: standing.isEarned) { was, now in if now && !was { ignite() } }
        .onAppear { if isFresh { ignite() } }
    }

    private var accessibilityState: String {
        switch standing.state {
        case .earned(let date):
            date.map { String(memina: "Earned \(ProfileCopy.date($0))") } ?? String(memina: "Earned")
        case .next: String(memina: "\(standing.percent)% there")
        case .locked: String(memina: "Locked")
        }
    }

    /// The medal gains its colour and the moment is marked as seen.
    private func ignite() {
        guard !reduceMotion else { onLit(); return }
        light = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            lit &+= 1
            onLit()
            withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 1.1)) { light = 1 }
            try? await Task.sleep(for: .seconds(1.1))
            light = nil
        }
    }
}

struct MeminaMilestoneLock: View {
    var body: some View {
        T3LoginIcon(name: "lock", size: 14)
            .foregroundStyle(T3LoginTheme.text)
            .frame(width: 24, height: 24)
            .background(T3LoginTheme.surface, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(T3LoginTheme.input, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

struct MeminaMilestoneBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(T3LoginTheme.input)
                Capsule().fill(T3LoginTheme.primary).frame(width: geometry.size.width * fraction)
            }
        }.frame(height: 3).accessibilityHidden(true)
    }
}
