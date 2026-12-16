import Foundation
import simd

// U7 owns this file (CONTRACT §1.1, §2.8; Amendment 1 A-5, C-3, C-4). Replaces RailTessellator.swift.
// Sources: `TransitLineSegment::addRibbons` @0x1cb817a08 (split insertion, end normals, flat ends),
// `RibbonSection<TransitRibbonDescriptor>::computeMesh` @0x1cb554bb8 (joins), `TransitRibbonWriter::writeVertex`
// @0x1cbb8ff44 (mix factor, vertex encoding), `transitLine_vertex` (vertex stage). HB ch07 GEOM-001…008, ch29 §29.2,
// ch31 §31.3.
//
// Space: tile-local tu, y south. `n(t) = (t.y, −t.x)` (CONTRACT §2.7, I-4); the vertex stage displaces the centre by
// `−offset·n`, so positive offsets lie right of the digitised direction.

extension RibbonMesh {
    /// GEOM-008: a section holds at most 65 535 vertices (a new one starts before 0x10000). EXACT.
    public static let maxVerticesPerSection = 65_535
    /// `0x3f24ce4b` = 1/(89°) in radians⁻¹ (computeMesh @0x1cb5554cc, EXACT).
    static let bendPieceScale: Float = 0.64377278
    /// One-piece miter radicand floor `0x3dcccccd` (computeMesh @0x1cb5552ac, EXACT). Never binds for |θ| ≤ 89°.
    static let miterRadicandFloor: Float = 0.1
    /// Split insertion offset threshold, pt (`0x3e4ccccd`, addRibbons @0x1cb817cd4 / 0x1cb817d64, EXACT).
    static let splitOffsetThreshold: Float = 0.2
    /// Split insertion margin against the section length, tu of the level's tile (`0x3a83126f` / `0xba83126f`,
    /// addRibbons @0x1cb817cec–cfc, EXACT; Q-1). The only margin: the per-segment parameter is clamped to [0, 1] without one.
    static let splitLengthMargin: Float = 0.001

    // MARK: Pure functions

    /// `writeVertex` mix factor `f` for the piece-local centreline distance `t` (tu), HB ch29 §29.2.2 verbatim (EXACT).
    /// Case 1 (`p0 == p2 ∧ p1 == p3`): direct start → end ramp, `f ∈ [−2, −1]`; case 2: `f ∈ [0, 1]` over `[p0, p1]`;
    /// case 3: 1, then `f ∈ [1, 2]` over `[p2, p3]`. `.unset` gives 1 everywhere.
    public static func mixFactor(_ t: Float, _ b: OffsetBreakpoints) -> Float {
        func ramp(_ lo: Float, _ hi: Float) -> Float { (min(max(t, lo), hi) - lo) / (hi - lo) }
        if b.p0 == b.p2 && b.p1 == b.p3 { return -1 - (b.p0 == b.p1 ? 0 : ramp(b.p0, b.p1)) }
        if t < b.p1 { return b.p0 == b.p1 ? 0 : ramp(b.p0, b.p1) }
        if t >= b.p2 && b.p2 != b.p3 { return 1 + ramp(b.p2, b.p3) }
        return 1
    }

    /// `max(1, ceil(|θ|·0.6437728))` (GEOM-005, EXACT): 1 up to 89°, 2 up to 178°, 3 above.
    public static func bendPieces(turnAngle: Float) -> Int {
        max(1, Int((abs(turnAngle) * bendPieceScale).rounded(.up)))
    }

    /// One-piece miter scale `1/sqrt(max(0.1, 1 − (m̂·d1)²))` with `m̂ = n(normalize(d0 + d1))` = `1/sqrt(max(0.1, cos²(θ/2)))`
    /// (GEOM-006, computeMesh @0x1cb55529c–c4, EXACT).
    public static func onePieceMiterScale(d0: Vec2f, d1: Vec2f) -> Float {
        let u0 = unit(d0) ?? Vec2f(1, 0), u1 = unit(d1) ?? u0
        let m = normal(unit(u0 + u1) ?? normal(u0))   // anti-parallel: unreachable on the one-piece path
        let q = simd_dot(m, u1)
        return 1 / sqrt(max(miterRadicandFloor, 1 - q * q))
    }

