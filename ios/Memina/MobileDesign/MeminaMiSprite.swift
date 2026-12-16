import SwiftUI
import UIKit

/// The same set of Mi poses drives the assistant and the development galleries.
enum MeminaMiClip: String, CaseIterable, Identifiable {
    case idle, hello, thinking, listening, found
    var id: String { rawValue }
    var title: String {
        switch self {
        case .idle: "Idle"
        case .hello: "Hello"
        case .thinking: "Thinking"
        case .listening: "Dictation"
        case .found: "Found it"
        }
    }
    var size: CGSize { CGSize(width: 96, height: 72) }
    var frameCount: Int {
        switch self {
        case .idle: 96
        case .hello: 72
        case .thinking: 125
        case .listening: 34
        case .found: 25
        }
    }
    var framesPerSecond: Double {
        switch self {
        case .idle: 12
        case .thinking, .listening, .found: 25
        case .hello: 24
        }
    }
    var duration: TimeInterval { Double(frameCount) / framesPerSecond }
    var asset: String { "MiChat-\(rawValue)" }
    func frame(at elapsed: TimeInterval, loops: Bool) -> Int {
        let step = max(0, Int((elapsed * framesPerSecond).rounded(.down)))
        return loops ? step % frameCount : min(step, frameCount - 1)
    }
}

/// Plays while visible. One-shot clips stop on their last frame.
struct MeminaMiSprite: View {
    let clip: MeminaMiClip
    var width: CGFloat = 96
    var playing = true
    var loops = true
    var seekTime: TimeInterval?
    @Environment(\.scenePhase) private var phase
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var isVisible = false
    @State private var startedAt: TimeInterval?
    @State private var elapsed: TimeInterval = 0
    private var canRun: Bool {
        isVisible && playing && phase == .active && !reduced && seekTime == nil && (loops || elapsed < clip.duration)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / clip.framesPerSecond, paused: !canRun)) { _ in
            let time = seekTime ?? elapsed + (startedAt.map { max(0, ProcessInfo.processInfo.systemUptime - $0) } ?? 0)
            let frame = clip.frame(at: time, loops: loops)
            MeminaMiSpriteImages.image(clip, frame: frame, reduced: reduced)
                .resizable().interpolation(.high)
                .frame(width: width, height: width * clip.size.height / clip.size.width)
        }
        .frame(width: width, height: width * clip.size.height / clip.size.width)
        .accessibilityHidden(true)
        .onAppear { isVisible = true }
        // Pause when the enclosing scroll view shows less than a tenth of the sprite.
        .onGeometryChange(for: Bool.self) { proxy in
            guard let viewport = proxy.bounds(of: .scrollView) else { return true }
            let shown = viewport.intersection(CGRect(origin: .zero, size: proxy.size))
            return !shown.isNull && shown.height >= proxy.size.height * 0.1
        } action: { isVisible = $0 }
        .onDisappear { pause(); isVisible = false }
        .onChange(of: canRun, initial: true) { _, run in
            if run { startedAt = ProcessInfo.processInfo.systemUptime } else { pause() }
        }
        .onChange(of: clip) { _, _ in
            elapsed = 0; startedAt = canRun ? ProcessInfo.processInfo.systemUptime : nil
        }
        .task(id: stopAt) {
            guard let stopAt else { return }
            do { try await Task.sleep(for: .seconds(max(0, stopAt - ProcessInfo.processInfo.systemUptime))) }
            catch { return }
            startedAt = nil
            elapsed = clip.duration
        }
    }
    private var stopAt: TimeInterval? {
        guard canRun, !loops, let startedAt else { return nil }
        return startedAt + clip.duration - elapsed
    }
    private func pause() {
        if let startedAt { elapsed += max(0, ProcessInfo.processInfo.systemUptime - startedAt) }
        startedAt = nil
    }
}

@MainActor enum MeminaMiSpriteImages {
    private static var cache: [MeminaMiClip: [CGImage]] = [:]
    static func frames(_ clip: MeminaMiClip) -> [CGImage] {
        if let cached = cache[clip] { return cached }
        guard let atlas = UIImage(named: clip.asset)?.cgImage else { assertionFailure("Missing Mi clip \(clip)"); return [] }
        let columns = 8
        let rows = (clip.frameCount + columns - 1) / columns
        let tileWidth = CGFloat(atlas.width / columns)
        let tileHeight = CGFloat(atlas.height / rows)
        let frames = (0..<clip.frameCount).compactMap { index in
            atlas.cropping(to: CGRect(x: CGFloat(index % columns) * tileWidth,
                                     y: CGFloat(index / columns) * tileHeight,
                                     width: tileWidth, height: tileHeight))
        }
        assert(frames.count == clip.frameCount)
        cache[clip] = frames
        return frames
    }
    static func image(_ clip: MeminaMiClip, frame: Int, reduced: Bool) -> Image {
        if reduced { return Image(clip.asset + "-still") }
        let frames = frames(clip)
        guard frames.indices.contains(frame) else { return Image(clip.asset + "-still") }
        return Image(decorative: frames[frame], scale: 1, orientation: .up)
    }
}
