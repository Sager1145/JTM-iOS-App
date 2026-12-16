import Foundation
import simd

// JunctionLayout.swift (U6, CONTRACT §1.1, §2.7 steps 2–5; Amendment 1 B-4, B-5, B-6, C-2, C-3).
// Per style update: merge passes (RailMerge.swift) and the slot accumulator per graph link, then per link piece the
// junction offsets from each junction's main link, end normals and the continuity collapse.
// `n(t) = (t.y, −t.x)` in map/tile-local space (y south, I-4): positive offsets lie right of the digitised direction.

extension ParallelLayout {
    /// Slot accumulator (HB ch32 §32.2, EXACT, Float). Walks `records`, skipping records without a representative
    /// (not visible). A record whose representative already has a slot reuses it (I-5 → EXACT: the slot sits where the
    /// group's first member appears and is sized by `style(rep, rep.mergeType)`); otherwise it opens the next slot.
    public static func layout(records: [LineIndex], merge: LineMap<SegmentMergeState>,
                              style: (LineIndex, UInt8) -> ResolvedLineStyle) -> LinkLayout {
        var slots: [LineIndex] = []
        var slotStyles: [ResolvedLineStyle] = []
        var centres: [Float] = []
        var slotIndex = LineMap<Int>()
        slotIndex.reserveCapacity(records.count)
        var cursor: Float = 0
        for r in records {
            guard let rep = merge[r]?.representative else { continue }
            if let i = slots.firstIndex(of: rep) { slotIndex[r] = i; continue }
            let s = style(rep, merge[rep]?.mergeType ?? 0)
            let gap = slotStyles.last.map { slotGap($0, s) } ?? 0
            centres.append(cursor + gap + s.fill / 2)
            cursor += gap + s.fill
            slotIndex[r] = slots.count
            slots.append(rep)
            slotStyles.append(s)
        }
        let total = cursor
        let slotOffset = slotIndex.mapValues { centres[$0] - total / 2 }
        let maxLinkOffset = slotStyles.isEmpty ? 0 : total - (slotStyles[0].fill + slotStyles[slotStyles.count - 1].fill) / 2
        return LinkLayout(records: records, merge: merge, slots: slots, slotStyles: slotStyles, slotIndex: slotIndex,
                          slotOffset: slotOffset, totalWidth: total, maxLinkOffset: maxLinkOffset)
    }

    /// Gap before slot `cur` (pt): equal sortKeys → `max(s_prev, s_cur)`; different sortKeys →
    /// `max(max(s_prev, (o_prev − w_prev)/2), max(s_cur, (o_cur − w_cur)/2))` (`fcsel` @0x1cb54c258, EXACT).
    static func slotGap(_ prev: ResolvedLineStyle, _ cur: ResolvedLineStyle) -> Float {
        if cur.sortKey == prev.sortKey { return max(prev.spacing, cur.spacing) }
        return max(max(prev.spacing, (prev.outer - prev.fill) / 2), max(cur.spacing, (cur.outer - cur.fill) / 2))
    }
}

