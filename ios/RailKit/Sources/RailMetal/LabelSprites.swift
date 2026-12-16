#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import CoreText
import Metal
import QuartzCore
import TransitCore
import simd

// Label sprite placement, GPU texture cache, binary StylePack logo masks, and zoom-invariant 18pt CoreText measurement.
// Lives in RailMetal: no CoreGraphics fallback rendering, no retained CPU pixel arrays after MTLTexture upload,
// no JSON/Base64 mask decoding, cached curve glyph walks across 120 Hz pan/rotate frames, and bounded O(1) LRU
// measurement caches keyed by `(text, FontKey)` at 18pt rather than continuous `font.size`.

public final class LabelSpriteComposer {
    public struct Content {
        public var result: LabelLayoutResult
        public var camera: CameraState
        public var alpha: (String) -> Float
        public var showStations: Bool
        public var showLines: Bool

        public init(result: LabelLayoutResult, camera: CameraState, alpha: @escaping (String) -> Float,
                    showStations: Bool, showLines: Bool) {
            self.result = result
            self.camera = camera
            self.alpha = alpha
            self.showStations = showStations
            self.showLines = showLines
        }
    }

    struct Placed {
        var sprite: Sprite
        var centre: Vec2
        var angle: Double
        var alpha: Double
        var label: Int
    }

    private struct GlyphCacheKey: Hashable {
        var key: String
        var text: String
        var font: TextFont
        var mppBits: UInt64
        var startBits: UInt64
        var lateralBits: UInt64
        var pathLenBits: UInt64
        var rev: Bool
    }

    private let maxGlyphCacheEntries: Int

    private(set) var placed: [Placed] = []
    private var partsScratch: [LabelPart] = []
    private var quadsScratch: [SpriteQuad] = []
    private let sprites: SpriteCache
    private var glyphCache: [GlyphCacheKey: [PlacedGlyph]] = [:]

    public init(device: MTLDevice?, compact: Bool = false) {
        self.maxGlyphCacheEntries = compact ? 1024 : 2048
        sprites = SpriteCache(device: device, compact: compact)
    }

    public var onSpritesReady: (() -> Void)? {
        get { sprites.onReady }
        set { sprites.onReady = newValue }
    }

    public var rasterisesSynchronously: Bool {
        get { sprites.synchronous }
        set { sprites.synchronous = newValue }
    }

    private func cachedGlyphs(for l: LineLabelPlacement, mpp: Double) -> [PlacedGlyph] {
        let k = GlyphCacheKey(
            key: l.key,
            text: l.text,
            font: l.textStyle.font,
            mppBits: mpp.bitPattern,
            startBits: l.startOffset.bitPattern,
            lateralBits: l.lateralOffsetPt.bitPattern,
            pathLenBits: (l.pathCumulative.last ?? 0).bitPattern,
            rev: l.reversed
        )
        if let hit = glyphCache[k] { return hit }
        if glyphCache.count >= maxGlyphCacheEntries {
            glyphCache.removeAll(keepingCapacity: true)
        }
        let glyphs = l.glyphs(mapPointsPerPoint: mpp)
        glyphCache[k] = glyphs
        return glyphs
    }

    public func update(_ c: Content, scale: Double) {
        placed.removeAll(keepingCapacity: true)
        var label = 0
        func place(_ sprite: Sprite?, centre: Vec2, angle: Double, opacity: Double) {
            guard let sprite else { return }
            var p = centre
            if angle == 0 {
                let tl = ((centre - sprite.drawSizePt / 2) * scale).rounded(.toNearestOrEven) / scale
                p = tl + sprite.drawSizePt / 2
            }
            placed.append(Placed(sprite: sprite, centre: p, angle: angle, alpha: opacity, label: label))
        }
        let rot = atan2(c.camera.axisX.y, c.camera.axisX.x)
        let mpp = c.camera.mapPointsPerPoint
        if c.showLines {
            func placeLineLabel(_ l: LineLabelPlacement) {
                let a = c.alpha(l.key)
                guard a >= 1 / 256 else { return }
                let st = l.textStyle
                for g in cachedGlyphs(for: l, mpp: mpp) {
                    place(sprites.glyph(g.text, style: st, scale: scale), centre: c.camera.view(g.mapPoint),
                          angle: g.mapAngle + rot, opacity: Double(a) * st.opacity)
                }
                for s in l.shields {
                    place(sprites.logo(s, scale: scale), centre: c.camera.view(s.centerMapPoint),
                          angle: s.mapAngle + rot, opacity: Double(a))
                }
                label += 1
            }
            for l in c.result.lineLabels { placeLineLabel(l) }
            for l in c.result.ghostLineLabels { placeLineLabel(l) }
        }
        if c.showStations {
            func placeStationLabel(_ s: StationLabelPlacement) {
                let a = c.alpha(s.key)
                guard a >= 1 / 256 else { return }
                let st = s.textStyle
                place(sprites.block(s.lines, size: s.size, style: st, scale: scale),
                      centre: c.camera.view(s.anchorMapPoint) + s.screenOffset, angle: 0, opacity: Double(a) * st.opacity)
                label += 1
            }
            for s in c.result.stations { placeStationLabel(s) }
            for s in c.result.ghostStations { placeStationLabel(s) }
        }
        sprites.endFrame()
    }

