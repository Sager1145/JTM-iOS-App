import Foundation
import simd
import Testing
@testable import TransitCore

// Reuse the app's 06-packs inputs when running RailKit in the app workspace.
// An explicit DEMO_PACKS_DIR always runs the suite, including on a missing input.
private let packsOverride = ProcessInfo.processInfo.environment["DEMO_PACKS_DIR"]
private let directory: URL = {
    if let packsOverride { return URL(fileURLWithPath: packsOverride) }
    let ios = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    return ios.appendingPathComponent("Resources/RailPacks")
}()

@Suite(.enabled(if: packsOverride != nil || FileManager.default.fileExists(atPath: directory.path)))
struct StationAlignmentTests {
    private let world = Rect2(minX: 0, minY: 0, maxX: Geo.worldMapPoints, maxY: Geo.worldMapPoints)

    // A demo-only export can keep the interval index but drop geometry for
    // rides absent from the samples. The editor still offers those intervals.
    @Test(arguments: ["japan", "taiwan", "hk", "mo"])
    func routableIntervalsHaveGeometry(_ region: String) throws {
        let pack = try TripPack(url: directory.appendingPathComponent(region + ".trippack"))
        let codes = pack.allIntervalChainCodes()
        try #require(!codes.isEmpty)
        let incomplete = codes.filter { code in
            let pieces = pack.intervalChain(forCode: code)
            return pieces.isEmpty || pieces.contains { piece in
                !pack.hasSection(Int(piece.slot)) || min(piece.startCm, piece.endCm) < 0 ||
                    max(piece.startCm, piece.endCm) > pack.sectionLengthCm(piece.slot)
            }
        }
        #expect(incomplete.isEmpty, "Missing geometry for \(incomplete.count) intervals, including \(incomplete.prefix(3))")
    }

    @Test func osakaBayStaysClearOfNankaiTracks() throws {
        let pack = try TripPack(url: directory.appendingPathComponent("japan.trippack"))
        let water = Geo.mapPoint(lon: 135.25, lat: 34.55)
        let coast = Geo.mapPoint(lon: 135.30, lat: 34.55)
        let codes = pack.allIntervalChainCodes().filter { $0.contains("南海電気鉄道") }
        try #require(!codes.isEmpty)
        for code in codes {
            for piece in pack.intervalChain(forCode: code) {
                let points = pack.alignedSubPolyline(sec: Int(piece.slot),
                    loCm: Int(min(piece.startCm, piece.endCm)), hiCm: Int(max(piece.startCm, piece.endCm)),
                    reversed: false, lod: 1)
                for (a, b) in zip(points, points.dropFirst()) {
                    let v = b - a
                    let t = max(0, min(1, simd_dot(water - a, v) / max(1e-9, simd_length_squared(v))))
                    #expect(simd_distance(a + t * v, water) > coast.x - water.x, "Offshore track in \(code)")
                }
            }
        }
    }

    @Test func osakaSharesSurfaceStationButKeepsUndergroundSeparate() throws {
        let pack = try TripPack(url: directory.appendingPathComponent("japan.trippack"))
        let station = try #require(pack.stationSlot(forN02Code: "007068"))
        #expect(pack.stationSlot(forN02Code: "007069") == station)
        func position(_ code: String, first: Bool) throws -> Vec2 {
            let pieces = pack.intervalChain(forCode: "jp-西日本旅客鉄道-" + code)
            let piece = try #require(first ? pieces.first : pieces.last)
            let cm = first ? piece.startCm : piece.endCm
            let far = first ? piece.endCm : piece.startCm
            let forward = TripPack.Ref(sec: piece.slot, startCm: cm, endCm: far, n02Line: piece.line,
                                       startStation: station, endStation: -1)
            let reverse = TripPack.Ref(sec: piece.slot, startCm: far, endCm: cm, n02Line: piece.line,
                                       startStation: -1, endStation: station)
            let a = TripStationAlignment(source: pack, refs: [forward], rect: world, bridge: nil)
            let b = TripStationAlignment(source: pack, refs: [reverse], rect: world, bridge: nil)
            #expect(a.refs[0].startCm == b.refs[0].endCm)
            let point = pack.alignedPoint(sec: Int(piece.slot), cm: Int(a.refs[0].startCm))
            #expect((a.starts[0] ?? point) == point)
            #expect((b.ends[0] ?? point) == point)
            #expect(pack.stationRecords(Int(station)).contains { pack.displayMapPoint(qx: $0.qx, qy: $0.qy) == point })
            return point
        }
        let tokaido = try position("東海道線@006911:007068", first: false)
        let loop = try position("大阪環状線@007068:007091", first: true)
        let underground = try position("東海道線-2@007068:007091", first: true)
        #expect(tokaido == loop)
        #expect(underground != loop)
        let approach = "東海道線-2@006911:007068"
        #expect(try position(approach, first: false) == underground)
        #expect(pack.allIntervalChainCodes().filter { $0 == "jp-西日本旅客鉄道-" + approach }.count == 1)
        let pieces = pack.intervalChain(forCode: "jp-西日本旅客鉄道-" + approach)
        for (a, b) in zip(pieces, pieces.dropFirst()) {
            let end = pack.alignedPoint(sec: Int(a.slot), cm: Int(a.endCm))
            let start = pack.alignedPoint(sec: Int(b.slot), cm: Int(b.startCm))
            #expect(simd_distance(end, start) < 2)
        }
    }

