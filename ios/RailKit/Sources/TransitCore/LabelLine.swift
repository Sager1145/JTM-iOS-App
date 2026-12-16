import Foundation
import simd

// U9 owns this file (CONTRACT §1.1, §2.9; HB ch28 §28.5.3–28.5.4, §28.9; STATIONS-LABELS §2.2 "Line-label algorithm";
// Amendment 1 E-1, E-2, E-3, E-7). Pure functions.

extension LabelLines {
    /// Chains of links with an identical ordered `records` list (W20, HB ch28 §28.9 approach 3); path = link.mapPoints.
    /// Two links chain when one ends where the next starts (`a.to == b.from`), both carry the same non-empty ordered
    /// record list, and that node has exactly one such incoming and one such outgoing link (the cross-tile stitching
    /// analogue, STATIONS-LABELS §2.2 FALLBACK; a link digitised the other way starts a new chain, since its stored order
    /// is mirrored). Chain key = id of its first link (a loop starts at its lowest link index).
    public static func build(graph: RailGraph, layout: LayoutResult) -> [LabelLine] {
        let records: [[LineIndex]] = graph.links.indices.map { k in
            k < layout.links.count && !layout.links[k].slots.isEmpty ? layout.links[k].records : []
        }
        func unique(_ ks: [LinkIndex], _ list: [LineIndex]) -> LinkIndex? {
            let m = ks.filter { records[$0] == list }
            return m.count == 1 ? m[0] : nil
        }
        var next = [LinkIndex?](repeating: nil, count: graph.links.count)
        var hasPrevious = [Bool](repeating: false, count: graph.links.count)
        for (k, link) in graph.links.enumerated() where !records[k].isEmpty && link.from != link.to {
            let node = graph.nodes[link.to]
            guard unique(node.incoming, records[k]) == k, let n = unique(node.outgoing, records[k]), n != k else { continue }
            next[k] = n
            hasPrevious[n] = true
        }
        var visited = [Bool](repeating: false, count: graph.links.count)
        var out: [LabelLine] = []
        func chain(from first: LinkIndex) {
            var ks: [LinkIndex] = []
            var k: LinkIndex? = first
            while let c = k, !visited[c] { visited[c] = true; ks.append(c); k = next[c] }
            var pts: [Vec2] = []
            for c in ks {
                let p = graph.links[c].mapPoints
                pts += pts.isEmpty ? p : Array(p.dropFirst())
            }
            out.append(LabelLine(key: graph.links[first].id, featureKey: records[first], links: ks, points: pts,
                                 classes: classes(of: layout.links[first], graph: graph, appleOrder: graph.links[first].appleOrder)))
        }
        for k in graph.links.indices where !records[k].isEmpty && !hasPrevious[k] && !visited[k] { chain(from: k) }
        for k in graph.links.indices where !records[k].isEmpty && !visited[k] { chain(from: k) }   // loops
        return out
    }

    /// MOD-1 name order (host choice, 2026-11-27): the members sorted by line index, so a given member set always reads
    /// the same. Only the representative of a merge group is drawn; the hidden members have no visible lane, so their
    /// stored order carries nothing the user can see, and it is not stable: a link digitised the other way stores it
    /// mirrored (and starts a new label run, W20), and the converter's corridor pieces can list members in different
    /// orders (東京–大宮 at z10: 秋田 / 上越 swap between e7826#1 and e9536#1).
    static func canonicalNameOrder(_ members: [LineIndex]) -> [LineIndex] { members.sorted() }

    static func classes(of l: LinkLayout, graph: RailGraph, appleOrder: [LineIndex] = []) -> [LabelClass] {
        // A parallel slot can belong to the same system while carrying a
        // completely different set of merged lines. Give each its own text.
        l.slots.map { slot in
            let lines = [slot] + l.records.filter { $0 != slot && l.merge[$0]?.representative == slot }
            let offsets = Dictionary(uniqueKeysWithValues: lines.map { ($0, Double(l.slotOffset[$0] ?? 0)) })
            return LabelClass(lines: lines, lateralOffsetPt: Double(l.slotOffset[slot] ?? 0),
                              shieldOffsetsPt: offsets, linkAttributes: linkAttributes(l, nameLine: slot, graph: graph),
                              nameMembers: canonicalNameOrder(lines),
                              nameLine: LabelNames.nameLine(of: lines, appleOrder: appleOrder, lines: graph.lines))
        }
    }