    public func purgeMemory() {
        glyphCache.removeAll(keepingCapacity: false)
        sprites.purgeMemory()
    }

    /// Emits GPU `SpriteQuad`s in exact `C1` halo-then-fill-then-logo order per label.
    public func quads(contentScale cs: Double) -> [SpriteQuad] {
        guard !placed.isEmpty else { return [] }
        quadsScratch.removeAll(keepingCapacity: true)
        if quadsScratch.capacity < placed.count * 2 { quadsScratch.reserveCapacity(placed.count * 2) }
        partsScratch.removeAll(keepingCapacity: true)
        if partsScratch.capacity < placed.count { partsScratch.reserveCapacity(placed.count) }
        for p in placed {
            let r = p.sprite.raster
            partsScratch.append(LabelPart(label: p.label, isText: r.kind == .text, hasHalo: r.haloTexels > 0))
        }
        let csF = Float(cs)
        for (k, pass) in SpriteQuad.drawOrder(partsScratch) {
            let p = placed[k]
            let r = p.sprite.raster
            guard let t = r.texture else { continue }
            let c = pass == .halo ? r.halo : r.fill
            quadsScratch.append(SpriteQuad(
                texture: t, uvOrigin: r.uvOrigin, uvSize: r.uvSize,
                centrePx: SIMD2(Float(p.centre.x) * csF, Float(p.centre.y) * csF),
                sizePx: SIMD2(Float(p.sprite.drawSizePt.x) * csF, Float(p.sprite.drawSizePt.y) * csF),
                angle: Float(p.angle), alpha: Float(p.alpha), pass: pass,
                color: SIMD4(Float(c.r), Float(c.g), Float(c.b), Float(c.a)) / 255,
                haloTexels: r.haloTexels, maxDistanceTexels: r.maxDistanceTexels
            ))
        }
        return quadsScratch
    }
}

/// Dynamic shelf-packed GPU texture atlas for label glyphs (RG8) and logos (RGBA8), collapsing
/// hundreds of per-glyph texture binds and draw calls into 1–2 instanced draws per frame.
final class DynamicTextureAtlas: @unchecked Sendable {
    final class Page {
        let texture: MTLTexture
        let size: Int
        var cursorX = 1
        var cursorY = 1
        var shelfHeight = 0
        var liveCount = 0

        init(texture: MTLTexture, size: Int) {
            self.texture = texture
            self.size = size
        }
    }

    private let device: MTLDevice
    private let pixelFormat: MTLPixelFormat
    private let bpp: Int
    private let pageSize: Int
    private let lock = NSLock()
    private var pages: [Page] = []

    init(device: MTLDevice, pixelFormat: MTLPixelFormat, bpp: Int, pageSize: Int) {
        self.device = device
        self.pixelFormat = pixelFormat
        self.bpp = bpp
        self.pageSize = pageSize
    }

    func upload(width: Int, height: Int, pixels: [UInt8]) -> (texture: MTLTexture, uvOrigin: SIMD2<Float>, uvSize: SIMD2<Float>, page: Page?)? {
        guard width > 0, height > 0 else { return nil }
        // Oversized raster falls back to a standalone texture.
        if width + 2 > pageSize || height + 2 > pageSize {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            guard let t = device.makeTexture(descriptor: d) else { return nil }
            pixels.withUnsafeBytes {
                t.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                          withBytes: $0.baseAddress!, bytesPerRow: width * bpp)
            }
            return (t, .zero, SIMD2(1, 1), nil)
        }

