import MetalKit
import MetalPerformanceShaders
import SwiftUI
import os

/// Shared with AmberOrb.metal, kept as aligned SIMD4 values
nonisolated struct AmberOrbUniforms {
    var motion: SIMD4<Float>
    var view: SIMD4<Float>
    var deep = SIMD4<Float>(0.0, 0.030713, 0.084376, 0)
    var mid = SIMD4<Float>(0.003035, 0.068478, 0.171441, 0)
    var light = SIMD4<Float>(0.417885, 0.737910, 0.879622, 0)
    var absorption = SIMD4<Float>(8.0, 2.4, 1.1, 0)
}

@MainActor final class AmberOrbRenderer: NSObject, MTKViewDelegate {
    private let queue: any MTLCommandQueue
    private let petalsPipeline: any MTLRenderPipelineState
    private let reflectionPipeline: any MTLRenderPipelineState
    private let nearestSurface: any MTLDepthStencilState
    private let compositePipeline: any MTLRenderPipelineState
    private let radiancePipeline: any MTLRenderPipelineState
    private let bloomFilter: MPSImageGaussianBlur
    private let vertices: any MTLBuffer
    private let indices: any MTLBuffer
    private let indexCount: Int
    private var colorTexture: (any MTLTexture)?
    private var transmissionTexture: (any MTLTexture)?
    private var reflectionTexture: (any MTLTexture)?
    private var depthTexture: (any MTLTexture)?
    private var radianceTexture: (any MTLTexture)?
    private var brightTexture: (any MTLTexture)?
    private var bloomTexture: (any MTLTexture)?
    private var lastFrame: CFTimeInterval?
    private(set) var elapsed: Float = 0
    private var response = VoiceOrbResponse()
    private var sampleRevision = -1
    private var heldVoice = VoiceOrbResponse.Frame(energy: 0, accent: 0, flow: 0)
    var reducedMotion = false
    var yaw: Float = 0
    var pitch: Float = 0
    var fixedTime: Float?
    var fixedVoice: VoiceOrbResponse.Frame?
    var transparentBackground = false
    var palette: MeminaOrbPalette?
    var isMoving = true
    nonisolated private static let logger = Logger(subsystem: "tech.memina.showcase", category: "AmberOrb")

