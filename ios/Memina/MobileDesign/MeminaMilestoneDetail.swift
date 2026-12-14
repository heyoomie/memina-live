import SwiftUI

/// One milestone up close: the medal in the hand and what it stands for.
struct MeminaMilestoneDetail: View {
    let people: PeopleStore
    let milestone: MeminaMilestone
    @Binding var pageHeight: CGFloat
    var seeAll: () -> Void
    @State private var light: Double?
    @BandDismiss private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    private var history: MeminaMilestoneHistory { people.achievementHistory }
    private var standing: MeminaMilestoneStanding { history.standing(of: milestone) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MeminaMilestoneStage(milestone: milestone, isLit: standing.isEarned, status: statusTitle, light: light)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if !standing.isEarned { T3LoginIcon(name: "lock", size: 14) }
                        Text(statusLine).meminaText(.counter)
                            .accessibilityIdentifier("milestone-status")
                    }
                    .foregroundStyle(T3LoginTheme.muted)
                    Text(milestone.headline).meminaText(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("milestone-headline")
                        .meminaGlyphDecode(trigger: standing.isEarned, duration: 0.7)
                    if let memory {
                        Text(memory).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                actions
            }.padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 16)
        }
        .accessibilityIdentifier("milestone-detail-scroll")
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) { backRow }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, height in
            pageHeight = height
        }
        .foregroundStyle(T3LoginTheme.text)
        .onChange(of: standing.isEarned) { was, now in if now && !was { ignite() } }
    }

    private var backRow: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    T3LoginIcon(name: "chevron-left", size: 18)
                    Text("Return to profile").meminaText(.button)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel("Return to profile")
            .accessibilityIdentifier("milestone-back")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 8)
        .background(T3LoginTheme.background)
    }

    private var actions: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if standing.isEarned {
                ShareLink(item: MeminaMilestoneSharePicture(milestone: milestone, date: standing.date),
                          preview: SharePreview(milestone.headline, image: Image(milestone.thumbnailArtwork))) {
                    HStack(spacing: 8) {
                        T3LoginIcon(name: "share-2", size: 18)
                        Text("Share")
                    }
                }
                .buttonStyle(T3LoginButtonStyle(variant: .outline))
                .accessibilityIdentifier("milestone-share")
            }
            Button(String(memina: "See all \(MeminaMilestone.all.count)"), action: seeAll)
                .buttonStyle(T3LoginButtonStyle())
                .accessibilityIdentifier("milestone-see-all")
        }
    }

    /// Where it stands for VoiceOver, the medal itself shows it to the eye.
    private var statusTitle: String {
        switch standing.state {
        case .earned: String(memina: "Milestone unlocked")
        case .next: String(memina: "\(standing.percent)% there")
        case .locked: String(memina: "Locked")
        }
    }

    private var statusLine: String {
        guard case .earned(let date) = standing.state, let date else { return statusTitle }
        return String(memina: "Earned \(ProfileCopy.date(date))")
    }

    private var memory: String? {
        guard milestone.family == .talks, standing.isEarned,
              let first = history.standings().first(where: { $0.milestone.family == .talks })?.date else { return nil }
        let names = Set(people.profileTalks.flatMap(\.voiceIDs)).count
        guard names > 0 else { return String(memina: "The first one was on \(ProfileCopy.date(first, format: "MMM d"))") }
        return String(memina: "\(names) voices since the first one on \(ProfileCopy.date(first, format: "MMM d"))")
    }

    private func ignite() {
        guard !reduceMotion else { return }
        light = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 1.3)) { light = 1 }
            try? await Task.sleep(for: .seconds(1.3))
            light = nil
        }
    }
}

/// The medal on the page. It leans with the phone and under a finger. Kept apart from the page so sixty
/// leans a second redraw only the medal.
private struct MeminaMilestoneStage: View {
    let milestone: MeminaMilestone
    let isLit: Bool
    let status: String
    var light: Double?
    @State private var tilt = MeminaGlassTilt()
    @State private var drag = CGSize.zero
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    private var lean: CGSize {
        reduceMotion ? .zero : CGSize(width: max(-1, min(1, tilt.lean.width + drag.width)),
                                      height: max(-1, min(1, tilt.lean.height + drag.height)))
    }

    var body: some View {
        MeminaMilestoneMedal(milestone: milestone, isLit: isLit, size: 244, tilt: lean, light: light)
        .saturation(isLit ? 1 : 0)
        .frame(maxWidth: .infinity).frame(height: 256).contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { value in
                drag = CGSize(width: max(-1, min(1, value.translation.width / 110)),
                              height: max(-1, min(1, value.translation.height / 110)))
            }
            .onEnded { _ in
                withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.5)) { drag = .zero }
            })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(milestone.title)
        .accessibilityValue(status)
        .accessibilityIdentifier("milestone-stage")
        // A finger on the medal leans the glass, it does not pull the panel down.
        .bandInteractiveDismissDisabled(drag != .zero)
        .onAppear { if !reduceMotion { tilt.start() } }
        .onDisappear { tilt.stop() }
    }
}

/// What Share hands over. The picture is drawn when someone shares it, not each time a medal opens.
struct MeminaMilestoneSharePicture: nonisolated Transferable, Sendable {
    let milestone: MeminaMilestone
    let date: Date?

    nonisolated static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
            .suggestedFileName("memina milestone.png")
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: MeminaMilestoneShareCard(milestone: milestone, date: date))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// The picture that leaves the app: the medal on black with what it marks.
private struct MeminaMilestoneShareCard: View {
    let milestone: MeminaMilestone
    let date: Date?

    var body: some View {
        VStack(spacing: 6) {
            MeminaMilestoneMedal(milestone: milestone, size: 300)
            Text(milestone.headline).meminaText(.screenTitle).foregroundStyle(T3LoginTheme.text)
            if let date {
                Text(ProfileCopy.date(date)).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
            }
            Text("Memina").meminaText(.navigation).foregroundStyle(T3LoginTheme.muted).padding(.top, 10)
        }
        .padding(32).frame(width: 420).background(.black)
        .environment(\.colorScheme, .dark)
    }
}
