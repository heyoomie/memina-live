import SwiftUI
import UIKit

/// Waves in a glyph field: taps on Home's open area and the voice of a take in progress.
@Observable final class MeminaGlyphRipples {
    struct Ripple {
        let center: CGPoint
        let start: Date
        var strength = 1.0
        /// Voice waves spread a little slower than a tap, so speech reads as a steady pulse.
        var scale = 1.0
        /// A tap leaves a faint grey wake inside its ring; voice waves are rings only, so frequent
        /// speech reads as separate pulses instead of filling the screen.
        var wake = true
    }
    static let lifetime: TimeInterval = 2.6
    private(set) var items: [Ripple] = []
    /// The latest tap; only taps lift the field's frame rate cap.
    private(set) var lastTap: Date?
    /// Smoothed voice level in 0...1: the field thickens while someone speaks.
    private(set) var energy = 0.0
    /// Where voice waves start, in global coordinates (memina band's icon or picture).
    var voiceOrigin: CGPoint?
    /// The band link dropped: the field stands still and grey and sends no waves until it returns
    var frozen = false
    private var voiceFloor = 0.0
    private var lastVoice = Date.distantPast

    /// `point` is in global coordinates. A stronger, wider wave marks a moment such as a take starting.
    /// Without a `wake` the wave is a ring only, for waves that cross text.
    func add(_ point: CGPoint, at date: Date = .now, strength: Double = 1, scale: Double = 1, wake: Bool = true) {
        guard !frozen else { return }
        append(Ripple(center: point, start: date, strength: strength, scale: scale, wake: wake), at: date)
        lastTap = date
    }

    /// One microphone reading. Speech that rises above the recent level sends a wave from
    /// `voiceOrigin`, at most about twice a second so each wave reads on its own; louder speech
    /// sends stronger ones.
    func listen(_ level: Double, at date: Date = .now) {
        guard !frozen else { return }
        let level = level.isFinite ? min(1, max(0, level)) : 0
        // Only a visible change of the smoothed level redraws the field.
        let smoothed = energy + (level - energy) * 0.35
        if abs(smoothed - energy) > 0.02 { energy = smoothed }
        voiceFloor = voiceFloor * 0.94 + level * 0.06
        guard let voiceOrigin, level > max(0.22, voiceFloor + 0.06), date.timeIntervalSince(lastVoice) > 0.55 else { return }
        lastVoice = date
        append(Ripple(center: voiceOrigin, start: date, strength: min(1, 0.65 + level * 0.5), scale: 0.8, wake: false), at: date)
    }

    func quiet() {
        energy = 0; voiceFloor = 0
    }

    private func append(_ ripple: Ripple, at date: Date) {
        items = Array((items.filter { date.timeIntervalSince($0.start) < Self.lifetime } + [ripple]).suffix(6))
    }
}

/// A glyph field that runs only while it is on screen. A tap uncaps the frame rate for its
/// wave; voice waves keep the calm 24 frames per second.
struct MeminaGlyphSurface: View {
    var ripples: MeminaGlyphRipples?
    /// Faint drifting patches; off where only waves should show.
    var ambient = true
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var rippling = false

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            let frozen = ripples?.frozen == true
            // Frozen, the timeline stops where it is, so the field holds its last frame without a jump.
            TimelineView(.animation(minimumInterval: rippling ? nil : 1.0 / 24,
                                    paused: frozen || !isVisible || scenePhase != .active || (reduceMotion && !rippling))) { timeline in
                MeminaGlyphField(date: timeline.date, ripples: ripples?.items ?? [], origin: origin,
                                 drifting: !reduceMotion, ambient: ambient, energy: ripples?.energy ?? 0, grey: frozen)
            }
            .opacity(frozen ? 0.5 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: frozen)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: ripples?.lastTap) { _, start in
            guard start != nil else { return }
            rippling = true
        }
        .task(id: ripples?.lastTap) {
            guard ripples?.lastTap != nil else { return }
            try? await Task.sleep(for: .seconds(MeminaGlyphRipples.lifetime))
            if !Task.isCancelled { rippling = false }
        }
    }
}

