import Foundation
import simd

// TileNetwork.swift (U2c, CONTRACT §1.1, §2.6; Amendment 2 Z-1, Z-2, W-3). Built once per level graph.
// Clipping at the tiles of the level in force (D-3 as amended, H-2) → `LinkPiece`s with tile-local Float32 polylines,
// lengths, shared runs (`TransitTileData::createFeatures`) and offset breakpoints (`TransitTileData::updateLineStyles`,
// HB ch29 §29.2.1a), all in tile units of the level's tile. Level selection (Z-2) and the stand-in bounds (W-3) live here.

extension TileNetwork {
    /// Ground length of the offset ramp beyond the shared run (`fmov d1,#25.0` @0x1cb54eea4, EXACT). [m]
    public static let rampMetres: Double = 25

    /// Z-2 (`TiledGEOResourceFetcher::resourceTileForTile` @0x1cb514fd4, EXACT): the requested zoom is clamped to the
    /// largest offered zoom and walked `z → z − 1` until a level offers it; below the smallest it fails. Equivalently
    /// `max { t ∈ offered : t ≤ requested }` (with the package levels: 4 → 3, 6 → 5, 8 → 7, 12 → 11, ≥ 15 → 15, < 2 → nil).
    /// `requested` = L_dl of the selection (A3 Z-12); nil = no level, an empty frame.
    public static func resourceZoom(requested: Int, offered: [Int]) -> Int? {
        offered.filter { $0 <= requested }.max()
    }

    /// LD-6 (`getFallbackDataForTile` @0x1cb73a1fc, EXACT bounds `@0x1cb73a240/27c/280`): stand-ins for a missing tile of
    /// zoom `zoom` are searched in `(max(zoom, 6) − 5) ... (zoom + 3)`.
    public static func fallbackRange(for zoom: Int) -> ClosedRange<Int> { (max(zoom, 6) - 5)...(zoom + 3) }

    /// Σ segment lengths in tu (TransitLink ctor `Σ sqrt`, +0xe8).
    static func length(_ pts: [Vec2f]) -> Float {
        var l: Float = 0
        for i in pts.indices.dropFirst() { l += simd_length(pts[i] - pts[i - 1]) }
        return l
    }

    static func cumulative(_ pts: [Vec2f]) -> [Float] {
        var out: [Float] = [0]
        out.reserveCapacity(pts.count)
        for i in pts.indices.dropFirst() { out.append(out[i - 1] + simd_length(pts[i] - pts[i - 1])) }
        return out
    }

    /// HB ch29 §29.2.1a verbatim (Float); all lengths tu. `a` = sharedRun(from) + R25, `b` = sharedRun(to) + R25.
    /// The inset `I = (float)(A * 0.0)` is 0 as shipped (`movi v1.2d,#0` @0x1cb54eeb0).
    public static func linkBreakpoints(length L: Float, a: Float, b: Float, sectionLengths: [Float]) -> OffsetBreakpoints {
        precondition(!sectionLengths.isEmpty, "a link has at least one section")
        let I: Float = 0
        if sectionLengths.count == 1 {
            let rem = L - a - b - I
            if rem > 0 {
                let i = rem < 2 * I ? rem / 2 : I
                return OffsetBreakpoints(p0: i, p1: a + i, p2: L - b - i, p3: L - i)
            }
            let m = max(0, (L - max(a, b)) / 2)                   // too short for two ramps → direct start→end
            return OffsetBreakpoints(p0: m, p1: L - m, p2: m, p3: L - m)
        }
        let first = sectionLengths[0], last = sectionLengths[sectionLengths.count - 1]
        return OffsetBreakpoints(p0: min(I, first), p1: min(a + I, first),
                                 p2: max(L - last, L - b - I), p3: max(L - last, L - I))
    }
}

// MARK: - Tile selection and stand-ins (Amendment 3 Z-12, Z-13, LD-6; U11)

extension TileNetwork {
    /// Z-12 / Z-13. `L_sel = clamp(ceil(Z_256 − 0.995), 1, 25)` (`tilesInView@0x1cbf1fa74` seed −0.99 and the `processTile`
    /// split at area > T²·exp2(1.99)), `L_dl = clamp(L_sel − 1, 1, 15)` (`requestDataKeys@0x1cb3a57b4`: log2(256/512) = −1),
    /// `L_tile = resourceZoom(L_dl, offered)`. Keys: the zoom-L_tile tiles whose square meets the oriented viewport rectangle
    /// (centre ± W/2·mpp × ± H/2·mpp, rotated by axisX) with positive area; ordered by distance from tile centre to view
    /// centre, then `TileKey` order (H-21). Reads `selectionZoom` only (never the style zoom or its bias).
    public static func selection(camera: CameraState, offered: [Int]) -> TileSelection {
        let z256 = camera.selectionZoom
        let lSel = min(max(Int((z256 - 0.995).rounded(.up)), 1), 25)
        let lDl = min(max(lSel - 1, 1), 15)
        guard let z = resourceZoom(requested: lDl, offered: offered) else {
            return TileSelection(selectionZoom: z256, requestedZoom: lDl, tileZoom: nil, keys: [])
        }
        return TileSelection(selectionZoom: z256, requestedZoom: lDl, tileZoom: z, keys: keysMeeting(camera, zoom: z))
    }