    init(device: any MTLDevice) throws {
        guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else {
            throw RenderError.unavailable
        }
        self.queue = queue
        let petals = MTLRenderPipelineDescriptor()
        petals.vertexFunction = library.makeFunction(name: "amberPetalVertex")
        petals.fragmentFunction = library.makeFunction(name: "amberPetalFragment")
        petals.colorAttachments[0].pixelFormat = .rgba16Float
        petals.colorAttachments[0].isBlendingEnabled = true
        petals.colorAttachments[0].sourceRGBBlendFactor = .one
        petals.colorAttachments[0].destinationRGBBlendFactor = .one
        petals.colorAttachments[0].sourceAlphaBlendFactor = .one
        petals.colorAttachments[0].destinationAlphaBlendFactor = .one
        petals.colorAttachments[1].pixelFormat = .r16Float
        petals.colorAttachments[1].isBlendingEnabled = true
        petals.colorAttachments[1].sourceRGBBlendFactor = .zero
        petals.colorAttachments[1].destinationRGBBlendFactor = .oneMinusSourceAlpha
        petals.colorAttachments[1].sourceAlphaBlendFactor = .zero
        petals.colorAttachments[1].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        petalsPipeline = try device.makeRenderPipelineState(descriptor: petals)
        let reflection = MTLRenderPipelineDescriptor()
        reflection.vertexFunction = library.makeFunction(name: "amberPetalVertex")
        reflection.fragmentFunction = library.makeFunction(name: "amberReflectionFragment")
        reflection.colorAttachments[0].pixelFormat = .rgba16Float
        reflection.depthAttachmentPixelFormat = .depth32Float
        reflectionPipeline = try device.makeRenderPipelineState(descriptor: reflection)
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let nearestSurface = device.makeDepthStencilState(descriptor: depth) else {
            throw RenderError.unavailable
        }
        self.nearestSurface = nearestSurface
        let composite = MTLRenderPipelineDescriptor()
        composite.vertexFunction = library.makeFunction(name: "amberCompositeVertex")
        composite.fragmentFunction = library.makeFunction(name: "amberCompositeFragment")
        composite.colorAttachments[0].pixelFormat = .bgra8Unorm
        compositePipeline = try device.makeRenderPipelineState(descriptor: composite)
        let radiance = MTLRenderPipelineDescriptor()
        radiance.vertexFunction = library.makeFunction(name: "amberCompositeVertex")
        radiance.fragmentFunction = library.makeFunction(name: "amberRadianceFragment")
        radiance.colorAttachments[0].pixelFormat = .rgba16Float
        radiance.colorAttachments[1].pixelFormat = .rgba16Float
        radiancePipeline = try device.makeRenderPipelineState(descriptor: radiance)
        bloomFilter = MPSImageGaussianBlur(device: device, sigma: 6)
        bloomFilter.edgeMode = .clamp

        let rows = 96, columns = 40
        var coordinates: [SIMD2<Float>] = []
        var triangles: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                coordinates.append(SIMD2(Float(row) / Float(rows), Float(column) / Float(columns) * .pi * 2))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column)
                let b = a + UInt32(columns + 1)
                triangles.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
            }
        }
        guard let vertices = device.makeBuffer(bytes: coordinates, length: coordinates.count * MemoryLayout<SIMD2<Float>>.stride),
              let indices = device.makeBuffer(bytes: triangles, length: triangles.count * MemoryLayout<UInt32>.stride) else {
            throw RenderError.unavailable
        }
        self.vertices = vertices
        self.indices = indices
        indexCount = triangles.count
        super.init()
    }

    enum RenderError: Error { case unavailable }

    func reset() { elapsed = 0; lastFrame = nil }

    func receive(level: Double, peak: Double, revision: Int) {
        guard sampleRevision != revision else { return }
        sampleRevision = revision
        response.receive(level: level, peak: peak, at: CACurrentMediaTime())
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        guard let device = view.device, size.width > 0, size.height > 0 else { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
            width: Int(size.width), height: Int(size.height), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        colorTexture = device.makeTexture(descriptor: descriptor)
        reflectionTexture = device.makeTexture(descriptor: descriptor)
        radianceTexture = device.makeTexture(descriptor: descriptor)
        brightTexture = device.makeTexture(descriptor: descriptor)
        descriptor.usage = [.shaderRead, .shaderWrite]
        bloomTexture = device.makeTexture(descriptor: descriptor)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.pixelFormat = .r16Float
        transmissionTexture = device.makeTexture(descriptor: descriptor)
        descriptor.pixelFormat = .depth32Float
        descriptor.usage = .renderTarget
        depthTexture = device.makeTexture(descriptor: descriptor)
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable, let target = view.currentRenderPassDescriptor else { return }
        if colorTexture == nil { mtkView(view, drawableSizeWillChange: view.drawableSize) }
        guard let colorTexture, let transmissionTexture, let reflectionTexture, let depthTexture,
              let radianceTexture, let brightTexture, let bloomTexture,
              let command = queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        if let fixedVoice { heldVoice = fixedVoice }
        else if isMoving || reducedMotion { heldVoice = response.frame(at: now, reducedMotion: reducedMotion) }
        if isMoving, let lastFrame { elapsed += Float(min(0.05, now - lastFrame)) * (1 + Float(heldVoice.energy) * 0.65) }
        lastFrame = now
        var uniforms = AmberOrbUniforms(motion: SIMD4(fixedTime ?? elapsed, Float(heldVoice.energy), Float(heldVoice.accent), reducedMotion ? 1 : 0),
                                       view: SIMD4(yaw, pitch, Float(view.drawableSize.width / view.drawableSize.height), transparentBackground ? 1 : 0))
        if let palette {
            let emission = palette.emission
            uniforms.deep = emission.halo * 0.14
            uniforms.mid = emission.particle * 0.18
            uniforms.light = (emission.secondary * 0.45 + emission.core * 0.55) * 0.88
            uniforms.absorption = SIMD4<Float>(repeating: 1.2) + (SIMD4<Float>(repeating: 1) - emission.particle) * 6
        }
        let inner = MTLRenderPassDescriptor()
        inner.colorAttachments[0].texture = colorTexture
        inner.colorAttachments[0].loadAction = .clear
        inner.colorAttachments[0].storeAction = .store
        inner.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        inner.colorAttachments[1].texture = transmissionTexture
        inner.colorAttachments[1].loadAction = .clear
        inner.colorAttachments[1].storeAction = .store
        inner.colorAttachments[1].clearColor = MTLClearColorMake(1, 1, 1, 1)
        guard let encoder = command.makeRenderCommandEncoder(descriptor: inner) else { return }
        encoder.label = "Amber folded membranes"
        encoder.setRenderPipelineState(petalsPipeline)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32,
                                      indexBuffer: indices, indexBufferOffset: 0, instanceCount: 17)
        encoder.endEncoding()
        // Surface reflection belongs to the first visible interface, independently of
        // the order-independent light transmitted through all underlying membranes.
        let front = MTLRenderPassDescriptor()
        front.colorAttachments[0].texture = reflectionTexture
        front.colorAttachments[0].loadAction = .clear
        front.colorAttachments[0].storeAction = .store
        front.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        front.depthAttachment.texture = depthTexture
        front.depthAttachment.loadAction = .clear
        front.depthAttachment.storeAction = .dontCare
        front.depthAttachment.clearDepth = 1
        guard let reflection = command.makeRenderCommandEncoder(descriptor: front) else { return }
        reflection.label = "Amber nearest glass interface"
        reflection.setRenderPipelineState(reflectionPipeline)
        reflection.setDepthStencilState(nearestSurface)
        reflection.setCullMode(.none)
        reflection.setVertexBuffer(vertices, offset: 0, index: 0)
        reflection.setVertexBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 1)
        reflection.setFragmentBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 0)
        reflection.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32,
                                         indexBuffer: indices, indexBufferOffset: 0, instanceCount: 17)
        reflection.endEncoding()
        let light = MTLRenderPassDescriptor()
        light.colorAttachments[0].texture = radianceTexture
        light.colorAttachments[1].texture = brightTexture
        for index in 0...1 {
            light.colorAttachments[index].loadAction = .dontCare
            light.colorAttachments[index].storeAction = .store
        }
        guard let resolve = command.makeRenderCommandEncoder(descriptor: light) else { return }
        resolve.label = "Amber transmitted radiance and bright pass"
        resolve.setRenderPipelineState(radiancePipeline)
        resolve.setVertexBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 0)
        resolve.setFragmentTexture(colorTexture, index: 0)
        resolve.setFragmentTexture(transmissionTexture, index: 1)
        resolve.setFragmentTexture(reflectionTexture, index: 2)
        resolve.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        resolve.endEncoding()
        bloomFilter.encode(commandBuffer: command, sourceTexture: brightTexture, destinationTexture: bloomTexture)
        guard let surface = command.makeRenderCommandEncoder(descriptor: target) else { return }
        surface.label = "Amber transmission and skin"
        surface.setRenderPipelineState(compositePipeline)
        surface.setVertexBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 0)
        surface.setFragmentTexture(radianceTexture, index: 0)
        surface.setFragmentTexture(bloomTexture, index: 1)
        surface.setFragmentBytes(&uniforms, length: MemoryLayout<AmberOrbUniforms>.stride, index: 0)
        surface.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        surface.endEncoding()
        command.present(drawable)
        command.addCompletedHandler { command in
            if let error = command.error { Self.logger.error("Orb render failed: \(error.localizedDescription)") }
        }
        command.commit()
    }
}

