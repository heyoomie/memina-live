#if DEBUG
import SwiftUI

struct MeminaMotionStudio: View {
    @State private var collection: MotionCollection
    private var items: [MotionExample] { collection.items }
    @State private var reviews: MotionReviews
    @State private var index: Int
    @State private var variant: MotionVariant
    @State private var reduced = false
    @State private var looping = false
    @State private var speed = 1.0
    @State private var transport = MotionTransport()
    @State private var panel: Panel?
    @State private var live = false
    @State private var reset = 0
    @State private var slowReference = false
    @State private var notices = MeminaStudioNotices()
    @Environment(\.meminaPieceReduceMotion) private var systemReduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    private enum Panel: Int, Identifiable {
        case catalogue, review
        var id: Int { rawValue }
    }
    private var item: MotionExample { items[index] }
    private var still: Bool { systemReduced || voiceOver || reduced }
    private var mark: MotionDecision? { reviews.marks[item.id] }

    init(collection: MotionCollection = .essentials, initialIndex: Int = 0, reviews: MotionReviews = MotionReviews()) {
        let initial = collection.items.indices.contains(initialIndex) ? initialIndex : 0
        _collection = State(initialValue: collection)
        _reviews = State(initialValue: reviews)
        _index = State(initialValue: initial)
        _variant = State(initialValue: reviews.initialVariant(for: collection.items[initial]))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 0) {
                    title
                    switch item {
                    case .reference(let entry):
                        reference(entry)
                    case .component(let entry):
                        interactive(entry)
                    default:
                        MotionPlayer(item: item, variant: variant, transport: transport, speed: speed,
                                     looping: looping, reduced: still)
                        playback
                        if item.hasVariants { variants }
                        options
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .id(item.id)
            .overlay(alignment: .bottom) {
                MeminaStudioNoticeHost(model: notices)
                    .environment(\.meminaPieceReduceMotion, still)
            }
            footer
        }
        .background(MeminaT3.background.ignoresSafeArea())
        .foregroundStyle(MeminaT3.text)
        .tint(MeminaT3.link)
        .sheet(item: $panel) { panel in
            switch panel {
            case .catalogue:
                MotionIndex(selectedID: item.id, reviews: reviews, collection: collection) { list, position in
                    collection = list
                    select(position)
                }
            case .review:
                MotionReviewForm(item: item, title: collection.title(for: item), variant: variant, previous: mark) { decision in
                    reviews.save(decision, for: item.id)
                    variant = reviews.initialVariant(for: item)
                    self.panel = nil
                }
                .presentationDetents([.medium, .large])
            }
        }
        .fullScreenCover(isPresented: $live) {
            MotionLivePreview(tab: item.contextTab, reduced: still)
        }
        .onChange(of: phase) { _, value in
            if value != .active { transport.pause(duration: item.duration, speed: speed) }
        }
        .onChange(of: still) { _, _ in
            if still { looping = false }
            transport.reset()
            if case .study(let study) = item, study == .arrival || study == .rows {
                transport.seek(item.duration)
            }
        }
    }