    // MARK: MOD-3 lane profiles (not Apple; docs/rebuild-spec/MOD-3-SMOOTH-CORRIDOR-JOINS.md, LanePaths.swift)

    /// MOD-3 mix factor at piece-local distance `t`: the profile's offset there, expressed for the vertex stage's
    /// `mix(mix(start, middle, a), end, b)` — `[0, 1]` up to the turn sample, `[1, 2]` after it.
    public static func profileMixFactor(_ t: Float, _ o: SegmentOffsets, _ p: LaneProfile) -> Float {
        let v = p.value(at: t)
        func frac(_ a: Float, _ b: Float) -> Float { abs(b - a) < 1e-6 ? 0 : min(max((v - a) / (b - a), 0), 1) }
        return t <= p.d[p.turn] ? frac(o.start, o.middle) : 1 + frac(o.middle, o.end)
    }

    /// MOD-3 split distances: every profile sample strictly inside the piece.
    public static func profileSplitDistances(_ p: LaneProfile, length: Float) -> [Float] {
        p.d.filter { $0 > 1e-6 && $0 < length - 1e-6 }
    }

    /// Accepted split distances (tu, ascending) of one segment (addRibbons @0x1cb817cc0–d90, HB ch32 §32.13, C-3, EXACT):
    /// nothing when `p0 == p2 ∧ p1 == p3`; `p0, p1` iff `|start − middle| > 0.2 pt`; `p2, p3` iff `|end − middle| > 0.2 pt`;
    /// each kept only when `0.001 < p < length − 0.001` (absolute, tu of the level's tile; Q-1).
    public static func splitDistances(_ o: SegmentOffsets, _ b: OffsetBreakpoints, length: Float) -> [Float] {
        if let p = o.profile { return profileSplitDistances(p, length: length) }
        let f = splitFlags(o, b)
        var out: [Float] = []
        if f.start { out += [b.p0, b.p1] }
        if f.end { out += [b.p2, b.p3] }
        return out.filter { $0 > splitLengthMargin && $0 < length - splitLengthMargin }.sorted()
    }

    /// The two split-insertion flags (start ramp, end ramp) before the length margin; both false in case 1 (C-3).
    static func splitFlags(_ o: SegmentOffsets, _ b: OffsetBreakpoints) -> (start: Bool, end: Bool) {
        if b.p0 == b.p2 && b.p1 == b.p3 { return (false, false) }
        return (abs(o.start - o.middle) > splitOffsetThreshold, abs(o.end - o.middle) > splitOffsetThreshold)
    }

    // MARK: Build

    public static func build(tile: TileKey, tiles: TileNetwork, layout: LayoutResult, graph: RailGraph,
                             sortKey: (LineIndex) -> UInt32, layer: (LineIndex) -> UInt8,
                             patterned: (LineIndex) -> Bool) -> TileMesh {
        let p = plan(tile: tile, tiles: tiles, layout: layout, sortKey: sortKey, layer: layer, patterned: patterned)
        return build(tile: tile, tiles: tiles, layout: layout, plan: p)
    }

    /// Computes `plan` once: reuses `stored` when `stored?.meshKey == plan.key` (W-7), otherwise builds from `plan`.
    public static func buildOrReuse(stored: TileMesh?, tile: TileKey, tiles: TileNetwork, layout: LayoutResult,
                                    graph: RailGraph, sortKey: (LineIndex) -> UInt32, layer: (LineIndex) -> UInt8,
                                    patterned: (LineIndex) -> Bool) -> TileMesh {
        let p = plan(tile: tile, tiles: tiles, layout: layout, sortKey: sortKey, layer: layer, patterned: patterned)
        if let stored, stored.meshKey == p.key { return stored }
        return build(tile: tile, tiles: tiles, layout: layout, plan: p)
    }

