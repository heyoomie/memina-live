import SwiftUI

// Glyph moments chosen from the third round of placements: 30, 32, 33, 35,
// 36, 38, 41, 42, 43 and 46. Each keeps the grammar of the earlier ones: changing glyphs are
// sound or work, settling with an accent flash is a result arriving, falling apart is leaving.

/// Hold to delete takes the words with it (placement 42): while the finger holds, the letters of
/// what is about to go fall out in their own random order, letting go before the end makes them
/// fall back up into place, and a finished hold leaves them gone. The hold control feeds it.
@Observable final class MeminaHoldCrumble {
    static let settle = 0.45
    private(set) var started: TimeInterval?
    private(set) var duration: TimeInterval = 1.2
    private(set) var released: (amount: Double, at: TimeInterval)?
    private(set) var done = false

    var moving: Bool { started != nil || released != nil }

    func begin(at time: TimeInterval, duration: TimeInterval) {
        started = time; self.duration = max(0.3, duration); released = nil; done = false
    }

    /// The hold ended early, or the deletion failed after it: the letters come back.
    func release(at time: TimeInterval) {
        let amount = self.amount(at: time)
        started = nil; done = false
        guard amount > 0 else { released = nil; return }
        let mark = (amount, time)
        released = mark
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.settle + 0.05))
            if let self, self.released?.at == mark.1 { self.released = nil }
        }
    }

    func commit() {
        started = nil; released = nil; done = true
    }

    func amount(at time: TimeInterval) -> Double {
        if done { return 1 }
        if let started { return min(1, max(0, (time - started) / duration)) }
        if let released {
            let t = min(1, max(0, (time - released.at) / Self.settle))
            return released.amount * (1 - t) * (1 - t)
        }
        return 0
    }
}

private struct MeminaHoldCrumbleModifier: ViewModifier {
    let crumble: MeminaHoldCrumble
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !crumble.moving)) { _ in
            let amount = reduceMotion ? 0 : crumble.amount(at: ProcessInfo.processInfo.systemUptime)
            content.textRenderer(MeminaGlyphDecodeRenderer(crumble: amount))
        }
    }
}

extension View {
    /// Every text inside falls apart with the hold that `crumble` follows.
    func meminaHoldCrumble(_ crumble: MeminaHoldCrumble) -> some View {
        modifier(MeminaHoldCrumbleModifier(crumble: crumble))
    }
}

/// An Undo window running out (placement 41): the message melts from its end towards its start as
/// the seconds pass, the glyph at the edge keeps changing, and what has melted stays faint and
/// readable. The Undo action itself stays whole. Layout is always the real text's.
struct MeminaGlyphMeltRenderer: TextRenderer {
    /// Share of the window left, 0...1.
    var left = 1.0
    var tick = 0

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard left < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty else { return }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        let kept = max(0, left) * Double(total)
        var faint = context
        faint.opacity = 0.24
        for index in slices.indices {
            let place = Double(index)
            if place < kept - 1 {
                context.draw(slices[index])
            } else if place < kept {
                // The melting edge: a changing letter of the same text, half lit.
                let other = MeminaGlyphField.hash(index &+ salt, tick) % total
                guard rects[index].width > 1, rects[other].width > 1 else { faint.draw(slices[index]); continue }
                var edge = context
                edge.opacity = 0.75
                edge.translateBy(x: rects[index].midX - rects[other].midX, y: rects[index].maxY - rects[other].maxY)
                edge.draw(slices[other])
            } else {
                faint.draw(slices[index])
            }
        }
    }
}

extension View {
    /// The text inside melts with an Undo window: `left` is the share of it still to run.
    func meminaGlyphMelt(left: Double, at date: Date, reduceMotion: Bool) -> some View {
        textRenderer(MeminaGlyphMeltRenderer(left: reduceMotion ? 1 : left, tick: Int(date.timeIntervalSinceReferenceDate * 12)))
    }
}

private nonisolated struct MeminaGlyphOuterSettleKey: EnvironmentKey {
    static let defaultValue = 1.0
}

extension EnvironmentValues {
    /// How far a surrounding list has settled after a search or a Load more, 0...1. Texts with a
    /// glyph renderer of their own read it, so they settle with the list.
    nonisolated var meminaGlyphOuterSettle: Double {
        get { self[MeminaGlyphOuterSettleKey.self] }
        set { self[MeminaGlyphOuterSettleKey.self] = newValue }
    }
}