    /// Tiles of `zoom` meeting the oriented viewport with positive area (separating-axis test with strict overlap on the
    /// map axes and the two view axes).
    static func keysMeeting(_ camera: CameraState, zoom: Int) -> [TileKey] {
        let size = TileKey.size(zoom: zoom)
        let n = Double(1 << zoom)
        let len = simd_length(camera.axisX)
        let a = len > 0 ? camera.axisX / len : Vec2(1, 0)
        let u = Vec2(a.x, -a.y), w = Vec2(a.y, a.x)                 // map directions of view +x and view +y
        let hx = camera.viewportPt.x / 2 * camera.mapPointsPerPoint, hy = camera.viewportPt.y / 2 * camera.mapPointsPerPoint
        let c = camera.center
        let ex = hx * abs(u.x) + hy * abs(w.x), ey = hx * abs(u.y) + hy * abs(w.y)   // half extents on the map axes
        func cell(_ v: Double) -> Double { min(max((v / size).rounded(.down), 0), n - 1) }
        let x0 = cell(c.x - ex), x1 = cell(c.x + ex), y0 = cell(c.y - ey), y1 = cell(c.y + ey)
        guard x0 <= x1, y0 <= y1 else { return [] }
        var out: [(d: Double, key: TileKey)] = []
        for ty in Int(y0)...Int(y1) {
            for tx in Int(x0)...Int(x1) {
                let lo = Vec2(Double(tx), Double(ty)) * size, hi = lo + Vec2(size, size)
                // map axes: open intervals must overlap
                guard lo.x < c.x + ex, hi.x > c.x - ex, lo.y < c.y + ey, hi.y > c.y - ey else { continue }
                // view axes: project the square's corners
                var separated = false
                for (axis, h) in [(u, hx), (w, hy)] {
                    let corners = [lo, Vec2(hi.x, lo.y), hi, Vec2(lo.x, hi.y)].map { simd_dot($0 - c, axis) }
                    if corners.min()! >= h || corners.max()! <= -h { separated = true; break }
                }
                if separated { continue }
                let centre = lo + Vec2(size, size) / 2
                out.append((simd_length(centre - c), TileKey(x: Int32(tx), y: Int32(ty), z: UInt8(zoom))))
            }
        }
        return out.sorted { $0.d != $1.d ? $0.d < $1.d : $0.key < $1.key }.map(\.key)
    }

    /// LD-6 (`getFallbackDataForTile@0x1cb73a1fc`, range `fallbackRange`; sources = stored tiles, `LayerDataStore::get`).
    /// Per hole: the first stored offered-level ancestor from z − 1 down to the range's low end; if none, the nearest
    /// offered zoom above z (≤ the range's high end) holding ≥ 1 stored descendant inside the hole, all of those (I-30:
    /// ring order read from loop structure only). Each list is deduplicated in the order found.
    public static func standIns(holes: [TileKey], isStored: (TileKey) -> Bool,
                                offered: [Int]) -> (ancestors: [TileKey], descendants: [TileKey]) {
        var ancestors: [TileKey] = [], descendants: [TileKey] = []
        var seenA = Set<TileKey>(), seenD = Set<TileKey>()
        let levels = offered.sorted()
        for hole in holes {
            let z = Int(hole.z), range = fallbackRange(for: z)
            var found = false
            for az in levels.reversed() where az < z && range.contains(az) {
                let shift = Int32(z - az)
                let a = TileKey(x: hole.x >> shift, y: hole.y >> shift, z: UInt8(az))
                if isStored(a) {
                    if seenA.insert(a).inserted { ancestors.append(a) }
                    found = true
                    break
                }
            }
            if found { continue }
            for dz in levels where dz > z && range.contains(dz) {
                let shift = Int32(dz - z), span = Int32(1) << shift
                var hits: [TileKey] = []
                for y in (hole.y << shift)..<((hole.y << shift) + span) {
                    for x in (hole.x << shift)..<((hole.x << shift) + span) {
                        let d = TileKey(x: x, y: y, z: UInt8(dz))
                        if isStored(d) { hits.append(d) }
                    }
                }
                if !hits.isEmpty {
                    for d in hits where seenD.insert(d).inserted { descendants.append(d) }
                    break
                }
            }
        }
        return (ancestors, descendants)
    }
}
