import simd

/// Map a platform mileage to the station vertex on the drawn track. The pack's
/// detail level is fixed, even when a different network level is on screen.
extension TripPack {
    func displayStation(_ station: Int32, section: Int32, cm: Int32, line: Int32)
        -> (record: TripPack.StRec, cm: Int32?)? {
        let sec = Int(section)
        guard station >= 0, section >= 0, sec < TripPack.eraMin, hasSection(sec) else { return nil }
        let records = stationRecords(Int(station))
        guard !records.isEmpty else { return nil }
        let raw = alignedPoint(sec: sec, cm: Int(cm))
        let pieces = chainPieces(tileZoom: 15, sec: sec)
        var best: (record: TripPack.StRec, cm: Int32?, rank: Int, distance: Double)?
        var tied = false
        for record in records where record.stationOrd >= 0 && record.minZ <= 15 && record.maxZ > 15 {
            let target = displayMapPoint(qx: record.qx, qy: record.qy)
            if target == raw { return (record, cm) }
            let matches = pieces?.contains { piece in
                guard piece.loCm <= cm, cm <= piece.hiCm,
                      let idx = resolveDrawnLine(sigIdx: piece.sigIdx, n02LineId: Int(line)) else { return false }
                return stationRecordHasLine(record, lineIdx: idx)
            } == true
            let offset = stationVertex(record, section: sec, near: cm, interpolate: matches)
            // A station group can contain detached platforms (e.g. Osaka's
            // underground tracks). A line match alone never creates a join.
            guard offset != nil || matches else { continue }
            let d = simd_distance_squared(raw, target)
            let rank = (offset != nil ? 2 : 0) + (matches ? 1 : 0)
            if let b = best {
                if b.rank > rank || (b.rank == rank && b.distance < d) { continue }
                if b.rank == rank && b.distance == d {
                    if b.record.qx != record.qx || b.record.qy != record.qy { tied = true }
                    continue
                }
            }
            best = (record, offset, rank, d)
            tied = false
        }
        guard let best, !tied else { return nil }
        return (best.record, best.cm)
    }
}

/// A display-only copy. Keep the original ref indices for stop lookups and
/// cross-day styling. Never edit the route, the mileage or the stored trips.
struct TripStationAlignment {
    private(set) var refs: [TripPack.Ref]
    private(set) var starts: [Int: Vec2] = [:]
    private(set) var ends: [Int: Vec2] = [:]
    private(set) var omitted = Set<Int>()
    private(set) var pins: [Int32: [Int32: Vec2]] = [:]

    private(set) var startTails: [Int: [Vec2]] = [:]
    private(set) var endTails: [Int: [Vec2]] = [:]

    init(source: TripPack, refs: [TripPack.Ref], rect: Rect2, bridge: TripTrackBridge?) {
        self.refs = refs
        let margin = rect.insetBy(-3_200)
        for i in refs.indices {
            let ref = refs[i]
            guard ref.startStation >= 0 || ref.endStation >= 0,
                  Int(ref.sec) < TripPack.eraMin, source.hasSection(Int(ref.sec)),
                  source.sectionBounds(Int(ref.sec)).intersects(margin) else { continue }
            if ref.startStation >= 0 { align(source, i, start: true, bridge: bridge) }
            if ref.endStation >= 0 { align(source, i, start: false, bridge: bridge) }
        }
    }

    /// Restrict a pass to the ridden interval and its immediate neighbours
    /// within the same leg. Repeated trips over this section stay independent.
    mutating func pinPass(_ pass: TripPack.Pass, source: TripPack) -> Vec2? {
        guard let anchor = source.displayStation(pass.station, section: pass.sec, cm: pass.cm, line: pass.n02Line)
        else { return nil }
        let point = source.displayMapPoint(qx: anchor.record.qx, qy: anchor.record.qy)
        for i in refs.indices where refs[i].sec == pass.sec && !omitted.contains(i) {
            let ref = refs[i]
            let range = min(ref.startCm, ref.endCm)...max(ref.startCm, ref.endCm)
            guard range.contains(pass.cm) else { continue }
            if let cm = anchor.cm, range.contains(cm) {
                pins[ref.sec, default: [:]][cm] = point
                return point
            }
            for start in [true, false] {
                let j = start ? i + 1 : i - 1
                guard refs.indices.contains(j), !omitted.contains(j),
                      (start ? ref.endStation : ref.startStation) < 0,
                      (start ? refs[j].startStation : refs[j].endStation) < 0 else { continue }
                let consumed = abs(Int(pass.cm) - Int(start ? ref.endCm : ref.startCm))
                if let cm = adjacentVertex(source, record: anchor.record, index: j, start: start, consumed: consumed) {
                    pins[refs[j].sec, default: [:]][cm] = point
                    return point
                }
            }
        }
        return nil
    }