/// Glyphs sit on a 6.5 x 13 pt grid in an 8 pt monospaced
/// face and mutate about once a second. Flat patches of them show where a slow noise rises and
/// drift right at about 26 pt/s. A tap sends out a loose circle with a randomly wavy edge. Its radius grows as
/// 323·t^0.71 pt, the ring is 0.18 of the radius deep with a hard outer edge, a faint grey wake
/// fills the inside of a tap's wave and the middle stays dark. Bright ring glyphs are in the accent colour and dim ones
/// grey; it holds for 1.5 s, then fades by 2.6 s. Voice energy thickens the patches.
struct MeminaGlyphField: View {
    let date: Date
    let ripples: [MeminaGlyphRipples.Ripple]
    let origin: CGPoint
    let drifting: Bool
    var ambient = true
    var energy = 0.0
    /// Without a link every glyph is grey, the accent of a wave included.
    var grey = false

    private struct Wave {
        let center: CGPoint
        let radius: Double
        let strength: Double
        /// The random wobble of the edge; plain values, so walking the waves copies no arrays.
        let phase0, phase1, phase2, phase3: Double
        let wake: Bool
        let outerSquared: Double
        let innerSquared: Double

        init(center: CGPoint, radius: Double, strength: Double, seed: Int, wake: Bool) {
            self.center = center; self.radius = radius; self.strength = strength; self.wake = wake
            phase0 = Double(MeminaGlyphField.hash(seed, 0) % 6283) / 1000
            phase1 = Double(MeminaGlyphField.hash(seed, 1) % 6283) / 1000
            phase2 = Double(MeminaGlyphField.hash(seed, 2) % 6283) / 1000
            phase3 = Double(MeminaGlyphField.hash(seed, 3) % 6283) / 1000
            outerSquared = pow(radius * 1.215 + 12, 2)
            // Without a wake, everything well inside a grown ring is empty.
            innerSquared = pow(radius * 0.785 * (wake ? 0.1 : radius > 80 ? 0.6 : 0), 2)
        }
    }

