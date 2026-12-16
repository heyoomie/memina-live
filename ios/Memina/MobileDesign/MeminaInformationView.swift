import SwiftUI

enum MeminaInformationKind: String {
    case privacy, help, about
    var document: MeminaInformationDocument {
        switch self {
        case .privacy: MeminaInformationContent.privacy
        case .help: MeminaInformationContent.help
        case .about: MeminaInformationContent.about
        }
    }
}

nonisolated struct MeminaInformationDocument: Decodable, Sendable {
    let introduction: String
    let topics: [MeminaInformationTopic]
}

nonisolated struct MeminaInformationTopic: Identifiable, Decodable, Sendable {
    let id: Int
    let title: String
    let shortTitle: String
    let introduction: String
    var illustration: String? = nil
    let paragraphs: [MeminaInformationParagraph]
}

nonisolated struct MeminaInformationParagraph: Identifiable, Decodable, Sendable {
    let number: String
    let title: String
    let text: String
    var id: String { number }
    var nested: Bool { number.split(separator: ".").count > 2 }
}

struct MeminaInformationView: View {
    let kind: MeminaInformationKind
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    /// The topic at the top of the viewport. The scroll view reports it while reading,
    /// and setting it scrolls to that topic; no per-topic geometry is measured.
    @State private var position: Int?
    /// A topic chosen from the dock or the contents. It stays the shown topic while the scroll
    /// animates there, so passing topics or a quick second tap cannot change it, and it gives
    /// way as soon as the reader scrolls by hand.
    @State private var target: Int?
    @State private var showingContents = false
    @State private var dockHeight: CGFloat = 48
    private var document: MeminaInformationDocument { kind.document }
    private var current: Int { (target ?? position).flatMap { id in document.topics.firstIndex { $0.id == id } } ?? 0 }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 48) {
                        Text(document.introduction)
                            .meminaText(.secondary)
                            .foregroundStyle(MeminaPieceTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 48) {
                            ForEach(document.topics) { topic in topicView(topic) }
                        }
                        .scrollTargetLayout()
                    }
                    .padding(.horizontal, 24).padding(.top, 18)
                    .padding(.bottom, dockHeight + geometry.safeAreaInsets.bottom + 36)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollPosition(id: $position, anchor: .top)
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting || (phase == .idle && position == target) { target = nil }
                }
                .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize).clipped()
                .accessibilityIdentifier("information-\(kind.rawValue)-scroll")
                if !document.topics.isEmpty {
                    MeminaInformationDock(index: current, total: document.topics.count,
                        title: document.topics[current].shortTitle,
                        previous: { jump(to: current - 1) },
                        next: { jump(to: current + 1) },
                        contents: { showingContents = true })
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
                        .padding(.horizontal, 20)
                        .padding(.bottom, geometry.safeAreaInsets.bottom + 12)
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .sheet(isPresented: $showingContents) {
                MeminaInformationContents(kind: kind, topics: document.topics, selected: current) { index in
                    showingContents = false
                    jump(to: index)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(MeminaPieceTheme.surface)
                .presentationCornerRadius(24)
            }
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .background(MeminaPieceTheme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityIdentifier("information-\(kind.rawValue)")
    }

    private func jump(to index: Int) {
        guard document.topics.indices.contains(index) else { return }
        let id = document.topics[index].id
        target = id
        withAnimation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.48)) {
            position = id
        }
    }

    private func topicView(_ topic: MeminaInformationTopic) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let illustration = topic.illustration {
                Image(decorative: illustration).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                    .padding(.bottom, 24).accessibilityHidden(true)
            }
            Text(topic.title)
                .meminaText(.screenTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("information-\(kind.rawValue)-topic-\(topic.id)")
            Text(topic.introduction).meminaText(.body)
                .foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16).padding(.bottom, 30)
            VStack(alignment: .leading, spacing: 26) {
                ForEach(topic.paragraphs) { paragraph in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(paragraph.number).meminaText(.secondary)
                                .foregroundStyle(MeminaPieceTheme.muted).fixedSize()
                            Text(paragraph.title)
                                .meminaText(paragraph.nested ? .item : .section)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        Text(paragraph.text).meminaText(.body)
                            .foregroundStyle(MeminaPieceTheme.muted)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            .accessibilityIdentifier("information-\(kind.rawValue)-paragraph-\(paragraph.number)")
                    }
                    .padding(.leading, paragraph.nested ? 14 : 0)
                }
            }
            Rectangle().fill(MeminaPieceTheme.control).frame(height: 0.5)
                .padding(.top, 42).accessibilityHidden(true)
        }
    }
}

