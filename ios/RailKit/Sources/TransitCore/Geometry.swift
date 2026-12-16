import Foundation
import simd

// Geometry.swift (U2c, CONTRACT §1.1, §2.1–2.2; Amendment 2 Z-1): projection, ground scale, camera-derived values, planar
// helpers. Every camera / zoom / ground-scale formula of the contract lives here and nowhere else; tile sizes come from
// `TileKey.size(zoom:)` (Types.swift), evaluated at the zoom of the level in force (D-21).

extension Geo {
    public static let worldMapPoints: Double = 268_435_456.0         // mp, MapKit world width 2^28
    public static let tolerance: Double = 1e-10                      // GEOM-002 duplicate-removal tolerance

    /// mp for a WGS84 lon/lat, identical to MapKit's `MKMapPoint(coordinate)`:
    /// `((lon+180)/360, 0.5 − ln((1+sin φ)/(1−sin φ))/4π) · 2^28`.
    public static func mapPoint(lon: Double, lat: Double) -> Vec2 {
        let x = (lon + 180.0) / 360.0 * worldMapPoints
        let s = sin(lat * .pi / 180.0)
        let y = (0.5 - log((1 + s) / (1 - s)) / (4 * .pi)) * worldMapPoints
        return Vec2(x, y)
    }

    /// Latitude in degrees of a map-point y (inverse of `mapPoint`).
    public static func latitudeDegrees(mapY: Double) -> Double {
        let mercatorY = 2 * .pi * (0.5 - mapY / worldMapPoints)       // = ln tan(π/4 + φ/2)
        return (2 * atan(exp(mercatorY)) - .pi / 2) * 180 / .pi
    }

    /// Normalised-Mercator world units per metre at latitude φ (HB ch29 §29.2.1a, EXACT; TransitTileData ctor
    /// 0x1cb545d70–0x1cb545f54, TileData+0x538):
    /// |y(φ+0.5°) − y(φ−0.5°)| / 2π / (111132.92 − 559.82·cos2φ + 1.175·cos4φ − 0.0023·cos6φ),  y(φ) = ln tan(π/4 + φ/2).
    public static func worldUnitsPerMetre(latitudeDegrees: Double) -> Double {
        let phi = latitudeDegrees * .pi / 180, half = 0.5 * .pi / 180
        func y(_ p: Double) -> Double { log(tan(.pi / 4 + p / 2)) }
        let worldPerDegree = abs(y(phi + half) - y(phi - half)) / (2 * .pi)
        let metresPerDegree = 111132.92 - 559.82 * cos(2 * phi) + 1.175 * cos(4 * phi) - 0.0023 * cos(6 * phi)
        return worldPerDegree / metresPerDegree
    }

    /// THE ground-scale convention, in one place (an RE recheck on the style-zoom ↔ ground-scale convention may amend it):
    /// tile units per metre of a level tile = `2^tile.z · worldUnitsPerMetre(tile-centre latitude)` in Double
    /// (HB ch29 §29.2.1a: `A = __powidf2(2.0, tile.z) * tile.worldUnitsPerMetre`, TileData+0x538). [tu/m]
    public static func groundScale(tile: TileKey) -> Double {
        let centreY = tile.origin.y + tile.size / 2
        return pow(2.0, Double(tile.z)) * worldUnitsPerMetre(latitudeDegrees: latitudeDegrees(mapY: centreY))
    }

    /// tu for a ground distance in metres, multiplied in Double and then cast (`R25 = (float)(A * 25.0)`, HB §29.2.1a).
    public static func tileUnits(metres: Double, tile: TileKey) -> Float { Float(groundScale(tile: tile) * metres) }

    /// Zoom-`zoom` tile containing `mp`: `floor(mp / TileKey.size(zoom:))` (a point on a tile line → the east / south tile).
    public static func tile(of mp: Vec2, zoom: Int) -> TileKey {
        let size = TileKey.size(zoom: zoom)
        return TileKey(x: Int32((mp.x / size).rounded(.down)), y: Int32((mp.y / size).rounded(.down)), z: UInt8(zoom))
    }
}

extension CameraState {
    /// px: viewportPt × contentScale
    public var viewportPx: Vec2 { viewportPt * contentScale }

