import Foundation
import Metal
import simd
import TransitCore

// U10 owns this file (CONTRACT §1.2, §4.2; Amendment 1 A-5; Amendment 2 W-2). Tile vertex/index buffers (rebuilt when
// `meshKey` changes), style textures (uploaded only when their bytes differ from the last upload), uniform layouts, the
// IsoAlphaAtlas and the dash textures. No layout maths: every value comes from RailCore.

/// `struct TileView { float4x4 modelViewProjectionMatrix; float tilePerPoint; }` (80 bytes with padding).
struct TileViewUniform {
    var modelViewProjectionMatrix: simd_float4x4   // tile-local tu → clip
    var tilePerPoint: Float                        // tu / pt
}

/// `struct LineStyle { float2 halfWidthRange; float2 normalOffsetRange; float imageWidth; float styleTextureColorPixelOffset; }`
/// (24 bytes).
struct LineStyleUniform {
    var halfWidthRange: SIMD2<Float>               // pt, already × 2.5
    var normalOffsetRange: SIMD2<Float>            // pt
    var imageWidth: Float                          // 128 × ribbonCrispness 0.8 = 102.4 (R-42 B2, GPU-007)
    var styleTextureColorPixelOffset: Float        // texture-x: 0.5 = one texel of the width-2 style texture

    /// `appendTransitLineCommandsToBuffer` @0x1cbb18744–4c: IsoAlphaAtlas width 128 × `[VKDebugSettings ribbonCrispness]`
    /// (runtime 0x42cccccd), written into the fill and casing Style (and so the patterned pass).
    static let imageWidth: Float = 128 * 0.8

    init(_ t: TileStyleTexture) {
        halfWidthRange = t.halfWidthRange; normalOffsetRange = t.normalOffsetRange
        imageWidth = Self.imageWidth; styleTextureColorPixelOffset = 0.5
    }
}

/// `struct Pattern { float4 color; float halfWidth; float distanceMultiplier; }` (32 bytes with padding), A-5.
struct PatternUniform {
    var color: SIMD4<Float>                        // 0x97 raw bytes as linear, straight alpha
    var halfWidth: Float                           // pt: PatternStyle.halfWidth · 2.5
    var distanceMultiplier: Float                  // 1/tu: ProceduralTextures.dashDistanceMultiplier (Sweep A2)

    /// Solid passes bind this; `transitLine_vertex` only forwards it into the unused pattern coordinate.
    static let none = PatternUniform(color: .zero, halfWidth: 0, distanceMultiplier: 0)

    init(color: SIMD4<Float>, halfWidth: Float, distanceMultiplier: Float) {
        self.color = color; self.halfWidth = halfWidth; self.distanceMultiplier = distanceMultiplier
    }

    init(_ p: PatternStyle, tilePerPoint: Float, contentScale: Float) {
        color = p.color.float4
        halfWidth = p.halfWidth * 2.5                                   // IsoAlphaAtlas inflation (CONTRACT §4.3)
        distanceMultiplier = ProceduralTextures.dashDistanceMultiplier(sum: p.dash.reduce(0, +), tilePerPoint: tilePerPoint,
                                                                       contentScale: contentScale)
    }
}

extension RGBA8 {
    /// Bytes → [0, 1] floats, straight alpha. The bytes are linear values (§20): the sRGB target encodes on store.
    var float4: SIMD4<Float> { SIMD4(Float(r), Float(g), Float(b), Float(a)) / 255 }
}

final class RibbonBuffers {
    /// GPU state of one tile of the current StyleFrame.
    final class Tile {
        let meshKey: UInt64
        let vertexBuffer: MTLBuffer?                // RibbonVertex, stride 40; nil for an empty mesh
        let indexBuffer: MTLBuffer?                 // UInt16 (every quad appends 6 indices = 12 bytes, 4-byte aligned)
        let sections: [(baseVertex: Int, indexRange: Range<Int>)]
        var fillTexture: MTLTexture?                // RGBA8Unorm, 2 × rows
        var casingTexture: MTLTexture?
        var fillBytes: [UInt8] = []                 // what fillTexture holds (hidden lines applied)
        var casingBytes: [UInt8] = []
        var fillStyle: LineStyleUniform
        var casingStyle: LineStyleUniform
        var reachPt: Float                          // pt: farthest a vertex can be displaced off its centreline (culling margin)

        /// GPU bytes held (cache cost).
        var bytes: Int {
            (vertexBuffer?.length ?? 0) + (indexBuffer?.length ?? 0) + fillBytes.count + casingBytes.count + 256
        }

