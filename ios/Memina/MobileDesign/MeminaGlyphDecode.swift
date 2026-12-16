import SwiftUI

private nonisolated struct MeminaGlyphAccentKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    /// Scoped palette overrides leave the existing product glyphs unchanged.
    nonisolated var meminaGlyphAccent: Color? {
        get { self[MeminaGlyphAccentKey.self] }
        set { self[MeminaGlyphAccentKey.self] = newValue }
    }
}

/// Text that settles out of Home's glyph field: memina's analysis turning sound into words
///. Layout always comes from the final text, so lines never jump; a glyph
/// that has not settled yet shows a dim, changing letter of the same text in its place, a glyph
/// that has just settled flashes in the accent. VoiceOver and text selection read the real text throughout.
struct MeminaGlyphDecodeRenderer: TextRenderer {
    /// 0 every glyph scrambled, 1 all settled. Glyphs settle roughly from the start with chaos.
    var progress = 1.0
    /// The last `tail` glyphs stay scrambled: the writing front of a reply.
    var tail = 0
    /// Steps the random letters; callers advance it with time.
    var tick = 0
    /// 0 intact, 1 every glyph has fallen out of the text: a deleted card leaving.
    var crumble = 0.0

    /// Falling letters leave the text's frame for a moment.
    var displayPadding: EdgeInsets {
        crumble > 0 ? EdgeInsets(top: 6, leading: 12, bottom: 32, trailing: 12) : EdgeInsets()
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if crumble > 0 {
            drawCrumble(layout, in: &context)
            return
        }
        guard progress < 1 || tail > 0 else {
            for line in layout { context.draw(line) }
            return
        }
        // A scrambled position borrows another glyph of the same text, already shaped in the
        // same face, so the chaos costs no extra text layout and every text scrambles differently.
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty else { return }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        for index in slices.indices {
            let seed = MeminaGlyphField.hash(index, salt)
            let settlesAt = 0.55 * Double(index) / Double(total) + 0.45 * Double(seed % 1000) / 1000
            let fromEnd = total - 1 - index
            let scrambled = progress < settlesAt || fromEnd < tail
            if !scrambled {
                // Just settled: early in a decode, or the few glyphs behind a writing front.
                if (progress < 1 && progress - settlesAt < 0.08) || (tail > 0 && fromEnd < tail + 3) {
                    var flash = context
                    flash.addFilter(.colorMultiply(context.environment.meminaGlyphAccent ?? MeminaAppearance.accent))
                    flash.draw(slices[index])
                } else {
                    context.draw(slices[index])
                }
                continue
            }
            let other = MeminaGlyphField.hash(index &+ salt, tick) % total
            guard rects[index].width > 1, rects[other].width > 1 else { continue }
            var layer = context
            layer.opacity = 0.3 + 0.35 * Double(seed % 97) / 96
            layer.translateBy(x: rects[index].midX - rects[other].midX, y: rects[index].maxY - rects[other].maxY)
            layer.draw(slices[other])
        }
    }

    /// Each glyph breaks at its own moment, roughly from the start: it flashes in the accent as a
    /// changing letter of the same text, drifts, falls a little and fades. Played backwards, the
    /// letters fall up into place.
    private func drawCrumble(_ layout: Text.Layout, in context: inout GraphicsContext) {
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty else { return }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        let tick = Int(crumble * 26)
        for index in slices.indices {
            let seed = MeminaGlyphField.hash(index, salt)
            let breaksAt = 0.15 * Double(index) / Double(total) + 0.45 * Double(seed % 1000) / 1000
            let fallen = min(1, max(0, (crumble - breaksAt) / 0.4))
            if fallen <= 0 {
                context.draw(slices[index])
                continue
            }
            let other = MeminaGlyphField.hash(index &+ salt, tick) % total
            guard fallen < 1, rects[index].width > 1, rects[other].width > 1 else { continue }
            var layer = context
            layer.opacity = (1 - fallen) * (0.6 + 0.4 * Double(seed % 97) / 96)
            if fallen < 0.2 { layer.addFilter(.colorMultiply(context.environment.meminaGlyphAccent ?? MeminaAppearance.accent)) }
            let drift = (Double(seed % 61) / 60 - 0.5) * 12 * fallen
            let fall = fallen * fallen * (12 + Double(seed % 17))
            layer.translateBy(x: rects[index].midX - rects[other].midX + drift,
                              y: rects[index].maxY - rects[other].maxY + fall)
            layer.draw(slices[other])
        }
    }
}