    /// z: (viewportPt.x > 0 && viewportPt.y > 0) ? log2(viewportPt.x / 512) : 0   CODE (U11b, R-36 §1) — the engine's
    /// style-zoom offset `frameState+0x27c`: `MapEngine::runUpdatePhase@0x1cb857b44`, `0x1cb85864c–0x1cb858684` computes
    /// `log2(layerSize.width · (1/512 = 0x3f60000000000000) · styleZOffsetScale)`, 0 when width or height ≤ 0, and stores it
    /// at `0x1cb858884` (frameState+0x27c). `layerSize` is `[MDDisplayLayer size]` in points, so contentScale never enters.
    /// `styleZOffsetScale` = 1.0f from the `MapEngine` ctor (`0x1cb826e38`); only the iPad idiom sets 0.77, so it is
    /// omitted here.
    public var styleZoomOffset: Double {
        (viewportPt.x > 0 && viewportPt.y > 0) ? log2(viewportPt.x / 512) : 0
    }

    /// z: min(23, max(1, centerZoomLevel + styleZoomOffset + styleZoomBias))   CODE (U11b, R-36 §4: StyleZChanged
    /// `max(1, c04 + c08)`, TransitRenderLayer `max(1, c00 + c08)`; c00 = c04 = max(1, z_c) top-down) — the style-zoom
    /// convention, in one place. Top-down (bias 0, unclamped) this equals `selectionZoom − 1` for any window width, and one
    /// point is `40 075 016.69·cos φ / (512·2^z)` m of ground at style zoom z (the viewport width cancels).
    /// `styleZoomBias` is a debug-only extra shift, default 0.
    /// Labels and the VLR read `frameState+0x70 = max(0, styleZoomOffset + z_c at the centre depth)` (R-36 §3) instead;
    /// top-down that is the same value, so one styleZoom serves all readers here.
    /// Values within 1e-9 of an integer are that integer [host]: the two-probe camera read (Z-11) carries ~1e-12 noise,
    /// which at an integer zoom flipped ⌊styleZoom⌋ every few frames and restyled (and rebuilt every tile) each time.
    /// Apple derives the zoom from its own camera and has no such noise; 1e-9 z is far below any style or label step.
    public var styleZoom: Double {
        let z = min(23, max(1, centerZoomLevel + styleZoomOffset + styleZoomBias))
        return abs(z - z.rounded()) < 1e-9 ? z.rounded() : z
    }

    /// z: clamp(log2(2^28 / (mpp·viewportPt.x)), 1, 25)                      EXACT §31.3
    public var centerZoomLevel: Double {
        min(max(log2(Geo.worldMapPoints / (mapPointsPerPoint * viewportPt.x)), 1), 25)
    }

    /// z: Z_256 = log2(2^28 / (256·mapPointsPerPoint))   (A3 Z-9, `FlatTileSelector::tilesInView@0x1cbf1fa74`, T = 256,
    /// selector bias −globals+0xd0 = 0). Top-down this is centerZoomLevel (unclamped) + log2(viewportPt.x/256): it depends on
    /// map scale only — not on viewport width, contentScale, styleZoomOffset or styleZoomBias. The tile level reads this, never
    /// styleZoom.
    public var selectionZoom: Double { log2(Geo.worldMapPoints / (256 * mapPointsPerPoint)) }

    /// tu / pt of a zoom-`zoom` tile: 2^(zoom − centerZoomLevel) / viewportPt.x   (= mpp / TileKey.size(zoom:) while
    /// centerZoomLevel is unclamped)
    public func tilePerPoint(zoom: Int) -> Float { Float(pow(2.0, Double(zoom) - centerZoomLevel) / viewportPt.x) }

    /// tu / px of a zoom-`zoom` tile: 2^(zoom − centerZoomLevel) / viewportPx.x   (the collapse scale is per pixel; no
    /// other contentScale term)
    public func collapseScale(zoom: Int) -> Float { Float(pow(2.0, Double(zoom) - centerZoomLevel) / viewportPx.x) }

    /// View-space direction of map +y: (−axisX.y, axisX.x).
    private var axisY: Vec2 { Vec2(-axisX.y, axisX.x) }

    /// mp → view pt: viewportPt/2 + (axisX·d.x + (−axisX.y, axisX.x)·d.y) / mpp,  d = mp − center
    public func view(_ mp: Vec2) -> Vec2 {
        let d = mp - center
        return viewportPt / 2 + (axisX * d.x + axisY * d.y) / mapPointsPerPoint
    }

    /// view pt → mp (exact inverse of `view`; does not assume |axisX| = 1)
    public func map(_ viewPt: Vec2) -> Vec2 {
        let v = (viewPt - viewportPt / 2) * mapPointsPerPoint
        let det = axisX.x * axisX.x + axisX.y * axisX.y
        return center + Vec2(axisX.x * v.x + axisX.y * v.y, -axisX.y * v.x + axisX.x * v.y) / det
    }