    private var header: some View {
        HStack {
            Text(verbatim: "Анимации").meminaText(.screenTitle)
            Spacer()
            Button {
                pause()
                panel = .catalogue
            } label: {
                Label {
                    Text(verbatim: "Каталог")
                } icon: { T3LoginIcon(name: "layout-grid", size: 16) }
                .labelStyle(.titleAndIcon)
                .meminaText(.navigation)
                .padding(.horizontal, 13).frame(minHeight: 38)
                .meminaPanel(radius: MeminaMobileCorners.control)
                .frame(minHeight: 44)
            }.accessibilityIdentifier("motion-catalogue")
        }.padding(.horizontal, 20).padding(.vertical, 6)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                T3LoginIcon(name: item.group.icon, size: 15)
                Text(verbatim: item.group.rawValue)
                Spacer()
                Text(verbatim: "\(index + 1) / \(items.count)").monospacedDigit().foregroundStyle(MeminaT3.muted)
            }
            .meminaText(.navigation).foregroundStyle(MeminaT3.link)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: collection.title(for: item)).meminaText(.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if case .study = item {
                    Button {
                        pause()
                        live = true
                    } label: {
                        HStack(spacing: 3) {
                            Text(verbatim: item.contextTab.title).meminaText(.navigation)
                            T3LoginIcon(name: "arrow-up-right", size: 15)
                        }.frame(minHeight: 44).foregroundStyle(MeminaT3.link)
                    }
                    .accessibilityLabel("Открыть исходный экран \(item.contextTab.title)")
                    .accessibilityIdentifier("motion-live")
                }
            }
        }.padding(.horizontal, 4).padding(.top, 14)
    }

    @ViewBuilder private func interactive(_ entry: MeminaLibraryEntry) -> some View {
        HStack {
            MotionIconButton("rotate-cw", "Сбросить пример") { notices.dismiss(); reset += 1 }
            Text(verbatim: "Интерактивный").motionCaption()
            Spacer()
            reduction
        }.padding(.bottom, 12)
        Group {
            switch entry.kind {
            case .study:
                if let study = MeminaComponentStudio.Study(rawValue: entry.key) {
                    MeminaComponentStudio.example(study)
                }
            case .reference:
                if let number = Int(entry.key) { MeminaSelectedComponentLibrary.study(number) }
            case .piece:
                if let piece = MeminaPiecesLibrary.Piece(rawValue: entry.key) { MeminaPieceDemo(piece: piece) }
            case .button:
                MeminaButtonGallery(initialFamily: MeminaButtonGallery.Family(rawValue: entry.key)) { family in
                    if let target = items.firstIndex(where: { $0.id == "library-button-" + family.rawValue }) {
                        select(target)
                    }
                }
            }
        }
        .id(reset)
        .environment(notices)
        .environment(\.meminaPieceReduceMotion, still)
        .environment(\.meminaStudioActive, true)
        .buttonStyle(MeminaButtonFeedbackStyle()).font(MeminaPieceFont.body)
        .foregroundStyle(MeminaPieceTheme.text).tint(MeminaButtonAccent.memina.tint)
    }

    @ViewBuilder private func reference(_ entry: MDSCatalogue.Entry) -> some View {
        Text(verbatim: "Пример из прежней библиотеки. Нажимай на элементы, чтобы проверить отклик.")
            .motionCaption().frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        HStack {
            MotionIconButton("rotate-cw", "Сбросить пример") { reset += 1 }
            MotionPill(title: slowReference ? "0,25×" : "1×", selected: slowReference) { slowReference.toggle() }
            Spacer()
            reduction
        }
        MDSPresentationHost { MDSMotionExamples(id: entry.id).frame(maxWidth: .infinity, minHeight: 340) }
            .modifier(MDSScope(reduced: still, slow: slowReference))
            .environment(\.meminaPieceReduceMotion, still)
            .id(reset)
            .padding(.vertical, 12)
    }

    private var playback: some View {
        HStack(spacing: 4) {
            MotionIconButton("undo-2", "В начало") { transport.reset() }
            MotionIconButton("rotate-cw", "Повторить") { transport.replay() }
            Spacer(minLength: 0)
            Button {
                if transport.playing { pause() } else { transport.play(duration: item.duration) }
            } label: {
                T3LoginIcon(name: transport.playing ? "pause" : "play", size: 21)
                    .foregroundStyle(Color.white).frame(width: 50, height: 50)
                    .background(MeminaT3.primary, in: .circle)
            }
            .accessibilityLabel(transport.playing ? "Пауза" : "Воспроизвести")
            .accessibilityIdentifier("motion-play")
            Spacer(minLength: 0)
            Button {
                let resume = transport.playing
                pause()
                speed = speed == 1 ? 0.5 : speed == 0.5 ? 0.25 : 1
                if resume { transport.play(duration: item.duration) }
            } label: {
                Text(verbatim: speed == 1 ? "1×" : speed == 0.5 ? "0,5×" : "0,25×")
                    .meminaText(.label)
                    .foregroundStyle(speed == 1 ? MeminaT3.text : MeminaT3.link)
                    .frame(minWidth: 48, minHeight: 44)
            }.accessibilityIdentifier("motion-speed")
            Button {
                looping.toggle()
                if looping && !transport.playing { transport.replay() }
            } label: {
                Text(verbatim: "∞").font(.system(size: 28, weight: .medium))
                    .foregroundStyle(looping ? MeminaT3.link : MeminaT3.muted)
                    .frame(width: 44, height: 44)
                    .background(looping ? MeminaT3.primary.opacity(0.18) : .clear, in: .circle)
            }.accessibilityLabel("Цикл").accessibilityAddTraits(looping ? .isSelected : [])
                .disabled(still).opacity(still ? 0.35 : 1).accessibilityIdentifier("motion-loop")
        }.padding(.bottom, 16)
    }

    private var variants: some View {
        HStack(spacing: 0) {
            ForEach(MotionVariant.allCases, id: \.self) { option in
                Button {
                    variant = option
                    transport.replay()
                } label: {
                    Text(verbatim: option.title)
                        .meminaText(.navigation)
                        .foregroundStyle(option == variant ? MeminaT3.text : MeminaT3.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(option == variant ? MeminaT3.raised : .clear, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("motion-variant-" + option.rawValue)
                .accessibilityAddTraits(option == variant ? .isSelected : [])
            }
        }.padding(6).meminaPanel()
    }

    private var options: some View {
        HStack {
            Text(verbatim: item.group == .mi ? "Клип Mi" : "Макет")
                .motionCaption()
            Spacer()
            reduction
        }.padding(.horizontal, 4).padding(.top, 6)
    }

    private var reduction: some View {
        Button { reduced.toggle() } label: {
            HStack(spacing: 8) {
                Text(verbatim: "Reduce Motion").meminaText(.navigation)
                Capsule().fill(still ? MeminaT3.primary : MeminaT3.raised)
                    .frame(width: 36, height: 22)
                    .overlay(alignment: still ? .trailing : .leading) {
                        Circle().fill(still ? .white : MeminaT3.muted).padding(3)
                    }
            }.frame(minHeight: 44).contentShape(.rect)
        }.accessibilityValue(still ? "Включено" : "Выключено")
            .accessibilityIdentifier("motion-reduce").disabled(systemReduced || voiceOver)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            MotionIconButton("chevron-left", "Предыдущий пример") { select(index - 1) }
                .disabled(index == 0).opacity(index == 0 ? 0.28 : 1)
            Button {
                pause()
                panel = .review
            } label: {
                HStack(spacing: 7) {
                    T3LoginIcon(name: mark == nil ? "circle" : mark?.status == .accepted ? "check" : "pencil", size: 16)
                    Text(verbatim: reviewLabel).meminaText(.navigation)
                }.foregroundStyle(mark == nil ? MeminaT3.text : mark?.status == .accepted ? MeminaT3.success : MeminaT3.warning)
                    .frame(maxWidth: .infinity, minHeight: 46).meminaPanel(radius: 12)
            }.accessibilityIdentifier("motion-review")
            MotionIconButton("chevron-right", "Следующий пример") { select(index + 1) }
                .disabled(index == items.count - 1).opacity(index == items.count - 1 ? 0.28 : 1)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
        .overlay(alignment: .top) { Divider() }
    }

    private var reviewLabel: String {
        guard let mark else { return "Оценить" }
        let status = mark.status == .accepted ? "Принято" : "Доработать"
        if item.hasVariants { return "\(status) (\(mark.variant.title))" }
        return status
    }
    private func pause() { transport.pause(duration: item.duration, speed: speed) }

    private func select(_ newIndex: Int) {
        guard items.indices.contains(newIndex) else { return }
        notices.dismiss()
        panel = nil
        index = newIndex
        variant = reviews.initialVariant(for: items[newIndex])
        transport.reset()
        looping = false
        if still, case .study(let study) = item, study == .arrival || study == .rows {
            transport.seek(item.duration)
        }
    }
}

struct MotionIconButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    init(_ icon: String, _ label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            T3LoginIcon(name: icon, size: 20).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }.accessibilityLabel(Text(verbatim: label)).accessibilityIdentifier("motion-" + icon)
    }
}