    /// Curvature zoom byte per vertex (HB ch28 §28.5.3 steps 1–2, EXACT `computeRadiusOfCurvature` @ 0x1cb9b3d44 and
    /// `createLists` @ 0x1cb9b51c8). Points in units of 2⁻¹⁵ world (`TileKey.size(zoom: 15)` mp) at every level,
    /// so `W = 2^−15` world (K-3; reading of HB §28.5.3: `W = 2^−z_tile`). Only differences matter. Endpoints are 0.
    public static func curvatureLevels(_ pointsTu: [Vec2]) -> [UInt8] {
        let n = pointsTu.count
        guard n >= 3 else { return [UInt8](repeating: 0, count: n) }
        let p = pointsTu.map { Vec2f(Float($0.x), Float($0.y)) }
        let eps: Float = 0x1p-23                                       // 0x34000000
        func norm(_ v: Vec2f, else fallback: Vec2f) -> Vec2f { simd_length_squared(v) > 0 ? simd_normalize(v) : fallback }
        var T = [Vec2f](repeating: .zero, count: n + 2)
        var r = [Double](repeating: 0, count: n)
        let t0 = norm(p[1] - p[0], else: Vec2f(1, 0))
        T[0] = t0; T[1] = t0
        var tPrev = t0
        for i in 1...(n - 2) {                                          // pass 1: tangents + kink flags
            let d = p[i + 1] - p[i]
            let t = simd_length_squared(d) > eps ? simd_normalize(d) : tPrev
            T[i + 1] = norm(t + 0.5 * (tPrev - t), else: t)            // bisector at vertex i
            r[i] = simd_dot(t, tPrev) < 0.7071 ? 0x1p-23 : 0            // 0x3f350481: a > 45° turn is a kink
            tPrev = t
        }
        T[n] = tPrev; T[n + 1] = tPrev
        let W = 0x1p-15
        var kPrev: Float = 0, lenPrev: Float = 1
        for i in 0..<n {                                                // pass 2: curvature of the longer neighbour
            let len: Float = i < n - 1 ? simd_length(p[i + 1] - p[i]) : 1
            let k = simd_length(T[i + 2] - T[i + 1]) / (len > eps ? len : 1)
            if r[i] == 0 {
                let kk = len >= lenPrev ? k : kPrev
                r[i] = kk > eps ? W / Double(kk) : .greatestFiniteMagnitude
            }
            kPrev = k; lenPrev = len
        }
        var levels = [UInt8](repeating: 0, count: n)
        for i in 1...(n - 2) { levels[i] = curvatureLevel(radius: r[i]) }
        return levels
    }

    /// `L = Q ? 31 − clz(Q) : 0`, `Q = UInt32(26/512 / r)` (fcvtzu saturates), r in world units (EXACT, `createLists`).
    static func curvatureLevel(radius r: Double) -> UInt8 {
        let q = (26.0 / 512.0) / r
        let Q: UInt32 = q >= Double(UInt32.max) ? .max : (q > 0 ? UInt32(q) : 0)
        return Q == 0 ? 0 : UInt8(31 - Q.leadingZeroBitCount)
    }

    /// World units per label point at integer zoom z: `2^−z / 768` (EXACT, `roadMetricsForZ`).
    static func worldPerLabelPoint(z: Int) -> Double { 0x1p0 / 768 / pow(2.0, Double(z)) }