    static let glyphs = Array("abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    /// Each distinct letter once: the lowercase letters repeat in `glyphs` for weight, not for drawing.
    static let faces: [Character] = glyphs.reduce(into: []) { faces, glyph in
        if !faces.contains(glyph) { faces.append(glyph) }
    }
    private static let faceOfGlyph = glyphs.map { glyph in faces.firstIndex(of: glyph) ?? 0 }
    private static let cell = CGSize(width: 6.5, height: 13)
    private static let epoch = Date(timeIntervalSinceReferenceDate: 800_000_000)
    /// The ring in the theme accent: orange on dark, dimmed to the brightness
    /// of the measured steel blue so the field stays quiet.
    private static let ringColor = MeminaAppearance.accent.mix(with: .black, by: 0.35)
    // The dimmest glyph colour measured in the reference video.
    static let grey = Color(red: 150 / 255, green: 154 / 255, blue: 157 / 255)

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            let time = drifting ? date.timeIntervalSince(Self.epoch) : 0
            let scale = context.environment.displayScale
            let quiet = MeminaGlyphFaces.shared.images(Self.faces, color: Self.grey.resolve(in: context.environment), scale: scale)
                .map { context.resolve($0) }
            let lit = grey ? quiet : MeminaGlyphFaces.shared.images(Self.faces, color: (context.environment.meminaGlyphAccent?.mix(with: .black, by: 0.35) ?? Self.ringColor).resolve(in: context.environment), scale: scale)
                .map { context.resolve($0) }
            let width = Self.cell.width
            let columns = Int(size.width / width) + 1
            let rows = Int(size.height / Self.cell.height) + 1
            let energy = min(1, max(0, energy))
            // Each wave: centre, radius, strength and its own random wobble of the edge.
            let waves = ripples.compactMap { ripple -> Wave? in
                let age = date.timeIntervalSince(ripple.start)
                guard age >= 0, age < MeminaGlyphRipples.lifetime else { return nil }
                let center = CGPoint(x: ripple.center.x - origin.x, y: ripple.center.y - origin.y)
                let strength = (age < 1.5 ? 1 : max(0, 1 - (age - 1.5) / (MeminaGlyphRipples.lifetime - 1.5))) * ripple.strength
                let seed = Int(ripple.start.timeIntervalSinceReferenceDate * 1000) & 0x7fff_ffff
                return Wave(center: center, radius: max(4, 323 * ripple.scale * pow(age, 0.71)), strength: strength,
                            seed: seed, wake: ripple.wake)
            }
            guard ambient || !waves.isEmpty else { return }
            // The patches change slowly along a row: sample their noise every fourth column and
            // interpolate, which keeps a full-screen field cheap.
            let stride = 4
            let patchFloor = 0.56 - energy * 0.05
            var lattice = [Double](repeating: 0, count: columns / stride + 2)
            // Ring and wake of the current row. A wave touches a row only between its inner and outer
            // edge, so only those cells pay for the trigonometry; `touched` is what to clear next row.
            var rings = [Double](repeating: 0, count: columns), wakes = rings
            var touched: ClosedRange<Int>?
            for row in 0..<rows {
                let y = (Double(row) + 0.5) * Self.cell.height
                if ambient {
                    for k in lattice.indices {
                        let x = (Double(k * stride) + 0.5) * width
                        lattice[k] = Self.noise(x * 0.006 - time * 0.16, y * 0.022) * 0.7
                            + Self.noise(x * 0.018 - time * 0.1, y * 0.06 + 7.3) * 0.3
                    }
                }
                if let cleared = touched {
                    for column in cleared { rings[column] = 0; wakes[column] = 0 }
                    touched = nil
                }
                for wave in waves {
                    let dy = y - wave.center.y, rest = wave.outerSquared - dy * dy
                    guard rest >= 0 else { continue }
                    let reach = rest.squareRoot()
                    let first = max(0, Int(((wave.center.x - reach) / width - 0.5).rounded(.up)))
                    let last = min(columns - 1, Int(((wave.center.x + reach) / width - 0.5).rounded(.down)))
                    guard first <= last else { continue }
                    touched = touched.map { min($0.lowerBound, first)...max($0.upperBound, last) } ?? first...last
                    for column in first...last {
                        let dx = (Double(column) + 0.5) * width - wave.center.x
                        // The wobble stays within ±21.5% of the radius: cells well outside the ring
                        // or in the dark middle skip the trigonometry.
                        let squared = dx * dx + dy * dy
                        if squared > wave.outerSquared || squared < wave.innerSquared { continue }
                        let distance = squared.squareRoot()
                        let radius = wave.radius, strength = wave.strength
                        let angle = atan2(dy, dx)
                        // A loose circle: the edge bulges and dents at random, and the dents drift as it spreads.
                        let wobble = 1 + 0.09 * sin(2 * angle + wave.phase0) + 0.06 * sin(3 * angle + wave.phase1 + radius * 0.004)
                            + 0.04 * sin(5 * angle + wave.phase2) + 0.025 * sin(9 * angle + wave.phase3 - radius * 0.01)
                        let depth = 1 - distance / (wobble * radius)
                        let band: Double
                        if depth < 0 {
                            band = exp(-pow(depth * radius / 3, 2))
                        } else if depth <= 0.18 {
                            band = 1
                        } else {
                            band = exp(-pow((depth - 0.18) * radius / 6, 2))
                        }
                        rings[column] = max(rings[column], band * strength)
                        if depth > 0, wave.wake { wakes[column] = max(wakes[column], 0.15 * Self.smooth(0.88, 0.7, depth) * strength) }
                    }
                }
                for column in 0..<columns {
                    let ring = rings[column], wake = wakes[column]
                    // A stretch where neither sampled end of the noise rises above the floor has no patch.
                    let k = column / stride
                    let patch = ambient && max(lattice[k], lattice[k + 1]) > patchFloor
                    // Most cells are empty: stop before any per-glyph work.
                    guard ring > 0.012 || wake > 0.015 || patch else { continue }
                    let x = (Double(column) + 0.5) * width
                    let seed = Self.hash(column, row)
                    let jitter = 0.35 + 0.65 * Double(seed % 1009) / 1008
                    // Flat patches drifting right; speech widens and brightens them.
                    var ambientOpacity = 0.0
                    if patch {
                        let f = Double(column % stride) / Double(stride)
                        let n = lattice[k] + (lattice[k + 1] - lattice[k]) * f
                        ambientOpacity = Self.smooth(patchFloor, 0.72, n) * 0.22 * (1 + energy * 0.45) * jitter
                    }
                    guard ring > 0.012 || wake * jitter > 0.015 || ambientOpacity > 0.015 else { continue }
                    // Bright ring glyphs are in the accent, dim ones grey; brightness gathers in soft clusters.
                    let cluster = Self.noise(x * 0.03 + 3.1, y * 0.03 - time * 0.2)
                    let level = min(1, (0.25 + 0.75 * Double(seed % 1013) / 1012) * 0.7 + cluster * 0.5)
                    let glow = ring * min(1, level * 1.3)
                    let bright = Self.smooth(0.45, 0.8, level)
                    let greyOpacity = max(ambientOpacity, wake * jitter, glow * (1 - bright) * 0.55)
                    let litOpacity = glow * bright
                    guard greyOpacity > 0.015 || litOpacity > 0.015 else { continue }
                    // Every glyph turns over about once a second at its own moment.
                    let period = 0.8 + 0.6 * Double(seed % 997) / 996
                    let turn = Int((time / period + Double(seed % 1000) / 1000).rounded(.down))
                    let face = Self.faceOfGlyph[Int(UInt32(truncatingIfNeeded: seed &+ turn &* 2_654_435_761) % UInt32(Self.glyphs.count))]
                    let point = CGPoint(x: x, y: y)
                    if greyOpacity > 0.015 {
                        context.opacity = min(1, greyOpacity)
                        context.draw(quiet[face], at: point)
                    }
                    if litOpacity > 0.015 {
                        context.opacity = min(1, litOpacity)
                        context.draw(lit[face], at: point)
                    }
                }
            }
        }
    }

    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    /// Smooth value noise in 0...1.
    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = Int(floor(x)), iy = Int(floor(y))
        let fx = x - floor(x), fy = y - floor(y)
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        func corner(_ cx: Int, _ cy: Int) -> Double { Double(hash(cx, cy) % 10_000) / 10_000 }
        let top = corner(ix, iy) + (corner(ix + 1, iy) - corner(ix, iy)) * ux
        let bottom = corner(ix, iy + 1) + (corner(ix + 1, iy + 1) - corner(ix, iy + 1)) * ux
        return top + (bottom - top) * uy
    }

    static func hash(_ column: Int, _ row: Int) -> Int {
        var value = UInt32(truncatingIfNeeded: column &* 73_856_093 ^ row &* 19_349_663)
        value ^= value >> 13
        value = value &* 0x5bd1e995
        value ^= value >> 15
        return Int(value & 0x7fff_ffff)
    }
}