    /// mp: bounding rect of the four viewport corners
    public var visibleMapRect: Rect2 {
        Rect2.bounding([Vec2(0, 0), Vec2(viewportPt.x, 0), viewportPt, Vec2(0, viewportPt.y)].map { map($0) })
    }

    /// tile-local [0,1]² (y south) → Metal NDC (y up); composed in Double, then cast.
    /// ndc = S·A·(origin − center + size·uv), A = [axisX | axisY], S = diag(2/(mpp·vp.x), −2/(mpp·vp.y)).
    public func tileToClip(_ tile: TileKey) -> simd_float4x4 {
        let sx = 2 / (mapPointsPerPoint * viewportPt.x), sy = -2 / (mapPointsPerPoint * viewportPt.y)
        let o = tile.origin - center
        // rows of S·A
        let r0 = Vec2(axisX.x, axisY.x) * sx, r1 = Vec2(axisX.y, axisY.y) * sy
        let s = tile.size
        let c0 = SIMD4<Float>(Float(r0.x * s), Float(r1.x * s), 0, 0)
        let c1 = SIMD4<Float>(Float(r0.y * s), Float(r1.y * s), 0, 0)
        let c3 = SIMD4<Float>(Float(simd_dot(r0, o)), Float(simd_dot(r1, o)), 0, 1)
        return simd_float4x4(columns: (c0, c1, SIMD4<Float>(0, 0, 1, 0), c3))
    }
}

extension StyleZoom {
    /// z = clamp(styleZoom, 1, 23).
    public init(styleZoom: Double) { self.init(z: min(max(styleZoom, 1), 23)) }
    public init(camera: CameraState) { self.init(styleZoom: camera.styleZoom) }
}

public extension SIMD2 where Scalar == Double {
    var length: Double { simd_length(self) }
    var normalizedOrZero: Vec2 {
        let l = simd_length(self)
        return l > Geo.tolerance ? self / l : Vec2(0, 0)
    }
    /// Left-hand perpendicular in a y-down space is (y, -x); we define the "left normal" as
    /// (-y, x) and use it consistently for offsets. Sign convention is documented in RULES.md.
    var perpendicular: Vec2 { Vec2(-y, x) }
    func rotated(by angle: Double) -> Vec2 {
        let c = cos(angle), s = sin(angle)
        return Vec2(x * c - y * s, x * s + y * c)
    }
}

/// Axis-aligned rectangle in any planar space.
public struct Rect2: Equatable, Sendable {
    public var minX: Double, minY: Double, maxX: Double, maxY: Double
    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
    }
    public init(center: Vec2, halfWidth: Double, halfHeight: Double) {
        self.init(minX: center.x - halfWidth, minY: center.y - halfHeight, maxX: center.x + halfWidth, maxY: center.y + halfHeight)
    }
    public static let null = Rect2(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
    public var isNull: Bool { minX > maxX || minY > maxY }
    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var center: Vec2 { Vec2((minX + maxX) / 2, (minY + maxY) / 2) }
    public func union(_ p: Vec2) -> Rect2 {
        Rect2(minX: min(minX, p.x), minY: min(minY, p.y), maxX: max(maxX, p.x), maxY: max(maxY, p.y))
    }
    public func union(_ r: Rect2) -> Rect2 {
        if r.isNull { return self }
        if isNull { return r }
        return Rect2(minX: min(minX, r.minX), minY: min(minY, r.minY), maxX: max(maxX, r.maxX), maxY: max(maxY, r.maxY))
    }
    public func insetBy(_ d: Double) -> Rect2 { Rect2(minX: minX + d, minY: minY + d, maxX: maxX - d, maxY: maxY - d) }
    public func intersects(_ o: Rect2) -> Bool {
        !(o.minX > maxX || o.maxX < minX || o.minY > maxY || o.maxY < minY)
    }
    public func contains(_ p: Vec2) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
    public static func bounding(_ pts: [Vec2]) -> Rect2 { pts.reduce(Rect2.null) { $0.union($1) } }
}

/// Oriented box used for label collision (screen space).
public struct OrientedBox: Equatable, Sendable {
    public var center: Vec2
    public var halfExtents: Vec2
    public var angle: Double
    public init(center: Vec2, halfExtents: Vec2, angle: Double = 0) {
        self.center = center; self.halfExtents = halfExtents; self.angle = angle
    }
    public var corners: [Vec2] {
        let ax = Vec2(cos(angle), sin(angle)), ay = Vec2(-sin(angle), cos(angle))
        let hx = ax * halfExtents.x, hy = ay * halfExtents.y
        return [center - hx - hy, center + hx - hy, center + hx + hy, center - hx + hy]
    }
    public var bounds: Rect2 { Rect2.bounding(corners) }
    /// Separating-axis test.
    public func intersects(_ o: OrientedBox) -> Bool { Prepared(self).intersects(Prepared(o)) }

