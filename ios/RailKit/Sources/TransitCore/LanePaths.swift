import Foundation
import simd

// MOD-3 (not Apple; docs/rebuild-spec/MOD-3-SMOOTH-CORRIDOR-JOINS.md): smooth corridor joins along each line's path.
//
// Apple's lane change (GEOM-013 … 016) happens on one piece, over shared run + 25 m, linearly. MOD-3 keeps Apple's
// lanes (each piece's `middle`, the slot rules, the side of the node where the change happens) but treats every node
// where a drawn line continues on exactly two pieces as an *event*: a step of the lane offset from the previous piece's
// lane to the next one's, eased (smoothstep) over a length ℓ on the piece side Apple ramps on (the non-main piece), and
// allowed to run on across further pieces (short corridor fragments) and tile edges. The offset along a piece is the sum
// of the eased steps of every event within `maxRampTu` along the path, so it is continuous at every node and tile edge
// (lanes meet exactly) and its slope never exceeds 1.5·Δ/ℓ. Where the line ends or branches (one or ≥ 3 carriers), the
// piece meets Apple's junction offset there with the same eased ramp inside the piece.

extension JunctionLayout {
    struct LaneEvent { var s: Float; var delta: Float; var length: Float; var after: Bool }
    /// Closest profile samples on screen, pt (a smoothstep ≥ 8 pt long is within 0.3 % of Δ between samples 1 pt apart).
    static let sampleSpacingPt: Float = 1
    /// Where the lane's path ends (the line ends, branches or its merged lane divides): node n at path position s,
    /// reached on lane (piece q, slot) with path-frame sign `sigma`.
    struct LaneBoundary { var s: Float; var q: PieceIndex; var slot: Int; var n: NodeIndex; var sigma: Float }

    /// smoothstep `3u² − 2u³`, u clamped to [0, 1].
    @inline(__always) static func ease(_ u: Float) -> Float { let x = min(max(u, 0), 1); return x * x * (3 - 2 * x) }

    /// Apple's ramp at one end of a piece as drawn: [p0, p1] when addRibbons inserts p1, else up to the first polyline
    /// vertex at or beyond p1 (writeVertex reaches 1 only there, GEOM-014 / GEOM-015); mirrored at the end.
    static func appleRamp(_ p: LinkPiece, atStart: Bool) -> Float {
        let L = p.length, bp = p.breakpoints, m = RibbonMesh.splitLengthMargin
        if atStart {
            if bp.p1 > m && bp.p1 < L - m { return bp.p1 }
            return TileNetwork.cumulative(p.points).first { $0 >= bp.p1 } ?? L
        }
        if bp.p2 > m && bp.p2 < L - m { return L - bp.p2 }
        return L - (TileNetwork.cumulative(p.points).last { $0 <= bp.p2 } ?? 0)
    }

    // A lane is a drawn slot of a piece; it continues through node n into the one lane (piece, slot) at n that holds
    // any of its member lines, provided that lane's members lead back only to it (no merge split, no branch).
    // Only a unique neighbour matters. Stop at the second distinct lane without
    // allocating filtered member arrays or concatenating incident piece lists.
    private static func uniqueLane(_ q: PieceIndex, _ slot: Int, at n: NodeIndex,
                                   tiles: TileNetwork, links: [LinkLayout]) -> (PieceIndex, Int)? {
        let source = links[tiles.pieces[q].link]
        var found: (PieceIndex, Int)?
        func scan(_ pieces: [PieceIndex]) -> Bool {
            for p in pieces where p != q {
                let target = links[tiles.pieces[p].link]
                for (m, index) in source.slotIndex where index == slot {
                    guard let s = target.slotIndex[m] else { continue }
                    if let found, found != (p, s) { return false }
                    found = (p, s)
                }
            }
            return true
        }
        guard scan(tiles.incoming[n]), scan(tiles.outgoing[n]) else { return nil }
        return found
    }

    static func continuation(_ q: PieceIndex, _ slot: Int, at n: NodeIndex,
                             tiles: TileNetwork, links: [LinkLayout]) -> (PieceIndex, Int)? {
        guard let next = uniqueLane(q, slot, at: n, tiles: tiles, links: links),
              let back = uniqueLane(next.0, next.1, at: n, tiles: tiles, links: links), back == (q, slot) else { return nil }
        return next
    }

