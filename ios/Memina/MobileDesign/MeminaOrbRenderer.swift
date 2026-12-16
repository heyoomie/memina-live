import MetalKit
import MetalPerformanceShaders
import SwiftUI
import ThinkingOrbsKit
import os

struct MeminaAssistantOrb: View {
    let size: CGFloat
    var palette: MeminaOrbPalette = .ice
    var style: MeminaOrbStyle = .thinking
    var reduceMotionOverride = false
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    var body: some View {
        Group {
            if style == .thinking {
                // Libraries.dev's hero labelled Thinking is the original composing/64
                // preset. Keep its geometry, neutral ink and speed without a tint.
                ThinkingOrb(state: .composing, size: .px64, theme: .dark,
                            paused: !visible || scenePhase != .active || reduceMotion || reduceMotionOverride,
                            displaySize: Double(size))
            } else if style == .thought {
                MeminaThoughtOrb(size: size, reduceMotionOverride: reduceMotionOverride, palette: palette)
            } else if style == .glass {
                AmberOrbCanvas(moving: visible && scenePhase == .active && !reduceMotion && !reduceMotionOverride,
                               reducedMotion: reduceMotion || reduceMotionOverride,
                               fixedTime: reduceMotion || reduceMotionOverride ? 0.55 : nil,
                               active: visible && scenePhase == .active,
                               transparentBackground: true, palette: palette)
                    .frame(width: size, height: size)
            } else {
                MeminaProceduralOrb(playing: visible && scenePhase == .active && !reduceMotion && !reduceMotionOverride,
                                    palette: palette)
                    .frame(width: size * 1.25, height: size * 1.25)
                    .frame(width: size, height: size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
    }
}

private struct MeminaProceduralOrb: UIViewRepresentable {
    let playing: Bool
    let palette: MeminaOrbPalette

    func makeCoordinator() -> MeminaParticleRenderer { MeminaParticleRenderer() }

    func makeUIView(context: Context) -> MTKView {
        let view = MeminaParticleView(frame: .zero, device: context.coordinator.device)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.enableSetNeedsDisplay = !playing
        view.isPaused = !playing
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.emission = palette.emission
        context.coordinator.setPlaying(playing)
        view.enableSetNeedsDisplay = !playing
        view.isPaused = !playing
        if !playing { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: MeminaParticleRenderer) {
        view.isPaused = true
        view.delegate = nil
    }
}

private final class MeminaParticleView: MTKView {
    override func layoutSubviews() {
        super.layoutSubviews()
        // A paused renderer still needs its first frame after SwiftUI supplies a size
        if isPaused { setNeedsDisplay() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && isPaused { setNeedsDisplay() }
    }
}

private final class MeminaParticleRenderer: NSObject, @preconcurrency MTKViewDelegate {
    let device = MTLCreateSystemDefaultDevice()
    var emission = MeminaOrbPalette.ice.emission
    private var queue: MTLCommandQueue?
    private var particles: MTLRenderPipelineState?
    private var glow: MTLRenderPipelineState?
    private var composite: MTLRenderPipelineState?
    private var field: MTLTexture?
    private var soft: MTLTexture?
    private var bloom: MTLTexture?
    private var focusBlur: MPSImageGaussianBlur?
    private var bloomBlur: MPSImageGaussianBlur?
    private var started = CACurrentMediaTime()
    private var pausedAt: CFTimeInterval?
    private var wantsPlayback = false

    override init() {
        super.init()
        pausedAt = started
        guard let device, let library = device.makeDefaultLibrary() else { return }
        queue = device.makeCommandQueue()
        do {
            particles = try pipeline(device, library, vertex: "meminaParticleVertex", fragment: "meminaParticleFragment", format: .rgba16Float)
            glow = try pipeline(device, library, vertex: "meminaGlowVertex", fragment: "meminaGlowFragment", format: .rgba16Float)
            composite = try pipeline(device, library, vertex: "meminaGlowVertex", fragment: "meminaCompositeFragment", format: .bgra8Unorm)
        } catch {
            assertionFailure("Particle renderer pipeline: \(error)")
        }
    }

    private func pipeline(_ device: MTLDevice, _ library: MTLLibrary, vertex: String,
                          fragment: String, format: MTLPixelFormat) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = format
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .one
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func setPlaying(_ playing: Bool) {
        guard playing != wantsPlayback else { return }
        let now = CACurrentMediaTime()
        if playing, let pausedAt { started += now - pausedAt }
        pausedAt = playing ? nil : now
        wantsPlayback = playing
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let device, let particles, let glow, let composite,
              let buffer = queue?.makeCommandBuffer() else { return }
        let width = drawable.texture.width, height = drawable.texture.height
        if field?.width != width || field?.height != height {
            let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                width: width, height: height, mipmapped: false)
            texture.usage = [.renderTarget, .shaderRead, .shaderWrite]
            texture.storageMode = .private
            field = device.makeTexture(descriptor: texture)
            soft = device.makeTexture(descriptor: texture)
            bloom = device.makeTexture(descriptor: texture)
            focusBlur = MPSImageGaussianBlur(device: device, sigma: max(0.6, Float(width) * 0.0025))
            bloomBlur = MPSImageGaussianBlur(device: device, sigma: max(1, Float(width) * 0.017))
            focusBlur?.edgeMode = .zero
            bloomBlur?.edgeMode = .zero
        }
        guard let field, let soft, let bloom, let focusBlur, let bloomBlur else { return }
        let particlePass = MTLRenderPassDescriptor()
        particlePass.colorAttachments[0].texture = field
        particlePass.colorAttachments[0].loadAction = .clear
        particlePass.colorAttachments[0].storeAction = .store
        particlePass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: particlePass) else { return }
        let now = pausedAt ?? CACurrentMediaTime()
        var parameters = SIMD4<Float>(Float(now - started), Float(view.drawableSize.width),
                                      Float(view.drawableSize.height), 0)
        encoder.setVertexBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setFragmentBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        var palette = emission
        encoder.setFragmentBytes(&palette, length: MemoryLayout<MeminaOrbEmission>.stride, index: 1)
        encoder.setRenderPipelineState(glow)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.setRenderPipelineState(particles)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 3800)
        encoder.endEncoding()
        focusBlur.encode(commandBuffer: buffer, sourceTexture: field, destinationTexture: soft)
        bloomBlur.encode(commandBuffer: buffer, sourceTexture: field, destinationTexture: bloom)
        guard let final = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        final.setRenderPipelineState(composite)
        final.setFragmentBytes(&palette, length: MemoryLayout<MeminaOrbEmission>.stride, index: 1)
        final.setFragmentTexture(field, index: 0)
        final.setFragmentTexture(soft, index: 1)
        final.setFragmentTexture(bloom, index: 2)
        final.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        final.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}