    static func build(tile: TileKey, tiles: TileNetwork, layout: LayoutResult, plan: Plan) -> TileMesh {
        let rowCount = Float(plan.rows.count)
        var writer = SectionWriter()
        var batches: [RibbonBatch] = []
        for b in plan.batches {
            let sections = b.segments.map { seg -> [CrossSection] in
                let s = plan.segments[seg]!
                let piece = tiles.pieces[seg.piece]
                return crossSections(points: insertSplits(piece.points, distances: s.splits),
                                     breakpoints: piece.breakpoints, start: s.start, end: s.end,
                                     offsets: layout.offsets[seg])
            }
            writer.beginBatch(vertexCount: sections.reduce(0) { $0 + 2 * $1.count })
            let i0 = writer.indices.count
            for (seg, cs) in zip(b.segments, sections) {
                writer.append(cs, styleCoord: Vec2f(0.25, (Float(plan.rowOf[seg]!) + 0.5) / rowCount))
            }
            batches.append(RibbonBatch(layer: b.layer, sortKey: b.sortKey, patterned: b.line != nil, line: b.line,
                                       segments: b.segments, indexRange: i0..<writer.indices.count))
        }
        writer.close()
        return TileMesh(tile: tile, meshKey: plan.key, vertices: writer.vertices, indices: writer.indices,
                        sections: writer.sections, batches: batches, rowOf: plan.rowOf)
    }

    /// The `meshKey` `build` would return, without building (CONTRACT §2.8 rules: drawn segments with rows, split flags,
    /// encoded end normals, batch assignment).
    public static func meshKey(tile: TileKey, tiles: TileNetwork, layout: LayoutResult, graph: RailGraph,
                               sortKey: (LineIndex) -> UInt32, layer: (LineIndex) -> UInt8,
                               patterned: (LineIndex) -> Bool) -> UInt64 {
        plan(tile: tile, tiles: tiles, layout: layout, sortKey: sortKey, layer: layer, patterned: patterned).key
    }

    // MARK: Plan (everything the buffers depend on)

    struct SegmentPlan {
        var splits: [Float]                // tu, accepted split distances
        var flags: (start: Bool, end: Bool)
        var start: Vec2f, end: Vec2f       // resolved end cross-section normals
    }
    struct BatchPlan {
        var layer: UInt8, sortKey: UInt32, line: LineIndex?   // line non-nil = patterned (A-5)
        var segments: [SegmentKey]
    }
    struct Plan {
        var rows: [SegmentKey]             // row order
        var rowOf: SegmentTable<Int>
        var segments: SegmentTable<SegmentPlan>
        var batches: [BatchPlan]           // ordered (layer, sortKey, patterned, line)
        var key: UInt64
    }

