import Foundation
import Metal
import simd

// §19 / R-39a / R-44: label parts drawn as GPU quads in the same pass (and render target) as the ribbons and icons. The
// host rasterises each label part once (its sprite cache) and hands the textures here; per frame only the quad list
// changes. Two pipelines (R-44 §1): glyphs straight alpha (GlyphWithNormalHalo), logos premultiplied (Icon).

/// One label part pass on screen.
public struct SpriteQuad {
    /// `fill` / `halo`: an RG8 text raster (coverage, distance); `image`: a premultiplied linear RGBA8 logo.
    public enum Pass: Int32 { case fill = 0, halo = 1, image = 2 }
    public var texture: MTLTexture
    public var uvOrigin: SIMD2<Float>
    public var uvSize: SIMD2<Float>
    public var centrePx: SIMD2<Float>
    public var sizePx: SIMD2<Float>
    public var angle: Float
    public var alpha: Float
    public var pass: Pass
    public var color: SIMD4<Float>          // raw stylesheet bytes / 255, used as linear (F1); unused for `image`
    public var haloTexels: Float            // h, atlas texels (R-44 §3)
    public var maxDistanceTexels: Float     // D, atlas texels
    public init(texture: MTLTexture, uvOrigin: SIMD2<Float> = .zero, uvSize: SIMD2<Float> = SIMD2(1, 1),
                centrePx: SIMD2<Float>, sizePx: SIMD2<Float>, angle: Float, alpha: Float,
                pass: Pass, color: SIMD4<Float> = .zero, haloTexels: Float = 0, maxDistanceTexels: Float = 1) {
        self.texture = texture; self.uvOrigin = uvOrigin; self.uvSize = uvSize
        self.centrePx = centrePx; self.sizePx = sizePx; self.angle = angle; self.alpha = alpha
        self.pass = pass; self.color = color; self.haloTexels = haloTexels; self.maxDistanceTexels = maxDistanceTexels
    }
}

/// One placed label part, for `SpriteQuad.drawOrder`.
public struct LabelPart {
    public var label: Int                   // parts of one label are consecutive
    public var isText: Bool                 // text raster (halo + fill) or image (logo)
    public var hasHalo: Bool
    public init(label: Int, isText: Bool, hasHalo: Bool) { self.label = label; self.isText = isText; self.hasHalo = hasHalo }
}

extension SpriteQuad {
    /// C1 (`LabelRenderer::renderLayers`: halo @0x1cae161d8, then fill @0x1cae16268; R-39a §3.2): per label, the halo
    /// pass of every text part, then the fill pass of every text part, then its logos (the Icon draws follow the glyph
    /// draws, R-44 §1); labels in placement order. Returns (part index, pass).
    public static func drawOrder(_ parts: [LabelPart]) -> [(part: Int, pass: Pass)] {
        var out: [(part: Int, pass: Pass)] = []
        out.reserveCapacity(parts.count * 2)
        var i = 0
        while i < parts.count {
            var j = i
            while j < parts.count, parts[j].label == parts[i].label { j += 1 }
            for k in i..<j where parts[k].isText && parts[k].hasHalo { out.append((k, .halo)) }
            for k in i..<j where parts[k].isText { out.append((k, .fill)) }
            for k in i..<j where !parts[k].isText { out.append((k, .image)) }
            i = j
        }
        return out
    }
}

/// `struct SpriteInstance` of LabelSprite.metal (80 bytes).
struct SpriteInstance {
    var color: SIMD4<Float>
    var centre: SIMD2<Float>
    var halfSize: SIMD2<Float>
    var axis: SIMD2<Float>
    var uvOrigin: SIMD2<Float>
    var uvSize: SIMD2<Float>
    var alpha: Float
    var haloTexels: Float
    var maxDistance: Float
    var pass: Int32
    var _pad: SIMD2<Float> = .zero
}

final class SpriteRenderer {
    let glyphPipeline: MTLRenderPipelineState
    let imagePipeline: MTLRenderPipelineState
    private var instanceScratch: [SpriteInstance] = []

    init(device: MTLDevice, pixelFormat: MTLPixelFormat, sampleCount: Int) throws {
        let lib = try MetalRailRenderer.makeLibrary(device: device, shader: "LabelSprite")
        let v = try MetalPipelineFactory.function(lib, "labelSprite_vertex")
        glyphPipeline = try MetalPipelineFactory.makePipeline(
            device: device, vertex: v, fragment: try MetalPipelineFactory.function(lib, "labelGlyph_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount, premultipliedRGB: false)
        imagePipeline = try MetalPipelineFactory.makePipeline(
            device: device, vertex: v, fragment: try MetalPipelineFactory.function(lib, "labelImage_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount, premultipliedRGB: true)
    }

    func encode(_ quads: [SpriteQuad], encoder: MTLRenderCommandEncoder, drawableSizePx: SIMD2<Int>,
                pool: MetalBufferPool, passIndex: UInt64, completedPass: UInt64) {
        guard !quads.isEmpty else { return }
        instanceScratch.removeAll(keepingCapacity: true)
        if instanceScratch.capacity < quads.count { instanceScratch.reserveCapacity(quads.count) }
        for q in quads {
            let axis: SIMD2<Float> = q.angle == 0 ? SIMD2(1, 0) : SIMD2(cos(q.angle), sin(q.angle))
            instanceScratch.append(SpriteInstance(
                color: q.color, centre: q.centrePx, halfSize: q.sizePx * 0.5,
                axis: axis, uvOrigin: q.uvOrigin, uvSize: q.uvSize, alpha: q.alpha,
                haloTexels: q.haloTexels, maxDistance: q.maxDistanceTexels, pass: q.pass.rawValue
            ))
        }
        guard let ib = instanceScratch.withUnsafeBytes({
            pool.upload($0, passIndex: passIndex, completedPass: completedPass)
        }) else { return }

        var u = SIMD2(Float(drawableSizePx.x), Float(drawableSizePx.y)) * 0.5
        encoder.setVertexBuffer(ib, offset: 0, index: 0)
        encoder.setVertexBytes(&u, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)

        var boundPipeline: MTLRenderPipelineState?
        var boundTexture: MTLTexture?
        var i = 0
        while i < quads.count {
            let q = quads[i]
            let p = q.pass == .image ? imagePipeline : glyphPipeline
            let tex = q.texture
            var j = i + 1
            while j < quads.count {
                let nq = quads[j]
                let np = nq.pass == .image ? imagePipeline : glyphPipeline
                guard np === p && nq.texture === tex else { break }
                j += 1
            }
            if boundPipeline !== p { encoder.setRenderPipelineState(p); boundPipeline = p }
            if boundTexture !== tex { encoder.setFragmentTexture(tex, index: 0); boundTexture = tex }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                   instanceCount: j - i, baseInstance: i)
            i = j
        }
    }
}