/// The field's letters drawn once into small pictures per colour and screen scale. Thousands of
/// glyphs a frame then cost a picture each instead of a text layout each.
nonisolated final class MeminaGlyphFaces: @unchecked Sendable {
    static let shared = MeminaGlyphFaces()
    private struct Key: Hashable { let color: Color.Resolved; let scale: CGFloat }
    private let lock = NSLock()
    private var cache: [Key: [Image]] = [:]

    func images(_ faces: [Character], color: Color.Resolved, scale: CGFloat) -> [Image] {
        let key = Key(color: color, scale: scale)
        lock.lock(); defer { lock.unlock() }
        if let images = cache[key] { return images }
        let font = UIFont.monospacedSystemFont(ofSize: 8, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(cgColor: color.cgColor)]
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let images = faces.map { face -> Image in
            let text = String(face) as NSString
            let size = text.size(withAttributes: attributes)
            let box = CGSize(width: ceil(size.width * scale) / scale, height: ceil(size.height * scale) / scale)
            let picture = UIGraphicsImageRenderer(size: box, format: format).image { _ in
                text.draw(at: .zero, withAttributes: attributes)
            }
            return Image(uiImage: picture)
        }
        cache[key] = images
        return images
    }
}

/// Feeds the voice of the take in progress into a glyph field: the microphone level of a real
/// recording, or the example signal the Device screen already shows in the example library.
/// It samples only while a take records and the screen is visible. A take starting sends one
/// strong wave, a take ending sends its glyphs to the Talks tab where the new talk appears, and a
/// dropped band link freezes the field until one wave marks its return.
struct MeminaVoiceRipplesModifier: ViewModifier {
    let ripples: MeminaGlyphRipples
    var streamsToTalks = false
    @Environment(AppSession.self) private var session
    @Environment(MeminaGlyphStreams.self) private var streams: MeminaGlyphStreams?
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let telemetry = session.deviceTelemetry(at: .now)
        let shown = isVisible && scenePhase == .active && !reduceMotion
        let listening = telemetry.recording == .recording && shown
        content.task(id: listening) {
            guard listening else { ripples.quiet(); return }
            while !Task.isCancelled {
                let current = session.deviceTelemetry(at: .now)
                let level: Double
                if current.demoAudio || MeminaBandTakeFixture.active {
                    level = MeminaDeviceSignal.demoLevel(at: Date.now.timeIntervalSince1970)
                } else {
                    let capture = session.activeCapture.audio
                    let audio = capture.state == .recording ? capture : session.activeEnrollment.audio
                    level = audio.state == .recording ? audio.level : 0
                }
                ripples.listen(level)
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
        .onChange(of: telemetry.recording) { old, new in
            guard shown, let origin = ripples.voiceOrigin else { return }
            if new == .recording, old != .recording {
                ripples.add(origin, strength: 1.35, scale: 1.15)
            } else if old == .recording, new == .idle, streamsToTalks {
                streams?.send(from: origin, to: AppTab.conversations.rawValue)
            }
        }
        .onChange(of: telemetry.status.connected, initial: true) { old, connected in
            if !connected, old { ripples.frozen = true }
            guard connected, ripples.frozen else { return }
            ripples.frozen = false
            if shown, let origin = ripples.voiceOrigin { ripples.add(origin) }
        }
    }
}

/// Glyphs that travel across the screen from one place to another: a finished take flowing from
/// memina band's icon into the Talks tab. Targets are the dock's tabs.
@Observable final class MeminaGlyphStreams {
    struct Stream: Identifiable {
        let id = UUID()
        let from: CGPoint
        let to: CGPoint
        let start: Date
    }
    static let duration = 1.35
    /// Each glyph's own trip; they leave one after another over the rest of the duration.
    static let travel = 0.8
    static let particles = 44
    private(set) var items: [Stream] = []
    /// Centres of the dock's tabs in global coordinates, by tab id; kept without redrawing anything.
    @ObservationIgnored var targets: [String: CGPoint] = [:]