    @Test func imamiyaJunctionFollowsBothApproachesInBothDirections() throws {
        let pack = try TripPack(url: directory.appendingPathComponent("japan.trippack"))
        let store = PackTileStore(pack: try TilePack(url: directory.appendingPathComponent("japan.railpack")))
        let bridge = TripTrackBridge(store: store)
        for code in ["大阪環状線@007379:007407", "関西線@007321:007407"] {
            let pieces = pack.intervalChain(forCode: "jp-西日本旅客鉄道-" + code)
            let refs = pieces.suffix(3).map {
                TripPack.Ref(sec: $0.slot, startCm: $0.startCm, endCm: $0.endCm, n02Line: $0.line,
                             startStation: -1, endStation: -1)
            }
            try #require(refs.count == 3)
            func reverse(_ ref: TripPack.Ref) -> TripPack.Ref {
                var copy = ref
                copy.startCm = ref.endCm
                copy.endCm = ref.startCm
                return copy
            }
            let a = pack.alignedPoint(sec: Int(refs[0].sec), cm: Int(refs[0].endCm))
            let b = pack.alignedPoint(sec: Int(refs[2].sec), cm: Int(refs[2].startCm))
            let path = try #require(bridge.junctionPath(refs[0], refs[1], refs[2], source: pack))
            let warm = store.decoded.stats
            #expect(warm.insertions > 0)
            bridge.purgeBridges()
            let back = try #require(bridge.junctionPath(reverse(refs[2]), reverse(refs[1]), reverse(refs[0]), source: pack))
            #expect(store.decoded.stats.hits > warm.hits)
            #expect(store.decoded.stats.insertions == warm.insertions)
            #expect(path.first == a && path.last == b)
            #expect(path == Array(back.reversed()))
            #expect(path.allSatisfy { Polyline.distance(from: $0, to: [a, b]) < 1 })
            var protected = refs[1]
            protected.endStation = try #require(pack.stationSlot(forN02Code: "007407"))
            #expect(bridge.junctionPath(refs[0], protected, refs[2], source: pack) == nil)
            var otherLine = refs[2]
            otherLine.n02Line += 1
            #expect(bridge.junctionPath(refs[0], refs[1], otherLine, source: pack) == nil)
        }
    }

    @Test(arguments: ["japan", "taiwan", "hk", "mo"])
    func allPlatformVerticesRespectStationIdentity(_ region: String) throws {
        let pack = try TripPack(url: directory.appendingPathComponent(region + ".trippack"),
                                appliesGCJ02Shift: region != "japan")
        var total = 0, positioned = 0, corrected = 0, tiedMileage = 0
        for station in 0..<pack.nStSlots {
            for entry in pack.platformEntries(station: Int32(station)) where pack.hasSection(Int(entry.slot)) {
                total += 1
                guard let anchor = pack.displayStation(Int32(station), section: entry.slot,
                                                       cm: entry.offCm, line: entry.line),
                      let cm = anchor.cm else { continue }
                positioned += 1
                let raw = pack.alignedPoint(sec: Int(entry.slot), cm: Int(entry.offCm))
                let point = pack.displayMapPoint(qx: anchor.record.qx, qy: anchor.record.qy)
                if raw != point {
                    corrected += 1
                    if cm == entry.offCm { tiedMileage += 1 }
                    let far = cm > 0 ? 0 : pack.sectionLengthCm(entry.slot)
                    let ref = TripPack.Ref(sec: entry.slot, startCm: entry.offCm, endCm: far, n02Line: entry.line,
                                           startStation: Int32(station), endStation: -1)
                    let layout = TripStationAlignment(source: pack, refs: [ref], rect: world, bridge: nil)
                    let adjusted = layout.refs[0].startCm
                    let drawn = layout.pins[entry.slot]?[adjusted] ?? pack.alignedPoint(sec: Int(entry.slot), cm: Int(adjusted))
                    #expect(layout.starts[0] == point)
                    #expect(drawn == point)
                }
                #expect(abs(Int(cm) - Int(entry.offCm)) <= 30_000)
                #expect(pack.stationRecords(station).contains {
                    $0.stationOrd >= 0 && pack.displayMapPoint(qx: $0.qx, qy: $0.qy) == point
                })
            }
        }
        print("[station-align] \(region) platforms=\(total) exact=\(positioned) corrected=\(corrected)")
        #expect(positioned > 0)
        if region == "japan" { #expect(tiedMileage > 0) }
    }
}