    /// Drawn segments of the tile: pieces ascending, then the link's slot order (`LinkLayout.slots` = drawn lines;
    /// hidden members are not slots and get no row and no vertices, D-9). One solid batch per (layer, sortKey); a dashed
    /// line also gets a patterned batch (layer, sortKey, line) with its own copy of the vertices (A-5: the engine's second
    /// `addRibbons`).
    static func plan(tile: TileKey, tiles: TileNetwork, layout: LayoutResult, sortKey: (LineIndex) -> UInt32,
                     layer: (LineIndex) -> UInt8, patterned: (LineIndex) -> Bool) -> Plan {
        var rows: [SegmentKey] = [], rowOf = SegmentTable<Int>(), segments = SegmentTable<SegmentPlan>()
        struct BatchID: Hashable, Comparable {
            var layer: UInt8, sortKey: UInt32, line: Int   // line −1 = solid
            static func < (a: Self, b: Self) -> Bool {
                (a.layer, a.sortKey, a.line >= 0 ? 1 : 0, a.line) < (b.layer, b.sortKey, b.line >= 0 ? 1 : 0, b.line)
            }
        }
        var batchSegments: [BatchID: [SegmentKey]] = [:]
        for k in (tiles.piecesInTile[tile] ?? []).sorted() {
            let piece = tiles.pieces[k]
            guard piece.points.count >= 2 else { continue }
            for l in layout.links[piece.link].slots {
                let seg = SegmentKey(piece: k, line: l)
                guard let o = layout.offsets[seg], let ends = layout.endNormals[seg] else { continue }
                rowOf[seg] = rows.count
                rows.append(seg)
                let (d0, d1) = endDirections(piece.points)
                segments[seg] = SegmentPlan(splits: splitDistances(o, piece.breakpoints, length: piece.length),
                                            flags: splitFlags(o, piece.breakpoints),
                                            start: endNormal(ends.start, direction: d0), end: endNormal(ends.end, direction: d1))
                let solid = BatchID(layer: layer(l), sortKey: sortKey(l), line: -1)
                batchSegments[solid, default: []].append(seg)
                if patterned(l) { batchSegments[BatchID(layer: solid.layer, sortKey: solid.sortKey, line: l), default: []].append(seg) }
            }
        }
        let batches = batchSegments.keys.sorted().map {
            BatchPlan(layer: $0.layer, sortKey: $0.sortKey, line: $0.line >= 0 ? $0.line : nil, segments: batchSegments[$0]!)
        }
        var h = FNV1a()
        // Tile zoom is part of the key: per-level networks (Amendment 2) reuse the same x/y at different z.
        h.add(UInt64(tile.z)); h.add(UInt64(bitPattern: Int64(tile.x))); h.add(UInt64(bitPattern: Int64(tile.y))); h.add(UInt64(rows.count))
        for b in batches {
            h.add(UInt64(b.layer)); h.add(UInt64(b.sortKey)); h.add(UInt64(bitPattern: Int64(b.line ?? -1)))
            h.add(UInt64(b.segments.count))
            for seg in b.segments {
                let s = segments[seg]!
                h.add(UInt64(seg.piece)); h.add(UInt64(seg.line)); h.add(UInt64(rowOf[seg]!))
                h.add((s.flags.start ? 1 : 0) | (s.flags.end ? 2 : 0))
                if let o = layout.offsets[seg], let p = o.profile {                      // MOD-3: zoom-dependent profiles
                    h.add(UInt64(p.turn)); h.add(UInt64(o.start.bitPattern) << 32 | UInt64(o.middle.bitPattern))
                    h.add(UInt64(o.end.bitPattern))
                    for (d, v) in zip(p.d, p.v) { h.add(UInt64(d.bitPattern) << 32 | UInt64(v.bitPattern)) }
                }
                for n in [s.start, s.end] {
                    let e = encodeNormal(n)
                    h.add(UInt64(UInt16(bitPattern: e.x)) << 16 | UInt64(UInt16(bitPattern: e.y)))
                }
            }
        }
        return Plan(rows: rows, rowOf: rowOf, segments: segments, batches: batches, key: h.value)
    }

    // MARK: Cross-sections

    struct CrossSection: Equatable {
        var point: Vec2f       // tu, tile-local centreline vertex
        var normal: Vec2f      // unit, miter-scaled or edge-scaled (|n| ≤ 4)
        var distance: Float    // tu, piece-local centreline distance
        var mixFactor: Float
    }

    /// Insert polyline vertices at `distances` (tu, ascending): on segment i the parameter `t = (p − cumBefore)/len_i`
    /// clamped to [0, 1] (no margin, Q-1) gives the vertex `P[i−1]·(1 − t) + P[i]·t`, inserted before `P[i]`. A vertex
    /// that equals its predecessor or `P[i]` exactly is dropped (computeMesh's exact-duplicate rule): a split on an
    /// existing vertex leaves that vertex, which carries the mix factor of its own distance.
    static func insertSplits(_ points: [Vec2f], distances: [Float]) -> [Vec2f] {
        guard points.count >= 2, !distances.isEmpty else { return points }
        let cum = TileNetwork.cumulative(points)
        var out = [points[0]], j = 0
        for i in 1..<points.count {
            let len = cum[i] - cum[i - 1]
            while j < distances.count && distances[j] <= cum[i] {
                let t = len > 0 ? min(max((distances[j] - cum[i - 1]) / len, 0), 1) : 0
                let q = points[i - 1] * (1 - t) + points[i] * t
                if q != out[out.count - 1] && q != points[i] { out.append(q) }
                j += 1
            }
            out.append(points[i])
        }
        return out
    }