/// Home's text settles out of the glyph field in place: each glyph keeps
/// changing into other letters and digits right where it stands, then the real glyph appears with
/// a flash of the accent, roughly from the start. Layout is always the final text's, so nothing
/// around it moves; VoiceOver reads the real text throughout.
struct MeminaGlyphRollRenderer: TextRenderer {
    /// 0 every glyph changing, 1 all settled.
    var progress = 1.0
    /// Seconds from 0 to 1; sets how fast the glyphs change.
    var duration = MeminaGlyphRoll.duration

    /// A short text such as a single count has too few glyphs of its own to change visibly,
    /// so it also borrows these field letters.
    private static let pool = Array("0123456789ABCDEFGHJKLMNPRSTUVWXYZabcdefghkmnprstuvwxyz")

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard progress < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty else { return }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        // About 14 changes a second, whatever the duration.
        let tick = Int(progress * duration * 14)
        // How long a settled glyph keeps the accent, as a share of the whole reveal.
        let flash = min(0.25, 0.14 / max(duration, 0.1))
        let borrows = total < 8
        let faceSize = (rects.map(\.height).max() ?? 17) * 0.78
        var faces: [Character: GraphicsContext.ResolvedText] = [:]
        for index in slices.indices {
            let rect = rects[index]
            guard rect.width > 1 else { continue }
            let seed = MeminaGlyphField.hash(index, salt)
            let settlesAt = (1 - flash) * (0.6 * Double(index) / Double(total) + 0.4 * Double(seed % 1000) / 1000)
            if progress >= settlesAt {
                if progress - settlesAt < flash {
                    var lit = context
                    lit.addFilter(.colorMultiply(context.environment.meminaGlyphAccent ?? MeminaAppearance.accent))
                    lit.draw(slices[index])
                } else {
                    context.draw(slices[index])
                }
                continue
            }
            var layer = context
            layer.opacity = 0.3 + 0.4 * Double(seed % 97) / 96
            let pick = MeminaGlyphField.hash(index &+ salt, tick)
            if borrows, pick % 3 != 0 {
                let face = Self.pool[pick % Self.pool.count]
                let resolved = faces[face] ?? layer.resolve(Text(String(face))
                    .font(.system(size: faceSize, weight: .medium, design: .monospaced)))
                faces[face] = resolved
                layer.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            } else {
                let other = pick % total
                guard rects[other].width > 1 else { continue }
                layer.translateBy(x: rect.midX - rects[other].midX, y: rect.maxY - rects[other].maxY)
                layer.draw(slices[other])
            }
        }
    }
}

/// Timing of Home's in-place glyph reveal.
enum MeminaGlyphRoll {
    static let duration = 0.8
    /// Each Home block starts this much after the one above it.
    static let step = 0.07
}

/// A block whose texts settle in place whenever the page shows (`meminaGlyphRevealEpoch` changes), `delay`
/// after the blocks above it, so the page settles from the top. Reduce Motion shows it as is.
private struct MeminaGlyphRevealModifier: ViewModifier {
    let delay: Double
    @Environment(\.meminaGlyphRevealEpoch) private var epoch
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion
        content.keyframeAnimator(initialValue: 1.0, trigger: epoch) { view, progress in
            let shown = still ? 1 : progress
            view.textRenderer(MeminaGlyphRollRenderer(progress: shown))
                .environment(\.meminaGlyphReveal, shown)
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(0.0, duration: delay)
                LinearKeyframe(1.0, duration: MeminaGlyphRoll.duration)
            }
        }
    }
}

/// One text settles again when its value changes, such as a new talk raising today's numbers.
/// While its block is still revealing, it follows the block.
private struct MeminaGlyphRollModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.meminaGlyphReveal) private var reveal
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let reveal = reveal, still = reduceMotion
        content.keyframeAnimator(initialValue: 1.0, trigger: value) { view, progress in
            view.textRenderer(MeminaGlyphRollRenderer(progress: still ? 1 : min(progress, reveal)))
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(1.0, duration: MeminaGlyphRoll.duration)
            }
        }
    }
}

