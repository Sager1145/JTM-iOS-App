import Foundation
import Metal
import simd
import TransitCore

// GPU-instanced station icon renderer (All-Lines dots/capsules). Shares
// `CameraProjectionUniforms` and immutable instance uploads with `TripLayer`.

/// `struct NodeUniforms` of TransitNode.metal (48 bytes): shared 40-byte camera projection + atlasSize.
struct NodeUniforms {
    var projection: CameraProjectionUniforms
    var atlasSize: SIMD2<Float>

    init(camera: CameraState, originMp: Vec2, drawableSizePx: SIMD2<Int>, atlasSize: SIMD2<Float>) {
        self.projection = CameraProjectionUniforms(camera: camera, originMp: originMp, drawableSizePx: drawableSizePx)
        self.atlasSize = atlasSize
    }
}

/// `struct IconInstance` of TransitNode.metal (112 bytes).
struct IconInstance {
    static let snap: UInt32 = 1
    static let capsule: UInt32 = 2

    var anchor: SIMD2<Float>
    var mapVec: SIMD2<Float>
    var pre: SIMD2<Float>
    var post: SIMD2<Float>
    var size: SIMD2<Float>
    var uvOrigin: SIMD2<Float>
    var uvSize: SIMD2<Float>
    var flags: UInt32
    var alphaIndex: UInt32
    var primary: SIMD4<Float>
    var secondary: SIMD4<Float>
    var brightness: Float
    var extent: Float
}

struct InstanceRun { var fragment: StationIconRenderer.Fragment; var first: Int; var count: Int }

struct IconInstances {
    var instances: [IconInstance] = []
    var runs: [InstanceRun] = []
    var originMp: Vec2 = .zero
    var labelKeys: [String] = []
}

final class StationIconRenderer {
    enum Fragment { case colorized, rgb }

    final class Atlas {
        let texture: MTLTexture
        let includesMultiPOI: Bool
        fileprivate let rects: [String: (origin: SIMD2<Int>, size: SIMD2<Int>)]
        fileprivate init(texture: MTLTexture, includesMultiPOI: Bool, rects: [String: (origin: SIMD2<Int>, size: SIMD2<Int>)]) {
            self.texture = texture; self.includesMultiPOI = includesMultiPOI; self.rects = rects
        }
        fileprivate func rect(key: UInt32, value: UInt8, sizeGroup: Int) -> (origin: SIMD2<Int>, size: SIMD2<Int>)? {
            rects["0x\(String(key, radix: 16))/\(value)/\(sizeGroup)"]
        }
        fileprivate func multiPOI(key: String) -> (origin: SIMD2<Int>, size: SIMD2<Int>)? {
            rects[key]
        }
    }

    private let device: MTLDevice
    private var atlases: [Int: Atlas] = [:]

    init(device: MTLDevice) { self.device = device }