extension JunctionLayout {
    /// `|sum|` below which a junction pair normal does not exist (EXACT).
    static let pairNormalCutoff: Float = 0.01
    /// |cos| of the angle between two pieces' outward directions at a node at/above which they count as
    /// one parallel corridor for main-slot adoption (0.85 ≈ 32° from collinear: a 26.6° feeder still joins
    /// the corridor, a 45° crossing — Yamanote vs Tokaido Shinkansen at Tokyo — no longer does). Below it
    /// the pieces cross: intersecting lines are not parallel lines and must not trigger the parallel join.
    static let parallelJunctionDot: Float = 0.85
    /// Dot margin by which a non-main straight-through continuation must beat the main link's own
    /// continuation dot before it overrides main-slot adoption (Phase F). 0.05 ≈ the gap between a
    /// ≤10°-from-straight continuation (dot ≤ −0.985) and an ≥18° bend (dot ≥ −0.95): only a clearly
    /// straighter non-main piece keeps the lane's own middle at the node; a main link that is itself
    /// (near-)straightest still adopts (L9/L10/L15 lane-change semantics unchanged).
    static let straightContinuationMargin: Float = 0.05
    /// `|Σ out(p)|` below which the main-link reference direction is the zero vector (C-2).
    static let mainDirectionCutoff: Float = 1e-6
    /// Largest tile-edge vector scale `1/d` that is applied (EXACT rule, I-9).
    static let tileEdgeScaleLimit: Float = 4
    /// Largest piece length (tu) whose tile-edge end tangent is taken from the sibling piece across
    /// the seam instead of the piece itself (Phase H sliver): ≈ 4 grid steps at 8191 (2 at 4095) --
    /// below this the piece's own end segment is quantisation noise and its tile-edge normal would
    /// disagree with the sibling's, stepping the displaced seam point between tiles.
    static let sliverTileEdgeLengthMax: Float = 0.0005
    /// Minimum |dot(perp(sibling tangent), seam axis)| for the sliver sibling-tangent substitution
    /// (Phase H): a shallow seam crossing (small d, tile-edge vector scaled ≫ 1) would let the
    /// along-seam displacement dominate the sliver segment for outer lanes (HK LRT 615, d = 0.31:
    /// amp trades from the +2.8 pt lane to the −2.8 pt lane), so only well-conditioned crossings
    /// (d ≥ 0.5, JP 34.48728 d = 0.92) take the sibling tangent; shallow ones keep their own.
    static let sliverTileEdgeMinDot: Float = 0.5
    /// Rendered length (pt) at/below which a junction-adjacent piece is a sliver for the Phase I-1
    /// junction-normal seam rule (below), when the TU bound above misses it at street zoom
    /// (JP 34.96874 piece 0.00078 tu = 2.3 pt at SELZ 18.5). Scope: pieces with a junction at one
    /// end and a tile edge at the other whose own junction normal exists -- all regions/line types;
    /// the touched-site census is in the Phase I-1 audit section. Longer pieces keep Phase H/Apple.
    static let sliverAtJunctionMaxPt: Float = 3.0
    /// Phase I-1 gate refinement: the junction-normal seam rule (below) replaces the Phase H sibling
    /// tangent only where Phase H is absent or fails -- a shallow sibling crossing
    /// (|dot| < sliverTileEdgeMinDot, HK LRT 615 d = 0.31), or a rendered piece longer than this
    /// (Phase H's 0.0005 tu bound is 0.36 pt at canonical z15; at street zoom the same TU piece is
    /// 0.5-0.8 pt and the sibling-tangent fold dominates the W3 chord: JP 39.70655 canonical
    /// -1.2 deg (sibling) vs street +97.0 deg; junction-normal seam: street +1.3 deg). At/below it
    /// with a well-conditioned sibling, Phase H behaviour is retained byte-for-byte. It also requires
    /// the sibling piece in this slice to be a tail-only stub (its stored points do not reach the
    /// seam point): with a complete sibling piece the two tiles' tile-edge seam points already agree
    /// and the junction-normal seam point instead steps against the sibling's ( JP 38.27742 canonical
    /// 1.8 -> 178.2 deg, JP 36.29742 street -2.9 -> 163.7 deg under the unrefined gate).
    static let sliverSiblingMaxPt: Float = 0.4
    /// A sibling piece whose tile-edge-end stored point lies further than this (tu, along the seam
    /// axis) from the tile edge is a tail-only spill stub: it carries no seam point in this slice.
    static let sliverSiblingStubEdgeTol: Float = 0.05
    /// Phase Z2 short-end-segment chord tangent (JP z15 sharp catalogue, 38 rows): when a piece's
    /// first/last segment is below this many grid units (mp at the piece's tile scale; the pack
    /// quantum is tile size - 1 per level, so mp ~= quantum steps), the junction bisector normal
    /// uses the chord to the arc-sampled point below instead of that segment alone. The gate
    /// isolates the sub-~4pt-at-canonical end segments (50 units = 4.4 pt at the harness
    /// canonical camera, 1 pt = 11.3 mp at z15); longer end segments keep Apple's first-segment
    /// tangent exactly (L9-L16 fixtures and the Phase F/I-1C evidence sites are above the gate).
    /// Scoped to `normalForLinkPair(chord: true)` inside `compute` only: junction decisions
    /// (main, adoption, Phase F, collinearity), the tile-edge tangent and the I-1C 115-165 deg
    /// window all stay on first-segment tangents (census-tuned, §Z2: decision/tile-edge chord
    /// regressed the sweep; gate 200 regressed canonical catalogue rows idx11/idx0).
    static let chordEndSegmentMaxUnits: Float = 50
    /// Minimum arc (grid units) to the second vertex for the chord to apply: the wider-380 scan
    /// distance of the Phase Y catalogue. Below it the two-segment chord is a local curve, not
    /// the long straight the micro-segment precedes (e392/e10724 sweep regressions, §Z2), and
    /// the first-segment tangent is kept.
    static let chordSampleUnits: Float = 380
    /// Phase I-1C scoped sharp-junction revert (below): through-turn window at a junction
    /// (radians, = harness raw bend between outward tangents) inside which a MOD-3 profiled
    /// segment reverts to its Apple ramp. 115-165 deg isolates hairpin feeder joins evidenced in
    /// JP z15 (119.2 deg at 35.34560, 121.2 deg at 35.72107; next profiled sharp through-pair is
    /// 103 deg and keeps MOD-3); the 165 deg cap excludes near-180 deg same-direction carrier
    /// pairings at parallel-overlap throats (not through lanes). Ordinary corners (90 deg) and
    /// L9/L10/L12/L15/L16 fixtures are untouched.
    static let sharpJunctionTurnMinRad: Float = 115 * .pi / 180
    static let sharpJunctionTurnMaxRad: Float = 165 * .pi / 180
    // The mini-Shinkansen and conventional lines have independent links
    // with coincident geometry. Give the dedicated branch a screen-space
    // lane while keeping the Tohoku through services on their shared track.
    // The captured link IDs retain the original orientation across tile cuts.
    static func miniShinkansenSide(_ link: GraphLink, lines: [GraphLine]) -> Float? {
        guard link.relations.count == 1, let index = link.relations.first,
              lines[index].routeType == 101, link.id.hasPrefix("hsr:") else { return nil }
        switch lines[index].id {
        case "apple:11021570446721951054": // Yamagata, positive towards Shinjo
            switch link.id {
            case "hsr:(238675838, 103616148):(238922141, 103758477)",
                 "hsr:(238691185, 103485995):(238694154, 103537878)",
                 "hsr:(238808420, 102805168):(238860014, 102964560)",
                 "hsr:(238860014, 102964560):(238868193, 103077732)": return -1
            default: return 1
            }
        case "apple:17172083190298160959": // Akita reverses at Omagari
            switch link.id {
            case "hsr:(238676873, 101886444):(238935488, 102126808)",
                 "hsr:(238935488, 102126808):(238937711, 102129562)": return 1
            default: return -1
            }
        default: return nil
        }
    }

