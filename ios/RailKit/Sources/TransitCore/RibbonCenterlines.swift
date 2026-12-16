import Foundation
import simd

/// Exact displaced ribbon centerlines and station-dot positions on a `RenderCoordinator.Level` + `StyleFrame` layout.
/// Uses the exact same `RibbonMesh` split-insertion, cross-section normal, and `RibbonVertexStage.centre` equations
/// (`q = point − normal · (offsetPt · tilePerPoint)`) as the Metal/CG ribbon renderers, so trips and trip markers
/// align sub-pixel with the drawn rail ribbons across all zoom levels, lane slots, corridor merges, and MOD-3 joins.
public enum RibbonCenterlines {
    public struct Polyline: Sendable {
        public let points: [Vec2]       // mp
        public let cum: [Double]        // cumulative mp length, same count as points
        public var totalLength: Double { cum.last ?? 0 }

        public init(points: [Vec2]) {
            self.points = points
            self.cum = TransitCore.Polyline.cumulative(points)
        }

        /// Closest point on the polyline to `mp`: returns `(distanceMp, arcMp)`.
        public func project(_ mp: Vec2) -> (dist: Double, arc: Double) {
            TransitCore.Polyline.project(mp, onto: points, cumulative: cum)
        }

        /// Follow the surveyed path in either direction, including short
        /// endpoint-only spans used to join adjacent pieces.
        func slice(from start: Double, to end: Double) -> [Vec2] {
            if start == end {
                return [TransitCore.Polyline.sample(points, cumulative: cum, at: start).point]
            }
            let part = TransitCore.Polyline.slice(points, cumulative: cum, from: min(start, end), to: max(start, end))
            return start < end ? part : Array(part.reversed())
        }
    }

    /// Displaced centerline of one `(link, slotLine)` in a `TileView`, split at any off-screen tile gaps (`runs`) and
    /// paired with `isFullLink` + `unshifted` so full links map `ChainPiece` `(u0, u1)` via perpendicular cross-section
    /// projection with zero curved-lane arc-length drift and zero false chords across off-screen tiles.
    public struct LinkRibbon: Sendable {
        public let runs: [Polyline]
        public let unshifted: Polyline
        public let isFullLink: Bool
        public var primary: Polyline { runs.first ?? unshifted }
    }

    /// Precomputed camera-independent cross-section spine of one `(link, slotLine)` on a `TileView`, plus a thread-safe
    /// cache shared across `TileView` consumers (`TripLayerModel`, `hitTest`) so `splitDistances + insertSplits + crossSections`
    /// never re-runs across continuous zoom/pan ticks.
    public final class Cache: @unchecked Sendable {
        private struct Key: Hashable { var link: LinkIndex; var slot: Int }
        private struct Sample {
            var origin: Vec2
            var size: Double
            var point: Vec2f
            var normal: Vec2f
            var offsetPt: Float
        }
        private enum Spine {
            case unshifted(runs: [Polyline], unshifted: Polyline, isFullLink: Bool)
            case displaced(tileZoom: Int, sampleRuns: [[Sample]], unshifted: Polyline, isFullLink: Bool)
        }
        private struct PolyKey: Hashable { var link: LinkIndex; var slot: Int; var tppBits: UInt32 }

        private let level: RenderCoordinator.Level
        private let layout: LayoutResult
        private let lock = NSLock()
        private var spines: [Key: Spine] = [:]
        private var linkRibbons: [PolyKey: LinkRibbon] = [:]

        public init(level: RenderCoordinator.Level, layout: LayoutResult) {
            self.level = level
            self.layout = layout
        }

        public func ribbon(link: LinkIndex, preferredLine: LineIndex?, camera: CameraState) -> Polyline {
            linkRibbon(link: link, preferredLine: preferredLine, camera: camera).primary
        }