/// A Live turn while it plays: glyphs up to `reached` are settled, the two just behind it flash in
/// the accent, a short front of changing letters leads, and the rest waits dimmed and readable
///. Layout always comes from the real text.
struct MeminaGlyphReadingRenderer: TextRenderer {
    /// Share of the text the recording has reached, 0...1.
    var reached = 1.0
    /// Scrambled glyphs ahead of the settled text; 0 while paused or with Reduce Motion.
    var front = 0
    var tick = 0
    /// Opacity of the text not reached yet.
    var waiting = 0.42

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard reached < 1 else {
            for line in layout { context.draw(line) }
            return
        }
        let slices = layout.flatMap { line in line.flatMap { run in run.map { $0 } } }
        guard !slices.isEmpty else { return }
        let rects = slices.map { $0.typographicBounds.rect }
        let salt = Int((rects.last?.maxX ?? 0) * 13 + (rects.first?.width ?? 0) * 101)
        let total = slices.count
        let boundary = min(total, Int(max(0, reached) * Double(total)))
        var waiting = context
        waiting.opacity = self.waiting
        var flash = context
        flash.addFilter(.colorMultiply(context.environment.meminaGlyphAccent ?? MeminaAppearance.accent))
        for index in slices.indices {
            if index < boundary {
                if front > 0 && index >= boundary - 2 { flash.draw(slices[index]) } else { context.draw(slices[index]) }
            } else if index < boundary + front {
                let seed = MeminaGlyphField.hash(index, salt)
                let other = MeminaGlyphField.hash(index &+ salt, tick) % total
                guard rects[index].width > 1, rects[other].width > 1 else { continue }
                var layer = context
                layer.opacity = 0.35 + 0.35 * Double(seed % 97) / 96
                layer.translateBy(x: rects[index].midX - rects[other].midX, y: rects[index].maxY - rects[other].maxY)
                layer.draw(slices[other])
            } else {
                waiting.draw(slices[index])
            }
        }
    }
}

/// Work in progress told in glyphs: the label names the real stage, its bright
/// settled part is the stage's place in the pipeline, and a short front of changing glyphs works at
/// that edge; the rest stays dimmed and readable. A later stage moves the edge on. Reduce Motion
/// keeps the split without the front.
struct MeminaGlyphProgressLabel: View {
    let title: String
    /// Position in the pipeline, 0...1; an order of stages, not a time estimate.
    let share: Double
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.scenePhase) private var scenePhase
    @State private var move = Move()
    private struct Move { var from = 0.0; var to = 0.0; var at = Date.distantPast }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 14, paused: reduceMotion || !isVisible || scenePhase != .active)) { tick in
            Text(title)
                .textRenderer(MeminaGlyphReadingRenderer(reached: reached(at: tick.date), front: reduceMotion ? 0 : 3,
                                                         tick: Int(tick.date.timeIntervalSinceReferenceDate * 14), waiting: 0.6))
        }
        .onChange(of: share, initial: true) { old, new in
            guard old != new else { move = Move(from: new, to: new); return }
            let now = Date.now
            move = Move(from: reached(at: now), to: new, at: now)
        }
    }

    private func reached(at date: Date) -> Double {
        let t = min(1, max(0, date.timeIntervalSince(move.at) / 0.6))
        return move.from + (move.to - move.from) * (1 - pow(1 - t, 3))
    }
}

/// Plays the decode once whenever `trigger` changes while the view is on screen; a view that
/// appears with its text already in place shows it as is. Reduce Motion skips it. With a `delay`
/// the text waits as changing glyphs before it settles, so several texts can settle in turn.
struct MeminaGlyphDecodeModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let duration: Double
    var delay = 0.0
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.meminaGlyphCrumble) private var crumble
    @Environment(\.meminaGlyphOuterSettle) private var outer

    func body(content: Content) -> some View {
        let crumble = crumble, delay = delay, duration = duration, still = reduceMotion, outer = outer
        let total = delay + duration
        // The animated value is the time since the trigger, so the letters keep changing while they wait.
        // At rest it is far past any delay, so a delay that changes later (a name moving down the
        // screen) never unsettles the text. A list settling around it (a search, a Load more) holds it back too.
        content.keyframeAnimator(initialValue: Self.rest, trigger: trigger) { view, elapsed in
            let progress = still ? 1 : min(outer, min(1, max(0, (elapsed - delay) / duration)))
            view.textRenderer(MeminaGlyphDecodeRenderer(progress: progress, tick: Int(elapsed * 18) &+ Int(outer * 14), crumble: crumble))
                .environment(\.meminaGlyphSettling, progress < 1)
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(total, duration: total)
                MoveKeyframe(Self.rest)
            }
        }
    }

    private static var rest: Double { 1_000_000 }
}