struct AmberOrbCanvas: UIViewRepresentable {
    var moving: Bool
    var level: Double = 0
    var peak: Double = 0
    var sampleRevision = 0
    var reducedMotion = false
    var yaw: Float = 0
    var pitch: Float = 0
    var resetID = 0
    var fixedTime: Float?
    var fixedVoice: VoiceOrbResponse.Frame?
    var active = true
    var transparentBackground = false
    var palette: MeminaOrbPalette?

    final class Coordinator {
        var renderer: AmberOrbRenderer?
        var resetID = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = AmberOrbMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.backgroundColor = transparentBackground ? .clear : .black
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, transparentBackground ? 0 : 1)
        view.preferredFramesPerSecond = 60
        view.isOpaque = !transparentBackground
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Memina orb"
        view.accessibilityIdentifier = "components-amber-orb"
        if let device = view.device, let renderer = try? AmberOrbRenderer(device: device) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        } else {
            view.accessibilityLabel = "Orb rendering unavailable"
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        guard let renderer = context.coordinator.renderer else { return }
        renderer.isMoving = moving && active
        renderer.reducedMotion = reducedMotion
        if active && fixedVoice == nil { renderer.receive(level: level, peak: peak, revision: sampleRevision) }
        renderer.yaw = yaw
        renderer.pitch = pitch
        renderer.fixedTime = fixedTime
        renderer.fixedVoice = fixedVoice
        renderer.transparentBackground = transparentBackground
        renderer.palette = palette
        if context.coordinator.resetID != resetID {
            renderer.reset()
            context.coordinator.resetID = resetID
        }
        view.isPaused = !moving || !active
        view.enableSetNeedsDisplay = !moving || !active
        view.accessibilityValue = moving ? "Animating" : "Paused"
        if !moving && active { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
        coordinator.renderer = nil
    }
}

private final class AmberOrbMetalView: MTKView {
    override func layoutSubviews() {
        super.layoutSubviews()
        if isPaused { setNeedsDisplay() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && isPaused { setNeedsDisplay() }
    }
}