    public static func compute(graph: RailGraph, tiles: TileNetwork,
                               present: (LineIndex) -> Bool,                      // z ≥ line.minZoom ∧ style.visible
                               style: (LineIndex, UInt8) -> ResolvedLineStyle,     // (line, mergeType)
                               mergeInputs: (LineIndex) -> MergeLineInputs,
                               disable: MergeDisableMask,
                               collapseScale: Float,                               // tu / px
                               smoothJoins: SmoothJoins? = nil,                    // MOD-3; nil = exactly Apple
                               pieceOrdinal: [Int]? = nil) -> LayoutResult {       // index along the link; nil = piecesOfLink order
        // Steps 1–2: merge passes and accumulator per graph link.
        let links: [LinkLayout] = graph.links.map { link in
            let records = link.relations.filter(present)
            // Japan's display pack already separates the Yokosuka tunnel from surface JR.
            // Narita Express shares that tunnel, so the normal same-colour merge applies.
            let merge = MergeGrouping.compute(order: records, inputs: mergeInputs, disable: disable)
            var layout = ParallelLayout.layout(records: records, merge: merge, style: style)
            if let line = layout.slots.first, let ink = layout.slotStyles.first,
               let side = miniShinkansenSide(link, lines: graph.lines) {
                // Leave room for the two independent platform dots at station zoom.
                let distance = max(7, ink.outer + max(1, ink.spacing))
                layout.slotOffset[line] = side * distance
                layout.miniShinkansenLane = true
            }
            return layout
        }
        let nodeCount = tiles.incoming.count
        let mains: [PieceIndex?] = (0..<nodeCount).map { mainLink(at: $0, tiles: tiles, links: links) }

        var offsets = SegmentTable<SegmentOffsets>()
        var endNormals = SegmentTable<(start: EndNormal, end: EndNormal)>()
        var junctionSlots = IndexMap<SmallMap<SegmentKey, JunctionSlot>>(count: nodeCount)
        var collapsedPieces = Set<PieceIndex>()
        var slotCache = [[Int]?](repeating: nil, count: tiles.pieces.count * 2)   // piece · 2 + end → junction slot k per own slot (R-46 §2.2)
        var linkOrdinal = [Int](repeating: 0, count: tiles.pieces.count)          // index along its link (sliver sibling lookup, Phase H)
        for ps in tiles.piecesOfLink { for (i, p) in ps.enumerated() { linkOrdinal[p] = i } }
        func laneKey(_ l: LineIndex) -> LaneKey {
            let m = mergeInputs(l)
            return LaneKey(system: m.system, rgba: m.rgba, isShinkansen: m.isShinkansen)
        }

        for (k, piece) in tiles.pieces.enumerated() {
            let lay = links[piece.link]
            for (l, ownSlot) in lay.slotIndex {
                guard let mid = lay.slotOffset[l] else { continue }   // not visible (B-4)
                let hidden = lay.merge[l]?.hidden ?? false
                let key = SegmentKey(piece: k, line: l)
                var junctionEndNormal: EndNormal? = nil   // Phase I-1: this segment's junction-end normal (sliver seam rule)

                // Steps 3–4 per end.
                func end(_ e: PieceEnd, atStart: Bool) -> (offset: Float, normal: EndNormal) {
                    let tangent = atStart ? startTangent(piece) : endTangent(piece)
                    switch e {
                    case .tileEdge(let edge):
                        // Sibling across the seam (Phase H lookup; also the Phase I-1 gate input).
                        let ptLength: Float? = smoothJoins.flatMap { $0.tilePerPoint > 0 ? piece.length / $0.tilePerPoint : nil }
                        let sliverCandidate = piece.length <= Self.sliverTileEdgeLengthMax
                            || (ptLength.map { $0 <= Self.sliverAtJunctionMaxPt } ?? false)
                        var siblingTangent: Vec2f? = nil
                        var siblingDot: Float? = nil
                        var siblingTailOnly = false   // Phase I-1: sibling stub carries no seam point in this slice
                        if sliverCandidate {
                            let pcs = tiles.piecesOfLink[piece.link]
                            let ord = linkOrdinal[k]
                            let eAxis: Vec2f = edge % 2 == 0 ? Vec2f(0, 1) : Vec2f(1, 0)
                            if atStart, ord > 0 {
                                let prev = tiles.pieces[pcs[ord - 1]]
                                if case .tileEdge(let pe) = prev.end, prev.length > Self.sliverTileEdgeLengthMax {
                                    let ts = endTangent(prev)
                                    siblingTangent = ts
                                    siblingDot = abs(simd_dot(perp(ts), eAxis))
                                    if let last = prev.points.last {
                                        let c = pe % 2 == 0 ? last.x : last.y
                                        siblingTailOnly = min(abs(c), abs(c - 1)) > Self.sliverSiblingStubEdgeTol
                                    }
                                }
                            } else if !atStart, ord + 1 < pcs.count {
                                let next = tiles.pieces[pcs[ord + 1]]
                                if case .tileEdge(let ne) = next.start, next.length > Self.sliverTileEdgeLengthMax {
                                    let ts = startTangent(next)
                                    siblingTangent = ts
                                    siblingDot = abs(simd_dot(perp(ts), eAxis))
                                    if let first = next.points.first {
                                        let c = ne % 2 == 0 ? first.x : first.y
                                        siblingTailOnly = min(abs(c), abs(c - 1)) > Self.sliverSiblingStubEdgeTol
                                    }
                                }
                            }
                        }
                        // Phase I-1 (junction-adjacent sliver; HK LRT 615 shallow seam, JP street-zoom
                        // slivers): when this sliver already meets a junction whose shared normal exists,
                        // displace the seam point with that junction normal instead of any tile-edge vector.
                        // The seam point then lies on the lane leaving the junction, so the drawn segment
                        // junction->seam follows the raw segment; a tile-edge vector (along the seam,
                        // scaled 1/d) instead folds the segment back across the seam whenever the lane
                        // offset carries the junction point past it (HK slot +2.8: 79.5 deg at W3; the
                        // ungated Phase H sibling tangent traded it to the -2.8 lane, +89.2 deg, because
                        // the stub sibling tangent is unrelated to the seam segment). Gate (Phase I-1
                        // refinement): only where the sibling in this slice is a tail-only stub (no seam
                        // point to agree with) AND Phase H sibling is shallow (|dot| < 0.5) or the
                        // rendered piece exceeds sliverSiblingMaxPt (street zoom) -- canonical
                        // well-conditioned sibling cases and complete-sibling seams keep Phase H/own
                        // exactly. Scope: junction-adjacent sliver pieces (TU bound, or <=
                        // sliverAtJunctionMaxPt rendered) of any region/line type with a junction normal
                        // at the other end; the touched-site census is listed in the Phase I-1 audit
                        // section. No junction normal -> Phase H/own below.
                        if sliverCandidate, siblingTailOnly,
                           let jn = junctionEndNormal, case .junction(let jv) = jn,
                           (ptLength.map { $0 > Self.sliverSiblingMaxPt } ?? false)
                               || (siblingDot.map { $0 < Self.sliverTileEdgeMinDot } ?? true) {
                            return (mid, .tileEdge(jv))
                        }
                        // Phase Z2: the tile-edge tangent stays first-segment (own-piece chord variant
                        // regressed the sweep census, §Z2; Phase H sibling rule below unchanged).
                        // Sliver piece (Phase H): its own end segment is a few quantisation steps, so
                        // its tangent is noise and the tile-edge normal would disagree with the
                        // sibling piece across the seam (stepped seam displacement, JP 34.48728 /
                        // HK LRT 615 W3 hooks). Use the sibling tangent at the seam instead so both
                        // sides displace the seam point identically; longer pieces keep their own.
                        var t = tangent
                        if piece.length <= Self.sliverTileEdgeLengthMax,
                           let ts = siblingTangent, let d = siblingDot, d >= Self.sliverTileEdgeMinDot { t = ts }
                        return (mid, tileEdgeNormal(edge: edge, tangent: t))
                    case .junction(let n):
                        let here = atStart ? tiles.outgoing[n] : tiles.incoming[n]
                        guard here.contains(k) else { return (mid, .perpendicular) }   // not attached (addLink)
                        let main = mains[n]
                        var offset = mid, slot = ownSlot
                        var adoptedMain = false
                        // Keep the local and mini lanes independent at shared stations.
                        // The two branches return to the common trunk at their junction.
                        if lay.miniShinkansenLane && (tiles.incoming[n] + tiles.outgoing[n]).contains(where: {
                            let other = graph.links[tiles.pieces[$0].link]
                            return other.relations.count > 1 && other.relations.contains(l)
                        }) { offset = 0 }
                        if let m = main, m != k, !lay.miniShinkansenLane,
                           !links[tiles.pieces[m].link].miniShinkansenLane {
                            // R-46 §2.2 (`updateLineStyles 0x1cb54d6e8–0x1cb54e500`): the lane takes main's slot k by
                            // identity, a line shared with a matched lane, (system, colour), its position, else the
                            // middle; the offset is main's at k (`calculateOffsetForLineSegment@0x1cb7adfdc`, GEOM-013).
                            // Intersecting lines are not parallel lines (user decision, 2026-12-11): when this piece
                            // crosses main at the node — not roughly collinear with main, while this very line
                            // continues straight through the node on another piece — adopting main's slot bends the
                            // crossing line into a sharp hairpin (e.g. Keiyo St. at Tokyo). Skip the adoption then
                            // and keep the piece's own middle offset, unless adoption would not change the offset
                            // anyway. A line that only branches/ends at the node still adopts main's slot (L16).
                            let continuesStraight: Bool = {
                                guard let towardK = towardNode(k, n, tiles) else { return false }
                                return (tiles.incoming[n] + tiles.outgoing[n]).contains { p in
                                    p != k && links[tiles.pieces[p].link].slotIndex[l] != nil
                                        && towardNode(p, n, tiles).map { simd_dot(towardK, $0) < -Self.parallelJunctionDot } ?? false
                                }
                            }()
                            // Phase F: a lane that continues straight through the node on a NON-main piece
                            // must not adopt main's slot when that would move it (candidate ≠ own mid):
                            // through lines must not kink (user directive). At a fork whose main piece is a
                            // same-side parallel-overlap piece (toward-dot ≈ +1 with this piece), collinearity
                            // with main alone adopted the lane into main's slot although its straight-through
                            // piece is the non-main one — the offset jog then concentrated at the node.
                            // Blocked only when the non-main continuation is clearly straighter than main's
                            // own (by `straightContinuationMargin`), or main is no through-continuation at
                            // all (dot > −parallelJunctionDot, or main does not carry this line). When main
                            // is the straightest continuation (L9/L10/L15) or no non-main continuation exists
                            // (L16 feeder), adoption is unchanged.
                            let straightThroughNonMainBlocked: Bool = {
                                guard let towardK = towardNode(k, n, tiles) else { return false }
                                var bestNonMain: Float? = nil
                                for p in tiles.incoming[n] + tiles.outgoing[n] where p != k && p != m {
                                    guard links[tiles.pieces[p].link].slotIndex[l] != nil,
                                          let tp = towardNode(p, n, tiles) else { continue }
                                    let d = simd_dot(towardK, tp)
                                    if bestNonMain.map({ d < $0 }) ?? true { bestNonMain = d }
                                }
                                guard let best = bestNonMain, best < -Self.parallelJunctionDot else { return false }
                                guard let tm = towardNode(m, n, tiles),
                                      links[tiles.pieces[m].link].slotIndex[l] != nil else { return true }
                                let mainDot = simd_dot(towardK, tm)
                                return mainDot > -Self.parallelJunctionDot
                                    || best < mainDot - Self.straightContinuationMargin
                            }()
                            let mLay = links[tiles.pieces[m].link]
                            let mainEndsHere = tiles.incoming[n].contains(m)
                            let cacheKey = k * 2 + (atStart ? 0 : 1)
                            let ks = slotCache[cacheKey] ?? junctionSlotAssignment(lay, main: mLay, sameEnd: !atStart == mainEndsHere,
                                                                                    key: laneKey)
                            slotCache[cacheKey] = ks
                            let kk = ks[ownSlot]
                            if mLay.slots.indices.contains(kk), let mOffset = mLay.slotOffset[mLay.slots[kk]] {
                                let candidate = (mainEndsHere == !atStart ? -1 : 1) * mOffset
                                let collinear: Bool = {
                                    guard let a = towardNode(k, n, tiles), let b = towardNode(m, n, tiles) else { return false }
                                    return abs(simd_dot(a, b)) >= Self.parallelJunctionDot
                                }()
                                if abs(candidate - mid) <= 1e-5
                                    || (!straightThroughNonMainBlocked && (collinear || !continuesStraight)) {
                                    offset = candidate
                                    slot = kk
                                    adoptedMain = true
                                }
                            }
                        }
                        let partnerPiece = partner(of: k, line: l, at: n, main: main, tiles: tiles, links: links)
                        let partnerCollinear: Bool = {
                            guard let p = partnerPiece, let a = towardNode(k, n, tiles),
                                  let b = towardNode(p, n, tiles) else { return false }
                            return abs(simd_dot(a, b)) >= Self.parallelJunctionDot
                        }()
                        // The shared bisector normal is a parallel-corridor join rule; across a crossing
                        // (main not adopted, partner not collinear) keep this piece's own perpendicular.
                        let normal = (partnerCollinear || adoptedMain || main == k)
                            ? partnerPiece
                                .flatMap { normalForLinkPair(k, $0, at: n, tiles: tiles, chord: true) }
                                .map { v -> Vec2f in simd_dot(v, perp(tangent)) < 0 ? -v : v }
                            : nil
                        junctionSlots[n, default: SmallMap()][key] = JunctionSlot(slot: UInt32(slot), offset: offset,
                                                                            hidden: hidden, normal: normal)
                        let endN: EndNormal = normal.map { .junction($0) } ?? .perpendicular
                        junctionEndNormal = endN
                        return (offset, endN)
                    }
                }
                // Phase I-1: a tileEdge-start/junction-end sliver needs its junction normal first.
                let s: (offset: Float, normal: EndNormal), e: (offset: Float, normal: EndNormal)
                if case .tileEdge = piece.start, case .junction = piece.end {
                    e = end(piece.end, atStart: false)
                    s = end(piece.start, atStart: true)
                } else {
                    s = end(piece.start, atStart: true)
                    e = end(piece.end, atStart: false)
                }

                // Step 5.
                let c = collapse(start: s.offset, end: e.offset, length: piece.length, collapseScale: collapseScale)
                offsets[key] = SegmentOffsets(start: c.start, middle: mid, end: c.end,
                                              junctionStart: s.offset, junctionEnd: e.offset, collapsed: c.collapsed)
                if !hidden { endNormals[key] = (s.normal, e.normal) }
            }
        }
        if let sj = smoothJoins {                                                   // MOD-3 (LanePaths.swift)
            let appleOffsets = offsets
            smoothPaths(offsets: &offsets, tiles: tiles, links: links, mains: mains, ordinal: pieceOrdinal ?? linkOrdinal, sj: sj)
            // Phase I-1C (scoped sharp-junction revert): at hairpin feeder joins (through-turn in
            // sharpJunctionTurnMinRad...sharpJunctionTurnMaxRad between this piece and another piece
            // at the node carrying a member of this slot), MOD-3's dense profile samples on the first
            // straight segment (normal = that segment's perp, offset still near the junction value)
            // rotate the drawn lane away from the raw trend within the first points, where Apple's
            // sparse breakpoint centreline (unit bisector junction normal -- unchanged here -- straight
            // to the first raw vertex) stays on trend: JP 35.34560 W3 amp +30.0 (MOD-3) vs +0.8
            // (Apple offsets+breakpoints, same end normals); 35.72107 +25.7 vs -3.4. Scope: only
            // profiled segments at such a junction; all other segments keep MOD-3. Reverting restores
            // the pre-MOD-3 Apple offsets (profile nil, start/end = collapsed junction offsets).
            // Touched-site census (JP z15 canonical+street, HK) is listed in the Phase I-1 audit.
            // Phase Z2: the 115-165 deg window stays on first-segment towardNode (no chord) -- it is
            // calibrated on the evidenced feeder bends (119.2/121.2 deg) and the Phase Z guard above
            // is relational in profile values, not tangents; chord bends are evaluated in the census.
            let sharpKeys = offsets.compactMap { (key, o) -> SegmentKey? in
                guard o.profile != nil else { return nil }
                let piece = tiles.pieces[key.piece], lay = links[piece.link]
                guard let slot = lay.slotIndex[key.line] else { return nil }
                let members = lay.records.filter { lay.slotIndex[$0] == slot }
                for end in [piece.start, piece.end] {
                    guard case .junction(let node) = end,
                          let outP = towardNode(key.piece, node, tiles).map({ -$0 }) else { continue }
                    for q in tiles.incoming[node] + tiles.outgoing[node] where q != key.piece {
                        guard let outQ = towardNode(q, node, tiles).map({ -$0 }),
                              members.contains(where: { links[tiles.pieces[q].link].slotIndex[$0] != nil }) else { continue }
                        let bend = acos(max(-1, min(1, -simd_dot(outP, outQ))))
                        if bend > Self.sharpJunctionTurnMinRad && bend < Self.sharpJunctionTurnMaxRad { return key }
                    }
                }
                return nil
            }
            // Phase Z (LanePathTileTests n0167 regression): the revert above is per-segment, but MOD-3's
            // invariant is relational — profiled lanes meet exactly at every through node, and a profiled
            // segment's endpoint value can sit far from its Apple junction offset when ramps from neighbouring
            // events overlap it (JP z9/z10 n0167: piece168's profiled end -0.141 pt vs its Apple junction
            // offset +1.375 pt, the ramp belonging to the piece on the other side of that node). Reverting
            // such a segment at its sharp end (237/246 at their far junction, bend 123-130 deg) while its
            // through-node partner keeps its profile steps the drawn lane ~1.5 pt at the through node.
            // Guard: a segment reverts only if its Apple value at every junction end with a unique
            // continuation partner (LanePaths' definition) still meets that partner's final value in the
            // node frame (the LanePathTile continuity criterion va == -vb); candidates are pruned to a
            // consistent subset (a partner's final value is its Apple value iff it also reverts). Ends
            // without a unique partner (hairpin feeder throats, branch/terminus ends) are unconstrained,
            // so the I-1C feeder sites above revert exactly as before.
            func zNodeFrame(_ key: SegmentKey, piece: PieceIndex, at n: NodeIndex, apple: Bool) -> Float? {
                guard let o = (apple ? appleOffsets[key] : offsets[key]) else { return nil }
                let starts = tiles.outgoing[n].contains(piece)
                let v: Float
                if !apple, let pr = o.profile { v = starts ? pr.v.first! : pr.v.last! }
                else { v = starts ? o.start : o.end }
                return starts ? v : -v
            }
            var revertSet = Set(sharpKeys)
            var pruned = true
            while pruned {
                pruned = false
                for key in revertSet {
                    let piece = tiles.pieces[key.piece], lay = links[piece.link]
                    guard let slot = lay.slotIndex[key.line] else { continue }
                    var violates = false
                    for end in [piece.start, piece.end] {
                        guard case .junction(let node) = end,
                              let (pp, pSlot) = continuation(key.piece, slot, at: node, tiles: tiles, links: links),
                              let vk = zNodeFrame(key, piece: key.piece, at: node, apple: true) else { continue }
                        let pLay = links[tiles.pieces[pp].link]
                        guard pLay.slots.indices.contains(pSlot) else { continue }
                        let pKey = SegmentKey(piece: pp, line: pLay.slots[pSlot])
                        guard let vp = zNodeFrame(pKey, piece: pp, at: node, apple: revertSet.contains(pKey)) else { continue }
                        if abs(vk + vp) > 1e-3 { violates = true; break }
                    }
                    if violates { revertSet.remove(key); pruned = true }
                }
            }
            for key in revertSet { if let apple = appleOffsets[key] { offsets[key] = apple } }
        }
        for (key, o) in offsets where o.collapsed { collapsedPieces.insert(key.piece) }
        return LayoutResult(links: links, offsets: offsets, endNormals: endNormals, junctionSlots: junctionSlots,
                            collapsedPieces: collapsedPieces)
    }