        init(meshKey: UInt64, vertexBuffer: MTLBuffer?, indexBuffer: MTLBuffer?,
             sections: [(baseVertex: Int, indexRange: Range<Int>)], fillStyle: LineStyleUniform,
             casingStyle: LineStyleUniform) {
            self.meshKey = meshKey; self.vertexBuffer = vertexBuffer; self.indexBuffer = indexBuffer
            self.sections = sections; self.fillStyle = fillStyle; self.casingStyle = casingStyle; reachPt = 0
        }
    }


    let device: MTLDevice
    let alphaAtlas: MTLTexture
    /// GPU state per tile (TILE-DESIGN §3.2): a byte-budgeted LRU (budget injected at init —
    /// `TileCacheBudgets.gpuBytes` via `MetalRailRenderer`) so a tile seen again
    /// within the budget keeps its buffers (meshKey unchanged → no rebuild, W-7); the tiles of the frame are pinned and
    /// never evicted; evicted buffers are released on a background queue, never on main.
    let cache: TileCache<TileKey, Tile>
    /// The pinned tiles of the current frame.
    private(set) var tiles: [TileKey: Tile] = [:]
    private var dashTextures: [[Float]: MTLTexture] = [:]
    private let storage: MTLStorageMode

    private struct PreparedTileSig: Equatable {
        var key: TileKey
        var meshKey: UInt64
        var fillAddr: UnsafeRawPointer?
        var fillLen: Int
        var casingAddr: UnsafeRawPointer?
        var casingLen: Int
    }
    private var lastPreparedTiles: [PreparedTileSig] = []
    private var lastPreparedHidden: Set<LineIndex> = []

    init(device: MTLDevice, gpuBytes: Int) throws {
        self.device = device
        storage = .shared
        cache = TileCache<TileKey, Tile>(budget: gpuBytes,
                                         releaseQueue: DispatchQueue(label: "RailMetal.release", qos: .utility))
        alphaAtlas = try Self.makeAlphaAtlas(device: device, storage: storage)
    }

