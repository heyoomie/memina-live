import SwiftUI
import MetalKit
import os

/// Shared personal silk artwork. The card uses the full seeded composition;
/// the microphone uses the same strands opened into a horizontal signal.
struct MeminaSilkArtwork: View {
    @Environment(\.meminaLaunchOptions) private var launchOptions
    enum Form: Float { case card = 0, voice = 1, home = 2 }
    let seed: UInt32
    var form: Form = .card
    var level = 0.0
    var animated = true
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    @Environment(\.bandIsVisible) private var pageVisible
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var scrollVisible = true

    var body: some View {
        MeminaSilkSurface(seed: effectiveSeed, form: form, level: level,
                          playing: animated && visible && scrollVisible && pageVisible && scenePhase == .active && !reduceMotion && !appReduceMotion)
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { visible = true }
            .onDisappear { visible = false }
            .onScrollVisibilityChange(threshold: 0.01) { scrollVisible = $0 }
    }

    private var effectiveSeed: UInt32 {
        #if DEBUG
        if let value = launchOptions.value(after: .silkSeed).flatMap({ UInt32($0) }) { return value }
        #endif
        return seed
    }
}

struct MeminaVoiceRibbon: View {
    let seed: UInt32
    let level: Double
    let recording: Bool
    var body: some View {
        MeminaSilkArtwork(seed: seed, form: .voice, level: level, animated: recording)
    }
}

private struct MeminaSilkSurface: UIViewRepresentable {
    let seed: UInt32
    let form: MeminaSilkArtwork.Form
    let level: Double
    let playing: Bool
    func makeCoordinator() -> MeminaSilkRenderer { MeminaSilkRenderer(seed: seed, form: form) }
    func makeUIView(context: Context) -> MTKView {
        let view = MeminaSilkMetalView(frame: .zero, device: context.coordinator.resources.device)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.colorPixelFormat = .bgra8Unorm
        view.sampleCount = 4
        view.preferredFramesPerSecond = form == .voice ? 60 : 30
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.enableSetNeedsDisplay = !playing
        view.isPaused = !playing
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.update(seed: seed, level: Float(level), playing: playing)
        view.enableSetNeedsDisplay = !playing
        view.isPaused = !playing
        if !playing { view.setNeedsDisplay() }
    }
    static func dismantleUIView(_ view: MTKView, coordinator: MeminaSilkRenderer) {
        view.isPaused = true
        view.delegate = nil
    }
}

private final class MeminaSilkMetalView: MTKView {
    override func layoutSubviews() { super.layoutSubviews(); if isPaused { setNeedsDisplay() } }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil && isPaused { setNeedsDisplay() } }
}

/// Compile pipelines once, shared by the card and the voice screen.
private final class MeminaSilkResources {
    static let shared = MeminaSilkResources()
    let device = MTLCreateSystemDefaultDevice()
    let queue: MTLCommandQueue?
    let strands: MTLRenderPipelineState?
    let background: MTLRenderPipelineState?
    private init() {
        queue = device?.makeCommandQueue()
        guard let device, let library = device.makeDefaultLibrary() else {
            strands = nil; background = nil; return
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.rasterSampleCount = 4
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        var builtStrands: MTLRenderPipelineState?
        var builtBackground: MTLRenderPipelineState?
        do {
            descriptor.vertexFunction = library.makeFunction(name: "meminaSilkVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "meminaSilkFragment")
            builtStrands = try device.makeRenderPipelineState(descriptor: descriptor)
            descriptor.vertexFunction = library.makeFunction(name: "meminaSilkBackgroundVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "meminaSilkBackgroundFragment")
            builtBackground = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            Logger(subsystem: "tech.memina.showcase", category: "Silk").error("Silk pipeline failed: \(error.localizedDescription)")
        }
        strands = builtStrands; background = builtBackground
    }
}

private final class MeminaSilkRenderer: NSObject, MTKViewDelegate {
    let resources = MeminaSilkResources.shared
    private var seed: UInt32
    private var recipe: MeminaSilkRecipe
    private let form: MeminaSilkArtwork.Form
    private var targetLevel: Float = 0
    private var playing = false
    private var timeline = MeminaSilkTimeline()
    private var previousFrame = CACurrentMediaTime()
    private let inFlight = DispatchSemaphore(value: 3)
    // All uniforms are aligned float4s, mirrored exactly in the Metal shader.
    private struct Uniforms {
        var viewport: SIMD4<Float> // pixel width/height, time, form
        var signal: SIMD4<Float> // instant microphone envelope
        var color0: SIMD4<Float>; var color1: SIMD4<Float>; var color2: SIMD4<Float>
        var anchor0: SIMD4<Float>; var anchor1: SIMD4<Float>; var anchor2: SIMD4<Float>
    }

    init(seed: UInt32, form: MeminaSilkArtwork.Form) {
        self.seed = seed; recipe = MeminaSilkRecipe(seed: seed, usesChangelogPalette: form != .card); self.form = form
        super.init()
    }
    func update(seed: UInt32, level: Float, playing: Bool) {
        if self.seed != seed { self.seed = seed; recipe = MeminaSilkRecipe(seed: seed, usesChangelogPalette: form != .card) }
        targetLevel = level.isFinite ? min(1, max(0, level)) : 0
        if playing != self.playing { previousFrame = CACurrentMediaTime() }
        self.playing = playing
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard view.window != nil, let strands = resources.strands,
              let background = resources.background, let queue = resources.queue else { return }
        // A dropped drawable must not block the UI or queue unbounded GPU work.
        guard inFlight.wait(timeout: .now()) == .success else { return }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            inFlight.signal(); return
        }
        let now = CACurrentMediaTime()
        timeline.advance(delta: Float(now - previousFrame), level: targetLevel, running: playing)
        previousFrame = now
        var uniforms = Uniforms(viewport: .init(Float(max(1, view.drawableSize.width)), Float(max(1, view.drawableSize.height)), timeline.time, form.rawValue),
                                signal: .init(timeline.energy, 0, 0, 0),
                                color0: recipe.colors[0], color1: recipe.colors[1], color2: recipe.colors[2],
                                anchor0: recipe.anchors[0], anchor1: recipe.anchors[1], anchor2: recipe.anchors[2])
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        if form != .voice {
            encoder.setRenderPipelineState(background)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.setRenderPipelineState(strands)
        recipe.sheets.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 192 * 53 * 6, instanceCount: 2)
        encoder.endEncoding()
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.present(drawable)
        command.commit()
    }
}