        public func linkRibbon(link: LinkIndex, preferredLine: LineIndex?, camera: CameraState) -> LinkRibbon {
            let slot = resolvedSlotLine(link: link, preferredLine: preferredLine, layout: layout)
            let key = Key(link: link, slot: slot ?? -1)

            lock.lock()
            var spine = spines[key]
            lock.unlock()

            if spine == nil {
                let built = Self.buildSpine(link: link, rep: slot, pieceIndices: level.tiles.piecesOfLink[link], level: level, layout: layout)
                lock.lock()
                if let existing = spines[key] {
                    spine = existing
                } else {
                    spines[key] = built
                    spine = built
                }
                lock.unlock()
            }

            switch spine! {
            case .unshifted(let runs, let unshifted, let isFull):
                return LinkRibbon(runs: runs, unshifted: unshifted, isFullLink: isFull)
            case .displaced(let tz, let sampleRuns, let unshifted, let isFull):
                let tpp = camera.tilePerPoint(zoom: tz)
                // Use the exact same Float scale as the network vertex stage.
                let pKey = PolyKey(link: link, slot: slot ?? -1, tppBits: tpp.bitPattern)

                lock.lock()
                if let hit = linkRibbons[pKey] {
                    lock.unlock()
                    return hit
                }
                lock.unlock()

                var runs: [Polyline] = []
                runs.reserveCapacity(sampleRuns.count)
                for samples in sampleRuns {
                    var pts: [Vec2] = []
                    pts.reserveCapacity(samples.count)
                    for s in samples {
                        let q = s.point - s.normal * (s.offsetPt * tpp)
                        let mp = s.origin + Vec2(Double(q.x), Double(q.y)) * s.size
                        if pts.last.map({ simd_length_squared(mp - $0) > 1e-12 }) ?? true {
                            pts.append(mp)
                        }
                    }
                    if pts.count >= 2 { runs.append(Polyline(points: pts)) }
                }
                // Demo fallback (static-code-compare item 4): a link whose
                // displaced samples all degenerate keeps its unshifted
                // polyline as the sole run instead of dropping out of lane
                // resolution (TripScene.laneProjection would find no run).
                if runs.isEmpty { runs = [unshifted] }
                let lr = LinkRibbon(runs: runs, unshifted: unshifted, isFullLink: isFull && runs.count == 1)
                lock.lock()
                if linkRibbons.count > 4096 { linkRibbons.removeAll(keepingCapacity: true) }
                linkRibbons[pKey] = lr
                lock.unlock()
                return lr
            }
        }

        private static func isJunctionEnd(_ e: PieceEnd) -> Bool {
            if case .junction = e { return true }
            return false
        }

        private static func buildSpine(link: LinkIndex, rep: LineIndex?, pieceIndices: [PieceIndex],
                                       level: RenderCoordinator.Level, layout: LayoutResult) -> Spine {
            let fallbackPts = level.graph.links[link].mapPoints
            let unshiftedPoly = Polyline(points: fallbackPts)
            let validPieces = pieceIndices.filter { level.tiles.pieces[$0].points.count >= 2 }
            guard !validPieces.isEmpty else {
                // Demo fallback: no usable pieces (degenerate/off-screen
                // link) still resolves to the unshifted link polyline as
                // a single run, never an empty run list. isFullLink stays
                // false here: with no pieces, junction-to-junction
                // coverage cannot be claimed (demo semantics).
                return .unshifted(runs: [unshiftedPoly], unshifted: unshiftedPoly, isFullLink: false)
            }

            let startsAtJunction = isJunctionEnd(level.tiles.pieces[validPieces[0]].start)
            let endsAtJunction = isJunctionEnd(level.tiles.pieces[validPieces[validPieces.count - 1]].end)

            // Partition validPieces into contiguous spatial runs (splitting whenever an off-screen tile creates a gap > 2.0 mp)
            var pieceRuns: [[PieceIndex]] = []
            var curRun: [PieceIndex] = [validPieces[0]]
            let prevPiece = level.tiles.pieces[validPieces[0]]
            var prevEndMp = prevPiece.tile.origin + Vec2(Double(prevPiece.points.last!.x), Double(prevPiece.points.last!.y)) * prevPiece.tile.size
            for k in 1..<validPieces.count {
                let pIdx = validPieces[k]
                let piece = level.tiles.pieces[pIdx]
                let startMp = piece.tile.origin + Vec2(Double(piece.points[0].x), Double(piece.points[0].y)) * piece.tile.size
                if simd_length_squared(startMp - prevEndMp) > 4.0 {
                    pieceRuns.append(curRun)
                    curRun = [pIdx]
                } else {
                    curRun.append(pIdx)
                }
                prevEndMp = piece.tile.origin + Vec2(Double(piece.points.last!.x), Double(piece.points.last!.y)) * piece.tile.size
            }
            pieceRuns.append(curRun)
            let isFull = startsAtJunction && endsAtJunction && pieceRuns.count == 1

            guard let rep else {
                let polys = pieceRuns.compactMap { run -> Polyline? in
                    var pts: [Vec2] = []
                    for pIdx in run {
                        let p = level.tiles.pieces[pIdx]
                        for q in p.points {
                            let mp = p.tile.origin + Vec2(Double(q.x), Double(q.y)) * p.tile.size
                            if pts.last.map({ simd_length_squared(mp - $0) > 1e-12 }) ?? true { pts.append(mp) }
                        }
                    }
                    return pts.count >= 2 ? Polyline(points: pts) : nil
                }
                return .unshifted(runs: polys.isEmpty ? [unshiftedPoly] : polys, unshifted: unshiftedPoly, isFullLink: isFull)
            }

            var hasNonZero = false
            var sampleRuns: [[Sample]] = []
            sampleRuns.reserveCapacity(pieceRuns.count)
            var tz = level.graph.tileZoom

            for run in pieceRuns {
                var samples: [Sample] = []
                samples.reserveCapacity(run.count * 16)
                for pIdx in run {
                    let piece = level.tiles.pieces[pIdx]
                    let tile = piece.tile
                    tz = Int(tile.z)
                    let size = tile.size, origin = tile.origin
                    let seg = SegmentKey(piece: pIdx, line: rep)
                    guard let o = layout.offsets[seg], let ends = layout.endNormals[seg],
                          !(o.profile == nil && abs(o.start) <= 1e-5 && abs(o.middle) <= 1e-5 && abs(o.end) <= 1e-5) else {
                        for q in piece.points {
                            samples.append(Sample(origin: origin, size: size, point: q, normal: .zero, offsetPt: 0))
                        }
                        continue
                    }
                    hasNonZero = true
                    let splits = RibbonMesh.splitDistances(o, piece.breakpoints, length: piece.length)
                    let splitPts = RibbonMesh.insertSplits(piece.points, distances: splits)
                    let (d0, d1) = RibbonMesh.endDirections(splitPts)
                    let nStart = RibbonMesh.endNormal(ends.start, direction: d0)
                    let nEnd = RibbonMesh.endNormal(ends.end, direction: d1)
                    let cs = RibbonMesh.crossSections(points: splitPts, breakpoints: piece.breakpoints,
                                                      start: nStart, end: nEnd, offsets: o)
                    for c in cs {
                        let a = min(max(c.mixFactor, 0), 1)
                        let b = max(abs(c.mixFactor) - 1, 0)
                        let gm = o.start + (o.middle - o.start) * a
                        let offset = gm + (o.end - gm) * b
                        samples.append(Sample(origin: origin, size: size, point: c.point, normal: c.normal, offsetPt: offset))
                    }
                }
                if !samples.isEmpty { sampleRuns.append(samples) }
            }

            if !hasNonZero {
                let polys = sampleRuns.compactMap { samples -> Polyline? in
                    var pts: [Vec2] = []
                    pts.reserveCapacity(samples.count)
                    for s in samples {
                        let mp = s.origin + Vec2(Double(s.point.x), Double(s.point.y)) * s.size
                        if pts.last.map({ simd_length_squared(mp - $0) > 1e-12 }) ?? true { pts.append(mp) }
                    }
                    return pts.count >= 2 ? Polyline(points: pts) : nil
                }
                // Demo fallback form: degenerate zero-offset polys keep
                // the unshifted polyline as the sole run (isFullLink per
                // the junction/single-run computation above, as in demo).
                let finalRuns = polys.isEmpty ? [unshiftedPoly] : polys
                return .unshifted(runs: finalRuns, unshifted: finalRuns.count == 1 ? finalRuns[0] : unshiftedPoly,
                                  isFullLink: isFull)
            }
            return .displaced(tileZoom: tz, sampleRuns: sampleRuns, unshifted: unshiftedPoly, isFullLink: isFull)
        }
    }