    /// Shared GEOM-002/003/005/006 ribbon cross-section generator used by BOTH All-Lines
    /// (`RibbonMesh.crossSections`) and User-Trips (`TripTess.ribbon`). Emits flat end caps
    /// (or explicit junction/tile-edge end normals) and miter / multi-piece bend fans at every
    /// interior vertex using `bendPieces(turnAngle:)` and `onePieceMiterScale(d0:d1:)`.
    public static func stripCrossSections(
        points: [Vec2f],
        startNormal: Vec2f? = nil,
        endNormal: Vec2f? = nil
    ) -> [(point: Vec2f, normal: Vec2f, distance: Float)] {
        guard points.count >= 2 else { return [] }
        let cum = TileNetwork.cumulative(points)
        // GEOM-002: degenerate directions fall back to the neighbouring one, never a normalised zero vector.
        var dirs: [Vec2f?] = (1..<points.count).map { unit(points[$0] - points[$0 - 1]) }
        let fallback = dirs.compactMap { $0 }.first ?? Vec2f(1, 0)
        var last = fallback
        for i in dirs.indices { if let d = dirs[i] { last = d } else { dirs[i] = last } }
        var out: [(point: Vec2f, normal: Vec2f, distance: Float)] = []
        out.reserveCapacity(points.count + 4)
        out.append((points[0], startNormal ?? normal(dirs[0]!), cum[0]))
        for i in 1..<(points.count - 1) {
            let d0 = dirs[i - 1]!, d1 = dirs[i]!
            var theta = atan2(d1.y, d1.x) - atan2(d0.y, d0.x)
            if theta > .pi { theta -= 2 * .pi } else if theta < -.pi { theta += 2 * .pi }
            let m = unit(d0 + d1).map(normal) ?? rotate(normal(d0), theta / 2)
            let pieces = bendPieces(turnAngle: theta)
            if pieces < 2 {
                out.append((points[i], m * onePieceMiterScale(d0: d0, d1: d1), cum[i]))
            } else {
                let denom = Float(pieces - 1)
                for k in 0..<pieces {
                    out.append((points[i], rotate(m, (Float(k) / denom - 0.5) * theta), cum[i]))
                }
            }
        }
        out.append((points[points.count - 1], endNormal ?? normal(dirs[points.count - 2]!), cum[points.count - 1]))
        return out
    }

    /// Cross-sections of one All-Lines segment with offset mixFactor interpolation.
    static func crossSections(points: [Vec2f], breakpoints b: OffsetBreakpoints, start: Vec2f, end: Vec2f,
                              offsets: SegmentOffsets? = nil) -> [CrossSection] {
        stripCrossSections(points: points, startNormal: start, endNormal: end).map { s in
            let f = offsets.flatMap { o in o.profile.map { profileMixFactor(s.distance, o, $0) } } ?? mixFactor(s.distance, b)
            return CrossSection(point: s.point, normal: s.normal, distance: s.distance, mixFactor: f)
        }
    }

    /// End cross-section normal: `.perpendicular` → `n(d)` of the end segment; junction and tile-edge vectors as given
    /// (already oriented and scaled by U6, CONTRACT §2.7 step 4).
    static func endNormal(_ e: EndNormal, direction d: Vec2f) -> Vec2f {
        switch e {
        case .perpendicular: return normal(d)
        case .junction(let v), .tileEdge(let v): return v
        }
    }

    static func endDirections(_ p: [Vec2f]) -> (Vec2f, Vec2f) {
        let dirs = (1..<p.count).compactMap { unit(p[$0] - p[$0 - 1]) }
        return (dirs.first ?? Vec2f(1, 0), dirs.last ?? Vec2f(1, 0))
    }