    /// map/tile space; nil when |sum| < 0.01. `normalize(n(t_a) + n(t_b))` with both tangents oriented to run through
    /// `node` from `a` to `b`; nil when either piece is not attached to `node`.
    public static func normalForLinkPair(_ a: PieceIndex, _ b: PieceIndex, at node: NodeIndex, tiles: TileNetwork,
                                         chord: Bool = false) -> Vec2f? {
        guard let ta = towardNode(a, node, tiles, chord: chord), let tb = towardNode(b, node, tiles, chord: chord) else { return nil }
        let sum = perp(ta) + perp(-tb)
        let len = simd_length(sum)
        return len < pairNormalCutoff ? nil : sum / len
    }

    // MARK: Junction slot assignment (R-46 §2.2)

    struct LaneKey: Hashable { var system: Int; var rgba: RGBA8; var isShinkansen: Bool }

    /// Per visible slot of `lay` (a link at the junction that is not main): the main-link slot k its lanes take at this
    /// end. Rules in order (R-46 §2.2, `0x1cb54d874`–`0x1cb54e4f8`): (1) a member line drawn on main → its slot;
    /// (2–3) an unmatched slot with a member line already mapped by a matched slot → that k; (4) an unmatched slot whose
    /// (system, colour) key equals a key of main's visible lanes or of a matched slot → that k; (5) position: with
    /// M = main's slot count, n = this link's: M < n → M/2, else (M − n)/2 + (sameEnd ? n − 1 − p : p) when no other slot
    /// of this link took it, else M/2 (the retry never advances: one candidate only); finally k ≥ M → M/2.
    static func junctionSlotAssignment(_ lay: LinkLayout, main: LinkLayout, sameEnd: Bool,
                                       key: (LineIndex) -> LaneKey) -> [Int] {
        let n = lay.slots.count, M = main.slots.count
        var members = [[LineIndex]](repeating: [], count: n)
        for (r, s) in lay.slotIndex { members[s].append(r) }
        var k = [Int?](repeating: nil, count: n)
        // 1 identity
        for s in 0..<n {
            for fid in members[s] { if let ms = main.slotIndex[fid] { k[s] = ms; break } }
        }
        // 2 / 3 via lines of matched entries
        var viaLine = LineMap<Int>()
        for s in 0..<n { if let ks = k[s] { for fid in members[s] where viaLine[fid] == nil { viaLine[fid] = ks } } }
        for s in 0..<n where k[s] == nil {
            for fid in members[s] { if let ks = viaLine[fid] { k[s] = ks; break } }
        }
        // 4 system + colour
        var viaKey = SmallMap<LaneKey, Int>()
        for (ms, rep) in main.slots.enumerated() where viaKey[key(rep)] == nil { viaKey[key(rep)] = ms }
        for s in 0..<n { if let ks = k[s] { let kk = key(lay.slots[s]); if viaKey[kk] == nil { viaKey[kk] = ks } } }
        for s in 0..<n where k[s] == nil { k[s] = viaKey[key(lay.slots[s])] }
        // 5 position
        let taken = k.compactMap { $0 }
        var out = [Int](repeating: M >> 1, count: n)
        var placed = taken
        for s in 0..<n {
            if let ks = k[s] { out[s] = ks; continue }
            if M < n { out[s] = M >> 1; continue }
            let cand = (M - n) / 2 + (sameEnd ? n - 1 - s : s)
            if placed.contains(cand) { out[s] = M >> 1 } else { out[s] = cand; placed.append(cand) }
        }
        return out.map { $0 >= M ? M >> 1 : $0 }
    }