        lock.lock()
        var targetPage: Page?
        var x = 0, y = 0
        if let cur = pages.last {
            if cur.cursorX + width + 1 <= cur.size && cur.cursorY + max(cur.shelfHeight, height) + 1 <= cur.size {
                targetPage = cur
                x = cur.cursorX; y = cur.cursorY
                cur.cursorX += width + 1
                cur.shelfHeight = max(cur.shelfHeight, height)
            } else {
                let nextY = cur.cursorY + cur.shelfHeight + 1
                if nextY + height + 1 <= cur.size {
                    targetPage = cur
                    x = 1; y = nextY
                    cur.cursorX = 1 + width + 1
                    cur.cursorY = nextY
                    cur.shelfHeight = height
                }
            }
        }
        if targetPage == nil {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: pageSize, height: pageSize, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            guard let t = device.makeTexture(descriptor: d) else { lock.unlock(); return nil }
            let p = Page(texture: t, size: pageSize)
            x = 1; y = 1
            p.cursorX = 1 + width + 1
            p.cursorY = 1
            p.shelfHeight = height
            pages.append(p)
            targetPage = p
        }
        let page = targetPage!
        page.liveCount += 1
        let tex = page.texture
        let inv = 1.0 / Float(page.size)
        lock.unlock()

        // Safe to replace disjoint subregions concurrently on shared-storage Metal textures.
        pixels.withUnsafeBytes {
            tex.replace(region: MTLRegionMake2D(x, y, width, height), mipmapLevel: 0,
                        withBytes: $0.baseAddress!, bytesPerRow: width * bpp)
        }
        return (tex, SIMD2(Float(x) * inv, Float(y) * inv), SIMD2(Float(width) * inv, Float(height) * inv), page)
    }

    func release(page: Page?) {
        guard let page else { return }
        lock.lock()
        page.liveCount -= 1
        if page.liveCount <= 0, pages.count > 1, let idx = pages.firstIndex(where: { $0 === page }), idx != pages.count - 1 {
            pages.remove(at: idx)
        }
        lock.unlock()
    }

    func purgeAll() {
        lock.lock()
        pages.removeAll(keepingCapacity: false)
        lock.unlock()
    }
}

/// GPU-backed rasterized label part. Releases temporary CPU `pixels` immediately once uploaded to `MTLTexture`.
final class SpriteRaster {
    enum Kind { case text, image }
    let kind: Kind
    let width: Int, height: Int
    var pixels: [UInt8]
    let sizePt: Vec2
    let fill: RGBA8, halo: RGBA8
    let haloTexels: Float
    let maxDistanceTexels: Float
    var texture: MTLTexture?
    var uvOrigin: SIMD2<Float> = .zero
    var uvSize: SIMD2<Float> = SIMD2(1, 1)
    weak var atlasPage: DynamicTextureAtlas.Page?

    init(kind: Kind, width: Int, height: Int, pixels: [UInt8], sizePt: Vec2,
         fill: RGBA8 = RGBA8(r: 0, g: 0, b: 0, a: 0),
         halo: RGBA8 = RGBA8(r: 0, g: 0, b: 0, a: 0),
         haloTexels: Float = 0, maxDistanceTexels: Float = 1) {
        self.kind = kind; self.width = width; self.height = height; self.pixels = pixels; self.sizePt = sizePt
        self.fill = fill; self.halo = halo; self.haloTexels = haloTexels; self.maxDistanceTexels = maxDistanceTexels
    }
}

struct Sprite {
    let raster: SpriteRaster
    var drawScale = 1.0
    var sizePt: Vec2 { raster.sizePt }
    var drawSizePt: Vec2 { raster.sizePt * drawScale }
}

final class SpriteCache {
    private let textAtlas: DynamicTextureAtlas?
    private let imageAtlas: DynamicTextureAtlas?
    private let queue = DispatchQueue(label: "RailMetal.sprites", qos: .userInitiated)
    var onReady: (() -> Void)?
    init(device: MTLDevice?, compact: Bool = false) {
        self.textAtlas = device.map { DynamicTextureAtlas(device: $0, pixelFormat: .rg8Unorm, bpp: 2, pageSize: compact ? 1024 : 2048) }
        self.imageAtlas = device.map { DynamicTextureAtlas(device: $0, pixelFormat: .rgba8Unorm, bpp: 4, pageSize: compact ? 512 : 1024) }
        self.softLimit = compact ? 1200 : 3000
        self.evictTo = compact ? 800 : 2000
    }

