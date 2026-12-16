import SwiftUI

struct MeminaChatIconButton: View {
    let icon: String
    let bold: Bool
    let label: LocalizedStringResource
    let identifier: String
    var action: () -> Void
    init(_ icon: String, bold: Bool = false, label: LocalizedStringResource, identifier: String, action: @escaping () -> Void) {
        self.icon = icon; self.bold = bold; self.label = label; self.identifier = identifier; self.action = action
    }
    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(T3LoginTheme.muted)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityHidden(true)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel(Text(memina: label))
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var glyph: some View {
        let size: CGFloat = 20
        switch (bold, icon) {
        case (true, "xmark"):
            MeminaCloseGlyph(size: size)
        case (true, "menu-2"), (true, "plus"), (true, "chevron.left"):
            // Keep the 24-unit T3 paths and match the heavier stroke of MeminaCloseGlyph.
            let unit = size / 24
            Path { path in
                if icon == "menu-2" {
                    for y in [5, 12, 19] {
                        path.move(to: CGPoint(x: 4 * unit, y: CGFloat(y) * unit))
                        path.addLine(to: CGPoint(x: 20 * unit, y: CGFloat(y) * unit))
                    }
                } else if icon == "chevron.left" {
                    path.move(to: CGPoint(x: 15 * unit, y: 18 * unit))
                    path.addLine(to: CGPoint(x: 9 * unit, y: 12 * unit))
                    path.addLine(to: CGPoint(x: 15 * unit, y: 6 * unit))
                } else {
                    path.move(to: CGPoint(x: 5 * unit, y: 12 * unit))
                    path.addLine(to: CGPoint(x: 19 * unit, y: 12 * unit))
                    path.move(to: CGPoint(x: 12 * unit, y: 5 * unit))
                    path.addLine(to: CGPoint(x: 12 * unit, y: 19 * unit))
                }
            }
            .stroke(style: StrokeStyle(lineWidth: 2.25 * unit, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
        default:
            T3ChatIcon(icon, size: size, scales: false)
        }
    }
}

struct MeminaMiVoiceMeter: View {
    var level: Double
    var active: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<16, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(active && Double(index) / 16 < level ? T3LoginTheme.primary : T3LoginTheme.control)
                    .frame(width: 3, height: 4 + CGFloat(index % 4) * 2)
            }
        }
        .frame(height: 12).accessibilityHidden(true)
    }
}

struct MeminaChatSuggestionRow: View {
    let question: String
    let identifier: String
    let showsDivider: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    Text(verbatim: question).meminaText(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    T3ChatArrow()
                        .rotationEffect(.degrees(45))
                        .frame(width: 16, height: 16)
                }
                .foregroundStyle(T3LoginTheme.muted)
                .padding(.horizontal, 8).padding(.vertical, 10).frame(minHeight: 46)
                .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityIdentifier(identifier)
            if showsDivider {
                Rectangle().fill(T3LoginTheme.border).frame(height: 0.5).padding(.horizontal, 8)
                    .accessibilityHidden(true)
            }
        }
    }
}

enum MeminaChatReplyLayout {
    static let markSize: CGFloat = 40
    static let markGap: CGFloat = 10
    static let leadInset = markSize + markGap
    static let sourceGap: CGFloat = 4
}

struct MeminaChatSourceRow<Content: View>: View {
    let count: Int
    let identifier: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        let label = Text(verbatim: (count == 1 ? String(memina: "Source") : String(memina: "Sources")) + ":")
            .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 7) {
                label.frame(minHeight: 44)
                content()
            }
            VStack(alignment: .leading, spacing: 0) {
                label
                content()
            }
        }
    }
}

/// The greeting mark settles beside the opening question.
struct MeminaChatWelcome: View {
    enum Phase { case greeting, moving, ready }
    @Binding var phase: Phase
    let height: CGFloat
    let visible: Bool
    let editing: Bool
    let listening: Bool
    let level: Double
    let typing: MiTypingMotion?
    let name: String
    let talk: ProfileTalk?
    let canAsk: Bool
    let open: (ProfileTalk, TalkEvidence?) -> Void
    let ask: (String, UUID?) -> Void

