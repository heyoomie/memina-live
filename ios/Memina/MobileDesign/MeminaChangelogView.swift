import SwiftUI

/// The development journal shown in More, Changelog. Two native compositions share
/// the same entries; the cover layout is the default.
enum MeminaChangelogPresentation: String {
    case cover, compact
}

struct MeminaChangelogView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let presentation: MeminaChangelogPresentation
    private let entries: [MeminaChangelogEntry]
    // More keeps a typed route path, so the reader opens from local state instead of a path value.
    @State private var reading: MeminaChangelogEntry?

    init(presentation: MeminaChangelogPresentation = .cover) {
        self.presentation = presentation
        // Read only from the bundled journal; no authoring, network, account or recording store.
        entries = MeminaLaunchOptions.current.contains(.changelogEmpty)
            ? [] : MeminaChangelogEntry.journal
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                introduction
                if entries.isEmpty {
                    emptyJournal
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                Rectangle().fill(MeminaT3.border)
                                    .frame(height: 1).padding(.vertical, presentation == .cover ? 30 : 26)
                                    .accessibilityHidden(true)
                            }
                            Button { reading = entry } label: {
                                Group {
                                    switch presentation {
                                    case .cover: coverEntry(entry, featured: index == 0)
                                    case .compact: compactEntry(entry)
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(entry.title), \(entry.date)")
                            }
                            .buttonStyle(MeminaJournalPressStyle())
                            .accessibilityHint("Read journal entry")
                            .accessibilityIdentifier("changelog-entry-\(entry.id)")
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .background(MeminaPieceTheme.background)
        .accessibilityIdentifier("changelog-\(presentation.rawValue)-journal")
        .navigationDestination(item: $reading) { entry in
            MeminaChangelogReader(entry: entry, presentation: presentation)
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Building Memina")
                .meminaText(.screenTitle).foregroundStyle(MeminaPieceTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("A journal of the work along the way")
                .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func coverEntry(_ entry: MeminaChangelogEntry, featured: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if featured {
                MeminaJournalCover().padding(.bottom, 20)
            }
            Text(entry.title)
                .meminaText(featured ? .screenTitle : .title)
                .foregroundStyle(MeminaPieceTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            date(entry).padding(.top, 8)
            Text(entry.summary)
                .meminaText(.secondary)
                .foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            readAffordance.padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
    }

    private func compactEntry(_ entry: MeminaChangelogEntry) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 22))
            layout {
                MeminaJournalGraphic(kind: entry.graphic).frame(width: 82, height: 82)
                compactHeading(entry)
            }
            Text(entry.summary)
                .meminaText(.secondary)
                .foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            readAffordance
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
    }

    private func compactHeading(_ entry: MeminaChangelogEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.title)
                .meminaText(.title).foregroundStyle(MeminaPieceTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            date(entry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func date(_ entry: MeminaChangelogEntry) -> some View {
        Text(entry.date).meminaText(.caption)
            .foregroundStyle(MeminaPieceTheme.muted)
    }

    private var readAffordance: some View {
        HStack(spacing: 10) {
            Text("Read entry").meminaText(.navigation)
            MeminaPieceIcon("arrow-right", size: 17, scales: false)
        }
        .foregroundStyle(MeminaPieceTheme.text).frame(minHeight: 44, alignment: .leading)
        .accessibilityHidden(true)
    }

    private var emptyJournal: some View {
        VStack(alignment: .leading, spacing: 22) {
            MeminaJournalGraphic(kind: .foundation).frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 10) {
                Text("Your story starts here").meminaText(.title)
                    .foregroundStyle(MeminaPieceTheme.text)
                Text("A place to keep the small steps and the big decisions")
                    .meminaText(.secondary)
                    .foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 36).accessibilityElement(children: .contain)
        .accessibilityIdentifier("changelog-empty")
    }
}

/// A published journal entry. The copy lives in Resources/Content/memina-changelog.json,
/// so it can be edited without touching Swift.
nonisolated struct MeminaChangelogEntry: Identifiable, Hashable, Decodable, Sendable {
    enum Graphic: String, Hashable, Decodable, Sendable { case rhythm, details, foundation }
    let id: String
    let title: String
    let date: String
    let summary: String
    let paragraphs: [String]
    let graphic: Graphic

    private struct Journal: Decodable { let entries: [MeminaChangelogEntry] }

    static let journal: [Self] = load()

    static func load(bundle: Bundle = .main) -> [Self] {
        guard let url = bundle.url(forResource: "memina-changelog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let journal = try? JSONDecoder().decode(Journal.self, from: data) else {
            assertionFailure("The bundled changelog is missing or unreadable")
            return []
        }
        return journal.entries
    }
}

private struct MeminaJournalCover: View {
    var body: some View {
        Image(decorative: "ChangelogBuildingCover")
            .resizable().interpolation(.high).scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous))
            .frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}

/// Pure geometry, not a simulated hand-drawn picture or a borrowed brand mark.
/// The blue and orange are the two chart colors, which stay the same in either theme.
private struct MeminaJournalGraphic: View {
    let kind: MeminaChangelogEntry.Graphic
    private var paper: Color { MeminaPieceTheme.text }
    private let blue = MDSTheme.chartBlue
    private let coral = MDSTheme.chartOrange

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            let stroke = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
            switch kind {
            case .rhythm:
                context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: 42, height: 42)), with: .color(blue))
                context.stroke(Path(roundedRect: CGRect(x: 59, y: 3, width: 34, height: 34), cornerRadius: 6), with: .color(paper), style: stroke)
                context.fill(step(in: CGRect(x: 1, y: 57, width: 42, height: 42)), with: .color(coral))
                nodes(&context, points: [CGPoint(x: 59, y: 90), CGPoint(x: 77, y: 64), CGPoint(x: 95, y: 81)], stroke: stroke)
            case .details:
                var diamond = Path()
                diamond.move(to: CGPoint(x: 21, y: 0))
                for point in [CGPoint(x: 42, y: 21), CGPoint(x: 21, y: 42), CGPoint(x: 0, y: 21)] { diamond.addLine(to: point) }
                diamond.closeSubpath()
                context.fill(diamond, with: .color(coral))
                nodes(&context, points: [CGPoint(x: 62, y: 5), CGPoint(x: 94, y: 5), CGPoint(x: 94, y: 37), CGPoint(x: 62, y: 37), CGPoint(x: 62, y: 5)], stroke: stroke)
                context.stroke(Path(ellipseIn: CGRect(x: 3, y: 61, width: 35, height: 35)), with: .color(paper), style: stroke)
                context.fill(Path(CGRect(x: 59, y: 59, width: 39, height: 39)), with: .color(blue))
            case .foundation:
                context.fill(step(in: CGRect(x: 0, y: 0, width: 43, height: 43)), with: .color(blue))
                context.fill(Path(ellipseIn: CGRect(x: 64, y: 4, width: 31, height: 31)), with: .color(coral))
                nodes(&context, points: [CGPoint(x: 5, y: 65), CGPoint(x: 37, y: 65), CGPoint(x: 37, y: 94), CGPoint(x: 5, y: 94), CGPoint(x: 5, y: 65)], stroke: stroke)
                var triangle = Path()
                triangle.move(to: CGPoint(x: 60, y: 95))
                triangle.addLine(to: CGPoint(x: 79, y: 59))
                triangle.addLine(to: CGPoint(x: 98, y: 95))
                triangle.closeSubpath()
                context.stroke(triangle, with: .color(paper), style: stroke)
            }
        }.accessibilityHidden(true)
    }

    private func step(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        let points = [
            CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.66),
            CGPoint(x: rect.minX + rect.width * 0.33, y: rect.minY + rect.height * 0.66),
            CGPoint(x: rect.minX + rect.width * 0.33, y: rect.minY + rect.height * 0.33),
            CGPoint(x: rect.minX + rect.width * 0.66, y: rect.minY + rect.height * 0.33),
            CGPoint(x: rect.minX + rect.width * 0.66, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)
        ]
        for point in points { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    private func nodes(_ context: inout GraphicsContext, points: [CGPoint], stroke: StrokeStyle) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(paper), style: stroke)
        for point in points {
            context.fill(Path(ellipseIn: CGRect(x: point.x - 4.8, y: point.y - 4.8, width: 9.6, height: 9.6)), with: .color(paper))
        }
    }
}