    private struct TextKey: Hashable {
        var lines: [TextLineLayout], font: TextFont, tracking: Double, fill: RGBA8, halo: RGBA8, haloPt: Double
        var haloMaxPt: Double, scale: Double
    }
    private enum Key: Hashable {
        case block(TextKey)
        case glyph(TextKey)
        case logo(String, LogoStyle, Double)
    }
    private let lock = NSLock()
    private var entries: [Key: (sprite: Sprite, used: Int)] = [:]
    private var pending = Set<Key>()
    private var frame = 0
    private let softLimit: Int
    private let evictTo: Int
    private static let evictEvery = 120
    private(set) var rasterised = 0
    var synchronous = false
    private(set) var evictions = 0
    private var lastEviction = -1_000_000

    func endFrame() {
        lock.lock()
        frame += 1
        guard entries.count > softLimit, frame - lastEviction >= Self.evictEvery else { lock.unlock(); return }
        lastEviction = frame
        evictions += 1
        let victims = entries.sorted { $0.value.used < $1.value.used }.prefix(entries.count - evictTo).map(\.key)
        var released: [Sprite] = []
        released.reserveCapacity(victims.count)
        for k in victims { if let e = entries.removeValue(forKey: k) { released.append(e.sprite) } }
        lock.unlock()
        queue.async { [textAtlas, imageAtlas] in
            for s in released {
                let atlas = s.raster.kind == .text ? textAtlas : imageAtlas
                atlas?.release(page: s.raster.atlasPage)
            }
        }
    }

    func purgeMemory() {
        lock.lock()
        let released = Array(entries.values.map(\.sprite))
        entries.removeAll(keepingCapacity: false)
        lock.unlock()
        queue.async { [textAtlas, imageAtlas] in
            _ = released.count
            textAtlas?.purgeAll()
            imageAtlas?.purgeAll()
        }
    }

    private func cached(_ k: Key, _ make: @escaping () -> SpriteRaster) -> Sprite? {
        lock.lock()
        if let e = entries[k] { entries[k]!.used = frame; lock.unlock(); return e.sprite }
        if synchronous {
            lock.unlock()
            let s = Sprite(raster: uploaded(make()))
            lock.lock(); entries[k] = (s, frame); rasterised += 1; lock.unlock()
            return s
        }
        guard pending.insert(k).inserted else { lock.unlock(); return nil }
        lock.unlock()
        queue.async { [self] in
            let s = Sprite(raster: uploaded(make()))
            lock.lock(); entries[k] = (s, frame); pending.remove(k); rasterised += 1
            let last = pending.isEmpty
            lock.unlock()
            if last { DispatchQueue.main.async { [weak self] in self?.onReady?() } }
        }
        return nil
    }

    private func uploaded(_ r: SpriteRaster) -> SpriteRaster {
        guard r.width > 0, r.height > 0 else { return r }
        let atlas = r.kind == .text ? textAtlas : imageAtlas
        guard let atlas, let slot = atlas.upload(width: r.width, height: r.height, pixels: r.pixels) else { return r }
        r.texture = slot.texture
        r.uvOrigin = slot.uvOrigin
        r.uvSize = slot.uvSize
        r.atlasPage = slot.page
        r.pixels = [] // Free CPU raster array immediately once uploaded to shared Metal atlas!
        return r
    }

    static let sizeStep = 0.25
    private static func bucket(_ size: Double) -> Double { max(sizeStep, (size / sizeStep).rounded() * sizeStep) }

    private static func key(_ lines: [TextLineLayout], _ st: ResolvedTextStyle, _ scale: Double, ratio r: Double) -> TextKey {
        TextKey(lines: lines.map { TextLineLayout(text: $0.text, x: $0.x * r, baseline: $0.baseline * r) },
                font: TextFont(key: st.font.key, size: bucket(st.font.size)), tracking: st.trackingPt * r,
                fill: st.textColor, halo: st.haloColor, haloPt: st.haloWidthPt * r, haloMaxPt: st.haloMaxDistancePt * r,
                scale: scale)
    }