    // MARK: Main link (C-2)

    /// The junction's main link: with `P(N)` = incoming then outgoing (I-11) and `out(p)` pointing away from N,
    /// (a) `m0` = first strict maximum of the link slot count in `P(N)` order; (b) `v = normalize(Σ out(p))`, zero when
    /// the sum is shorter than 1e-6; (c) among `m0` and every piece whose link draws every line `m0`'s link draws
    /// (`isSuperset`, I-7), the lowest `dot(out(p), v)`, ties → first in `P(N)`. nil when no piece at N has a slot.
    static func mainLink(at n: NodeIndex, tiles: TileNetwork, links: [LinkLayout], chord: Bool = false) -> PieceIndex? {
        let ends = tiles.incoming[n] + tiles.outgoing[n]
        var m0: PieceIndex? = nil, most = 0
        for p in ends where links[tiles.pieces[p].link].slots.count > most {
            m0 = p
            most = links[tiles.pieces[p].link].slots.count
        }
        guard let m0 else { return nil }
        let outward = ends.map { -(towardNode($0, n, tiles, chord: chord) ?? .zero) }
        let sum = outward.reduce(Vec2f.zero, +)
        let len = simd_length(sum)
        let v = len < mainDirectionCutoff ? Vec2f.zero : sum / len
        let mainLines = links[tiles.pieces[m0].link].slots
        var main: PieceIndex? = nil, lowest = Float.infinity
        for (i, p) in ends.enumerated() {
            guard p == m0 || { let s = links[tiles.pieces[p].link].slots; return mainLines.allSatisfy(s.contains) }() else { continue }
            let d = simd_dot(outward[i], v)
            if main == nil || d < lowest { main = p; lowest = d }
        }
        return main
    }

