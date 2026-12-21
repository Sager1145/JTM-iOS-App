import Foundation
import simd

/// Local `TilePack` (`.railpack` z15) track-graph bridge: resolves short physical gaps
/// between consecutive compiled section refs (such as N02 section discontinuities at Akabane
/// or Shin-Osaka) along the actual connected railway links of the All-Lines network.
/// Results are cached by `(secA, cmA, secB, cmB)` and are 100% zoom-invariant.
public final class TripTrackBridge: @unchecked Sendable {
    public struct GapKey: Hashable, Sendable {
        public var secA: Int32
        public var cmA: Int32
        public var secB: Int32
        public var cmB: Int32
        public init(secA: Int32, cmA: Int32, secB: Int32, cmB: Int32) {
            self.secA = secA; self.cmA = cmA; self.secB = secB; self.cmB = cmB
        }
    }

    private let store: PackTileStore
    private let lock = NSLock()
    private var bridgeCache: [GapKey: [Vec2]?] = [:]

    public init(store: PackTileStore) {
        self.store = store
    }

    public func purgeBridges() {
        lock.lock()
        bridgeCache.removeAll()
        lock.unlock()
    }

    /// Returns a connected `.railpack` track polyline from `pA` to `pB` (in display MapPoints),
    /// or `nil` if no connected track exists within `2.5 × straight + 400 mp`.
    public func polyline(from pA: Vec2, to pB: Vec2, key: GapKey) -> [Vec2]? {
        polyline(from: pA, to: pB, key: key, stationLinks: nil)
    }

    func polyline(from pA: Vec2, to pB: Vec2, key: GapKey, stationLinks: Set<Int>?) -> [Vec2]? {
        lock.lock()
        if let cached = bridgeCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let result = computeBridge(from: pA, to: pB, startLinks: stationLinks)
        lock.lock()
        bridgeCache[key] = result
        lock.unlock()
        return result
    }

    func join(_ prev: TripPack.Ref, _ next: TripPack.Ref, source: TripPack,
              rect: Rect2? = nil) -> [Vec2]? {
        guard Int(prev.sec) < TripPack.eraMin, Int(next.sec) < TripPack.eraMin,
              source.hasSection(Int(prev.sec)), source.hasSection(Int(next.sec)) else { return nil }
        let a = source.alignedPoint(sec: Int(prev.sec), cm: Int(prev.endCm))
        let b = source.alignedPoint(sec: Int(next.sec), cm: Int(next.startCm))
        let d2 = simd_length_squared(b - a)
        guard d2 > 250 * 250, d2 < 8_000 * 8_000 else { return nil }
        if let rect, !Rect2.null.union(a).union(b).intersects(rect) { return nil }
        let key = GapKey(secA: prev.sec, cmA: prev.endCm, secB: next.sec, cmB: next.startCm)
        return polyline(from: a, to: b, key: key)
    }