    /// Corners, bounds and the two edge axes computed once (§18: the collider tests each box against many). The
    /// arithmetic is exactly that of `corners` / `bounds` / the separating-axis test, so every answer is unchanged.
    public struct Prepared: Sendable {
        public let c0, c1, c2, c3: Vec2
        public let bounds: Rect2
        let e0, e1: Vec2                                    // normalizedOrZero(c1 − c0), normalizedOrZero(c3 − c0)

        public init(_ b: OrientedBox) {
            let ax = Vec2(cos(b.angle), sin(b.angle)), ay = Vec2(-sin(b.angle), cos(b.angle))
            let hx = ax * b.halfExtents.x, hy = ay * b.halfExtents.y
            c0 = b.center - hx - hy; c1 = b.center + hx - hy; c2 = b.center + hx + hy; c3 = b.center - hx + hy
            bounds = Rect2.null.union(c0).union(c1).union(c2).union(c3)
            e0 = (c1 - c0).normalizedOrZero; e1 = (c3 - c0).normalizedOrZero
        }

        private func project(_ axis: Vec2) -> (lo: Double, hi: Double) {
            let p0 = simd_dot(c0, axis), p1 = simd_dot(c1, axis), p2 = simd_dot(c2, axis), p3 = simd_dot(c3, axis)
            return (min(min(p0, p1), min(p2, p3)), max(max(p0, p1), max(p2, p3)))
        }

        public func intersects(_ o: Prepared) -> Bool {
            if !bounds.intersects(o.bounds) { return false }
            for axis in [e0, e1, o.e0, o.e1] where axis != Vec2(0, 0) {
                let pa = project(axis), pb = o.project(axis)
                if pa.hi < pb.lo || pb.hi < pa.lo { return false }
            }
            return true
        }
    }
}

/// Uniform-grid collider for screen-space label boxes (PERF-014 "grid collider", PERF-028 row "Label pool, grid
/// collider"). `isFree` answers exactly what a linear scan of `OrientedBox.intersects` over every inserted box answers:
/// two boxes can only intersect when their bounds overlap, and overlapping bounds share at least one cell.
public struct BoxCollider {
    public static let cellPt = 64.0
    private static let maxCellsPerBox = 4096
    private var boxes: [OrientedBox.Prepared] = []
    private var cells: [SIMD2<Int32>: [Int32]] = [:]
    private var large: [Int32] = []                         // boxes spanning more than `maxCellsPerBox` cells
    private var stamp: [Int32] = []                          // last query that tested box i (de-duplication)
    private var query: Int32 = 0

    public init() {}
    public var count: Int { boxes.count }

    private static func range(_ r: Rect2) -> (x0: Int32, y0: Int32, x1: Int32, y1: Int32)? {
        let lim = 1e9
        guard r.minX.isFinite, r.minY.isFinite, r.maxX.isFinite, r.maxY.isFinite,
              abs(r.minX) < lim, abs(r.minY) < lim, abs(r.maxX) < lim, abs(r.maxY) < lim else { return nil }
        let c = cellPt
        return (Int32((r.minX / c).rounded(.down)), Int32((r.minY / c).rounded(.down)),
                Int32((r.maxX / c).rounded(.down)), Int32((r.maxY / c).rounded(.down)))
    }

    public mutating func insert(_ b: OrientedBox) {
        let p = OrientedBox.Prepared(b)
        let i = Int32(boxes.count)
        boxes.append(p); stamp.append(0)
        guard let g = Self.range(p.bounds),
              (Int(g.x1) - Int(g.x0) + 1) * (Int(g.y1) - Int(g.y0) + 1) <= Self.maxCellsPerBox else { large.append(i); return }
        for y in g.y0...g.y1 { for x in g.x0...g.x1 { cells[SIMD2(x, y), default: []].append(i) } }
    }

    public mutating func insert(_ bs: [OrientedBox]) { for b in bs { insert(b) } }

