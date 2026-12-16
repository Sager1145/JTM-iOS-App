import Metal
import TransitCore

/// One resolved rail overlay. The basemap is never captured or dimmed.
/// Every tick projects its corners through the live camera, including during a reversal.
struct ZoomOverlay {
    let texture: MTLTexture
    let camera: CameraState
    let start: Double

    static func pipeline(device: MTLDevice, library: MTLLibrary, format: MTLPixelFormat,
                         samples: Int) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = try MetalPipelineFactory.function(library, "zoomOverlay_vertex")
        descriptor.fragmentFunction = try MetalPipelineFactory.function(library, "zoomOverlay_fragment")
        descriptor.rasterSampleCount = samples
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = format
        // Mix the two *completed* layers once. Source-over would darken overlaps
        // and leave a dip in opacity even for a line common to both levels.
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .blendAlpha
        attachment.sourceAlphaBlendFactor = .blendAlpha
        attachment.destinationRGBBlendFactor = .oneMinusBlendAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusBlendAlpha
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    static func weight(elapsed: Double, zoomDelta: Double) -> Float {
        // Also retire a snapshot during a fast pinch before its pixels stretch too far.
        let t = min(1, max(0, elapsed / 0.22, abs(zoomDelta) / 0.65))
        return Float(1 - t * t * (3 - 2 * t))
    }

    static func clipPoint(_ uv: Vec2, from: CameraState, to: CameraState) -> SIMD2<Float> {
        let p = to.view(from.map(uv * from.viewportPt)) / to.viewportPt
        return SIMD2(Float(2 * p.x - 1), Float(1 - 2 * p.y))
    }

    func draw(on encoder: MTLRenderCommandEncoder, pipeline: MTLRenderPipelineState,
              camera live: CameraState, weight: Float) {
        guard weight > 0 else { return }
        var corners = (Self.clipPoint(.zero, from: camera, to: live),
                       Self.clipPoint(Vec2(1, 0), from: camera, to: live),
                       Self.clipPoint(Vec2(0, 1), from: camera, to: live),
                       Self.clipPoint(Vec2(1, 1), from: camera, to: live))
        encoder.setRenderPipelineState(pipeline)
        encoder.setBlendColor(red: 0, green: 0, blue: 0, alpha: weight)
        encoder.setVertexBytes(&corners, length: MemoryLayout.size(ofValue: corners), index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}