/// Text that settles out of changing glyphs as `progress` goes from 0 to 1; animatable, so a
/// transition or a state change can drive it. Without `drawsText` only texts with a glyph renderer
/// of their own take part, which keeps numeric transitions elsewhere in a card.
private struct MeminaGlyphSettleEffect: ViewModifier, Animatable {
    var progress: Double
    var drawsText = true
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        if drawsText {
            content.textRenderer(MeminaGlyphDecodeRenderer(progress: progress, tick: Int(progress * 14)))
                .environment(\.meminaGlyphOuterSettle, progress)
                .environment(\.meminaGlyphSettling, progress < 1)
        } else {
            content.environment(\.meminaGlyphOuterSettle, progress)
                .environment(\.meminaGlyphSettling, progress < 1)
        }
    }
}

/// A row that has just arrived settles out of dim changing glyphs (placement 33): rows a Load more
/// brings in start as noise of their own length and settle one after another. A row created
/// again later, such as after scrolling, shows as is.
private struct MeminaGlyphArrivalModifier: ViewModifier {
    let delay: Double
    let drawsText: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var progress: Double

    init(arriving: Bool, delay: Double, drawsText: Bool) {
        self.delay = delay
        self.drawsText = drawsText
        _progress = State(initialValue: arriving ? 0 : 1)
    }

    func body(content: Content) -> some View {
        content.modifier(MeminaGlyphSettleEffect(progress: reduceMotion ? 1 : progress, drawsText: drawsText))
            .onAppear {
                guard progress < 1 else { return }
                withAnimation(.linear(duration: 0.55).delay(delay)) { progress = 1 }
            }
    }
}

extension MeminaPageWindow {
    /// The rows the latest Load more brought in, while they are still arriving.
    func arrivalOrder(_ index: Int, at date: Date = .now) -> Int? {
        guard let arrival, date.timeIntervalSince(arrival.at) < 1.2, arrival.range.contains(index) else { return nil }
        return index - arrival.range.lowerBound
    }
}

extension View {
    /// This row settles out of glyphs when it has just arrived; `order` staggers rows from the top.
    /// `drawsText` false for a card whose texts carry glyph renderers of their own.
    func meminaGlyphArrival(_ order: Int?, drawsText: Bool = true) -> some View {
        modifier(MeminaGlyphArrivalModifier(arriving: order != nil, delay: min(0.6, Double(order ?? 0) * 0.08), drawsText: drawsText))
    }
}

/// Search answers in glyphs (placement 32): once typing pauses, the results settle out of changing
/// glyphs, and the matching letters of each result keep the accent while the search stays.
private struct MeminaGlyphSearchModifier: ViewModifier {
    let query: String
    let drawsText: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var settled = ""

    func body(content: Content) -> some View {
        let drawsText = drawsText, still = reduceMotion
        content
            .keyframeAnimator(initialValue: 1.0, trigger: settled) { view, progress in
                view.modifier(MeminaGlyphSettleEffect(progress: still ? 1 : progress, drawsText: drawsText))
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: 0.5)
                }
            }
            .task(id: query) {
                let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard query != settled else { return }
                // Each keystroke does not reshuffle the list, only a pause in typing.
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                settled = query
            }
    }
}

extension View {
    /// The results inside settle out of glyphs whenever the search `query` settles.
    func meminaGlyphSearch(_ query: String, drawsText: Bool = true) -> some View {
        modifier(MeminaGlyphSearchModifier(query: query, drawsText: drawsText))
    }
}

/// The matching letters of a search result in the accent.
enum MeminaSearchHighlight {
    static func text(_ value: String, query: String, color: Color = MeminaAppearance.accent) -> AttributedString {
        var text = AttributedString(value)
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return text }
        for range in MeminaTalkParticipantSearch.highlightedRanges(in: value, query: query) {
            guard let lower = AttributedString.Index(range.lowerBound, within: text),
                  let upper = AttributedString.Index(range.upperBound, within: text) else { continue }
            text[lower..<upper].foregroundColor = color
        }
        return text
    }
}

/// Text that falls apart into glyphs as `amount` goes from 0 to 1 and fades with its last letters.
private struct MeminaGlyphCrumbleOut: ViewModifier, Animatable {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        let fade = min(1, max(0, (amount - 0.6) / 0.4))
        content.textRenderer(MeminaGlyphDecodeRenderer(crumble: amount))
            .opacity(1 - fade)
    }
}

extension AnyTransition {
    /// Leaves by crumbling into glyphs and arrives by falling up out of them (placement 43:
    /// a failure clears away when Retry starts). Opacity only under Reduce Motion.
    static func meminaGlyphCrumble(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity
            : AnyTransition.modifier(active: MeminaGlyphCrumbleOut(amount: 1), identity: MeminaGlyphCrumbleOut(amount: 0))
                .animation(.easeIn(duration: 0.55))
    }
}