/// A name given to a voice decodes into place wherever it shows, in a wave down the screen: each
/// copy starts by its height on screen. Showing a name never decodes it.
private struct MeminaGlyphRenameModifier: ViewModifier {
    let name: String
    @State private var place = MeminaGlyphPlace()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Double.self) { $0.frame(in: .global).minY } action: { place.minY = $0 }
            .modifier(MeminaGlyphDecodeModifier(trigger: name, duration: 0.45,
                                                delay: min(0.5, max(0, place.minY - 80) / 1500)))
    }
}

/// Where a text sits on screen, kept without redrawing it.
private final class MeminaGlyphPlace {
    var minY = 0.0
}

/// Where a wave of glyphs should start, in global coordinates, kept without redrawing the view.
final class MeminaGlyphAnchor {
    var point: CGPoint?
}

private nonisolated struct MeminaGlyphSettlingKey: EnvironmentKey {
    static let defaultValue = false
}

private nonisolated struct MeminaGlyphCrumbleKey: EnvironmentKey {
    static let defaultValue = 0.0
}

private nonisolated struct MeminaGlyphRevealEpochKey: EnvironmentKey {
    static let defaultValue = 0
}

private nonisolated struct MeminaGlyphRevealKey: EnvironmentKey {
    static let defaultValue = 1.0
}

extension EnvironmentValues {
    /// True while text is settling out of the glyph field. Nonisolated: the keyframe animator sets it.
    nonisolated var meminaGlyphSettling: Bool {
        get { self[MeminaGlyphSettlingKey.self] }
        set { self[MeminaGlyphSettlingKey.self] = newValue }
    }

    /// How far the surrounding card has crumbled, 0...1; its letters read it.
    nonisolated var meminaGlyphCrumble: Double {
        get { self[MeminaGlyphCrumbleKey.self] }
        set { self[MeminaGlyphCrumbleKey.self] = newValue }
    }

    /// Changes each time the page shows, so its blocks settle in again. Pages that never set it stay still.
    nonisolated var meminaGlyphRevealEpoch: Int {
        get { self[MeminaGlyphRevealEpochKey.self] }
        set { self[MeminaGlyphRevealEpochKey.self] = newValue }
    }

    /// How far the surrounding block has settled, 0...1; texts with their own reveal read it.
    nonisolated var meminaGlyphReveal: Double {
        get { self[MeminaGlyphRevealKey.self] }
        set { self[MeminaGlyphRevealKey.self] = newValue }
    }
}

/// Cards that leave by crumbling into glyphs and come back by settling out of them: a deleted
/// talk or person, and its Undo. The card crumbles in place first and only
/// then leaves the list, so the rows close the gap after the letters have fallen.
@Observable final class MeminaGlyphCrumbles {
    static let duration = 0.75
    private(set) var leaving: Set<UUID> = []
    @ObservationIgnored private var returning: Set<UUID> = []

    /// Crumbles the card, then runs `remove`; at once under Reduce Motion. A card still on screen
    /// a moment later was not removed, so it settles back.
    func crumble(_ id: UUID, reduceMotion: Bool, then remove: @escaping () -> Void) {
        guard !reduceMotion else { remove(); return }
        Task {
            // Its own transaction: closing the confirmation animates quickly and would carry it along.
            leaving.insert(id)
            try? await Task.sleep(for: .seconds(Self.duration))
            remove()
            try? await Task.sleep(for: .seconds(0.4))
            leaving.remove(id)
        }
    }

    /// The card's next appearance settles out of the glyphs, if it comes back on screen soon.
    func restore(_ id: UUID) {
        returning.insert(id)
        Task {
            try? await Task.sleep(for: .seconds(1))
            returning.remove(id)
        }
    }

    fileprivate func takeReturning(_ id: UUID) -> Bool { returning.remove(id) != nil }
}