    /// Normal partner of segment (k, l) at N (I-8 per C-2): the main link when k is not main and main carries l;
    /// otherwise the best other piece at N carrying l (most slots, then larger `totalWidth`, then lower piece index);
    /// otherwise the other piece when N has exactly two pieces; otherwise none.
    static func partner(of k: PieceIndex, line l: LineIndex, at n: NodeIndex, main: PieceIndex?,
                        tiles: TileNetwork, links: [LinkLayout]) -> PieceIndex? {
        func carries(_ p: PieceIndex) -> Bool { links[tiles.pieces[p].link].slotIndex[l] != nil }
        if let m = main, m != k, carries(m) { return m }
        func before(_ a: PieceIndex, _ b: PieceIndex) -> Bool {
            let la = links[tiles.pieces[a].link], lb = links[tiles.pieces[b].link]
            if la.slots.count != lb.slots.count { return la.slots.count > lb.slots.count }
            if la.totalWidth != lb.totalWidth { return la.totalWidth > lb.totalWidth }
            return a < b
        }
        let inc = tiles.incoming[n], out = tiles.outgoing[n]
        var ranked: PieceIndex? = nil
        for ends in [inc, out] {
            for p in ends where p != k && carries(p) { if ranked.map({ before(p, $0) }) ?? true { ranked = p } }
        }
        if let r = ranked { return r }
        if inc.count + out.count == 2 { return inc.first { $0 != k } ?? out.first { $0 != k } }
        return nil
    }