/// Marks a word that changed when a text was written again.
struct MeminaGlyphChangedWord: TextAttribute {}

/// A summary written again (placement 35): only the words that changed settle out of glyphs and
/// keep the accent for a moment; the rest of the text never moves. `value` runs 0...1 for the
/// settling, then 1...2 while the new words keep the accent. With `everything` the whole text
/// settles instead, for a summary arriving for the first time.
struct MeminaGlyphChangeRenderer: TextRenderer {
    var value = 2.0
    var tick = 0
    var everything = false

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if everything {
            MeminaGlyphDecodeRenderer(progress: min(1, value), tick: tick).draw(layout: layout, in: &context)
            return
        }
        guard value < 2 else {
            for line in layout { context.draw(line) }
            return
        }
        var lit = context
        lit.addFilter(.colorMultiply(MeminaAppearance.accent))
        for line in layout {
            for run in line {
                guard run[MeminaGlyphChangedWord.self] != nil else { context.draw(run); continue }
                let slices = run.map { $0 }
                let rects = slices.map { $0.typographicBounds.rect }
                let salt = Int((rects.first?.minX ?? 0) * 7 + (rects.first?.minY ?? 0) * 31)
                for index in slices.indices {
                    let seed = MeminaGlyphField.hash(index, salt)
                    let settlesAt = 0.75 * Double(seed % 1000) / 1000
                    if value >= settlesAt + 0.25 {
                        lit.draw(slices[index])
                        continue
                    }
                    let other = MeminaGlyphField.hash(index &+ salt, tick) % slices.count
                    guard rects[index].width > 1, rects[other].width > 1 else { continue }
                    var layer = context
                    layer.opacity = 0.35 + 0.35 * Double(seed % 97) / 96
                    layer.translateBy(x: rects[index].midX - rects[other].midX, y: rects[index].maxY - rects[other].maxY)
                    layer.draw(slices[other])
                }
            }
        }
    }
}

/// Which words of a text written again are new, by paragraph and word position: the longest
/// common run of words stays, everything else changed.
enum MeminaWordChanges {
    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func changed(from old: [String], to paragraphs: [[String]]) -> [Set<Int>] {
        let new = paragraphs.flatMap { $0 }
        let m = old.count, n = new.count
        guard m > 0, n > 0, m * n <= 400_000 else { return paragraphs.map { Set($0.indices) } }
        var table = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                table[i][j] = old[i] == new[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = Set<Int>()
        var i = 0, j = 0
        while i < m && j < n {
            if old[i] == new[j] { kept.insert(j); i += 1; j += 1 }
            else if table[i + 1][j] >= table[i][j + 1] { i += 1 }
            else { j += 1 }
        }
        var result: [Set<Int>] = []
        var start = 0
        for paragraph in paragraphs {
            result.append(Set(paragraph.indices.filter { !kept.contains(start + $0) }))
            start += paragraph.count
        }
        return result
    }

    /// The text with its changed words marked, spacing kept exactly.
    static func marked(_ text: String, changed: Set<Int>) -> Text {
        guard !changed.isEmpty else { return Text(text) }
        var result = Text(verbatim: "")
        var word = 0
        var rest = Substring(text)
        while !rest.isEmpty {
            let space = rest.prefix { $0.isWhitespace }
            if !space.isEmpty {
                result = Text("\(result)\(Text(verbatim: String(space)))")
                rest = rest.dropFirst(space.count)
                continue
            }
            let piece = rest.prefix { !$0.isWhitespace }
            let part = Text(verbatim: String(piece))
            result = changed.contains(word) ? Text("\(result)\(part.customAttribute(MeminaGlyphChangedWord()))") : Text("\(result)\(part)")
            word += 1
            rest = rest.dropFirst(piece.count)
        }
        return result
    }
}

/// A chat's title in the history (placement 36): while memina is still answering it works in
/// glyphs, and when the answer is done it settles out of them. The title is the chat's first question.
struct MeminaChatTitle: View {
    let title: String
    let replying: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.bandIsVisible) private var isVisible
    @State private var settle = 1.0

    var body: some View {
        let working = replying && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 14, paused: !working || !isVisible)) { tick in
            Text(title).modifier(MeminaChatTitleEffect(settle: settle, working: working,
                                                       tick: Int(tick.date.timeIntervalSinceReferenceDate * 14)))
        }
        .onChange(of: replying) { old, new in
            guard old, !new, !reduceMotion else { return }
            settle = 0
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(.linear(duration: 0.6)) { settle = 1 }
            }
        }
    }
}

private struct MeminaChatTitleEffect: ViewModifier, Animatable {
    var settle: Double
    let working: Bool
    let tick: Int
    var animatableData: Double {
        get { settle }
        set { settle = newValue }
    }