    /// A short section can survive in the mileage table after its geometry
    /// has been absorbed into a detail-level junction. Only replace detached
    /// stubs when the two actual adjoining links share a physical node.
    func junctionPath(_ prev: TripPack.Ref, _ stub: TripPack.Ref, _ next: TripPack.Ref,
                      source: TripPack) -> [Vec2]? {
        guard stub.startStation < 0, stub.endStation < 0, prev.endStation < 0, next.startStation < 0,
              stub.n02Line >= 0, prev.n02Line == stub.n02Line, next.n02Line == stub.n02Line,
              Int(stub.sec) < TripPack.eraMin, source.hasSection(Int(stub.sec)),
              (1...6_000).contains(abs(Int(stub.endCm) - Int(stub.startCm))),
              source.chainPieces(tileZoom: 15, sec: Int(stub.sec)) == nil else { return nil }
        func link(_ ref: TripPack.Ref, at cm: Int32) -> Int? {
            let sec = Int(ref.sec)
            guard sec < TripPack.eraMin, source.hasSection(sec),
                  let pieces = source.chainPieces(tileZoom: 15, sec: sec) else { return nil }
            // At a piece boundary use the side actually traversed by this ref.
            guard let piece = pieces.first(where: {
                $0.loCm <= cm && cm <= $0.hiCm &&
                max($0.loCm, min(ref.startCm, ref.endCm)) < min($0.hiCm, max(ref.startCm, ref.endCm))
            }) else { return nil }
            return Int(piece.levelLinkOrd)
        }
        guard let incoming = link(prev, at: prev.endCm), let outgoing = link(next, at: next.startCm),
              incoming != outgoing else { return nil }
        let a = source.alignedPoint(sec: Int(prev.sec), cm: Int(prev.endCm))
        let b = source.alignedPoint(sec: Int(next.sec), cm: Int(next.startCm))
        let first = source.alignedPoint(sec: Int(stub.sec), cm: Int(stub.startCm))
        let last = source.alignedPoint(sec: Int(stub.sec), cm: Int(stub.endCm))
        let entry = simd_distance(a, first), exit = simd_distance(last, b)
        guard entry > 1, exit > 1, entry + exit + simd_distance(first, last) > 1.2 * simd_distance(a, b),
              var path = computeBridge(from: a, to: b, startLinks: [incoming], endLink: outgoing),
              path.count >= 2 else { return nil }
        // The graph projection can differ by a fraction of a map point.
        // Keep both original ends exact in either direction.
        path[path.count - 1] = b
        // Reject a junction reached by reversing over either ridden piece.
        let before = source.alignedPoint(sec: Int(prev.sec), cm: Int(prev.endCm) +
            max(-1000, min(1000, Int(prev.startCm) - Int(prev.endCm))))
        let after = source.alignedPoint(sec: Int(next.sec), cm: Int(next.startCm) +
            max(-1000, min(1000, Int(next.endCm) - Int(next.startCm))))
        guard simd_dot(a - before, path[1] - a) > 0,
              simd_dot(b - path[path.count - 2], after - b) > 0 else { return nil }
        return path
    }

