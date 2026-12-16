import Foundation
import simd

// Line-label position map and dedupe (R-50, apple-maps-rail-re/analysis/recon2/R-50-LABEL-POSITION-DEDUPE.md).
//
// Apple keeps one `LineLabelPlacer` inside every `LineLabelFeature` (feature+0xc0, built by
// `LineLabelFeature::LineLabelFeature` @ 0x1cafb6d08), so there is one position map per label feature (ordered line list,
// LABEL-003). The map is `std::map<LabelIdentifier, shared_ptr<RoadPosition>>` at placer+0x20, keyed by a per-placer
// insertion counter (placer+0x40). It lives as long as the feature: across frames, tiles and zooms. Each position carries
// a mask of the zooms it was proposed at (+0xc) and a mask of the zooms it was accepted at (+0x10).
//
// `updatePlacements(z)` @ 0x1cb0d1724, when the feature's lines changed or z was not computed yet:
//   1. sweep: a position proposed at z that no longer lies on a path at z loses z; a position with no zoom left is erased;
//   2. candidates in order (label line → block → start, end, k = 1…M−1) go through `addPositionIfValid` @ 0x1cb90a3fc:
//      the nearest position of the same RoadPositionType, justification, and (for type 1 only) textIndex (any zoom, any
//      label line of the feature) within 15 label points (`RoadMetricsEntry+0x30`) is reused and gains z; otherwise a new
//      position is inserted;
//   3. positions proposed at z but not re-proposed in step 2 lose z;
//   4. `dedupePlacements` (inlined): the positions proposed at z, sorted by rank ↑, block span ↓, then address, are accepted
//      greedily; a position within the Road Label Spacing S (`RoadMetricsEntry+0x00`, label with text) of an accepted
//      position of the same RoadPositionType (and, for type 1 only, same textIndex) is rejected. 2-D Euclidean distance in
//      world (Web-Mercator) units — R-50 §8.1 confirmed `store+0x9f == 0` for all Web-Mercator / transit tiles
//      (`QuadTile+0x00 == 0xff`).
// `placementsForRect` @ 0x1cb0d1470 then returns the positions accepted at z inside the view.
// The (0.8·pitch)² test of the `createPlacements` lambda @ 0x1cb911a1c only runs when placer+0x18 == 1; that byte is
// zeroed by the constructor and no code writes it, so it never runs for transit lines (and the app does not model it).

/// Apple's `md::RoadPositionType` values produced for transit in `LineLabelPlacer::updatePlacements`
/// (`0x1cb0d20c8–0x1cb0d2388`, confirmed in `TransitLineLabelFeature::newRootPart` @ `0x1cba42050–d8`, R-50 §8.2).
enum RoadPositionType: UInt8, Hashable {
    /// Text / name only (`hasVisibleShields == 0 && textVisible`). Merge and spacing dedupe also match `textIndex`.
    case text = 1
    /// Shield + annotated text (`hasVisibleShields == 1 && hasAnnotatedShieldText && textVisible`; type 3 at z ≥ 13).
    /// Merge and spacing dedupe match `RoadPositionType` without a `textIndex` check.
    case shieldWithText = 2
    /// Shield only (`hasVisibleShields == 1 && (!hasAnnotatedShieldText || !textVisible)`).
    case shield = 3
}

/// Owner of one position map (Apple: `LineLabelFeature+0xc0`). App mapping: the ordered records list (= Apple's feature
/// key, LABEL-003) and the MOD-1 version (host: the combined text has its own pitch, so it keeps its own map).
struct LinePlacerKey: Hashable {
    var feature: [LineIndex]
    var members: [LineIndex] = []
    var mod1: Bool
}

/// One proposal of a pass, in `updatePlacements` call order.
struct LinePositionCandidate {
    var key: String                    // label key the position takes if this proposal creates it
    var line: String                   // label line key
    var path: [Vec2]                   // mp
    var cumulative: [Double]           // mp
    var blocked: [Double]              // mp, curvature breaks of the path at z
    var distance: Double               // mp along `path`
    var point: Vec2                    // mp
    var positionType: RoadPositionType = .text
    var textIndex: LineIndex = 0       // Apple: segment+0x26 / vtable +0x98 (checked only when positionType == .text)
    var justification: Justification
    var rank: Int
    var span: Double                   // block length (Apple: + 2·min(margins); the app's blocks have no margins)
    var blockIndex: Int, k: Int, m: Int
    var proposerClass: Int = 0         // host: class index of the proposing run on `line`
}

/// Apple's `LineLabelPlacer` position map (see the file header).
final class LinePlacer {
    struct Position {
        var id: Int                    // LabelIdentifier: insertion counter of the map
        var key: String                // label key of the creating proposal; kept for the position's life
        var line: String
        var path: [Vec2], cumulative: [Double], blocked: [Double]
        var distance: Double
        var point: Vec2
        var positionType: RoadPositionType  // +0x9, set at creation only
        var textIndex: LineIndex            // segment+0x26 (vtable +0x98), checked only for type 1
        var justification: Justification
        var rank: Int                  // +0x14, set at creation only
        var span: Double               // +0x20, set at creation only
        var blockIndex: Int, k: Int, m: Int
        var proposedZooms: UInt64 = 0  // +0xc
        var acceptedZooms: UInt64 = 0  // +0x10
        var touched = false            // +0xb: re-proposed in the running computation
        var proposer: String           // label line of the last proposal that reached it (host: staging parameters)
        var proposerClass: Int = 0     // class index of the last proposal that reached it (host: staging parameters)
    }

    private(set) var positions: [Position] = []   // ascending id = map order
    private var nextID = 0
    private var computed: [Int: Int] = [:]        // zoom → input signature of its last computation