    func block(_ lines: [TextLineLayout], size: Vec2, style st: ResolvedTextStyle, scale: Double) -> Sprite? {
        let r = Self.bucket(st.font.size) / st.font.size
        let k = Self.key(lines, st, scale, ratio: r)
        return scaled(cached(.block(k)) { Self.renderText(k, boxPt: size * r) }, 1 / r)
    }

    func glyph(_ text: String, style st: ResolvedTextStyle, scale: Double) -> Sprite? {
        let bSize = Self.bucket(st.font.size)
        let r = bSize / st.font.size
        let m = CoreTextMeasurer.typographic(text, font: TextFont(key: st.font.key, size: bSize))
        let line = TextLineLayout(text: text, x: -m.width / 2 / r, baseline: (m.ascent - m.descent) / 2 / r)
        let k = Self.key([line], st, scale, ratio: r)
        return scaled(cached(.glyph(k)) { Self.renderText(k, boxPt: Vec2(m.width, m.ascent + m.descent)) }, 1 / r)
    }

    private func scaled(_ s: Sprite?, _ f: Double) -> Sprite? {
        guard var s else { return nil }
        s.drawScale = f
        return s
    }

    private static let graySpace = CGColorSpaceCreateDeviceGray()
    private static let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let linearSRGBSpace = CGColorSpace(name: CGColorSpace.linearSRGB)!

    private static func renderText(_ k: TextKey, boxPt: Vec2) -> SpriteRaster {
        let fontPx = max(k.font.size * k.scale, 1)
        let q = LabelHalo.rasterRatio(fontPx: fontPx)
        let tpp = k.scale * q
        let dTex = max(k.haloMaxPt * k.scale, 1)
        let marginPt = dTex / tpp + 1 / k.scale
        let pw = max(1, Int(((boxPt.x + 2 * marginPt) * tpp).rounded(.up)))
        let ph = max(1, Int(((boxPt.y + 2 * marginPt) * tpp).rounded(.up)))
        let size = Vec2(Double(pw), Double(ph)) / tpp
        let cov = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                            space: graySpace, bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        cov.scaleBy(x: tpp, y: tpp)
        cov.setShouldSmoothFonts(false)
        cov.setFillColor(gray: 1, alpha: 1)
        for l in k.lines {
            CoreTextMeasurer.draw(l.text, font: k.font, trackingPt: k.tracking,
                                  origin: CGPoint(x: size.x / 2 + l.x, y: size.y / 2 - l.baseline), in: cov)
        }
        let coverage = Array(UnsafeBufferPointer(start: cov.data!.assumingMemoryBound(to: UInt8.self), count: pw * ph))
        let haloPx = min(max(k.haloPt * k.scale, 0), (k.haloMaxPt * k.scale).rounded(.towardZero))
        let hTex = Float(haloPx * q)
        let dist = LabelHalo.signedDistance(coverage: coverage, width: pw, height: ph, maxPx: dTex)
        var px = [UInt8](repeating: 0, count: pw * ph * 2)
        for i in 0..<(pw * ph) {
            px[2 * i] = coverage[i]
            px[2 * i + 1] = LabelHalo.encodeDistance(dist[i], inside: coverage[i] >= 128, maxTexels: Float(dTex))
        }
        return SpriteRaster(kind: .text, width: pw, height: ph, pixels: px, sizePt: size, fill: k.fill, halo: k.halo,
                            haloTexels: hTex >= 1e-4 ? hTex : 0, maxDistanceTexels: Float(dTex))
    }

    func logo(_ sh: ShieldPlacement, scale: Double) -> Sprite? {
        cached(.logo(sh.text, sh.style, scale)) { Self.renderLogo(text: sh.text, style: sh.style) }
    }

