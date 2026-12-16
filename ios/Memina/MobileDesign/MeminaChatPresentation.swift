import SwiftUI

/// Presentation only. The verified response is already saved in full by MeminaChatModel.
enum MeminaChatReveal {
    static func steps(for text: String) -> [Int] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }
        var ends = characters.indices.filter { characters[$0].isWhitespace }.map { $0 + 1 }
        if ends.last != characters.count { ends.append(characters.count) }
        let stride = max(1, Int(ceil(Double(ends.count) / 72)))
        return ends.enumerated().compactMap { index, end in
            index % stride == 0 || end == characters.count ? end : nil
        }
    }
}

struct MeminaChatReplyText: View {
    let text: String
    var resources: [MeminaChatResource] = []
    var openResource: (MeminaChatResource) -> Void = { _ in }
    let reveals: Bool
    /// The reply is still arriving from GPT: new words come in as glyphs and settle a moment later.
    var streaming = false
    var onFinish: () -> Void
    /// While this reply is read aloud, the heard part settles and a short glyph front leads it.
    var speech: MeminaAgentSpeechPlayback?
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    @State private var revealedCount = 0
    /// How many of the newest characters are still scrambled glyphs: the reply writes itself out
    /// of the Home glyph field and each word settles a moment after it appears.
    @State private var front = 0
    private static let frontWidth = 18
    /// Parsed once, not on every reveal step; parsed again only when the text or its links change.
    @State private var reply: MeminaChatRichReply
    @ScaledMetric(relativeTo: .body) private var wordSpace: CGFloat = 4.5
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = MeminaTextRole.body.size
    @ScaledMetric(relativeTo: .headline) private var headingSize: CGFloat = MeminaTextRole.section.size

    init(text: String, resources: [MeminaChatResource] = [], openResource: @escaping (MeminaChatResource) -> Void = { _ in },
         reveals: Bool, streaming: Bool = false, speech: MeminaAgentSpeechPlayback? = nil, onFinish: @escaping () -> Void) {
        self.text = text; self.resources = resources; self.openResource = openResource
        self.reveals = reveals; self.streaming = streaming; self.speech = speech; self.onFinish = onFinish
        _reply = State(initialValue: MeminaChatRichReply(text: text, resources: resources, continues: streaming))
    }

    /// Where reading aloud stands: characters heard and the width of the front.
    private struct Reading { let heard: Double; let front: Int; let tick: Int }

    private var parseKey: [String] { [text, streaming ? "streaming" : ""] + resources.map(\.key) }
    private var writing: Bool { reveals && revealedCount < reply.plainText.count }
    private var visibleText: String { reveals ? String(reply.plainText.prefix(revealedCount)) : reply.plainText }
    /// Characters before this index have settled.
    private var settled: Int { revealedCount - front }
    private func scrambledTail(end: Int, length: Int) -> Int { min(length, max(0, end - settled)) }
    /// `from` is where this text starts in the reply, for reading aloud.
    private func glyphs(end: Int, length: Int, from: Int, reading: Reading?) -> MeminaChatGlyphs {
        let decode = MeminaGlyphDecodeRenderer(tail: front == 0 ? 0 : scrambledTail(end: end, length: length), tick: revealedCount &+ front)
        guard let reading, front == 0 else { return MeminaChatGlyphs(decode: decode) }
        let start = Double(from)
        let span = max(1, Double(end) - start)
        // Only the text being spoken carries the front; text ahead waits dimmed.
        let speaking = reading.heard >= start && reading.heard < Double(end)
        return MeminaChatGlyphs(decode: decode, reading: MeminaGlyphReadingRenderer(
            reached: min(1, max(0, (reading.heard - start) / span)), front: speaking ? reading.front : 0, tick: reading.tick))
    }