    // MARK: Collapse (C-3)

    /// HB ch32 §32.13 (EXACT): when `|start − end|·collapseScale ≥ length` or the difference is NaN, both ends take
    /// the value nearer 0 (`abs(start) > abs(end) ? end : start`). Offsets are pt compared as pixels, as the binary does.
    static func collapse(start: Float, end: Float, length: Float, collapseScale: Float) -> (start: Float, end: Float, collapsed: Bool) {
        let d = start - end
        guard abs(d) * collapseScale >= length || d.isNaN else { return (start, end, false) }
        let keep = abs(start) > abs(end) ? end : start
        return (keep, keep, true)
    }

    // MARK: Geometry

    /// `n(t) = (t.y, −t.x)` (I-4).
    static func perp(_ t: Vec2f) -> Vec2f { Vec2f(t.y, -t.x) }

    /// Unit tangent of the piece at `node`, pointing towards the node; nil when the piece is not attached there.
    /// `chord: true` (Phase Z2, inside `compute` only): a micro end segment (< `chordEndSegmentMaxUnits`)
    /// before a long straight is replaced by the two-segment chord (see `chordTangent`); all other
    /// callers keep Apple's first-segment tangent.
    static func towardNode(_ p: PieceIndex, _ node: NodeIndex, _ tiles: TileNetwork, chord: Bool = false) -> Vec2f? {
        if tiles.incoming[node].contains(p) { return endTangent(tiles.pieces[p], chord: chord) }
        if tiles.outgoing[node].contains(p) { return -startTangent(tiles.pieces[p], chord: chord) }
        return nil
    }