    static func renderLogo(text: String, style st: LogoStyle) -> SpriteRaster {
        let cs = Int(st.contentScale.rounded())
        let font = CoreTextMeasurer.packFont(st.font.key, px: st.fontPx)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let v = st.variant(characters: text.count)
        let (w, h) = st.imagePx(characters: text.count, advancePx: advance)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgbSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        let prefix = "\(st.artwork)/\(cs)/\(st.sizeGroup)/"
        func tint(_ mask: CGImage?, _ c: RGBA8?) {
            guard let mask, let c else { return }
            ctx.saveGState(); ctx.clip(to: full, mask: mask); ctx.setFillColor(c.cg); ctx.fill(full); ctx.restoreGState()
        }
        if st.shape.isStretchedPill {
            if v.stretched, v.capsPx.count == 3 {
                tint(LogoMasks.shared.stretched(prefix + "v\(v.chars)", width: w), st.outer)
            } else {
                tint(LogoMasks.shared.image(prefix + "v\(v.chars)"), st.outer)
            }
        } else {
            tint(LogoMasks.shared.image(prefix + "layer0"), st.outer)
            tint(LogoMasks.shared.image(prefix + "layer1"), st.inner)
        }
        let x = v.stretched ? v.paddingPx : (Double(w) - advance) / 2
        ctx.setFillColor(st.textColor.cg)
        ctx.textPosition = CGPoint(x: x, y: v.baselinePx)
        CTLineDraw(line, ctx)
        let lin = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: linearSRGBSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        lin.draw(ctx.makeImage()!, in: full)
        let px = Array(UnsafeBufferPointer(start: lin.data!.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
        return SpriteRaster(kind: .image, width: w, height: h, pixels: px,
                            sizePt: Vec2(Double(w), Double(h)) / st.contentScale)
    }
}

/// Binary `StylePack.shared.logoMask(_:)` backed CGImage mask provider (zero JSON / Base64 decoding).
/// Caches fixed mask `CGImage` instances in a thread-safe dictionary so `CGDataProvider` / `CGImage` is created at most once per key.
final class LogoMasks: @unchecked Sendable {
    static let shared = LogoMasks()
    private static let graySpace = CGColorSpaceCreateDeviceGray()
    private let lock = NSLock()
    private var images: [String: CGImage] = [:]
    private init() {}

    private static func cgImage(_ w: Int, _ h: Int, _ bytes: [UInt8]) -> CGImage? {
        guard w > 0, h > 0, bytes.count == w * h,
              let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                       space: graySpace, bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    func image(_ key: String) -> CGImage? {
        lock.lock()
        if let hit = images[key] { lock.unlock(); return hit }
        lock.unlock()
        guard let m = StylePack.shared.logoMask(key),
              let img = Self.cgImage(m.width, m.height, m.bytes) else { return nil }
        lock.lock()
        if let existing = images[key] { lock.unlock(); return existing }
        images[key] = img
        lock.unlock()
        return img
    }

    func stretched(_ key: String, width: Int) -> CGImage? {
        let pack = StylePack.shared
        guard let l = pack.logoMask(key + ".l"),
              let m = pack.logoMask(key + ".m"),
              let r = pack.logoMask(key + ".r"),
              l.height == m.height, m.height == r.height,
              l.width > 0, m.width > 0, r.width > 0,
              l.bytes.count == l.width * l.height,
              m.bytes.count == m.width * m.height,
              r.bytes.count == r.width * r.height,
              width >= l.width + r.width else { return nil }
        let h = l.height
        var out = [UInt8](repeating: 0, count: width * h)
        for y in 0..<h {
            for x in 0..<width {
                let v: UInt8
                if x < l.width { v = l.bytes[y * l.width + x] }
                else if x >= width - r.width { v = r.bytes[y * r.width + (x - (width - r.width))] }
                else { v = m.bytes[y * m.width] }
                out[y * width + x] = v
            }
        }
        return Self.cgImage(width, h, out)
    }
}

/// Zoom-invariant 18pt CoreText measurer (R-40 §2.4): caches 18pt unscaled metrics in a bounded `TileCache` LRU keyed by
/// `(text, FontKey)` so continuous zoom steps evaluate in O(1) arithmetic with ~100% hit rate and zero `removeAll()` spikes.
public final class CoreTextMeasurer: TextMeasurer {
    private struct BaseKey: Hashable, Sendable { var text: String; var fontKey: FontKey }
    private struct BaseLineEntry: Sendable {
        var width18: Double
        var inkTop18: Double
        var inkBottom18: Double
        var firstGlyphTop18: Double
        var lastGlyphTop18: Double
        var glyphCount: Int
    }
    private struct TypoBox18: Sendable {
        var width18: Double
        var ascent18: Double
        var descent18: Double
    }
    private struct LogoKey: Hashable, Sendable { var text: String; var fontKey: FontKey; var pxX8: Int }

    private static var fonts: [FontKey: CTFont] = [:]
    private static let fontLock = NSLock()
    private static let typoCache = TileCache<BaseKey, TypoBox18>(budget: 2 << 20)

    private let baseLineCache = TileCache<BaseKey, BaseLineEntry>(budget: 4 << 20)
    private let baseAdvanceCache = TileCache<BaseKey, [(String, Double)]>(budget: 4 << 20)
    private let logoAdvanceCache = TileCache<LogoKey, Double>(budget: 512 * 1024)

    public init() {}

    static func layoutFont(_ key: FontKey) -> CTFont {
        fontLock.lock(); defer { fontLock.unlock() }
        if let hit = fonts[key] { return hit }
        let size = CGFloat(TextFont.layoutSize)
        #if canImport(UIKit)
        let font: UIFont
        if let name = key.postScriptName {
            font = UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size, weight: .bold)
        } else {
            // iOS approximation of the macOS private font-design names: UIFontDescriptor's
            // SystemDesign exposes only `.rounded` among the demo's designs, so `.compact`/`.condensed`
            // both map to the `.traitCondensed` symbolic trait (the compact/condensed distinction is lost;
            // a family without a condensed face keeps the plain descriptor). Weight raw values are the same
            // kCTFontWeight*/UIFontWeight constants, so `cgWeight` carries over unchanged.
            var d = UIFont.systemFont(ofSize: size, weight: UIFont.Weight(rawValue: CGFloat(key.weight.cgWeight))).fontDescriptor
            switch key.design {
            case .default:
                break
            case .rounded:
                if let dd = d.withDesign(.rounded) { d = dd }
            case .compact, .condensed:
                if let dd = d.withSymbolicTraits(d.symbolicTraits.union(.traitCondensed)) { d = dd }
            }
            if key.italic {
                if let dd = d.withSymbolicTraits(d.symbolicTraits.union(.traitItalic)) { d = dd }
            }
            font = UIFont(descriptor: d, size: size)
        }
        fonts[key] = font as CTFont
        return font as CTFont
        #else
        let font: NSFont
        if let name = key.postScriptName {
            font = NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: .bold)
        } else {
            var d = NSFont.systemFont(ofSize: size, weight: NSFont.Weight(CGFloat(key.weight.cgWeight))).fontDescriptor
            if key.design != .default {
                let raw = "NSCTFontUIFontDesign" + key.design.rawValue.prefix(1).uppercased() + key.design.rawValue.dropFirst()
                if let dd = d.withDesign(NSFontDescriptor.SystemDesign(rawValue: raw)) { d = dd }
            }
            if key.italic { d = d.withSymbolicTraits(d.symbolicTraits.union(.italic)) }
            font = NSFont(descriptor: d, size: size) ?? NSFont.systemFont(ofSize: size)
        }
        fonts[key] = font as CTFont
        return font as CTFont
        #endif
    }

    static func packFont(_ key: FontKey, px: Double) -> CTFont {
        CTFontCreateCopyWithAttributes(layoutFont(key), CGFloat(px), nil, nil)
    }

    public func logoAdvancePx(_ text: String, font: FontKey, fontPx: Double) -> Double {
        let k = LogoKey(text: text, fontKey: font, pxX8: Int((fontPx * 8).rounded()))
        if let hit = logoAdvanceCache.value(for: k) { return hit }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: Self.packFont(font, px: fontPx)]))
        let adv = CTLineGetTypographicBounds(line, nil, nil, nil)
        logoAdvanceCache.insert(adv, for: k, cost: 64 + text.utf8.count)
        return adv
    }

    private static func ctLine(_ text: String, _ key: FontKey) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: layoutFont(key)]))
    }

    static func typographic(_ text: String, font: TextFont) -> (width: Double, ascent: Double, descent: Double) {
        let k = BaseKey(text: text, fontKey: font.key)
        let b: TypoBox18
        if let hit = typoCache.value(for: k) {
            b = hit
        } else {
            var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
            let w = CTLineGetTypographicBounds(ctLine(text, font.key), &a, &d, &l)
            b = TypoBox18(width18: Double(w), ascent18: Double(a), descent18: Double(d))
            typoCache.insert(b, for: k, cost: 80 + text.utf8.count)
        }
        let s = font.size / TextFont.layoutSize
        return (b.width18 * s, b.ascent18 * s, b.descent18 * s)
    }

    static func draw(_ text: String, font: TextFont, trackingPt: Double, origin: CGPoint, in ctx: CGContext) {
        let s = font.size / TextFont.layoutSize
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: s, y: s)
        var index = 0
        for run in CTLineGetGlyphRuns(ctLine(text, font.key)) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
            for j in 0..<n { pos[j].x += CGFloat(Double(index + j) * trackingPt / s) }
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName] as! CTFont
            CTFontDrawGlyphs(runFont, glyphs, pos, n, ctx)
            index += n
        }
        ctx.restoreGState()
    }

    public func line(_ text: String, font: TextFont, trackingPt: Double) -> TextLineMetrics {
        let k = BaseKey(text: text, fontKey: font.key)
        let b: BaseLineEntry
        if let hit = baseLineCache.value(for: k) {
            b = hit
        } else {
            let ct = Self.ctLine(text, font.key)
            let width18 = Double(CTLineGetTypographicBounds(ct, nil, nil, nil))
            let ink = CTLineGetBoundsWithOptions(ct, .useGlyphPathBounds)
            var firstTop = 0.0, lastTop = 0.0, hasFirst = false, count = 0
            for run in CTLineGetGlyphRuns(ct) as! [CTRun] {
                let n = CTRunGetGlyphCount(run)
                guard n > 0 else { continue }
                var glyphs = [CGGlyph](repeating: 0, count: n), rects = [CGRect](repeating: .zero, count: n)
                CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
                let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                CTFontGetBoundingRectsForGlyphs(runFont, .default, glyphs, &rects, n)
                if !hasFirst { firstTop = Double(rects[0].maxY); hasFirst = true }
                lastTop = Double(rects[n - 1].maxY)
                count += n
            }
            b = BaseLineEntry(width18: width18, inkTop18: Double(ink.maxY), inkBottom18: Double(ink.minY),
                              firstGlyphTop18: firstTop, lastGlyphTop18: lastTop, glyphCount: count)
            baseLineCache.insert(b, for: k, cost: 112 + text.utf8.count)
        }
        let s = font.size / TextFont.layoutSize
        return TextLineMetrics(
            width: b.width18 * s + Double(max(0, b.glyphCount - 1)) * trackingPt,
            inkTop: b.inkTop18 * s,
            inkBottom: b.inkBottom18 * s,
            firstGlyphTop: b.firstGlyphTop18 * s,
            lastGlyphTop: b.lastGlyphTop18 * s
        )
    }

    public func advances(of text: String, font: TextFont) -> [(String, Double)] {
        let k = BaseKey(text: text, fontKey: font.key)
        let base: [(String, Double)]
        if let hit = baseAdvanceCache.value(for: k) {
            base = hit
        } else {
            let ct = Self.ctLine(text, font.key)
            let ns = text as NSString
            var out: [(String, Double)] = []
            out.reserveCapacity(ns.length)
            var i = 0
            while i < ns.length {
                let r = ns.rangeOfComposedCharacterSequence(at: i)
                let x0 = CTLineGetOffsetForStringIndex(ct, r.location, nil)
                let x1 = CTLineGetOffsetForStringIndex(ct, r.location + r.length, nil)
                out.append((ns.substring(with: r), Double(abs(x1 - x0))))
                i = r.location + r.length
            }
            baseAdvanceCache.insert(out, for: k, cost: 96 + out.count * 32)
            base = out
        }
        let s = font.size / TextFont.layoutSize
        return base.map { ($0.0, $0.1 * s) }
    }
}

public extension RGBA8 {
    #if canImport(UIKit)
    var ui: UIColor {
        let red: CGFloat = CGFloat(r) / 255
        let green: CGFloat = CGFloat(g) / 255
        let blue: CGFloat = CGFloat(b) / 255
        let alpha: CGFloat = CGFloat(a) / 255
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }
    var cg: CGColor { ui.cgColor }
    #else
    var ns: NSColor {
        let red: CGFloat = CGFloat(r) / 255
        let green: CGFloat = CGFloat(g) / 255
        let blue: CGFloat = CGFloat(b) / 255
        let alpha: CGFloat = CGFloat(a) / 255
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
    var cg: CGColor { ns.cgColor }
    #endif
    var hex: String { String(format: "#%02x%02x%02x%02x", r, g, b, a) }
}