    private static func matchesType(_ p: Position, _ type: RoadPositionType, _ textIndex: LineIndex) -> Bool {
        p.positionType == type && (type != .text || p.textIndex == textIndex)
    }

    /// One computation of zoom `z` (steps 1–4). `lines`: the feature's label lines in this pass by key (path, cumulative
    /// and curvature breaks, mp). `mergeRadius` and `spacingRadius` in mp. Returns the positions accepted at z, in id order.
    /// Skipped, returning the previous result, when the inputs are those of the last computation of z (Apple recomputes
    /// only when the store's generation changed, the zoom was not computed, or the attributes are dirty; host: the
    /// candidate list and radii stand in for the generation).
    @discardableResult
    func update(z: Int, lines: [String: (path: [Vec2], cumulative: [Double], blocked: [Double])],
                candidates: [LinePositionCandidate], mergeRadius: Double, spacingRadius: Double) -> [Position] {
        let bit: UInt64 = 1 << UInt64(max(0, min(63, z)))
        let signature = Self.signature(candidates, mergeRadius, spacingRadius)
        if computed[z] == signature { return positions.filter { $0.acceptedZooms & bit != 0 } }

        // 1. Sweep: revalidate the positions proposed at z (`moveOntoPathForZoom`, vtable +0xb0). Host: valid while its
        //    label line is in the pass; it then follows that line's current geometry.
        for i in positions.indices where positions[i].proposedZooms & bit != 0 {
            if let l = lines[positions[i].line] {
                let d = min(max(0, positions[i].distance), l.cumulative.last ?? 0)
                positions[i].path = l.path; positions[i].cumulative = l.cumulative; positions[i].blocked = l.blocked
                positions[i].distance = d
                positions[i].point = Polyline.sample(l.path, cumulative: l.cumulative, at: d).point
                positions[i].touched = false
            } else {
                positions[i].proposedZooms &= ~bit
                positions[i].acceptedZooms &= ~bit
            }
        }
        positions.removeAll { $0.proposedZooms == 0 }

        // 2. addPositionIfValid: nearest matching (RoadPositionType, justification, and for type 1 textIndex) position
        //    (first minimum in map order) within mergeRadius.
        let r2 = mergeRadius * mergeRadius
        for c in candidates {
            var best: Int?
            var bestD2 = Double.greatestFiniteMagnitude
            for i in positions.indices where positions[i].justification == c.justification
                                          && Self.matchesType(positions[i], c.positionType, c.textIndex) {
                let d2 = simd_length_squared(positions[i].point - c.point)
                if d2 < bestD2 { bestD2 = d2; best = i }
            }
            if let i = best, bestD2 < r2 {
                positions[i].proposedZooms |= bit
                positions[i].touched = true
                positions[i].proposer = c.line
                positions[i].proposerClass = c.proposerClass
            } else {
                positions.append(Position(id: nextID, key: c.key, line: c.line, path: c.path, cumulative: c.cumulative,
                                          blocked: c.blocked, distance: c.distance, point: c.point,
                                          positionType: c.positionType, textIndex: c.textIndex,
                                          justification: c.justification, rank: c.rank, span: c.span,
                                          blockIndex: c.blockIndex, k: c.k, m: c.m, proposedZooms: bit, touched: true,
                                          proposer: c.line, proposerClass: c.proposerClass))
                nextID += 1
            }
        }

        // 3. Positions proposed at z but not re-proposed lose z.
        var pool: [Int] = []
        for i in positions.indices where positions[i].proposedZooms & bit != 0 {
            if positions[i].touched { pool.append(i) } else {
                positions[i].proposedZooms &= ~bit
                positions[i].acceptedZooms &= ~bit
            }
        }

        // 4. dedupePlacements: SorterByPriority (rank ↑, span ↓, address ↑; host: id for the address), greedy.
        //    Neighbours must match RoadPositionType and (for type 1 only) textIndex (0x1cb0d4d94–e0).
        pool.sort { a, b in
            let pa = positions[a], pb = positions[b]
            if pa.rank != pb.rank { return pa.rank < pb.rank }
            if pa.span != pb.span { return pa.span > pb.span }
            return pa.id < pb.id
        }
        let s2 = spacingRadius * spacingRadius
        var state = [Int: UInt8]()                      // +0xa: 0 open, 1 accepted, 2 rejected
        for i in pool where state[i, default: 0] == 0 {
            let pi = positions[i]
            let near = pool.filter {
                $0 != i && Self.matchesType(positions[$0], pi.positionType, pi.textIndex)
                    && simd_length_squared(positions[$0].point - pi.point) < s2
            }
            if near.contains(where: { state[$0] == 1 }) {
                state[i] = 2
            } else {
                state[i] = 1
                for j in near { state[j] = 2 }
            }
        }
        for i in pool {
            if state[i] == 1 { positions[i].acceptedZooms |= bit } else { positions[i].acceptedZooms &= ~bit }
        }
        positions.removeAll { $0.proposedZooms == 0 }
        computed[z] = signature
        return positions.filter { $0.acceptedZooms & bit != 0 }
    }

    private static func signature(_ cs: [LinePositionCandidate], _ merge: Double, _ spacing: Double) -> Int {
        var h = Hasher()
        h.combine(merge.bitPattern); h.combine(spacing.bitPattern); h.combine(cs.count)
        for c in cs {
            h.combine(c.key); h.combine(c.line); h.combine(c.distance.bitPattern)
            h.combine(c.point.x.bitPattern); h.combine(c.point.y.bitPattern)
            h.combine(c.positionType); h.combine(c.textIndex); h.combine(c.proposerClass)
            h.combine(c.justification); h.combine(c.rank); h.combine(c.span.bitPattern)
            h.combine(c.path.count); h.combine(c.blocked)
        }
        return h.finalize()
    }
}