    /// Road Label Spacing in world units (E-1, EXACT `roadMetricsForZ` @ 0x1cafb82b8):
    /// `u · min(max(S, 10), max(10, 0.375·(w + h)))` with `S = spacingPt > 0 ? spacingPt : 300`, `u = 2^−z/768`.
    /// `spacingPt` is `LineLabelStyle.spacing` (`0x7a`, 250 on every transit record); 300 is the engine's substitute for
    /// a value ≤ 0 only (`fcsel … 0x43960000`).
    public static func roadMetrics(z: Int, viewportPt: Vec2, spacingPt: Float) -> Double {
        let hi = max(10, 0.375 * Float(viewportPt.x + viewportPt.y))
        let s: Float = spacingPt > 0 ? spacingPt : 300
        return worldPerLabelPoint(z: z) * Double(min(max(s, 10), hi))
    }

    /// One lattice candidate of a block. `k / m` is the subdivision slot: centres `k = 1…M−1`, the start-justified
    /// candidate `k = 0`, the end-justified one `k = M`; `M ≤ 2` gives the single centre `1 / 2`.
    struct LatticeCandidate: Equatable {
        var distance: Double
        var rank: Int
        var justification: Justification
        var k: Int, m: Int
    }

    /// Placements per block (E-2, EXACT `updatePlacements` @ 0x1cb0d1724; HB ch28 §28.5.4(d)). All lengths in one unit.
    /// `N = ⌊len/pitch⌋`, `M = N > 0 ? 2^⌊log2 N⌋ : 0`; `M ≤ 2` (N = 0 included) → one centre candidate at `len/2`;
    /// else a start- and an end-justified candidate at the margin when `len/2 > pitch + margin`, then `len·k/M`,
    /// `rank = ctz(k)+1 == log2 M ? 0 : log2 M + 2 − ctz(k)`. The rank of the two justified candidates is not lifted;
    /// they take the odd-k rank `log2 M + 2` (reported in the U9 notes). Order = `updatePlacements` call order
    /// (start, end, then k = 1…M−1). No dedupe here (R-50): the `(0.8f·pitch)²` test is the `createPlacements` lambda
    /// @ 0x1cb911a1c, which returns at once unless placer+0x18 == 1, a byte nothing sets; the dedupe that does run is the
    /// feature's position map (`LinePlacer`).
    static func lattice(blockLength len: Double, pitch: Double, endMargin: Double) -> [LatticeCandidate] {
        let n = pitch > 0 ? len / pitch : 0
        let N: UInt32 = n >= Double(UInt32.max) ? .max : (n > 0 ? UInt32(n) : 0)
        let M = N > 0 ? 1 << (31 - N.leadingZeroBitCount) : 0
        if M <= 2 { return [LatticeCandidate(distance: len / 2, rank: 0, justification: .centre, k: 1, m: 2)] }
        let log2M = M.trailingZeroBitCount
        var raw: [LatticeCandidate] = []
        if len / 2 > pitch + endMargin {
            raw.append(LatticeCandidate(distance: endMargin, rank: log2M + 2, justification: .start, k: 0, m: M))
            raw.append(LatticeCandidate(distance: len - endMargin, rank: log2M + 2, justification: .end, k: M, m: M))
        }
        for k in 1..<M {
            let tz = k.trailingZeroBitCount
            raw.append(LatticeCandidate(distance: len * Double(k) / Double(M), rank: tz + 1 == log2M ? 0 : log2M + 2 - tz,
                                        justification: .centre, k: k, m: M))
        }
        return raw
    }

    /// Blocks of a label line at integer zoom z (`LineLabelPlacer::populateBlocks`, HB ch28 §28.5.4(c)): the path splits
    /// at every vertex whose curvature byte is `> z` (type-4 break, E-7); a block shorter than `minLength` is dropped.
    /// `cumulative` and the returned ranges share one unit.
    static func blocks(cumulative: [Double], levels: [UInt8], z: Int, minLength: Double) -> [ClosedRange<Double>] {
        guard let total = cumulative.last, cumulative.count == levels.count else { return [] }
        var out: [ClosedRange<Double>] = []
        var start = 0.0
        func emit(_ end: Double) { if end - start >= minLength { out.append(start...end) } }
        for i in levels.indices where Int(levels[i]) > z {
            emit(cumulative[i])
            start = cumulative[i]
        }
        emit(total)
        return out
    }
}