    private mutating func align(_ source: TripPack, _ i: Int, start: Bool, bridge: TripTrackBridge?) {
        let ref = refs[i]
        let cm = start ? ref.startCm : ref.endCm
        let station = start ? ref.startStation : ref.endStation
        let terminal = i == (start ? refs.startIndex : refs.count - 1)
        let adjacent = i + (start ? 1 : -1)
        let other = start ? ref.endCm : ref.startCm
        let hasNext = refs.indices.contains(adjacent) && (start ? ref.endStation : ref.startStation) < 0
            && (start ? refs[adjacent].startStation : refs[adjacent].endStation) < 0
            && Int(refs[adjacent].sec) < TripPack.eraMin
            && source.hasSection(Int(refs[adjacent].sec))
            && abs(Int(cm) - Int(other)) <= 30_000
        let raw = source.alignedPoint(sec: Int(ref.sec), cm: Int(cm))
        var anchor = source.displayStation(station, section: ref.sec, cm: cm, line: ref.n02Line)
        // A short platform stub may have no level link. Look for the
        // station on the very next solved piece of the same line and leg.
        if anchor == nil, hasNext {
            let next = refs[adjacent]
            let near = start ? next.startCm : next.endCm
            guard next.n02Line == ref.n02Line,
                  let match = source.displayStation(station, section: next.sec, cm: near, line: next.n02Line),
                  match.cm != nil else { return }
            anchor = (match.record, nil)
        }
        guard let anchor else { return }
        let point = source.displayMapPoint(qx: anchor.record.qx, qy: anchor.record.qy)
        if point == raw { return }
        var j = i
        let offset: Int32
        if let vertex = anchor.cm {
            offset = vertex
        } else {
            // Only a line-matched station can reach this branch. Small
            // interpolation errors at that very platform need no new track.
            let distance = simd_distance(raw, point)
            let units = Geo.worldMapPoints * Geo.worldUnitsPerMetre(latitudeDegrees: Geo.latitudeDegrees(mapY: raw.y))
            guard distance <= 300 * units else { return }
            if distance <= 3 * units {
                offset = cm
            } else if hasNext, let vertex = adjacentVertex(source, record: anchor.record, index: adjacent,
                                                           start: start, consumed: abs(Int(cm) - Int(other))) {
                j = adjacent
                offset = vertex
                if !terminal {
                    // The train already passes this point. Moving one half of
                    // the boundary would create an artificial out-and-back.
                    pins[refs[j].sec, default: [:]][vertex] = point
                    if start { starts[i] = point } else { ends[i] = point }
                    return
                }
            } else {
                guard let bridge else { return }
                if !terminal {
                    // The station can lie on the already rendered link between
                    // two pieces. Only use an actual vertex of that bridge.
                    for k in [i, i + 1] where k > 0 && k < refs.count {
                        let left = refs[k - 1], right = refs[k]
                        guard let path = bridge.join(left, right, source: source), path.contains(point) else { continue }
                        if start { starts[i] = point } else { ends[i] = point }
                        break
                    }
                    return
                }
                // A station may be just outside this section or inside the
                // physical join to its neighbour. Trim only toward the leg.
                let toward = source.alignedPoint(sec: Int(ref.sec), cm: Int(other)) - raw
                let trim = simd_dot(toward, point - raw) > 0
                if trim {
                    guard hasNext, refs[adjacent].n02Line == ref.n02Line else { return }
                    j = adjacent
                }
                guard let tail = terminalPath(source, j, start: start, record: anchor.record, bridge: bridge) else { return }
                if trim { omitted.insert(i) }
                if start { starts[i] = point; startTails[j] = tail }
                else { ends[i] = point; endTails[j] = tail }
                return
            }
        }
        let before = refs[j]
        let a = start ? offset : before.startCm
        let b = start ? before.endCm : offset
        guard a == b ? (j == i && (start ? before.endStation : before.startStation) < 0)
                     : (a < b) == (before.startCm < before.endCm) else { return }
        // Distinct vertices may share a mileage. The interpolator returns the
        // last one, which need not be the surveyed station vertex.
        if point != source.alignedPoint(sec: Int(before.sec), cm: Int(offset)) {
            pins[before.sec, default: [:]][offset] = point
        }
        if j != i { omitted.insert(i) }
        if start { starts[i] = point; refs[j].startCm = offset }
        else { ends[i] = point; refs[j].endCm = offset }
    }

    private func adjacentVertex(_ source: TripPack, record: TripPack.StRec, index: Int,
                                start: Bool, consumed: Int) -> Int32? {
        let next = refs[index]
        let near = start ? next.startCm : next.endCm
        guard let vertex = source.stationVertex(record, section: Int(next.sec), near: near, interpolate: false),
              (min(next.startCm, next.endCm)...max(next.startCm, next.endCm)).contains(vertex),
              consumed + abs(Int(vertex) - Int(near)) <= 30_000 else { return nil }
        return vertex
    }

    // A terminal can be just beyond the platform section. Follow only a
    // proven railpack continuation, never a straight chord to a nearby dot.
    private func terminalPath(_ source: TripPack, _ i: Int, start: Bool,
                              record: TripPack.StRec, bridge: TripTrackBridge) -> [Vec2]? {
        let ref = refs[i], sec = Int(ref.sec)
        let cm = start ? ref.startCm : ref.endCm
        let opposite = start ? ref.endCm : ref.startCm
        let raw = source.alignedPoint(sec: sec, cm: Int(cm))
        let target = source.displayMapPoint(qx: record.qx, qy: record.qy)
        let inward = source.alignedPoint(sec: sec, cm: Int(cm) + max(-1500, min(1500, Int(opposite) - Int(cm)))) - raw
        let limit = 300 * Geo.worldMapPoints * Geo.worldUnitsPerMetre(latitudeDegrees: Geo.latitudeDegrees(mapY: raw.y))
        guard simd_distance(raw, target) <= limit, simd_dot(inward, target - raw) < 0,
              let pieces = source.chainPieces(tileZoom: 15, sec: sec) else { return nil }
        let links = Set(pieces.filter { $0.loCm <= cm && cm <= $0.hiCm }.map { Int($0.levelLinkOrd) })
        // Negative destination slots are reserved for station tails.
        let key = TripTrackBridge.GapKey(secA: ref.sec, cmA: cm, secB: -1, cmB: record.stationOrd)
        guard !links.isEmpty, let tail = bridge.polyline(from: raw, to: target, key: key, stationLinks: links),
              tail.count >= 2, simd_dot(inward, tail[1] - raw) <= 0 else { return nil }
        return tail
    }
}