    /// Shelf-packs station dot artwork at `contentScale`. MultiPOI operator icons are skipped
    /// unless actually needed (`includeMultiPOI == true`), saving ~4 MB RGBA8 texture & startup work
    /// under JTM's `stationDotsOnly` profile.
    func atlas(contentScale: Double, includeMultiPOI: Bool) throws -> Atlas {
        let scale = StationArtwork.artScale(contentScale: contentScale)
        if let a = atlases[scale], !includeMultiPOI || a.includesMultiPOI { return a }
        var groups: [(keys: [String], art: StationArt)] = StationArtwork.allArt(contentScale: contentScale).map {
            ([String($0.name.drop { $0 != "/" }.dropFirst())], $0.art)
        }
        if includeMultiPOI {
            groups.append(contentsOf: StationArtwork.allMultiPOIOperatorGroups(contentScale: contentScale))
        }
        let width = groups.count > 64 ? 1024 : 256, pad = 2
        var rects: [String: (origin: SIMD2<Int>, size: SIMD2<Int>)] = [:]
        var origins: [SIMD2<Int>] = []
        origins.reserveCapacity(groups.count)
        var x = pad, y = pad, shelf = 0
        for g in groups {
            let sz = g.art.size
            if x + sz.x + pad > width { x = pad; y += shelf + pad; shelf = 0 }
            let o = SIMD2(x, y)
            origins.append(o)
            for k in g.keys { rects[k] = (o, sz) }
            x += sz.x + pad
            shelf = max(shelf, sz.y)
        }
        let height = max(1, y + shelf + pad)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (g, o) in zip(groups, origins) {
            let art = g.art
            for row in 0..<art.size.y {
                let src = row * art.size.x * 4, dst = ((o.y + row) * width + o.x) * 4
                bytes.replaceSubrange(dst..<(dst + art.size.x * 4), with: art.rgba[src..<(src + art.size.x * 4)])
            }
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: d) else { throw MetalRailRendererError.resource("icon atlas") }
        bytes.withUnsafeBytes {
            tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: $0.baseAddress!,
                        bytesPerRow: width * 4)
        }
        let a = Atlas(texture: tex, includesMultiPOI: includeMultiPOI, rects: rects)
        atlases[scale] = a
        return a
    }

    static func instances(markers: [StationMarker], atlas: Atlas, contentScale cs: Double) -> IconInstances {
        var lo = Vec2(.infinity, .infinity), hi = Vec2(-.infinity, -.infinity)
        func extend(_ v: Vec2) { lo = pointwiseMin(lo, v); hi = pointwiseMax(hi, v) }
        for m in markers where m.icon != .none {
            extend(m.anchor)
            for d in m.dots { if let b = d.base { extend(b) } }
        }
        var out = IconInstances()
        out.originMp = lo.x <= hi.x ? (lo + hi) / 2 : .zero
        let origin = out.originMp
        func off(_ mp: Vec2) -> SIMD2<Float> { SIMD2(Float(mp.x - origin.x), Float(mp.y - origin.y)) }

        var streams: [[IconInstance]] = [[], [], [], [], []]
        var emitted = false
        var index = 0
        func emit(_ stream: Int, anchor: Vec2, mapVec: Vec2f = .zero, extent: Float = 0, pre: SIMD2<Float> = .zero,
                  post: SIMD2<Float>, size: SIMD2<Float>, uvOrigin: SIMD2<Float>, uvSize: SIMD2<Float>, flags: UInt32,
                  primary: SIMD4<Float>, secondary: SIMD4<Float>, brightness: Float) {
            streams[stream].append(IconInstance(anchor: off(anchor), mapVec: mapVec, pre: pre, post: post, size: size,
                                                uvOrigin: uvOrigin, uvSize: uvSize, flags: flags,
                                                alphaIndex: UInt32(index), primary: primary, secondary: secondary,
                                                brightness: brightness, extent: extent))
            emitted = true
        }
        func f2(_ v: SIMD2<Int>) -> SIMD2<Float> { SIMD2(Float(v.x), Float(v.y)) }

        for m in markers where m.icon != .none {
            emitted = false
            let byte = UInt8(min(255, Int(m.style.brightness * 100)))
            let brightness = Float(byte) / 255
            let secondary = m.style.ring.float4
            let white = SIMD4<Float>(1, 1, 1, 1)

            if m.icon == .multiPOI {
                let keys = m.multiPOIIcons.isEmpty ? ["TRANSIT-Fallback/\(m.sizeGroup)"] : m.multiPOIIcons
                let rects = keys.compactMap { atlas.multiPOI(key: $0) }
                guard !rects.isEmpty else { continue }
                let gapPx = Float((Double(StationArtwork.multiPOIGapPt) * cs).rounded())
                let totalW = rects.reduce(Float(0)) { $0 + Float($1.size.x) } + gapPx * Float(rects.count - 1)
                var cum: Float = 0
                for r in rects {
                    emit(4, anchor: m.anchor, pre: SIMD2(-totalW * 0.5, -Float(r.size.y) * 0.5), post: SIMD2(cum, 0),
                         size: f2(r.size), uvOrigin: f2(r.origin), uvSize: f2(r.size), flags: IconInstance.snap,
                         primary: white, secondary: secondary, brightness: brightness)
                    cum += Float(r.size.x) + gapPx
                }
            } else if let art = atlas.rect(key: m.atlasKey, value: m.iconValue, sizeGroup: m.sizeGroup) {
                let s = m.style.imageScale
                func anchored(_ stream: Int, anchor: Vec2, dir: Vec2f, extent: Float, primary: SIMD4<Float>) {
                    let a = StationArtwork.anchor(size: art.size)
                    emit(stream, anchor: anchor, mapVec: dir, extent: extent, post: -(SIMD2(Float(a.x), Float(a.y)) * s),
                         size: f2(art.size) * s, uvOrigin: f2(art.origin), uvSize: f2(art.size), flags: IconInstance.snap,
                         primary: primary, secondary: secondary, brightness: brightness)
                }
                switch m.mode {
                case .separateDots:
                    for dot in m.dots {
                        anchored(3, anchor: dot.base ?? m.anchor, dir: dot.direction, extent: dot.extentPx,
                                 primary: dot.color.float4)
                    }
                case .singleWhite:
                    anchored(2, anchor: m.anchor, dir: .zero, extent: 0, primary: white)
                case .elongated:
                    func capsule(_ stream: Int, _ art: (origin: SIMD2<Int>, size: SIMD2<Int>)) {
                        let w = art.size.x, h = art.size.y, si = Int(cs)
                        let xs = [-(m.capPx + m.hPx), -m.hPx, m.mPx - m.hPx, m.mPx - m.hPx + m.capPx].map(Float.init)
                        let ys = [-(h / 2), h - h / 2].map(Float.init)
                        let us = [0, m.capPx, m.capPx + si, w].map { Float(art.origin.x + $0) }
                        let vs = [Float(art.origin.y), Float(art.origin.y + h)]
                        for i in 0..<3 {
                            emit(stream, anchor: m.anchor, mapVec: m.pairNormal ?? Vec2f(1, 0), post: SIMD2(xs[i], ys[0]),
                                 size: SIMD2(xs[i + 1] - xs[i], ys[1] - ys[0]), uvOrigin: SIMD2(us[i], vs[0]),
                                 uvSize: SIMD2(us[i + 1] - us[i], vs[1] - vs[0]), flags: IconInstance.capsule,
                                 primary: white, secondary: secondary, brightness: brightness)
                        }
                    }
                    if m.hasOverlay, let ov = atlas.rect(key: m.atlasKey, value: 3, sizeGroup: m.sizeGroup) {
                        capsule(0, ov)
                    }
                    capsule(1, art)
                }
            }
            if emitted { out.labelKeys.append(m.labelKey); index += 1 }
        }
        for (i, stream) in streams.enumerated() where !stream.isEmpty {
            out.runs.append(InstanceRun(fragment: i == 3 ? .colorized : .rgb, first: out.instances.count, count: stream.count))
            out.instances += stream
        }
        return out
    }

    struct InstanceSet {
        let buffer: MTLBuffer
        let runs: [InstanceRun]
        let originMp: Vec2
        let labelKeys: [String]
        var instanceCount: Int { runs.reduce(0) { $0 + $1.count } }
    }

    private var cache: (markers: [StationMarker], storage: UnsafePointer<StationMarker>?, atlas: ObjectIdentifier,
                        contentScale: Double, set: InstanceSet?)?
    private var alphaScratch: [Float] = []
    private var unitAlphaBuffer: (count: Int, buffer: MTLBuffer)?

    func instanceSet(markers: [StationMarker], atlas: Atlas, contentScale: Double) -> InstanceSet? {
        let storage = markers.withUnsafeBufferPointer { $0.baseAddress }
        if let c = cache, c.storage == storage, c.markers.count == markers.count, c.atlas == ObjectIdentifier(atlas),
           c.contentScale == contentScale {
            return c.set
        }
        let built = Self.instances(markers: markers, atlas: atlas, contentScale: contentScale)
        var set: InstanceSet?
        if let buffer = device.immutableBuffer(copying: built.instances) {
            set = InstanceSet(buffer: buffer, runs: built.runs, originMp: built.originMp, labelKeys: built.labelKeys)
        }
        cache = (markers, storage, ObjectIdentifier(atlas), contentScale, set)
        return set
    }

    func alphaBuffer(for set: InstanceSet, markerAlpha: (String) -> Float, replay: Bool,
                     pool: MetalBufferPool, passIndex: UInt64, completedPass: UInt64) -> MTLBuffer? {
        // A zoom swap can retire keys from the animator before we capture
        // the outgoing layer. Use its last drawn alphas, never the new keys.
        var allOne = true
        if replay && alphaScratch.count == set.labelKeys.count {
            allOne = alphaScratch.allSatisfy { $0 == 1 }
        } else {
            alphaScratch.removeAll(keepingCapacity: true)
            for k in set.labelKeys {
                let a = markerAlpha(k)
                if a != 1 { allOne = false }
                alphaScratch.append(a)
            }
        }
        guard !alphaScratch.isEmpty else { return nil }
        if allOne {
            if let existing = unitAlphaBuffer, existing.count >= alphaScratch.count {
                return existing.buffer
            }
            let cap = max(alphaScratch.count, 512)
            let ones = [Float](repeating: 1, count: cap)
            if let buf = ones.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
                unitAlphaBuffer = (cap, buf)
                return buf
            }
        }
        return alphaScratch.withUnsafeBytes {
            pool.upload($0, passIndex: passIndex, completedPass: completedPass)
        }
    }

    func purgeMemory() {
        cache = nil
        unitAlphaBuffer = nil
    }
}