    // MARK: Vertex encoding (writeVertex, DefaultVbo, SCALE §3e, EXACT)

    /// Widened tile-local encoding (host deviation from Apple's `clamp(p, 0, 1)·65535`): PackTile.decode shifts
    /// TW/HK/MO piece points in absolute mp against the packed tile, so a packed point in [0, 1]² lands at up to
    /// (1.48, 1.30) tu at z15 (HK candidate-box maximum; measured TW/HK/MO samples (1.36–1.47, 1.27–1.29)) — the old
    /// clamp snapped that east/south band onto the tile edge (up to ~0.47 tu). Codes now span [−1, 2] tu:
    /// `(p + 1)·21845` rounded (65535/3 = 21845 exactly), step 3/65535 tu (z15: 0.375 mp, ≤0.19 mp rounding error;
    /// z16 step 0.19 mp), covering the z16 box maxima (1.96, 1.60). Decoded as `code/65535·3 − 1` in
    /// `RibbonVertexStage.position` below and in `transitLine_vertex` (TransitLine.metal); the ushort2Normalized
    /// attribute and 40-byte stride are unchanged (the shader remaps, it does not sample position).
    static func encodePosition(_ p: Vec2f) -> SIMD2<UInt16> {
        func code(_ v: Float) -> UInt16 { UInt16(((min(max(v, -1), 2) + 1) * 21845).rounded()) }
        return SIMD2(code(p.x), code(p.y))
    }
    /// `Int16(n·8191.875 − 0.5)` (`0x45ffff00`); the shader receives n/4.
    static func encodeNormal(_ n: Vec2f) -> SIMD2<Int16> { SIMD2(snorm(n.x * 8191.875 - 0.5), snorm(n.y * 8191.875 - 0.5)) }
    /// `Int16(t·32767.5 − 0.5)`.
    static func encodeTexCoord(_ t: Vec2f) -> SIMD2<Int16> { SIMD2(snorm(t.x * 32767.5 - 0.5), snorm(t.y * 32767.5 - 0.5)) }
    private static func snorm(_ v: Float) -> Int16 { Int16(min(max(v, -32768), 32767)) }

    /// Accumulates vertices and 16-bit indices into sections of at most 65 535 vertices (GEOM-008). A batch that fits
    /// starts a new section when it would not fit in the current one, so it is drawable with one base vertex; a segment
    /// longer than a section continues in the next one from a repeated cross-section.
    struct SectionWriter {
        var vertices: [RibbonVertex] = []
        var indices: [UInt16] = []
        var sections: [(baseVertex: Int, indexRange: Range<Int>)] = []
        var base = 0, indexStart = 0

        mutating func beginBatch(vertexCount: Int) {
            let used = vertices.count - base
            if used > 0 && used + vertexCount > maxVerticesPerSection { close() }
        }
        mutating func close() {
            guard vertices.count > base else { return }
            sections.append((base, indexStart..<indices.count))
            base = vertices.count; indexStart = indices.count
        }
        mutating func append(_ cs: [CrossSection], styleCoord: Vec2f) {
            var i = 0
            while i < cs.count {
                if vertices.count - base + 4 > maxVerticesPerSection { close() }
                let room = (maxVerticesPerSection - (vertices.count - base)) / 2
                let j = min(cs.count, i + room)
                let first = UInt16(vertices.count - base)
                for c in cs[i..<j] {
                    let pos = encodePosition(c.point)
                    vertices.append(RibbonVertex(position: pos, normal: encodeNormal(c.normal),
                                                 texCoord: encodeTexCoord(Vec2f(0, -1)), styleCoord: styleCoord,
                                                 mixFactor: c.mixFactor, distance: c.distance))
                    vertices.append(RibbonVertex(position: pos, normal: encodeNormal(-c.normal),
                                                 texCoord: encodeTexCoord(Vec2f(0, 1)), styleCoord: styleCoord,
                                                 mixFactor: c.mixFactor, distance: c.distance))
                }
                for q in 0..<UInt16(max(0, j - i - 1)) {
                    let v = first + 2 * q
                    indices += [v, v + 1, v + 2, v + 1, v + 3, v + 2]
                }
                if j == cs.count { break }
                close()
                i = j - 1   // the next section repeats the last cross-section
            }
        }
    }
}