    /// True when no inserted box intersects `b`.
    public mutating func isFree(_ b: OrientedBox) -> Bool {
        let p = OrientedBox.Prepared(b)
        query &+= 1
        for i in large where boxes[Int(i)].intersects(p) { return false }
        guard let g = Self.range(p.bounds),
              (Int(g.x1) - Int(g.x0) + 1) * (Int(g.y1) - Int(g.y0) + 1) <= Self.maxCellsPerBox else {
            return !boxes.contains { $0.intersects(p) }
        }
        for y in g.y0...g.y1 {
            for x in g.x0...g.x1 {
                guard let list = cells[SIMD2(x, y)] else { continue }
                for i in list where stamp[Int(i)] != query {
                    stamp[Int(i)] = query
                    if boxes[Int(i)].intersects(p) { return false }
                }
            }
        }
        return true
    }

    public mutating func isFree(_ bs: [OrientedBox]) -> Bool { bs.allSatisfy { isFree($0) } }
}

/// Polyline helpers in planar space.
public enum Polyline {
    public static func length(_ pts: [Vec2]) -> Double {
        guard pts.count > 1 else { return 0 }
        var l = 0.0
        for i in 1..<pts.count { l += simd_length(pts[i] - pts[i - 1]) }
        return l
    }

    public static func cumulative(_ pts: [Vec2]) -> [Double] {
        var out = [0.0]
        out.reserveCapacity(pts.count)
        for i in 1..<max(1, pts.count) { out.append(out[i - 1] + simd_length(pts[i] - pts[i - 1])) }
        return out
    }

    /// Point and unit tangent at arc length `s`.
    public static func sample(_ pts: [Vec2], cumulative cum: [Double], at s: Double) -> (point: Vec2, tangent: Vec2) {
        guard pts.count > 1 else { return (pts.first ?? Vec2(0, 0), Vec2(1, 0)) }
        let total = cum.last!
        let d = min(max(0, s), total)
        var lo = 0, hi = cum.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cum[mid] <= d { lo = mid } else { hi = mid }
        }
        let segLen = cum[hi] - cum[lo]
        let t = segLen > Geo.tolerance ? (d - cum[lo]) / segLen : 0
        let p = pts[lo] + (pts[hi] - pts[lo]) * t
        var tan = (pts[hi] - pts[lo]).normalizedOrZero
        if tan == Vec2(0, 0) { tan = Vec2(1, 0) }
        return (p, tan)
    }

    /// Closest point projection of `p` onto polyline `pts` with precomputed `cumulative` arc lengths: `(distance, arcLength)`.
    public static func project(_ p: Vec2, onto pts: [Vec2], cumulative cum: [Double]) -> (dist: Double, arc: Double) {
        guard pts.count >= 2 else {
            return (pts.first.map { simd_length(p - $0) } ?? .infinity, 0)
        }
        var bestD2 = Double.infinity
        var bestArc = 0.0
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1], s = b - a
            let l2 = simd_length_squared(s)
            let t: Double = l2 <= 1e-18 ? 0 : min(max(simd_dot(p - a, s) / l2, 0), 1)
            let d2 = simd_length_squared(p - (a + s * t))
            if d2 < bestD2 {
                bestD2 = d2
                bestArc = cum[i] + t * (cum[i + 1] - cum[i])
            }
        }
        return (bestD2.squareRoot(), bestArc)
    }

    /// Distance from point to segment `a..b`.
    @inline(__always)
    public static func segmentDistance(from p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let ab = b - a, l2 = simd_length_squared(ab)
        let t = l2 > 0 ? min(1, max(0, simd_dot(p - a, ab) / l2)) : 0
        return simd_length(a + ab * t - p)
    }

    /// Distance from point to polyline.
    public static func distance(from p: Vec2, to pts: [Vec2]) -> Double {
        guard pts.count > 1 else { return pts.first.map { simd_length($0 - p) } ?? .infinity }
        var best = Double.infinity
        for i in 1..<pts.count {
            best = min(best, segmentDistance(from: p, pts[i - 1], pts[i]))
        }
        return best
    }

    /// Remove consecutive duplicates (GEOM-002).
    public static func cleaned(_ pts: [Vec2], tolerance: Double = Geo.tolerance) -> [Vec2] {
        var out: [Vec2] = []
        out.reserveCapacity(pts.count)
        for p in pts {
            if let last = out.last, simd_length(p - last) <= tolerance { continue }
            out.append(p)
        }
        return out
    }

    /// Sub-polyline between arc lengths a..b.
    public static func slice(_ pts: [Vec2], cumulative cum: [Double], from a: Double, to b: Double) -> [Vec2] {
        guard pts.count > 1, b > a else { return [] }
        var out = [sample(pts, cumulative: cum, at: a).point]
        for i in 0..<pts.count where cum[i] > a && cum[i] < b { out.append(pts[i]) }
        out.append(sample(pts, cumulative: cum, at: b).point)
        return cleaned(out)
    }
}