    @Environment(\.meminaPieceReduceMotion) private var reduced
    private let markSize = MeminaChatReplyLayout.markSize
    private let topInset: CGFloat = 36
    private var skip: Bool { reduced || editing || !visible }
    private var greeting: LocalizedStringResource {
        let first = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return first.isEmpty ? .init("Hello", table: "HomePlaceholders")
            : .init("Hello, \(first)", table: "HomePlaceholders")
    }

    var body: some View {
        let large = phase == .greeting && !skip
        let ready = phase == .ready || skip
        let center = height * 0.39
        VStack(alignment: .leading, spacing: 14) {
            if ready {
                introduction
                    .transition(.opacity.combined(with: .offset(y: reduced ? 0 : 7)))
            }
        }
        .padding(.top, topInset)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            GeometryReader { area in
                MeminaMiLiveMark(clip: listening ? .voice : editing ? .focus : phase == .greeting ? .welcome : .idle,
                                 playing: visible && (large || editing), level: level, typing: typing)
                    .frame(width: 132, height: 132)
                    .scaleEffect(large ? 1 : markSize / 132)
                    .position(x: large ? area.size.width / 2 : markSize / 2,
                              y: large ? center : topInset + markSize / 2)
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if large {
                Text(memina: greeting)
                    .meminaText(.screenTitle).foregroundStyle(T3LoginTheme.text)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, center + 84)
                    .accessibilityIdentifier("chat-greeting")
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-mi-welcome")
        .task(id: skip) {
            guard !skip, phase == .greeting else { phase = .ready; return }
            do {
                try await Task.sleep(for: .seconds(MiMarkMotion.welcome.duration))
                withAnimation(.timingCurve(0.35, 0, 0.15, 1, duration: 0.52)) { phase = .moving }
                try await Task.sleep(for: .milliseconds(455))
                withAnimation(.easeOut(duration: 0.23)) { phase = .ready }
            } catch { return }
        }
    }

    /// Only a decision with an exact transcript anchor may appear as a quote.
    static func decision(in talk: ProfileTalk) -> TalkEvidence? {
        MeminaTalkContent(talk: talk).analysis?.events
            .filter { $0.kind == "decision" && $0.conversationStatus == "decided" }
            .flatMap { event in
                if let current = event.currentEvidence, !current.isEmpty { return current }
                return event.evidence
            }
            .first { evidence in
                (1...160).contains(evidence.quote.count) && talk.transcript.contains {
                    $0.id == evidence.segmentID && $0.text == evidence.quote
                }
            }
    }

    private func headline(_ title: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if reduced {
                Text(memina: greeting).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
            }
            title.meminaText(.section).foregroundStyle(T3LoginTheme.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("chat-welcome-title")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: markSize, alignment: .leading)
        .padding(.leading, MeminaChatReplyLayout.leadInset)
    }

    @ViewBuilder private var introduction: some View {
        if let talk {
            let decision = Self.decision(in: talk)
            headline(Text(memina: decision == nil ? .init("Let’s pick up where you left off", table: "Assistant")
                : .init("Want to revisit this decision?", table: "Assistant")))
            VStack(alignment: .leading, spacing: MeminaChatReplyLayout.sourceGap) {
                if let decision {
                    Text(verbatim: "“\(decision.quote)”").meminaText(.body).foregroundStyle(T3LoginTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chat-welcome-quote")
                } else {
                    Text(memina: .init("I can recap your latest talk or help you find the decisions you made.", table: "Assistant"))
                        .meminaText(.body).foregroundStyle(T3LoginTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                sourceRow(talk, decision: decision)
            }
        } else {
            headline(Text("What’s on your mind?"))
            Text(memina: .init("I can help you sort out your priorities or plan a next step.", table: "Assistant"))
                .meminaText(.body).foregroundStyle(T3LoginTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 0) {
            if let talk {
                action(1, String(memina: "Summarize my latest talk"))
                action(2, String(memina: .init("What did we decide?", table: "Assistant")), talkID: talk.id)
            } else {
                action(1, String(memina: .init("Help me plan my day", table: "Assistant")))
                action(2, String(memina: .init("What should I follow up on?", table: "Assistant")))
            }
            action(0, String(memina: "What needs my attention?"), showsDivider: false)
        }
        .padding(.top, 4)
    }

    private func sourceRow(_ talk: ProfileTalk, decision: TalkEvidence?) -> some View {
        let title = talk.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = MeminaChatResource(target: .recording(talk.id, title.isEmpty ? String(memina: "Source talk") : title))
        return MeminaChatSourceRow(count: 1, identifier: "chat-welcome-source-label") {
            Button { open(talk, decision) } label: {
                MeminaChatResourceLabel(resource: source)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel(Text(verbatim: source.title))
            .accessibilityHint(Text(memina: "Open conversation"))
            .accessibilityIdentifier("chat-welcome-source")
        }
    }

    private func action(_ index: Int, _ question: String, talkID: UUID? = nil, showsDivider: Bool = true) -> some View {
        MeminaChatSuggestionRow(question: question, identifier: "chat-suggestion-\(index)", showsDivider: showsDivider) {
            ask(question, talkID)
        }
        .disabled(!canAsk)
    }
}

struct MeminaMiMotionLab: View {
    var onBack: () -> Void
    @State private var clip = MeminaMiClip.thinking
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                MeminaChatIconButton("chevron.left", label: "Back to chat", identifier: "mi-lab-back", action: onBack)
                Text("Memina in motion").meminaText(.section).foregroundStyle(T3LoginTheme.text)
                Spacer(minLength: 0)
                Text("Dev Mode").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
            }.padding(.horizontal, 12).padding(.vertical, 6)
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 24) { player; options; previewNote }
                        .padding(.bottom, 24)
                }
                .accessibilityIdentifier("mi-lab-options")
            } else {
                player
                ScrollView {
                    VStack(spacing: 18) { options; previewNote }
                        .padding(.top, 16).padding(.bottom, 24)
                }
                .accessibilityIdentifier("mi-lab-options")
            }
        }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mi-motion-lab")
    }
    private var player: some View {
        MeminaMiLabPlayer(clip: clip).id(clip)
            .padding(.horizontal, 20)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
    }
    private var options: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 140 : 102), spacing: 8)], spacing: 8) {
            ForEach(MeminaMiClip.allCases) { item in
                Button { clip = item } label: {
                    Text(item.title).meminaText(.segment(selected: clip == item))
                        .foregroundStyle(clip == item ? T3LoginTheme.text : T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(clip == item ? T3LoginTheme.control : T3LoginTheme.surface,
                                    in: .rect(cornerRadius: MeminaMobileCorners.control))
                }
                .buttonStyle(T3HomeControlStyle())
                .accessibilityAddTraits(clip == item ? .isSelected : [])
                .accessibilityIdentifier("mi-lab-clip-\(item.rawValue)")
            }
        }
        .padding(.horizontal, 20).frame(maxWidth: 620).frame(maxWidth: .infinity)
    }
    private var previewNote: some View {
        Text("Preview only\nNo message is sent")
            .meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
    }

}