/// The card's side of a crumble: its letters read the amount, its surface fades once most letters
/// have fallen, and it takes no touches while it goes or comes back.
private struct MeminaGlyphCrumbleEffect: AnimatableModifier {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }
    func body(content: Content) -> some View {
        let fade = min(1, max(0, (amount - 0.45) / 0.55))
        content
            .environment(\.meminaGlyphCrumble, amount)
            .opacity(1 - fade * fade * (3 - 2 * fade))
            .allowsHitTesting(amount < 0.01)
    }
}

private struct MeminaGlyphCrumbleModifier: ViewModifier {
    let id: UUID
    @Environment(MeminaGlyphCrumbles.self) private var crumbles: MeminaGlyphCrumbles?
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var amount = 0.0
    @State private var settling = false

    func body(content: Content) -> some View {
        let leaving = crumbles?.leaving.contains(id) == true
        content.modifier(MeminaGlyphCrumbleEffect(amount: amount))
            .onChange(of: leaving) { _, leaving in
                withAnimation(.easeIn(duration: MeminaGlyphCrumbles.duration)) { amount = leaving ? 1 : 0 }
            }
            .onAppear {
                guard crumbles?.takeReturning(id) == true, !reduceMotion else { return }
                // A card back from Undo starts as scattered glyphs, without the list's insertion animation.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { amount = 1 }
                settling = true
            }
            .task(id: settling) {
                guard settling else { return }
                // The rows open the gap first, then the letters fall up into place.
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.easeOut(duration: MeminaGlyphCrumbles.duration)) { amount = 0 }
                settling = false
            }
    }
}

/// Lets a text's glyphs crumble with the card around it.
private struct MeminaGlyphCrumbling: ViewModifier {
    @Environment(\.meminaGlyphCrumble) private var crumble
    @Environment(\.meminaGlyphOuterSettle) private var outer
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let settle = reduceMotion ? 1 : outer
        content.textRenderer(MeminaGlyphDecodeRenderer(progress: settle, tick: Int(settle * 14), crumble: crumble))
    }
}

/// Selectable text is drawn outside the custom renderer, so selection waits until the
/// glyphs have settled.
private struct MeminaSettledSelection: ViewModifier {
    var settling = false
    @Environment(\.meminaGlyphSettling) private var inherited
    func body(content: Content) -> some View {
        if settling || inherited { content } else { content.textSelection(.enabled) }
    }
}

extension View {
    /// `.textSelection(.enabled)` once the text has settled out of the glyph field.
    func meminaSelectableWhenSettled(_ settling: Bool = false) -> some View {
        modifier(MeminaSettledSelection(settling: settling))
    }

    /// This card crumbles into glyphs when `MeminaGlyphCrumbles` lets it go, and settles back out
    /// of them after an Undo. Its texts take part through `meminaGlyphCrumbling()` or `meminaGlyphDecode`.
    func meminaGlyphCrumble(_ id: UUID) -> some View {
        modifier(MeminaGlyphCrumbleModifier(id: id))
    }

    /// The text inside falls apart with the surrounding card. Not for text with a numeric content
    /// transition: a custom renderer draws it without one.
    func meminaGlyphCrumbling() -> some View {
        modifier(MeminaGlyphCrumbling())
    }

    /// Text inside settles out of the glyph field when `trigger` changes, `delay` seconds later.
    func meminaGlyphDecode<Trigger: Equatable>(trigger: Trigger, duration: Double = 0.9, delay: Double = 0) -> some View {
        modifier(MeminaGlyphDecodeModifier(trigger: trigger, duration: duration, delay: delay))
    }

    /// This speaker name decodes into a new one in a wave from the top of the screen.
    func meminaGlyphRename(_ name: String) -> some View {
        modifier(MeminaGlyphRenameModifier(name: name))
    }

    /// Every text inside settles in place out of changing glyphs when the page shows; `order` counts the
    /// blocks from the top. Not for text with a numeric content transition.
    func meminaGlyphReveal(order: Int) -> some View {
        modifier(MeminaGlyphRevealModifier(delay: Double(order) * MeminaGlyphRoll.step))
    }

    /// This text settles again, through changing letters and digits, when `value` changes.
    func meminaGlyphRoll<Value: Equatable>(_ value: Value) -> some View {
        modifier(MeminaGlyphRollModifier(value: value))
    }
}