// MARK: - Vertex stage

/// CPU mirror of transitLine_vertex (CONTRACT §4.3): hit test, probes, CG fallback, tests.
extension RibbonVertexStage {
    /// mp position of vertex `v` (tile of any level: `tile.origin + local·tile.size`): `p + normal·4·(texCoord.y·offset + inflation·hw_q)·tilePerPoint` with `hw_q`, start,
    /// middle, end decoded from the vertex's style-texture row and `offset = mix(mix(start, middle, a), end, b)`,
    /// `a = clamp(f, 0, 1)`, `b = max(|f| − 1, 0)`. `inflation` 2.5 = GPU quad, 1.0 = visible (0.5-alpha) edge.
    /// Mercator factor 1 (I-14). `tilePerPoint` in tu / pt.
    public static func position(_ v: RibbonVertex, tile: TileKey, texture: TileStyleTexture, tilePerPoint: Float,
                                inflation: Float) -> Vec2 {
        let p = Vec2f(Float(v.position.x) / 65535 * 3 - 1, Float(v.position.y) / 65535 * 3 - 1)   // inverse of encodePosition ([−1, 2] tu); mirrors TransitLine.metal
        let rows = texture.pixels.count
        guard rows > 0 else { return tile.origin + Vec2(p) * tile.size }
        let row = min(max(Int((v.styleCoord.y * Float(rows)).rounded(.down)), 0), rows - 1)
        let s = texture.decoded(row: row)
        let a = min(max(v.mixFactor, 0), 1), b = max(abs(v.mixFactor) - 1, 0)
        let gm = s.start + (s.middle - s.start) * a
        let offset = gm + (s.end - gm) * b
        func unorm(_ c: Int16) -> Float { max(Float(c) / 32767, -1) }
        let normal = Vec2f(unorm(v.normal.x), unorm(v.normal.y)) * 4
        let side = unorm(v.texCoord.y)
        let q = p + normal * ((side * offset + inflation * s.halfWidth) * tilePerPoint)
        return tile.origin + Vec2(q) * tile.size
    }

    /// mp of the ribbon centre at vertex `v` (half width 0): `p − offset·n·tilePerPoint`, the same for both vertices of a pair.
    public static func centre(_ v: RibbonVertex, tile: TileKey, texture: TileStyleTexture, tilePerPoint: Float) -> Vec2 {
        position(v, tile: tile, texture: texture, tilePerPoint: tilePerPoint, inflation: 0)
    }
}

// MARK: - Helpers

/// `n(t) = (t.y, −t.x)`: the vertex-pair normal in tile-local space (y south), CONTRACT §2.7.
@inline(__always) private func normal(_ t: Vec2f) -> Vec2f { Vec2f(t.y, -t.x) }
/// Unit vector, nil when both components are within 1e-10 of zero (GEOM-002).
@inline(__always) private func unit(_ v: Vec2f) -> Vec2f? {
    abs(v.x) < 1e-10 && abs(v.y) < 1e-10 ? nil : simd_normalize(v)
}
@inline(__always) private func rotate(_ v: Vec2f, _ a: Float) -> Vec2f {
    let c = cos(a), s = sin(a)
    return Vec2f(v.x * c - v.y * s, v.x * s + v.y * c)
}

/// FNV-1a 64 over little-endian 64-bit words (deterministic across processes, unlike `Hasher`).
private struct FNV1a {
    var value: UInt64 = 0xcbf29ce484222325
    mutating func add(_ w: UInt64) {
        for i in 0..<8 { value = (value ^ (w >> (8 * UInt64(i)) & 0xff)) &* 0x100000001b3 }
    }
}