    /// Digitised-direction unit tangent of the first non-degenerate segment; with `chord`, the
    /// Phase Z2 chord tangent when that segment is short (see `chordTangent`).
    static func startTangent(_ p: LinkPiece, chord: Bool = false) -> Vec2f {
        if chord { return chordTangent(p, atStart: true) }
        for i in p.points.indices.dropFirst() {
            let d = p.points[i] - p.points[i - 1]
            if simd_length(d) > 0 { return simd_normalize(d) }
        }
        return .zero
    }

    /// Digitised-direction unit tangent of the last non-degenerate segment; with `chord`, the
    /// Phase Z2 chord tangent when that segment is short (see `chordTangent`).
    static func endTangent(_ p: LinkPiece, chord: Bool = false) -> Vec2f {
        if chord { return chordTangent(p, atStart: false) }
        for i in p.points.indices.dropFirst().reversed() {
            let d = p.points[i] - p.points[i - 1]
            if simd_length(d) > 0 { return simd_normalize(d) }
        }
        return .zero
    }

    /// Phase Z2 chord tangent at one end, in digitised direction (grid units = tu x tile size
    /// in mp): node -> second vertex, gated on the first segment being a micro-segment
    /// (< `chordEndSegmentMaxUnits`) and the arc to that vertex reaching `chordSampleUnits`.
    /// Falls back to the end segment's own tangent otherwise, for < 3 points, or on degeneracy.
    static func chordTangent(_ p: LinkPiece, atStart: Bool) -> Vec2f {
        let pts = atStart ? p.points : Array(p.points.reversed())
        guard pts.count > 2, p.tile.size > 0 else { return atStart ? startTangent(p) : endTangent(p) }
        let scale = Float(p.tile.size)
        var firstLen: Float = 0
        for i in pts.indices.dropFirst() {
            let l = simd_length(pts[i] - pts[i - 1])
            if l > 0 { firstLen = l; break }
        }
        guard firstLen > 0, firstLen * scale < chordEndSegmentMaxUnits else {
            return atStart ? startTangent(p) : endTangent(p)
        }
        // Local chord: to the second vertex (node -> pts[2]), not an arc-380 interpolation --
        // census (§Z2) showed the 380-unit chord over-rotates normals on curved short approaches
        // (e392 vertex-1 fold), while the two-segment chord keeps the idx8 street gain. Gated on
        // the arc to pts[2] reaching chordSampleUnits, so curved approaches keep first-segment.
        let arc2 = simd_length(pts[1] - pts[0]) + simd_length(pts[2] - pts[1])
        guard arc2 * scale >= chordSampleUnits else { return atStart ? startTangent(p) : endTangent(p) }
        let sample = pts[2]
        let d = sample - pts[0], l = simd_length(d)
        // `d` points away from the node along the piece; startTangent wants that direction,
        // endTangent wants the digitised direction (sample -> node).
        return l > 0 ? (atStart ? d / l : -d / l) : (atStart ? startTangent(p) : endTangent(p))
    }

    /// Tile-edge cross-section vector (`TransitLineSegment::addRibbons` @0x1cb817dfc–0x1cb817ef4, EXACT):
    /// `e` = unit vector along the edge on the piece's `+n` side, `d = dot(n(t), e)`. When `d > 0 && 1/d < 4`, returns
    /// `.tileEdge(e * (1/d))`; otherwise keeps the section's own perpendicular normal `.perpendicular` (`b.pl` skips
    /// overwriting `section+0x08/+0x30`), preventing shallow tile-edge crossings from pinching to zero width.
    static func tileEdgeNormal(edge: UInt8, tangent: Vec2f) -> EndNormal {
        var e = edge % 2 == 0 ? Vec2f(0, 1) : Vec2f(1, 0)     // 0 / 2: x-min / x-max (vertical); 1 / 3: y-min / y-max
        var d = simd_dot(perp(tangent), e)
        if d < 0 { e = -e; d = -d }
        guard d > 0, 1 / d < tileEdgeScaleLimit else { return .perpendicular }
        return .tileEdge(e * (1 / d))
    }
}