    /// Resolves the drawn representative `LineIndex` on `link` for `preferredLine` (or any candidate in `candidates`),
    /// returning `nil` when no candidate maps to a drawn slot on `link`.
    public static func resolvedSlotLine(link: LinkIndex, preferredLine: LineIndex?, layout: LayoutResult) -> LineIndex? {
        guard link >= 0 && link < layout.links.count else { return nil }
        let lay = layout.links[link]
        if let l = preferredLine {
            let rep = lay.merge[l]?.representative ?? l
            if lay.slotIndex[rep] != nil { return rep }
        }
        return nil
    }

    /// Resolves the exact `MapPoint` of a drawn `StationMarker` across all `MarkerMode`s:
    /// - `.separateDots`: visible (`!hidden`) `StationDot` of `preferredLine` (slot representative) or `rawLine`,
    ///   falling back to the single visible dot or `iconCentre` (`anchor + centerDirection · centerPx`).
    /// - `.elongated` (capsule spanning parallel lanes `[-h, m-h]`): `ribbonPt` when on the capsule's lane span so
    ///   the stop dot sits directly on its lane inside Apple's white capsule; otherwise `marker.anchor`.
    /// - `.singleWhite` / `.multiPOI`: `marker.anchor` (100% concentric with Apple's single icon) unless a wide
    ///   multi-lane `.multiPOI` strip shifts `ribbonPt` beyond the stop-dot radius (`> 2.25 pt`), in which case
    ///   `ribbonPt` keeps the dot attached to its own lane under the wide MultiPOI icon.
    ///
    /// Trip-resolution opt-ins, both defaulting to the exact drawn-dot behaviour above (network station
    /// rendering never calls this function — `StationIconRenderer` draws `dots`/the capsule directly):
    /// - `guardSingleVisibleFallbackAgainstHiddenLine`: in `.separateDots`, when a requested line
    ///   (`preferredLine` or `rawLine`) has its own hidden dot and the sole visible dot belongs to a
}