/// Uses the same back button and title row as the other More pages.
private struct MeminaChangelogReader: View {
    let entry: MeminaChangelogEntry
    let presentation: MeminaChangelogPresentation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var hasEntered = false

    var body: some View {
        VStack(spacing: 0) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                BandBackButton(label: "Back to Changelog") { dismiss() }
                    .accessibilityIdentifier("changelog-reader-back")
                Text("Changelog").font(typeSize.isAccessibilitySize ? MeminaPieceFont.headline : MeminaPieceFont.title3)
                    .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .meminaPageHeaderInsets()
            .accessibilityElement(children: .contain)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if presentation == .compact {
                        MeminaJournalGraphic(kind: entry.graphic).frame(width: 92, height: 92)
                            .padding(.bottom, 26)
                    }
                    Text(entry.title)
                        .meminaText(.screenTitle).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("changelog-reader-title")
                    Text(entry.date).meminaText(.secondary)
                        .foregroundStyle(MeminaPieceTheme.muted).padding(.top, 12)
                    if presentation == .cover && entry.graphic == .rhythm {
                        MeminaJournalCover().padding(.top, 28)
                    }
                    Text(entry.summary).meminaText(.section)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 28)
                    Rectangle().fill(MeminaPieceTheme.control).frame(height: 0.5)
                        .padding(.vertical, 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(Array(entry.paragraphs.enumerated()), id: \.offset) { index, paragraph in
                            Text(paragraph).meminaText(.body)
                                .foregroundStyle(MeminaPieceTheme.muted)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                .accessibilityIdentifier(index == entry.paragraphs.count - 1 ? "changelog-reader-end" : "changelog-reader-paragraph-\(index)")
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("changelog-reader-scroll")
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .background(MeminaPieceTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .navigationTransition(.automatic)
        .opacity(hasEntered ? 1 : 0.96)
        .onAppear {
            guard !hasEntered else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.22)) { hasEntered = true }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("changelog-reader")
    }
}

private struct MeminaJournalPressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        MeminaButtonGestureFeedbackStyle(reduceMotion: reduceMotion).makeBody(configuration: configuration)
    }
}

#Preview("Changelog: cover") {
    NavigationStack { MeminaChangelogView(presentation: .cover) }
        .preferredColorScheme(.dark)
}

#Preview("Changelog: compact") {
    NavigationStack { MeminaChangelogView(presentation: .compact) }
        .preferredColorScheme(.dark)
}