    /// `ProceduralTextures.isoAlphaAtlas(2.5)`: R8Unorm 128×128, 8 mip levels (CONTRACT §4.4).
    private static func makeAlphaAtlas(device: MTLDevice, storage: MTLStorageMode) throws -> MTLTexture {
        let levels = ProceduralTextures.isoAlphaAtlas(inflation: 2.5)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 128, height: 128, mipmapped: true)
        d.mipmapLevelCount = levels.count
        d.usage = .shaderRead
        d.storageMode = storage
        guard let t = device.makeTexture(descriptor: d) else { throw MetalRailRendererError.resource("alpha atlas") }
        for (l, bytes) in levels.enumerated() {
            let w = 128 >> l
            bytes.withUnsafeBytes {
                t.replace(region: MTLRegionMake2D(0, 0, w, w), mipmapLevel: l, withBytes: $0.baseAddress!, bytesPerRow: w)
            }
        }
        return t
    }

    /// Brings the GPU state up to `frame`: vertex/index buffers for tiles whose `meshKey` changed, a style texture only
    /// when its bytes (hidden lines applied) differ from the last upload (W-2), the LineStyle uniforms; tiles absent from
    /// the frame are dropped.
    func update(_ frame: StyleFrame, hiddenLines: Set<LineIndex>) {
        if hiddenLines == lastPreparedHidden, frame.tiles.count == lastPreparedTiles.count {
            var allMatch = true
            for s in lastPreparedTiles {
                guard let tf = frame.tiles[s.key],
                      tf.mesh.meshKey == s.meshKey,
                      tf.fill.bytes.count == s.fillLen,
                      tf.casing.bytes.count == s.casingLen,
                      tf.fill.bytes.withUnsafeBufferPointer({ UnsafeRawPointer($0.baseAddress) == s.fillAddr }),
                      tf.casing.bytes.withUnsafeBufferPointer({ UnsafeRawPointer($0.baseAddress) == s.casingAddr }) else {
                    allMatch = false
                    break
                }
            }
            if allMatch { return }
        }
        var current: [TileKey: Tile] = [:]
        var nextSigs: [PreparedTileSig] = []
        nextSigs.reserveCapacity(frame.tiles.count)
        for (key, tf) in frame.tiles {
            let tile: Tile
            let old = tiles[key] ?? cache.value(for: key)
            if let existing = old, existing.meshKey == tf.mesh.meshKey {
                tile = existing
            } else {
                tile = makeTile(tf)
                if let old {                                            // a new mesh keeps the textures its bytes still match
                    tile.fillTexture = old.fillTexture; tile.fillBytes = old.fillBytes
                    tile.casingTexture = old.casingTexture; tile.casingBytes = old.casingBytes
                }
            }
            current[key] = tile
            upload(tf.fill, mesh: tf.mesh, hidden: hiddenLines, bytes: &tile.fillBytes, texture: &tile.fillTexture)
            upload(tf.casing, mesh: tf.mesh, hidden: hiddenLines, bytes: &tile.casingBytes, texture: &tile.casingTexture)
            tile.fillStyle = LineStyleUniform(tf.fill)
            tile.casingStyle = LineStyleUniform(tf.casing)
            func hw(_ t: TileStyleTexture) -> Float { max(abs(t.halfWidthRange.x), abs(t.halfWidthRange.y)) }
            let halfWidth = max(hw(tf.fill), hw(tf.casing), tf.patterns.values.map { $0.halfWidth * 2.5 }.max() ?? 0)
            let offset = max(abs(tf.fill.normalOffsetRange.x), abs(tf.fill.normalOffsetRange.y),
                             abs(tf.casing.normalOffsetRange.x), abs(tf.casing.normalOffsetRange.y))
            tile.reachPt = 4 * (halfWidth + offset)                     // RibbonVertex.normal: |n| ≤ 4
            nextSigs.append(PreparedTileSig(
                key: key, meshKey: tf.mesh.meshKey,
                fillAddr: tf.fill.bytes.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) },
                fillLen: tf.fill.bytes.count,
                casingAddr: tf.casing.bytes.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) },
                casingLen: tf.casing.bytes.count
            ))
        }
        tiles = current
        lastPreparedTiles = nextSigs
        lastPreparedHidden = hiddenLines
        cache.pin(current.keys)
        for (key, tile) in current { cache.insert(tile, for: key, cost: tile.bytes) }
    }

    func purgeMemory() {
        tiles.removeAll()
        lastPreparedTiles.removeAll()
        lastPreparedHidden.removeAll()
        cache.pin([])
        cache.removeAll()
    }

    private func makeTile(_ tf: TileFrame) -> Tile {
        let m = tf.mesh
        precondition(MemoryLayout<RibbonVertex>.stride == 40, "RibbonVertex must be Apple's 40-byte DefaultVbo")
        let vb = device.immutableBuffer(copying: m.vertices)
        let ib = device.immutableBuffer(copying: m.indices)
        return Tile(meshKey: m.meshKey, vertexBuffer: vb, indexBuffer: ib, sections: m.sections,
                    fillStyle: LineStyleUniform(tf.fill), casingStyle: LineStyleUniform(tf.casing))
    }

    /// RGBA8Unorm 2 × rows, nearest-sampled; compare-before-write (W-2): a new texture is created only when the bytes
    /// differ from `bytes`. `DrawFilter.hiddenLines` uploads alpha 0 in those rows' colour texels (CONTRACT §4.5);
    /// layout and buffers are untouched.
    private func upload(_ t: TileStyleTexture, mesh: TileMesh, hidden: Set<LineIndex>, bytes stored: inout [UInt8],
                        texture: inout MTLTexture?) {
        let rows = t.bytes.count / 8
        let effectiveBytes: [UInt8]
        if hidden.isEmpty {
            effectiveBytes = t.bytes
        } else {
            var copy = t.bytes
            for (seg, row) in mesh.rowOf where row >= 0 && row < rows && hidden.contains(seg.line) { copy[row * 8 + 7] = 0 }
            effectiveBytes = copy
        }
        guard effectiveBytes != stored || (texture == nil && rows > 0) else { return }
        stored = effectiveBytes
        guard rows > 0 else { texture = nil; return }
        // A previous command buffer may still be sampling the old texture.
        texture = MetalPipelineFactory.makeTexture2D(
            device: device, pixelFormat: .rgba8Unorm, width: 2, height: rows,
            bytes: effectiveBytes, bytesPerRow: 8, storageMode: storage)
    }

    /// R8Unorm 1 × N pattern mask, one per pattern (Sweep A3: no contentScale).
    func dashTexture(pattern: [Float]) -> MTLTexture? {
        let key = pattern
        if let t = dashTextures[key] { return t }
        guard pattern.reduce(0, +) > 0 else { return nil }
        let bytes = ProceduralTextures.dashTexture(pattern: pattern)
        guard let tex = MetalPipelineFactory.makeTexture2D(
            device: device, pixelFormat: .r8Unorm, width: 1, height: bytes.count,
            bytes: bytes, bytesPerRow: 1, storageMode: storage) else { return nil }
        dashTextures[key] = tex
        return tex
    }
}