    var body: some View {
        Group {
            if let speech, speech.isActive {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: speech.phase != .speaking)) { tick in
                    blocks(reading: speech.heardFraction().map {
                        Reading(heard: $0 * Double(reply.plainText.count),
                                front: speech.phase == .speaking && !reduceMotion ? 6 : 0,
                                tick: Int(tick.date.timeIntervalSinceReferenceDate * 14))
                    })
                }
            } else {
                blocks(reading: nil)
            }
        }
        .onChange(of: parseKey) {
            let before = reply.plainText.count
            reply = MeminaChatRichReply(text: text, resources: resources, continues: streaming)
            guard !reveals else { return }
            revealedCount = reply.plainText.count
            if streaming, !reduceMotion { front = min(Self.frontWidth, front + max(0, revealedCount - before), revealedCount) }
        }
        // Each streamed piece settles about a quarter second after it arrives; the last one once the reply is checked.
        .task(id: streaming ? revealedCount : -1) {
            guard !reveals else { return }
            while front > 0 {
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                front = max(0, front - 2)
            }
        }
        .task(id: reveals) {
            guard reveals else {
                if !streaming { front = 0 }
                revealedCount = reply.plainText.count; onFinish(); return
            }
            front = Self.frontWidth
            do {
                for count in MeminaChatReveal.steps(for: reply.plainText) {
                    try Task.checkCancellation()
                    revealedCount = count
                    try await Task.sleep(for: .milliseconds(45))
                }
                // The last words settle once the whole reply is out.
                while front > 0 {
                    try await Task.sleep(for: .milliseconds(30))
                    front = max(0, front - 3)
                }
                onFinish()
            } catch { front = 0 /* Leaving the view never truncates the saved answer. */ }
        }
    }

    private func blocks(reading: Reading?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(reply.blocks) { block in
                let tokens = block.tokens.filter { !reveals || $0.end <= revealedCount }
                if !tokens.isEmpty {
                    Group {
                    if tokens.contains(where: { $0.resource != nil || $0.timecode != nil }) {
                        MeminaChatTextFlow {
                            ForEach(tokens) { token in
                                if let resource = token.resource {
                                    MeminaChatResourceButton(resource: resource, prefix: "chat-mention", open: openResource)
                                        .chatWordGap(token.hasSpace ? wordSpace : 0)
                                } else if let timecode = token.timecode {
                                    HStack(spacing: 0) {
                                        Text(timecode)
                                            .meminaText(.counter)
                                            .monospacedDigit()
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(T3LoginTheme.control, in: .rect(cornerRadius: MeminaMobileCorners.control))
                                            .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(T3LoginTheme.border) }
                                        Text(String(token.text.dropFirst(timecode.count)))
                                            .font(MDSFont.fixed(bodySize))
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                    .chatWordGap(token.hasSpace ? wordSpace : 0)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(token.text)
                                    .accessibilityIdentifier("chat-timecode-\(block.id)-\(token.id)")
                                } else {
                                    Text(token.text)
                                        .font(block.heading ? MDSFont.fixed(headingSize, weight: .semibold) : MDSFont.fixed(bodySize, weight: token.strong ? .semibold : .regular))
                                        .textRenderer(glyphs(end: token.end, length: token.text.count,
                                                             from: token.end - token.text.count, reading: reading))
                                        .meminaText(block.heading ? .section : .body)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .chatWordGap(token.hasSpace ? wordSpace : 0)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(tokens.map { ($0.hasSpace ? " " : "") + $0.text }.joined())
                    } else {
                        paragraph(tokens, heading: block.heading)
                            .meminaText(block.heading ? .section : .body)
                            .textRenderer(glyphs(end: tokens.last?.end ?? 0, length: .max,
                                                 from: tokens.first.map { $0.end - $0.text.count } ?? 0, reading: reading))
                            // Selection draws text without the renderer, so it waits while the reply is read aloud.
                            .meminaSelectableWhenSettled(front > 0 || reading != nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    }
                    // Reserve the mark's column for the lead only. Subsequent paragraphs use the full width.
                    .frame(minHeight: block.id == 0 ? MeminaChatReplyLayout.markSize : nil, alignment: .leading)
                    .padding(.leading, block.id == 0 ? MeminaChatReplyLayout.leadInset : 0)
                    .padding(.top, block.id == 0 ? 0 : reply.blocks[block.id - 1].heading ? 6 : 10)
                }
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(visibleText)
        .accessibilityValue(writing || streaming ? "Writing" : "")
        .accessibilityIdentifier("chat-answer")
    }

    private func paragraph(_ tokens: [MeminaChatRichReply.Token], heading: Bool) -> Text {
        tokens.reduce(Text("")) { result, token in
            let word = Text((token.hasSpace ? " " : "") + token.text)
                .font(heading ? MDSFont.fixed(headingSize, weight: .semibold) : MDSFont.fixed(bodySize, weight: token.strong ? .semibold : .regular))
            return Text("\(result)\(word)")
        }
    }
}

/// Writing out of the glyph field while the reply arrives, then following the voice while it is read aloud.
private struct MeminaChatGlyphs: TextRenderer {
    var decode: MeminaGlyphDecodeRenderer
    var reading: MeminaGlyphReadingRenderer?
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if let reading { reading.draw(layout: layout, in: &context) } else { decode.draw(layout: layout, in: &context) }
    }
}

struct MeminaChatSendFlight: Identifiable {
    let id: UUID
    let text: String
    let origin: CGRect
    var destination: CGRect?
    var frame: CGRect { destination ?? origin }
}

struct MeminaChatFlyingMessage: View {
    let flight: MeminaChatSendFlight
    var body: some View {
        Text(flight.text)
            .meminaText(.body).foregroundStyle(T3LoginTheme.text)
            .padding(.horizontal, 16).padding(.vertical, 13)
            .frame(width: flight.frame.width, height: flight.frame.height, alignment: .leading)
            .background(T3LoginTheme.surface, in: .rect(cornerRadius: MeminaMobileCorners.container))
            .clipped()
            .position(x: flight.frame.midX, y: flight.frame.midY)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct MeminaChatReplyAvatar: View {
    var width: CGFloat = 32

    var body: some View {
        MiMarkArt(clip: .idle, progress: 0)
            .frame(width: width, height: width)
            .accessibilityHidden(true)
    }
}

struct MeminaChatReplyHeading: View {
    enum Phase: Equatable { case waiting, answer, other }
    let phase: Phase
    let startedAt: Date
    let visible: Bool
    var typing: MiTypingMotion?
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var foundSince: Date?

    @ViewBuilder private var heading: some View {
        if phase == .waiting {
            MeminaChatThinking(startedAt: startedAt, playing: visible)
        } else if phase == .answer {
            let size = MeminaChatReplyLayout.markSize
            Group {
                if visible, !reduceMotion, let foundSince {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                        foundAvatar(elapsed: tick.date.timeIntervalSince(foundSince))
                    }
                } else if visible, let typing {
                    MeminaMiLiveMark(clip: .focus, typing: typing)
                } else {
                    MeminaChatReplyAvatar(width: size)
                }
            }
            .frame(width: size, height: size)
            .allowsHitTesting(false)
        } else {
            HStack(spacing: 8) {
                MeminaChatReplyAvatar()
                Text(verbatim: "Mi").meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
            }
            .frame(minHeight: 39)
        }
    }

    var body: some View {
        heading
            .onChange(of: visible && !reduceMotion ? phase : Phase.other, updateNod)
            .onDisappear(perform: clearNod)
            .task(id: foundSince) { await finishNod() }
    }

    private func updateNod(_ previous: Phase, _ current: Phase) {
        // Only a visible wait turning into actual words earns the nod. History opens at rest.
        foundSince = previous == .waiting && current == .answer ? Date.now : nil
    }

    private func clearNod() { foundSince = nil }

    private func finishNod() async {
        guard let start = foundSince else { return }
        let remaining = MiMarkMotion.ready.duration - Date.now.timeIntervalSince(start)
        do { try await Task.sleep(for: .seconds(max(0, remaining))) } catch { return }
        foundSince = nil
    }

    private func foundAvatar(elapsed: TimeInterval) -> some View {
        let phase = min(1, max(0, elapsed / MiMarkMotion.ready.duration))
        // Settle into the standard portrait over the last third of the nod.
        let progress = CGFloat(max(0, (phase - 0.68) / 0.32))
        let blend = progress * progress * (3 - 2 * progress)
        let size = MeminaChatReplyLayout.markSize
        let width = 52 - (52 - size) * blend
        return MiMarkArt(clip: .ready, progress: phase)
            .frame(width: width, height: size)
    }
}

/// Mi thinking, without a halo. After ten seconds a calm line says how long it has
/// been and that the reply keeps loading if the chat is closed.
struct MeminaChatThinking: View {
    let startedAt: Date
    var playing = true
    static let patience: TimeInterval = 10

    static func elapsedLine(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= patience else { return nil }
        // The duration follows the app language, not the iPhone's.
        let elapsed = Duration.seconds(Int(seconds)).formatted(
            .units(allowed: [.minutes, .seconds], width: .wide).locale(MeminaLanguage.shared.locale))
        return String(memina: "Still working on it, \(elapsed)\nThe reply keeps loading if you close the chat")
    }

    var body: some View {
        HStack(spacing: 12) {
            MeminaMiLiveMark(clip: .thinking, playing: playing).frame(width: 52, height: 39)
            VStack(alignment: .leading, spacing: 4) {
                Text("Thinking").meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    if let line = Self.elapsedLine(context.date.timeIntervalSince(startedAt)) {
                        Text(line).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("chat-thinking-elapsed")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mi is thinking")
        .accessibilityIdentifier("chat-thinking")
    }
}

/// Dictated words settle out of the glyph field as recognition hears them: new
/// characters arrive as changing glyphs and settle a moment later with a flash of the accent; a
/// revised word settles again. Drawn over the message field, whose own text is hidden meanwhile;
/// VoiceOver keeps reading the field.
struct MeminaDictationEcho: View {
    let text: String
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var reduceMotion: Bool { appReduceMotion }
    @State private var settled: Int

    /// Text already in the field when dictation starts stays settled.
    init(text: String) {
        self.text = text
        _settled = State(initialValue: text.count)
    }

    var body: some View {
        let unsettled = reduceMotion ? 0 : max(0, text.count - settled)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: unsettled == 0)) { tick in
            Text(text).textRenderer(MeminaGlyphDecodeRenderer(tail: unsettled,
                                                               tick: Int(tick.date.timeIntervalSinceReferenceDate * 14)))
        }
        .onChange(of: text) { old, new in
            settled = min(settled, zip(old, new).prefix { $0 == $1 }.count)
        }
        .task(id: text) {
            while settled < text.count {
                do { try await Task.sleep(for: .milliseconds(28)) } catch { return }
                settled = min(text.count, settled + 1)
            }
        }
        .accessibilityHidden(true)
    }
}