    private func computeBridge(from pA: Vec2, to pB: Vec2, startLinks: Set<Int>?, endLink: Int? = nil) -> [Vec2]? {
        let straight = simd_length(pB - pA)
        guard straight > 1.0 && straight < 8_000.0 else { return nil }
        let tz = 15
        let tileMp = 268_435_456.0 / Double(1 << tz)
        let pad = max(straight * 0.6, 1_500.0)
        let minX = Int(floor((min(pA.x, pB.x) - pad) / tileMp))
        let maxX = Int(floor((max(pA.x, pB.x) + pad) / tileMp))
        let minY = Int(floor((min(pA.y, pB.y) - pad) / tileMp))
        let maxY = Int(floor((max(pA.y, pB.y) + pad) / tileMp))

        // Bind physical junctions by pack ordinal. A clipped tile boundary
        // continues only along its own link, even at a grade-separated crossing.
        enum NodeKey: Hashable {
            case junction(Int)
            case boundary(link: Int, ordinal: Int)
        }
        var nodeIdOf: [NodeKey: Int] = [:]
        func nodeId(_ key: NodeKey) -> Int {
            if let id = nodeIdOf[key] { return id }
            let id = nodeIdOf.count
            nodeIdOf[key] = id
            return id
        }
        struct LEdge {
            let to: Int
            let len: Double
            let pts: [Vec2]
            var reversed = false
        }
        var adj: [[LEdge]] = []
        func ensureAdj(_ id: Int) { while adj.count <= id { adj.append([]) } }

        var allLinks: [(u: Int, v: Int, path: RibbonCenterlines.Polyline, ordinal: Int)] = []
        for tx in minX...maxX {
            for ty in minY...maxY {
                guard let td = try? store.tile(TileKey(x: Int32(tx), y: Int32(ty), z: UInt8(tz))) else { continue }
                for index in td.ownPieces {
                    let piece = td.network.pieces[index]
                    guard piece.points.count >= 2 else { continue }
                    let link = td.linkOrder[piece.link]
                    if let endLink, link != endLink, startLinks?.contains(link) != true { continue }
                    let ordinal = td.pieceOrdinal[index]
                    func node(_ end: PieceEnd, at offset: Int) -> Int {
                        switch end {
                        case .junction(let n): return nodeId(.junction(td.nodeOrder[n]))
                        case .tileEdge: return nodeId(.boundary(link: link, ordinal: ordinal + offset))
                        }
                    }
                    let pts = piece.points.map { piece.tile.origin + Vec2($0) * piece.tile.size }
                    let u = node(piece.start, at: 0), v = node(piece.end, at: 1)
                    ensureAdj(max(u, v))
                    let path = RibbonCenterlines.Polyline(points: pts)
                    adj[u].append(LEdge(to: v, len: path.totalLength, pts: pts))
                    adj[v].append(LEdge(to: u, len: path.totalLength, pts: pts, reversed: true))
                    allLinks.append((u, v, path, link))
                }
            }
        }
        guard !allLinks.isEmpty else { return nil }

        let startNode = nodeIdOf.count; ensureAdj(startNode)
        let endNode = startNode + 1; ensureAdj(endNode)
        // Station tails and junctions allow only endpoint quantisation noise.
        let snapTol = startLinks == nil ? 220.0 : 1.0
        var directBest: (len: Double, pts: [Vec2])? = nil

        for lk in allLinks {
            let path = lk.path
            let prA = path.project(pA)
            let prB = path.project(pB)
            let fromSection = (startLinks?.contains(lk.ordinal) ?? true) && prA.dist <= snapTol
            let toSection = (endLink == nil || endLink == lk.ordinal) && prB.dist <= snapTol
            if fromSection && toSection {
                let d = abs(prA.arc - prB.arc) + prA.dist + prB.dist
                if directBest == nil || d < directBest!.len {
                    directBest = (d, path.slice(from: prA.arc, to: prB.arc))
                }
            }
            if fromSection {
                adj[startNode].append(LEdge(to: lk.u, len: prA.dist + prA.arc, pts: path.slice(from: prA.arc, to: 0)))
                adj[startNode].append(LEdge(to: lk.v, len: prA.dist + (path.totalLength - prA.arc),
                                            pts: path.slice(from: prA.arc, to: path.totalLength)))
            }
            if toSection {
                adj[lk.u].append(LEdge(to: endNode, len: prB.dist + prB.arc, pts: path.slice(from: 0, to: prB.arc)))
                adj[lk.v].append(LEdge(to: endNode, len: prB.dist + (path.totalLength - prB.arc),
                                       pts: path.slice(from: path.totalLength, to: prB.arc)))
            }
        }

        let maxLen = startLinks == nil ? straight * 2.5 + 400.0 : straight * 1.2 + 2
        var dist = [Double](repeating: .infinity, count: adj.count)
        var prev = [(node: Int, edgeIdx: Int)?](repeating: nil, count: adj.count)
        dist[startNode] = 0
        var queue: [(Double, Int)] = [(0, startNode)]
        var bestTotal = directBest.map { min(maxLen, $0.len) } ?? maxLen
        var foundGraph = false

        while !queue.isEmpty {
            var minIdx = 0
            for i in 1..<queue.count where queue[i].0 < queue[minIdx].0 { minIdx = i }
            let (d, u) = queue.remove(at: minIdx)
            if d > dist[u] || d > bestTotal { continue }
            if u == endNode { bestTotal = d; foundGraph = true; break }
            for (ei, e) in adj[u].enumerated() {
                let nd = d + e.len
                if nd < dist[e.to] && nd <= bestTotal {
                    dist[e.to] = nd
                    prev[e.to] = (u, ei)
                    queue.append((nd, e.to))
                }
            }
        }

        var out = [pA]
        func append(_ point: Vec2) {
            if simd_distance_squared(point, out.last!) > 0.25 { out.append(point) }
        }
        if foundGraph {
            var route: [LEdge] = []
            var cur = endNode
            while let p = prev[cur] {
                route.append(adj[p.node][p.edgeIdx])
                cur = p.node
            }
            for edge in route.reversed() {
                if edge.reversed { edge.pts.reversed().forEach(append) }
                else { edge.pts.forEach(append) }
            }
        } else if let direct = directBest, direct.len <= maxLen {
            direct.pts.forEach(append)
        } else {
            return nil
        }
        // Deduplicate near-coincident projections without losing the exact
        // section endpoint. The reverse traversal already starts at pB.
        if simd_distance_squared(pB, out.last!) <= 0.25 {
            out[out.count - 1] = pB
        } else {
            out.append(pB)
        }
        return out.count >= 2 ? out : nil
    }
}