    /// MOD-3 over every drawn segment of the layout. `ordinal[p]` = the piece's index along its link (tile-edge
    /// neighbours are ordinals ± 1 of the same link).
    static func smoothPaths(offsets: inout SegmentTable<SegmentOffsets>, tiles: TileNetwork, links: [LinkLayout],
                            mains: [PieceIndex?], ordinal: [Int], sj: SmoothJoins) {
        // neighbour piece of the same link across a tile edge
        var byOrdinal: [Int: [Int: PieceIndex]] = [:]
        for (i, p) in tiles.pieces.enumerated() { byOrdinal[p.link, default: [:]][ordinal[i]] = i }
        func mid(_ p: PieceIndex, _ slot: Int) -> Float {
            let lay = links[tiles.pieces[p].link]
            return lay.slotOffset[lay.slots[slot]] ?? 0
        }
        func slots(_ p: PieceIndex) -> Int { links[tiles.pieces[p].link].slots.count }
        func need(_ d: Float) -> Float {
            min(min(max(sj.minRampPt, sj.rampPerOffsetPt * abs(d)), sj.maxRampPt) * sj.tilePerPoint, sj.maxRampTu)
        }

        /// Events met walking from piece k ahead (+s, from its end) or behind (−s, from its start), with their path
        /// position s (piece k = [0, L]); `boundary` = k's own end is a line end / branch (no continuation).
        func walk(_ k: PieceIndex, _ kSlot: Int, ahead: Bool) -> (events: [LaneEvent], boundary: LaneBoundary?) {
            let L = tiles.pieces[k].length
            var events: [LaneEvent] = []
            var q = k, slot = kSlot, forward = ahead          // q traversed along its digitised direction?
            var x: Float = 0                     // path distance from k's end (ahead) or start (behind) to q's exit
            var steps = 0
            while steps < 256 {
                steps += 1
                let piece = tiles.pieces[q]
                let exit = forward ? piece.end : piece.start
                // path-frame sign of a piece traversed with `fwd`: +1 when its digitised direction is +s
                func sigma(_ fwd: Bool) -> Float { (fwd == ahead) ? 1 : -1 }
                switch exit {
                case .tileEdge:
                    guard let o = byOrdinal[piece.link]?[ordinal[q] + (forward ? 1 : -1)] else { return (events, nil) }
                    q = o                                       // same link: same lanes
                case .junction(let n):
                    let here = LaneBoundary(s: ahead ? L + x : -x, q: q, slot: slot, n: n, sigma: sigma(forward))
                    guard let (next, nextSlot) = continuation(q, slot, at: n, tiles: tiles, links: links) else { return (events, here) }
                    let nextStarts = tiles.outgoing[n].contains(next), nextEnds = tiles.incoming[n].contains(next)
                    guard nextStarts != nextEnds else { return (events, here) }   // a loop at n: stop
                    let nextForward = nextStarts
                    // P is on the −s side of n, Q on the +s side
                    let (P, slP, sP, Q, slQ, sQ) = ahead ? (q, slot, sigma(forward), next, nextSlot, sigma(nextForward))
                                                         : (next, nextSlot, sigma(nextForward), q, slot, sigma(forward))
                    let delta = sQ * mid(Q, slQ) - sP * mid(P, slP)
                    if abs(delta) > 1e-4 {
                        let after: Bool
                        if mains[n] == P { after = true } else if mains[n] == Q { after = false }
                        else { after = slots(Q) <= slots(P) }
                        let side = after ? Q : P
                        let apple = appleRamp(tiles.pieces[side], atStart: tiles.outgoing[n].contains(side))
                        let length = max(apple, need(delta))
                        events.append(LaneEvent(s: ahead ? L + x : -x, delta: delta, length: length, after: after))
                    }
                    q = next; slot = nextSlot; forward = nextForward
                }
                if x > sj.maxRampTu { return (events, nil) }
                x += tiles.pieces[q].length
            }
            return (events, nil)
        }

        for (k, piece) in tiles.pieces.enumerated() {
            let lay = links[piece.link]
            let L = piece.length
            guard piece.points.count >= 2, L > 0 else { continue }
            for (kSlot, l) in lay.slots.enumerated() {
                let key = SegmentKey(piece: k, line: l)
                guard let apple = offsets[key], let M = lay.slotOffset[l] else { continue }
                let ahead = walk(k, kSlot, ahead: true), behind = walk(k, kSlot, ahead: false)
                // events in path order: behind ones (s ≤ 0) first, then ahead ones (s ≥ L)
                let events = behind.events.sorted { $0.s < $1.s } + ahead.events.sorted { $0.s < $1.s }
                let nBehind = behind.events.count
                func E(_ e: LaneEvent, _ s: Float) -> Float {
                    ease(e.after ? (s - e.s) / e.length : (s - (e.s - e.length)) / e.length)
                }
                // f = M + Σ Δᵢ·(Pᵢ − [i behind]), Pᵢ = ½(Π_{j≤i} Eⱼ + 1 − Π_{j≥i} (1 − Eⱼ)): the progress of a later step never
                // runs ahead of an earlier one (so overlapping ramps of opposite steps hold the lane instead of overshooting),
                // the same from either direction (both pieces at a node compute the same value), smooth, within the lanes.
                var e = [Float](repeating: 0, count: events.count)
                func path(_ s: Float) -> Float {
                    for i in events.indices { e[i] = E(events[i], s) }
                    var f = M, fw: Float = 1
                    var bw = [Float](repeating: 1, count: events.count + 1)
                    for i in events.indices.reversed() { bw[i] = bw[i + 1] * (1 - e[i]) }
                    for i in events.indices {
                        fw *= e[i]
                        let p = 0.5 * (fw + 1 - bw[i])
                        f += events[i].delta * (p - (i < nBehind ? 1 : 0))
                    }
                    return f
                }
                // Where the path ends, the lane meets Apple's junction offset of the lane it reaches there (its own; or,
                // when it runs into exactly one lane that divides, that trunk lane's), eased over a screen length that may
                // run back across pieces. Both pieces at that node know the anchor and the path value there.
                func anchor(_ b: LaneBoundary) -> Float {
                    let qStarts = tiles.outgoing[b.n].contains(b.q)
                    let rep = links[tiles.pieces[b.q].link].slots[b.slot]
                    guard let own = offsets[SegmentKey(piece: b.q, line: rep)] else { return 0 }
                    var j = qStarts ? own.junctionStart : own.junctionEnd
                    if let fwd = uniqueLane(b.q, b.slot, at: b.n, tiles: tiles, links: links),
                       let to = offsets[SegmentKey(piece: fwd.0, line: links[tiles.pieces[fwd.0].link].slots[fwd.1])] {
                        let tStarts = tiles.outgoing[b.n].contains(fwd.0)
                        let v = tStarts ? to.junctionStart : to.junctionEnd
                        j = (tStarts == qStarts) ? -v : v                  // both leave (or both enter) n: mirrored frames
                    }
                    return b.sigma * j
                }
                var corr: [(s: Float, c: Float, length: Float, ahead: Bool)] = []
                for (b, isAhead) in [(behind.boundary, false), (ahead.boundary, true)] {
                    guard let b else { continue }
                    let c = anchor(b) - path(b.s)
                    guard abs(c) > 1e-4 else { continue }
                    let apple = min(appleRamp(tiles.pieces[b.q], atStart: tiles.outgoing[b.n].contains(b.q)), sj.maxRampTu)
                    corr.append((b.s, c, max(apple, need(c)), isAhead))
                }
                func f(_ d: Float) -> Float {
                    var v = path(d)
                    for c in corr {
                        v += c.ahead ? c.c * ease((d - (c.s - c.length)) / c.length) : c.c * (1 - ease((d - c.s) / c.length))
                    }
                    return v
                }
                let f0 = f(0), f1 = f(L)
                // samples: the piece ends, 8 steps over every ramp that changes inside the piece
                var ds: [Float] = [0, L]
                func addRamp(_ a: Float, _ b: Float) {
                    guard b > 0, a < L, b > a else { return }
                    for i in 0...8 { let t = a + (b - a) * Float(i) / 8; if t > 0 && t < L { ds.append(t) } }
                }
                for e in behind.events + ahead.events {
                    let a = e.after ? e.s : e.s - e.length
                    addRamp(a, a + e.length)
                }
                for c in corr { let a = c.ahead ? c.s - c.length : c.s; addRamp(a, a + c.length) }
                guard ds.count > 2 || abs(f0 - apple.start) > 1e-4 || abs(f1 - apple.end) > 1e-4
                        || abs(apple.start - M) > 1e-4 || abs(apple.end - M) > 1e-4 else { continue }   // flat: Apple
                ds.sort()
                var d: [Float] = [], v: [Float] = []
                let spacing = max(1e-7, sampleSpacingPt * sj.tilePerPoint)     // ≥ 1 pt apart on screen: no vertex flood
                for t in ds where d.last.map({ t - $0 >= spacing }) ?? true { d.append(t); v.append(f(t)) }
                if d.last! < L { d.append(L); v.append(f(L)) } else { d[d.count - 1] = L; v[v.count - 1] = f(L) }
                let turn = Self.turnIndex(v)
                offsets[key] = SegmentOffsets(start: v[0], middle: v[turn], end: v[v.count - 1],
                                              junctionStart: apple.junctionStart, junctionEnd: apple.junctionEnd,
                                              collapsed: false, profile: LaneProfile(d: d, v: v, turn: turn))
            }
        }
    }

    /// Sample encoded as `middle`: the last sample for a monotone profile, else its interior extremum with the larger
    /// excursion beyond both ends (the vertex stage draws start → middle → end monotonically on each side).
    static func turnIndex(_ v: [Float]) -> Int {
        let n = v.count
        var up = false, down = false
        for i in 1..<n { if v[i] > v[i - 1] + 1e-6 { up = true }; if v[i] < v[i - 1] - 1e-6 { down = true } }
        guard up && down else { return n - 1 }
        let iMax = v.indices.max { v[$0] < v[$1] }!, iMin = v.indices.min { v[$0] < v[$1] }!
        let hi = v[iMax] - max(v[0], v[n - 1]), lo = min(v[0], v[n - 1]) - v[iMin]
        return hi >= lo ? iMax : iMin
    }
}