private struct MeminaInformationDock: View {
    let index: Int
    let total: Int
    let title: String
    let previous: () -> Void
    let next: () -> Void
    let contents: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            Button(action: previous) {
                MeminaPieceIcon("arrow-left", size: 20, scales: false)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .disabled(index == 0).opacity(index == 0 ? 0.35 : 1)
            .accessibilityLabel("Previous topic").accessibilityIdentifier("information-previous")
            Button(action: contents) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 7))
                layout {
                    Text("\(index + 1) / \(total)")
                        .meminaText(.caption).monospacedDigit()
                        .foregroundStyle(MeminaPieceTheme.muted)
                        .contentTransition(.numericText()).fixedSize()
                    Text(title).meminaText(.button)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(title).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 5)))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 76 : 48)
                .contentShape(.rect)
            }
            .accessibilityLabel(title).accessibilityValue("\(index + 1) of \(total)")
            .accessibilityHint("Choose a topic from the contents")
            .accessibilityIdentifier("information-topic-control")
            Button(action: next) {
                MeminaPieceIcon("arrow-right", size: 20, scales: false)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .disabled(index == total - 1).opacity(index == total - 1 ? 0.35 : 1)
            .accessibilityLabel("Next topic").accessibilityIdentifier("information-next")
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: typeSize.isAccessibilitySize ? 340 : 260)
        .meminaPanel(fill: MeminaT3.raised)
        .foregroundStyle(MeminaPieceTheme.text).buttonStyle(MeminaInformationPressStyle())
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.26), value: index)
        .accessibilityElement(children: .contain).accessibilityIdentifier("information-topic-dock")
    }
}

private struct MeminaInformationContents: View {
    let kind: MeminaInformationKind
    let topics: [MeminaInformationTopic]
    let selected: Int
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Contents").meminaText(.title)
                Spacer()
                Button { dismiss() } label: { MeminaPieceIcon("x", size: 20).frame(width: 44, height: 44) }
                    .accessibilityLabel("Close contents").accessibilityIdentifier("information-contents-close")
            }.padding(.horizontal, 24).padding(.top, 16)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                        Button { choose(index) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text("\(index + 1)").meminaText(.secondary).monospacedDigit()
                                    .foregroundStyle(MeminaPieceTheme.muted).frame(width: 20, alignment: .leading)
                                Text(topic.title).meminaText(.item)
                                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                                if index == selected { MeminaPieceIcon("check", size: 18).foregroundStyle(MeminaPieceTheme.ice) }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 52)
                            .background(index == selected ? MeminaPieceTheme.raised : .clear, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                            .contentShape(.rect)
                        }
                        .accessibilityIdentifier("information-contents-topic-\(topic.id)")
                        .accessibilityAddTraits(index == selected ? .isSelected : [])
                    }
                }.padding(.horizontal, 12).padding(.bottom, 24)
            }.scrollIndicators(.hidden).accessibilityIdentifier("information-contents-scroll")
        }
        .foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.surface)
        .buttonStyle(MeminaInformationPressStyle())
        .accessibilityElement(children: .contain).accessibilityIdentifier("information-contents")
    }
}

private struct MeminaInformationPressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        MeminaButtonGestureFeedbackStyle(reduceMotion: reduceMotion).makeBody(configuration: configuration)
    }
}