    func send(from origin: CGPoint, to target: String, at date: Date = .now) {
        guard let destination = targets[target] else { return }
        items = items.filter { date.timeIntervalSince($0.start) < Self.duration } + [Stream(from: origin, to: destination, start: date)]
    }

    func prune(at date: Date = .now) {
        items.removeAll { date.timeIntervalSince($0.start) >= Self.duration }
    }
}

/// Draws the streams over the whole screen. It runs a clock only while a stream travels.
struct MeminaGlyphStreamOverlay: View {
    let streams: MeminaGlyphStreams
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            if !streams.items.isEmpty && !reduceMotion {
                TimelineView(.animation) { timeline in
                    Canvas { context, _ in draw(in: &context, origin: origin, at: timeline.date) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: streams.items.last?.id) {
            guard !streams.items.isEmpty else { return }
            try? await Task.sleep(for: .seconds(MeminaGlyphStreams.duration))
            streams.prune()
        }
    }

    private func draw(in context: inout GraphicsContext, origin: CGPoint, at date: Date) {
        let faces = MeminaGlyphField.faces
        let scale = context.environment.displayScale
        let lit = MeminaGlyphFaces.shared.images(faces, color: MeminaAppearance.accent.resolve(in: context.environment), scale: scale)
            .map { context.resolve($0) }
        for stream in streams.items {
            let age = date.timeIntervalSince(stream.start)
            let from = CGPoint(x: stream.from.x - origin.x, y: stream.from.y - origin.y)
            let to = CGPoint(x: stream.to.x - origin.x, y: stream.to.y - origin.y)
            // A soft arc that leans away from the screen's middle on its way down.
            let control = CGPoint(x: (from.x + to.x) / 2 + (to.y - from.y) * 0.18, y: (from.y + to.y) / 2)
            let spacing = (MeminaGlyphStreams.duration - MeminaGlyphStreams.travel - 0.05) / Double(MeminaGlyphStreams.particles)
            for particle in 0..<MeminaGlyphStreams.particles {
                let seed = MeminaGlyphField.hash(particle, 77)
                let travel = (age - Double(particle) * spacing) / MeminaGlyphStreams.travel
                guard travel > 0, travel < 1 else { continue }
                let eased = travel * travel * (3 - 2 * travel)
                let rest = 1 - eased
                // A ribbon: each glyph keeps its own lane across the path, widest mid-way.
                let lane = (Double(seed % 41) / 40 - 0.5) * 16 * sin(.pi * eased)
                let x = rest * rest * from.x + 2 * rest * eased * control.x + eased * eased * to.x
                let y = rest * rest * from.y + 2 * rest * eased * control.y + eased * eased * to.y
                let dx = 2 * rest * (control.x - from.x) + 2 * eased * (to.x - control.x)
                let dy = 2 * rest * (control.y - from.y) + 2 * eased * (to.y - control.y)
                let length = max(1, (dx * dx + dy * dy).squareRoot())
                let point = CGPoint(x: x - dy / length * lane, y: y + dx / length * lane)
                let face = (seed + Int(age * 16)) % faces.count
                context.opacity = sin(.pi * travel) * (0.55 + 0.45 * Double(seed % 97) / 96)
                let size = lit[face].size
                context.draw(lit[face], in: CGRect(x: point.x - size.width * 0.75, y: point.y - size.height * 0.75,
                                                   width: size.width * 1.5, height: size.height * 1.5))
            }
        }
    }
}

/// A take that starts and ends on a schedule with the band link dropping and returning, so start,
/// stop, the stream to Talks and the frozen field can be watched in the Simulator. DEBUG only.
@MainActor @Observable final class MeminaBandTakeFixture {
    static let shared = MeminaBandTakeFixture()
    var state: MeminaLibraryRecordingState = .idle
    static var active: Bool {
        #if DEBUG
        MeminaLaunchOptions.current.contains(.bandTakeFixture)
        #else
        false
        #endif
    }

    /// `long` keeps the take recording, for checks that need a take in progress.
    func run(_ session: AppSession) {
        session.bandStatus = MeminaBandStatus(batteryPercent: 84, connected: true)
        let long = MeminaLaunchOptions.current.value(after: .bandTakeFixture) == "long"
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3)); state = .recording
            guard !long else { return }
            try? await Task.sleep(for: .seconds(7)); state = .idle
            try? await Task.sleep(for: .seconds(3)); session.bandStatus = MeminaBandStatus(batteryPercent: 84, connected: false)
            try? await Task.sleep(for: .seconds(4)); session.bandStatus = MeminaBandStatus(batteryPercent: 84, connected: true)
        }
    }
}

extension View {
    /// `streamsToTalks` where the dock shows, so a finished take can be seen arriving in Talks.
    func meminaVoiceRipples(_ ripples: MeminaGlyphRipples, streamsToTalks: Bool = false) -> some View {
        modifier(MeminaVoiceRipplesModifier(ripples: ripples, streamsToTalks: streamsToTalks))
    }
}