struct MotionPill: View {
    let title: String
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(verbatim: title).meminaText(.navigation)
                .foregroundStyle(selected ? .white : MeminaT3.muted)
                .padding(.horizontal, 10).frame(minHeight: 35)
                .background(selected ? MeminaT3.primary : MeminaT3.surface, in: .rect(cornerRadius: 12))
                .frame(minHeight: 44)
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    func motionCaption() -> some View {
        meminaText(.secondary).foregroundStyle(MeminaT3.muted)
    }
}

/// A fresh synthetic library per visit, without running any external integration fixtures.
private struct MotionLivePreview: View {
    var tab: AppTab
    var reduced: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var session: AppSession?
    private let options = MeminaLaunchOptions(arguments: ["-memina-home-fixture", "-memina-home-notice-cards", "0"])
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    HStack(spacing: 5) {
                        T3LoginIcon(name: "chevron-left", size: 16)
                        Text(verbatim: "Анимации")
                    }.frame(minHeight: 44)
                }.accessibilityIdentifier("motion-close-live")
                Spacer()
                Text(verbatim: "Исходный экран").motionCaption()
                MotionIconButton("rotate-cw", "Сбросить экран") { load() }
            }.padding(.leading, 16).padding(.trailing, 6)
            if let session {
                MeminaNavigationCanvas(session: session, stage: stage).id(ObjectIdentifier(session))
                    .environment(\.meminaLaunchOptions, options)
                    .environment(\.meminaPieceReduceMotion, reduced)
            } else { Color.clear }
        }.background(MeminaT3.background).onAppear { if session == nil { load() } }
    }
    private var stage: MeminaCanvasStage {
        var stage = MeminaCanvasStage()
        stage.initialTab = tab
        stage.reducedMotion = reduced
        return stage
    }
    private func load() {
        let canvas = AppSession.canvas(emptyTalks: true, options: options)
        MeminaHomeDashboardFixtures.apply(to: canvas, options: options)
        session = canvas
    }
}
#endif