public final class TripScene: @unchecked Sendable {
    public let pack: any TripDataSource
    private struct EndpointRef { var sec: Int; var cm: Int }

    public init(pack: any TripDataSource) {
        self.pack = pack
    }

    /// Vertex LOD of the fallback polylines per whole zoom at latitude 35 (trip prototype display.py LOD_BY_ZOOM).
    private static let lodByZoom: [Int] = [0, 0, 0, 0, 0, 0, 0, 1, 2, 2, 3, 3, 3, 3, 3, 4, 4, 5]
    public static func lod(zoom: Double) -> Int {
        lodByZoom[max(0, min(lodByZoom.count - 1, Int(floor(zoom + 0.5))))]
    }

    // MARK: - Aligned MapPoint-space mesh builder

    /// The trip mesh of `buildRect` (MapPoint offsets from its centre).
    /// Station vertices come from the fixed track geometry, independent of the
    /// visible network, camera zoom and other visits.
    public func buildMesh(buildRect: Rect2, camera: CameraState, dark: Bool, selected: Int?,
                          included: Set<Int>? = nil, middleStations: Bool = true,
                          trackBridge: TripTrackBridge? = nil,
                          dashedRefs: [Int: Set<Int>] = [:],
                          inspectCenterline: (([Vec2]) -> Void)? = nil) -> TripMesh {
        typealias P = SIMD2<Float>
        let source = self.pack
        let pack = source.tables
        let eraMin = TripPack.eraMin
        let lod = Self.lod(zoom: camera.selectionZoom + log2(camera.contentScale))
        let originMp = Vec2(0.5 * (buildRect.minX + buildRect.maxX), 0.5 * (buildRect.minY + buildRect.maxY))
        let trips = source.trips
        let selected = selected.flatMap { id -> Int? in
            guard included?.contains(id) ?? true else { return nil }
            return trips.firstIndex { Int($0.tripId) == id }
        }
        @inline(__always)
        func rel(_ mp: Vec2) -> P { P(Float(mp.x - originMp.x), Float(mp.y - originMp.y)) }
        @inline(__always)
        func straight(_ rgb: SIMD3<Float>, _ a: Double) -> SIMD4<Float> { SIMD4(rgb, Float(a)) }
        @inline(__always)
        func fallbackMp(_ qx: Int32, _ qy: Int32) -> Vec2? {
            qx == TripPack.noFallback ? nil : pack.displayMapPoint(qx: qx, qy: qy)
        }
        @inline(__always)
        func endpoint(refIndex i: Int32, atEnd: Bool) -> EndpointRef? {
            guard i >= 0, Int(i) < source.refs.count else { return nil }
            let rf = source.refs[Int(i)]
            return EndpointRef(sec: Int(rf.sec), cm: Int(atEnd ? rf.endCm : rf.startCm))
        }

        // Stop indices refer to the whole table, while each leg is drawn from its local slice.
        var stationStarts: [Int: Vec2] = [:]
        var stationEnds: [Int: Vec2] = [:]
        var passPoints: [Int: Vec2] = [:]
        func resolveEndpointMp(station: Int, ep: EndpointRef?, fallback: Vec2?) -> Vec2? {
            if let ep {
                if ep.sec >= eraMin { return fallback }
                if pack.hasSection(ep.sec) {
                    return pack.alignedPoint(sec: ep.sec, cm: ep.cm)
                }
            }
            if let fallback { return fallback }
            if station < 0 { return nil }
            return pack.stationAnchor(station, preferredLineIdx: nil, styleZoom: 15.0)
        }

        func sliceRefInterval(_ rf: TripPack.Ref, subLoCm: Int, subHiCm: Int) -> [Vec2] {
            guard subHiCm > subLoCm else { return [] }
            let sec = Int(rf.sec), startCm = Int(rf.startCm), endCm = Int(rf.endCm)
            let rev = startCm > endCm
            if sec >= eraMin {
                let pts = pack.eraSubPolyline(sec: sec, loCm: subLoCm, hiCm: subHiCm, reversed: rev, lod: lod)
                return pts
            }
            guard pack.hasSection(sec) else { return [] }

            return pack.alignedSubPolyline(sec: sec, loCm: subLoCm, hiCm: subHiCm, reversed: rev, lod: lod)
        }

        /// Whether a ref can have geometry in `buildRect`.
        @inline(__always)
        func refInRect(_ rf: TripPack.Ref) -> Bool {
            let sec = Int(rf.sec)
            if sec < eraMin { return pack.hasSection(sec) && pack.sectionBounds(sec).intersects(buildRect) }
            if let bb = pack.eraBounds(sec) { return bb.intersects(buildRect) }
            return true
        }
        @inline(__always)
        func rgbKey(_ t: TripPack.Trip) -> UInt32 { UInt32(t.r) << 16 | UInt32(t.g) << 8 | UInt32(t.b) }
        @inline(__always)
        func linear(rgb k: UInt32) -> SIMD3<Float> {
            TripStyle.linear(r: Double(k >> 16 & 255), g: Double(k >> 8 & 255), b: Double(k & 255))
        }
        func gapLines(_ t: TripPack.Trip) -> [[P]] {
            var out: [[P]] = []
            for g in source.gaps(of: t) {
                let a = pack.displayMapPoint(qx: g.ax, qy: g.ay), b = pack.displayMapPoint(qx: g.bx, qy: g.by)
                let bb = Rect2(minX: min(a.x, b.x), minY: min(a.y, b.y), maxX: max(a.x, b.x), maxY: max(a.y, b.y))
                if bb.intersects(buildRect) { out.append([rel(a), rel(b)]) }
            }
            return out
        }

        var out: [TripVertex] = []
        out.reserveCapacity(16_384)
        var outIndices: [UInt32] = []
        outIndices.reserveCapacity(32_768)
        let hasSel = selected != nil

        let tripRect = buildRect.insetBy(-3_200)
        let visible = trips.indices.filter {
            let trip = trips[$0]
            return (included?.contains(Int(trip.tripId)) ?? true) && pack.tripBounds(trip).intersects(tripRect)
        }

        // Source order is chronological. Complete each chain before drawing the
        // next trip. Removing a covered trunk first leaves a detached branch.
        var selectedIndexRange = 0..<0
        let selectedCasingColor = straight(TripStyle.linear(hex: TripStyle.casingHex(dark: dark)), TripStyle.casingAlpha)
        // Record only vertices actually drawn on the two decks. A single
        // route stays on its physical alignment, including in isolation mode.
        var deckVertices: [(Int, Int16)] = []
        var eastDrawn = false, westDrawn = false
        for t in visible {
            let trip = trips[t]
            let isSelected = t == selected
            let start = outIndices.count
            let color = straight(linear(rgb: rgbKey(trip)), TripStyle.riddenOpacity)
            var layout = TripStationAlignment(source: pack, refs: Array(source.refs(of: trip)), rect: buildRect, bridge: trackBridge)
            let refs = layout.refs
            let base = Int(trip.refsStart)
            for (i, point) in layout.starts { stationStarts[base + i] = point }
            for (i, point) in layout.ends { stationEnds[base + i] = point }
            // A pass must stay inside a travelled interval. Retain that vertex
            // even when lower detail would simplify a bend out of the stroke.
            if middleStations || isSelected {
                for (index, pass) in source.passes(of: trip).enumerated() where pass.sec >= 0 {
                    guard Int(pass.sec) < eraMin, pack.hasSection(Int(pass.sec)),
                          pack.sectionBounds(Int(pass.sec)).intersects(buildRect) else { continue }
                    if let point = layout.pinPass(pass, source: pack) {
                        passPoints[Int(trip.passesStart) + index] = point
                    }
                }
            }
            let dashed = dashedRefs[Int(trip.tripId)]
            var stroke = TripStyle.Kind.solid
            var chain: [P] = []
            var deckWeights: [P: Int16] = [:]
            func emit(_ points: [P], _ style: TripStyle.Kind) {
                guard points.count > 1 else { return }
                inspectCenterline?(points.map { originMp + Vec2($0) })
                let firstVertex = out.count
                TripTess.ribbon(points, widthKind: isSelected ? .selectedCore : .unselectedCore,
                                dashKind: style, color: color, into: &out, indices: &outIndices)
                if !deckWeights.isEmpty {
                    for index in firstVertex..<out.count {
                        let v = out[index]
                        if let weight = deckWeights[P(v.x, v.y)] {
                            deckVertices.append((index, weight))
                            if weight > 0 { eastDrawn = true } else { westDrawn = true }
                        }
                    }
                    deckWeights.removeAll(keepingCapacity: true)
                }
            }
            func flush() {
                emit(chain, stroke)
                chain.removeAll(keepingCapacity: true)
            }
            func append(_ point: Vec2) {
                let p = rel(point)
                if chain.last != p { chain.append(p) }
            }
            var previous: TripPack.Ref?
            for i in refs.indices where !layout.omitted.contains(i) {
                let ref = refs[i]
                defer { previous = ref }
                let lo = Int(min(ref.startCm, ref.endCm)), hi = Int(max(ref.startCm, ref.endCm))
                guard refInRect(ref) || layout.startTails[i] != nil || layout.endTails[i] != nil else { flush(); continue }
                var points: [Vec2]
                if let offsets = layout.pins[ref.sec] {
                    let boundaries = [lo] + offsets.keys.map(Int.init).filter { lo < $0 && $0 < hi }.sorted() + [hi]
                    points = []
                    let forward = ref.startCm < ref.endCm
                    for step in 1..<boundaries.count {
                        let k = forward ? step : boundaries.count - step
                        let left = boundaries[k - 1], right = boundaries[k]
                        var part = sliceRefInterval(ref, subLoCm: left, subHiCm: right)
                        guard !part.isEmpty else { continue }
                        if let a = offsets[Int32(forward ? left : right)] { part[0] = a }
                        if let b = offsets[Int32(forward ? right : left)] { part[part.count - 1] = b }
                        points += part
                    }
                } else if hi - lo <= 6_000, i > 0, i + 1 < refs.count,
                          !layout.omitted.contains(i - 1), !layout.omitted.contains(i + 1),
                          pack.chainPieces(tileZoom: 15, sec: Int(ref.sec)) == nil,
                          !source.passes(of: trip).contains(where: { $0.sec == ref.sec }),
                          let junction = trackBridge?.junctionPath(refs[i - 1], ref, refs[i + 1], source: pack) {
                    points = junction
                } else {
                    points = sliceRefInterval(ref, subLoCm: lo, subHiCm: hi)
                }
                if hi == lo, let anchor = layout.starts[i] ?? layout.ends[i] {
                    points = [anchor]
                }
                if let tail = layout.startTails[i] { points.insert(contentsOf: tail.dropFirst().reversed(), at: 0) }
                if let tail = layout.endTails[i] { points.append(contentsOf: tail.dropFirst()) }
                guard let first = points.first else { flush(); continue }
                if let previous, let last = chain.last, last != rel(first) {
                    // Distinct platforms at one stop are not evidence of a track connection.
                    if previous.endStation >= 0 && previous.endStation == ref.startStation,
                       let arrival = layout.ends[i - 1], let departure = layout.starts[i], arrival != departure {
                        flush()
                    } else if let bridge = trackBridge?.join(previous, ref, source: pack, rect: buildRect) {
                        for p in bridge { append(p) }
                    } else if simd_length_squared(last - rel(first)) > 480 * 480 {
                        flush()
                    }
                }
                let next: TripStyle.Kind = dashed?.contains(i) == true ? .crossDay : .solid
                if stroke != next {
                    // Finish any inter-section bridge at the shared endpoint before switching paint.
                    if !chain.isEmpty { append(first) }
                    flush()
                    stroke = next
                }
                if (ref.sec == 8965 || ref.sec == 21867) && pack.separatesYodoDecks {
                    for p in points {
                        let weight = Int16((TripPack.yodoWeight(p.y) * 32767).rounded())
                        if weight > 0 { deckWeights[rel(p)] = ref.sec == 8965 ? weight : -weight }
                    }
                }
                for p in points { append(p) }
            }
            flush()
            for gap in gapLines(trip) { emit(gap, .unproven) }
            if isSelected { selectedIndexRange = start..<outIndices.count }
        }
        if eastDrawn && westDrawn {
            for (index, weight) in deckVertices { out[index].deckOffset = weight }
        }

        // GPU-instanced station markers (TransitNode.metal model) with fixed, zoom-invariant
        // positions shared with the displayed ends of the corresponding legs:
        //   - Terminals (origin / destination / dayBreak, selected or unselected) ALWAYS have
        //     `minZoom = 0.0` so trip endpoints never disappear at any zoom level.
        //   - All selected visits are visible. Other calls and passes fade in by `minZoom` without
        //     ever permanently dropping a station or changing its coordinate across zooms.
        struct Visit {
            var roleCode: UInt32    // TripMarkerInstance.role*
            var mp: Vec2
            var isSel: Bool
            var alwaysVisible: Bool
        }

        // Paint smaller symbols first so a later call cannot draw a second
        // ring inside a terminal at the same platform. Retain every visit and
        // keep the selected group last, independent of ribbon chronology.
        enum Symbol: Int, CaseIterable {
            case pass, call, terminal, overnight

            var roleCode: UInt32 {
                switch self {
                case .pass: return TripMarkerInstance.rolePass
                case .call: return TripMarkerInstance.roleCall
                case .terminal: return TripMarkerInstance.roleTerminal
                case .overnight: return TripMarkerInstance.roleDayBreak
                }
            }
        }
        let groupSize = Symbol.allCases.count
        var groups = [[Visit]](repeating: [], count: 2 * groupSize)
        func queueMarker(_ symbol: Symbol, mp: Vec2, isSel: Bool) {
            guard buildRect.contains(mp) else { return }
            let priority = symbol.rawValue + (isSel ? groupSize : 0)
            let alwaysVisible = isSel || symbol == .terminal || symbol == .overnight
            groups[priority].append(Visit(roleCode: symbol.roleCode, mp: mp, isSel: isSel,
                                          alwaysVisible: alwaysVisible))
        }

        for t in visible {
            let trip = trips[t]
            let isSel = t == selected

            if middleStations || isSel {
                for (index, pe) in source.passes(of: trip).enumerated() {
                    let point = passPoints[Int(trip.passesStart) + index]
                    let ref: EndpointRef? = pe.sec >= 0 ? EndpointRef(sec: Int(pe.sec), cm: Int(pe.cm)) : nil
                    if let mp = point ?? resolveEndpointMp(station: Int(pe.station), ep: ref, fallback: fallbackMp(pe.fallbackQx, pe.fallbackQy)) {
                        queueMarker(.pass, mp: mp, isSel: isSel)
                    }
                }
            }
            for se in source.stops(of: trip) {
                let role: Symbol = se.role == 0 || se.role == 1 ? .terminal : se.role == 3 ? .overnight : .call
                if role == .call && !middleStations && !isSel { continue }
                let station = Int(se.station), fb = fallbackMp(se.fallbackQx, se.fallbackQy)
                let ep = endpoint(refIndex: se.legOutRef, atEnd: false) ?? endpoint(refIndex: se.legInRef, atEnd: true)
                let aligned = stationEnds[Int(se.legInRef)] ?? stationStarts[Int(se.legOutRef)]
                if let p = aligned ?? resolveEndpointMp(station: station, ep: ep, fallback: fb) {
                    queueMarker(role, mp: p, isSel: isSel)
                }
            }
        }

        // Progressive zoom-independent spacing tiers for intermediate calls & passes (~18 pt
        // clearance at each tier's `minZoom`). Terminals (origin / destination / dayBreak)
        // always stay at `minZoom = 0.0` and never disappear; crowded intermediate stations
        // fall back to the finest tier rather than being dropped.
        let tiers: [(minZoom: Float, spacingMp: Double)] = [
            (0.0,  260_000.0), // Tier 0: country hubs (~26 km)
            (7.5,  104_000.0), // Tier 1: regional hubs (~10.4 km, ~18 pt at z=7.5)
            (9.5,   26_000.0), // Tier 2: metro hubs (~2.6 km, ~18 pt at z=9.5)
            (11.5,   6_500.0), // Tier 3: city stations (~650 m, ~18 pt at z=11.5)
            (13.5,   1_625.0), // Tier 4: neighborhood stations (~162 m, ~18 pt at z=13.5)
            (15.0,     406.0), // Tier 5: street-level stations (~41 m, ~18 pt at z=15.0)
            (16.0,     144.0), // Tier 6: platform-level detail (~14 m, ~18 pt at z=16.0)
        ]

        struct GridKey: Hashable { var gx: Int; var gy: Int }
        var tierGrids = [[GridKey: [Vec2]]](repeating: [:], count: tiers.count)

        func isCrowded(_ mp: Vec2, inTier t: Int) -> Bool {
            let sp = tiers[t].spacingMp
            let sp2 = sp * sp
            let gx = Int(floor(mp.x / sp))
            let gy = Int(floor(mp.y / sp))
            let grid = tierGrids[t]
            for dx in -1...1 {
                for dy in -1...1 {
                    if let pts = grid[GridKey(gx: gx + dx, gy: gy + dy)] {
                        for p in pts {
                            let d = mp - p
                            if p != mp && d.x * d.x + d.y * d.y < sp2 { return true }
                        }
                    }
                }
            }
            return false
        }

        func insertPoint(_ mp: Vec2, fromTier startTier: Int) {
            for t in startTier..<tiers.count {
                let sp = tiers[t].spacingMp
                let key = GridKey(gx: Int(floor(mp.x / sp)), gy: Int(floor(mp.y / sp)))
                tierGrids[t][key, default: []].append(mp)
            }
        }

        // Reserve space for prominent symbols first, then paint them last.
        var markers: [TripMarkerInstance] = []
        markers.reserveCapacity(groups.reduce(0) { $0 + $1.count })
        var reserved = Set<Vec2>()
        for group in groups.reversed() {
            var zoomAtPoint: [Vec2: Float] = [:]
            for spot in group {
                func addMarker(_ zoom: Float) {
                    markers.append(TripMarkerInstance(anchor: rel(spot.mp), role: spot.roleCode,
                                                      isSelected: spot.isSel, minZoom: zoom, baseAlpha: 1))
                }
                if let zoom = zoomAtPoint[spot.mp] {
                    addMarker(zoom)
                    continue
                }
                let assignedMinZoom: Float
                let reserveFromTier: Int
                if spot.alwaysVisible {
                    // Every trip's origin, destination, and dayBreak terminal dot stays visible at
                    // every zoom level (never hidden by spacing tiers, never dropped) and reserves
                    // space so intermediate calls/passes stay clear of terminals when zoomed out.
                    assignedMinZoom = 0.0
                    reserveFromTier = 0
                } else {
                    let baseMinZoom: Float
                    let firstTier: Int
                    switch spot.roleCode {
                    case TripMarkerInstance.roleCall:
                        baseMinZoom = 9.0; firstTier = 2
                    default: // unselected pass
                        baseMinZoom = 11.6; firstTier = 4
                    }

                    var chosenTier = tiers.count - 1
                    for t in firstTier..<tiers.count {
                        if !isCrowded(spot.mp, inTier: t) {
                            chosenTier = t
                            break
                        }
                    }
                    assignedMinZoom = max(baseMinZoom, tiers[chosenTier].minZoom)
                    reserveFromTier = chosenTier
                }

                if reserved.insert(spot.mp).inserted { insertPoint(spot.mp, fromTier: reserveFromTier) }
                zoomAtPoint[spot.mp] = assignedMinZoom
                addMarker(assignedMinZoom)
            }
        }
        markers.reverse()

        return TripMesh(out, indices: outIndices,
                        hasSelection: hasSel, selectedIndexRange: selectedIndexRange,
                        selectedCasingColor: selectedCasingColor,
                        markers: markers, originMp: originMp)
    }
}