    func body(content: Content) -> some View {
        if working {
            content.textRenderer(MeminaGlyphReadingRenderer(reached: 0.45, front: 3, tick: tick, waiting: 0.6))
        } else {
            content.textRenderer(MeminaGlyphDecodeRenderer(progress: settle, tick: Int(settle * 16)))
        }
    }
}

private struct MeminaGlyphSettleModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let duration: Double
    let drawsText: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion, drawsText = drawsText, duration = duration
        content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, progress in
            view.modifier(MeminaGlyphSettleEffect(progress: still ? 1 : progress, drawsText: drawsText))
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(1.0, duration: duration)
            }
        }
    }
}

extension View {
    /// Everything inside settles out of glyphs when `trigger` changes, texts with glyph renderers
    /// of their own included: a person receiving a voice (placement 38).
    func meminaGlyphSettle<Trigger: Equatable>(trigger: Trigger, duration: Double = 0.8, drawsText: Bool = true) -> some View {
        modifier(MeminaGlyphSettleModifier(trigger: trigger, duration: duration, drawsText: drawsText))
    }
}

/// Glyphs flowing across a control while it moves something from one place to another
/// (placement 46: the conversations flowing into the export file). Runs only while `active`.
struct MeminaGlyphTrickle: View {
    var active: Bool
    var from = UnitPoint(x: 0.9, y: 0.5)
    var to = UnitPoint(x: 0.06, y: 0.5)
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        if active && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 40)) { timeline in
                Canvas { context, size in
                    let faces = MeminaGlyphField.faces
                    let lit = MeminaGlyphFaces.shared.images(faces, color: MeminaAppearance.accent.resolve(in: context.environment),
                                                             scale: context.environment.displayScale).map { context.resolve($0) }
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let start = CGPoint(x: from.x * size.width, y: from.y * size.height)
                    let end = CGPoint(x: to.x * size.width, y: to.y * size.height)
                    for particle in 0..<18 {
                        let seed = MeminaGlyphField.hash(particle, 41)
                        let period = 0.9 + Double(seed % 50) / 100
                        let phase = (time / period + Double(seed % 1000) / 1000).truncatingRemainder(dividingBy: 1)
                        let eased = phase * phase * (3 - 2 * phase)
                        let lane = (Double(seed % 41) / 40 - 0.5) * size.height * 0.5 * sin(.pi * eased)
                        let point = CGPoint(x: start.x + (end.x - start.x) * eased,
                                            y: start.y + (end.y - start.y) * eased + lane - sin(.pi * eased) * 5)
                        let face = (seed + Int(time * 14)) % faces.count
                        context.opacity = sin(.pi * phase) * (0.45 + 0.45 * Double(seed % 97) / 96)
                        context.draw(lit[face], at: point)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Speech the server could not hear clearly (placement 30): it recovered these words from a pause
/// in the main transcript and asks for a check. The words stay readable while a few of their
/// glyphs keep turning into others, the way the field shows sound that is not words yet.
struct MeminaGlyphNoiseRenderer: TextRenderer {
    var tick = 0
    /// Share of glyphs changing at any moment.
    var share = 0.14

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty, share > 0 else {
            for line in layout { context.draw(line) }
            return
        }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        for index in slices.indices {
            let seed = MeminaGlyphField.hash(index, salt)
            // Each glyph keeps its own slow rhythm, so the noise moves through the words.
            let roll = MeminaGlyphField.hash(index &+ salt, tick / 2 &+ seed % 5) % 1000
            guard Double(roll) / 1000 < share, rects[index].width > 1 else {
                context.draw(slices[index])
                continue
            }
            let other = MeminaGlyphField.hash(index, tick &+ salt) % total
            guard rects[other].width > 1 else { context.draw(slices[index]); continue }
            var layer = context
            layer.opacity = 0.5
            layer.translateBy(x: rects[index].midX - rects[other].midX, y: rects[index].maxY - rects[other].maxY)
            layer.draw(slices[other])
        }
    }
}

private struct MeminaGlyphNoiseModifier: ViewModifier {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 8, paused: reduceMotion || !isVisible || scenePhase != .active)) { tick in
            content.textRenderer(MeminaGlyphNoiseRenderer(tick: Int(tick.date.timeIntervalSinceReferenceDate * 8),
                                                          share: reduceMotion ? 0 : 0.09))
        }
    }
}

extension View {
    /// The text inside keeps a little live noise: words the transcript is not sure of.
    func meminaGlyphNoise() -> some View {
        modifier(MeminaGlyphNoiseModifier())
    }
}