private struct MeminaMiLabPlayer: View {
    let clip: MeminaMiClip
    @State private var playing = true
    @State private var loop = true
    @State private var reducePreview = false
    @State private var elapsed: TimeInterval = 0
    @State private var startedAt = ProcessInfo.processInfo.systemUptime
    @Environment(\.meminaPieceReduceMotion) private var systemReduced
    @Environment(\.scenePhase) private var phase
    private var reduced: Bool { reducePreview || systemReduced }
    private var running: Bool { playing && phase == .active && !reduced }
    private var lastFrameTime: TimeInterval { Double(clip.frameCount - 1) / clip.framesPerSecond }
    private var stopDeadline: TimeInterval? { running && !loop ? startedAt + max(0, clip.duration - elapsed) : nil }
    private func currentTime(_ now: TimeInterval) -> TimeInterval {
        elapsed + (running ? max(0, now - startedAt) : 0)
    }
    var body: some View {
        VStack(spacing: 14) {
            TimelineView(.animation(minimumInterval: 1 / clip.framesPerSecond, paused: !running)) { _ in
                let time = currentTime(ProcessInfo.processInfo.systemUptime)
                let position = loop ? time.truncatingRemainder(dividingBy: clip.duration) : min(time, clip.duration)
                VStack(spacing: 8) {
                    MeminaMiSprite(clip: clip, width: clip.size.width * 2, playing: false, loops: loop, seekTime: time)
                        .environment(\.meminaPieceReduceMotion, reduced)
                        .frame(maxWidth: .infinity).frame(height: 168)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Memina \(clip.title)")
                        .accessibilityValue(reduced ? "Still frame" : playing ? "Playing" : "Paused")
                        .accessibilityIdentifier("mi-lab-stage")
                    HStack {
                        Text(clip.title).meminaText(.section)
                        Spacer()
                        Text(String(format: "%.1f / %.1f s", position, clip.duration)).meminaText(.caption).monospacedDigit()
                            .foregroundStyle(T3LoginTheme.muted).accessibilityHidden(true)
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T3LoginTheme.control).frame(height: 3)
                            Capsule().fill(T3LoginTheme.primary).frame(width: max(3, geometry.size.width * position / clip.duration), height: 3)
                            Circle().fill(T3LoginTheme.text).frame(width: 12, height: 12)
                                .offset(x: max(0, min(geometry.size.width - 12, geometry.size.width * position / clip.duration - 6)))
                        }
                        .frame(height: 44).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            playing = false
                            elapsed = max(0, min(lastFrameTime, value.location.x / geometry.size.width * clip.duration))
                        })
                    }.frame(height: 44)
                        .accessibilityElement(children: .ignore).accessibilityLabel("Animation position")
                        .accessibilityValue(String(format: "%.1f seconds", position))
                        .accessibilityAdjustableAction { direction in
                            playing = false
                            elapsed = max(0, min(lastFrameTime, position + (direction == .increment ? 0.25 : -0.25)))
                        }.accessibilityIdentifier("mi-lab-scrubber")
                }
            }
            HStack(spacing: 10) {
                control(playing ? String(memina: "Pause") : String(memina: "Play"), icon: playing ? "player-pause" : "player-play", id: "mi-lab-play") {
                    if playing { elapsed = currentTime(ProcessInfo.processInfo.systemUptime) }
                    if !playing, !loop, elapsed >= lastFrameTime { elapsed = 0 }
                    startedAt = ProcessInfo.processInfo.systemUptime; playing.toggle()
                }
                control(String(memina: "Replay"), icon: "arrow.clockwise", id: "mi-lab-replay") {
                    elapsed = 0; startedAt = ProcessInfo.processInfo.systemUptime; playing = true
                }
            }
            MeminaMiLabToggle(title: String(memina: "Loop"), value: $loop, id: "mi-lab-loop")
            MeminaMiLabToggle(title: String(memina: "Reduced motion"), value: $reducePreview, id: "mi-lab-reduce")
            if systemReduced {
                Text("Reduce Motion is on in iPhone Settings")
                    .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .task(id: stopDeadline) {
            guard let deadline = stopDeadline else { return }
            do { try await Task.sleep(for: .seconds(max(0, deadline - ProcessInfo.processInfo.systemUptime))) }
            catch { return }
            elapsed = lastFrameTime; playing = false
        }
        .onChange(of: loop) { _, _ in
            elapsed = currentTime(ProcessInfo.processInfo.systemUptime).truncatingRemainder(dividingBy: clip.duration)
            startedAt = ProcessInfo.processInfo.systemUptime
        }
        .onChange(of: phase) { old, new in
            if old == .active, new != .active, playing && !reduced { elapsed += max(0, ProcessInfo.processInfo.systemUptime - startedAt) }
            startedAt = ProcessInfo.processInfo.systemUptime
        }
                .onChange(of: reduced) { _, next in
            let time = ProcessInfo.processInfo.systemUptime
            if next, playing, phase == .active { elapsed += max(0, time - startedAt) }
            startedAt = time
        }
    }
    private func control(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                T3ChatIcon(icon, size: 18, scales: false)
                Text(title)
            }
        }.buttonStyle(T3LoginButtonStyle(variant: .outline)).accessibilityIdentifier(id)
    }
}
