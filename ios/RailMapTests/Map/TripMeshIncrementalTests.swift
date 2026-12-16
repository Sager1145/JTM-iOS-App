import Foundation
import RailCore
import Testing
import TransitCore
@testable import RailMap

/// Trip-display performance path (batch publish): the incremental
/// `CompiledTripSource` (`append` one trip at a time) must be
/// element-identical to the bulk init for the same trip sequence; the
/// host's batch builder (`buildTripMeshBatch`, one conversion + one
/// `TripScene` tessellation per session, source reused across
/// pan/zoom) must produce exactly the mesh a bulk source produces; and removing trips a bounds prefilter
/// would skip (TripScene already culls by widened tripBounds, so the
/// host deliberately does not prefilter — see `buildTripMeshBatch`)
/// must not change the batch mesh.
struct TripMeshIncrementalTests {
    @Test func detectedCorridorPreservesOverridesAndPassBoundaries() {
        var train = Train(id: "corridor", number: "", origin: "A", destination: "B",
                          stops: [Stop(name: "A"), Stop(name: "Pass", stopType: "pass_through"),
                                  Stop(name: "B")], region: "jp")
        var trip = meshTrips()[0]
        trip.refs.append(CompiledRef(sec: 2, startCm: 300, endCm: 0, n02Line: 43,
                                     startStation: 0, endStation: 0))
        trip.stops[1].legInRef = 1
        trip.passes = [CompiledPass(station: 4, sec: 1, cm: 2000, n02Line: 42, fallbackQx: 0, fallbackQy: 0)]
        let ids: [Int32: String] = [42: "jp-JR-東北線", 43: "jp-JR-高崎線"]
        let detected = RiddenLineSequence.detected(train: train, trip: trip, lineIDs: ids)
        #expect(detected.stopInterval(0).runs.map(\.name) == ["東北線"])
        #expect(detected.stopInterval(1).runs.map(\.name) == ["高崎線"])
        #expect(detected.resolvedLineIDs == [ids[42]!, ids[43]!])
        train.routeSections = [RouteSection(lineNames: ["Manual"]), RouteSection(lineIDs: [ids[42]!])]
        let manual = RiddenLineSequence.detected(train: train, trip: trip, lineIDs: ids)
        #expect(manual.summary.runs.map(\.name) == ["Manual", "東北線"])
        train.routeConfirmation = .pending
        #expect(RiddenLineSequence.detected(train: train, trip: trip, lineIDs: ids).summary.runs.isEmpty)
    }

    @Test func mergedNamesKeepEveryDistinctRailway() {
        func line(_ name: String) -> GraphLine {
            GraphLine(id: name, name: name, nameEn: name, badge: nil, system: 1,
                      rgba: RGBA8(r: 1, g: 2, b: 3, a: 255), group53: -1, attr10: nil, attr57: nil,
                      routeType: 100, minZoom: 7)
        }
        let members = ["A", "B", " B ", "", "C"].map(line)
        #expect(LabelNames.merged(members, tileLanguage: "en") == "A · B · C")
        #expect(LabelNames.merged(members, tileLanguage: "ja") == "A・B・C")
    }

    @Test func purgeReleasesLinkedTiles() {
        final class Resource {}
        let cache = TileCache<Int, Resource>(budget: 10)
        weak var first: Resource?
        do {
            let resource = Resource()
            first = resource
            cache.insert(resource, for: 1, cost: 1)
            cache.insert(Resource(), for: 2, cost: 1)
        }
        #expect(first != nil)
        cache.removeAll()
        #expect(first == nil)
    }

    @Test func sharedTrackUsesSourceOrderAndOneSelectedRange() throws {
        let trips = Array(meshTrips().prefix(2))
        let scene = TripScene(pack: CompiledTripSource(compiledTrips: trips, tables: try syntheticTables()))
        let mesh = scene.buildMesh(buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: nil)
        #expect(mesh.selectedIndexRange.isEmpty)
        #expect(!mesh.hasSelection)
        #expect(mesh.markers.contains { $0.minZoom > 0 })
        #expect(TripStyle.networkDim < TripStyle.selectDim)
        #expect(TripStyle.selectDim < 1)
        let last = try #require(mesh.vertices.last)
        #expect(last.g > last.r)
        let selected = scene.buildMesh(buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: 1)
        #expect(!selected.selectedIndexRange.isEmpty)
        #expect(selected.selectedIndexRange.lowerBound == 0)
        #expect(selected.selectedIndexRange.upperBound < selected.indices.count)
        #expect(selected.indices.count == mesh.indices.count)
        let top = try #require(selected.vertices.last)
        #expect(top.g > top.r)
        #expect(top.a == 1)
        #expect(selected.markers.count == 6)
        #expect(selected.hasSelection)
        #expect(selected.selectedMarkerStart == 3)
        #expect(selected.markers.suffix(3).allSatisfy { $0.minZoom == 0 && $0.baseAlpha == 1 })
        #expect(selected.markers.prefix(3).contains { $0.minZoom > 0 })
        #expect(selected.markers.suffix(3).allSatisfy { $0.isSelected == 1 })
        #expect(selected.markers.filter { $0.role == TripMarkerInstance.rolePass }.count == 2)
        #expect(selected.markers.filter { $0.role == TripMarkerInstance.roleTerminal }.count == 4)
    }

    @Test func selectedVisitUsesItsOwnMarkerAtAnotherTripsEndpoint() throws {
        let first = meshTrips()[0]
        var second = first
        second.id = 2
        second.stops[0].role = 2
        let source = CompiledTripSource(compiledTrips: [first, second], tables: try syntheticTables())
        let mesh = TripScene(pack: source).buildMesh(
            buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: 2)
        let calls = mesh.markers.filter { $0.role == TripMarkerInstance.roleCall }
        #expect(calls.count == 1)
        #expect(calls.first?.isSelected == 1)
        #expect(calls.first?.minZoom == 0)
        let sparse = TripScene(pack: source).buildMesh(
            buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: 2, middleStations: false)
        #expect(sparse.markers.filter { $0.isSelected == 1 }.count == 3)
        #expect(sparse.markers.allSatisfy { $0.minZoom == 0 })
        second.stops[0].role = 3
        let night = CompiledTripSource(compiledTrips: [first, second], tables: try syntheticTables())
        let nightMesh = TripScene(pack: night).buildMesh(
            buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: 2)
        let moons = nightMesh.markers.filter { $0.role == TripMarkerInstance.roleDayBreak }
        #expect(moons.count == 1)
        #expect(moons.first?.minZoom == 0)
        #expect(mesh.markers.filter { $0.role == TripMarkerInstance.roleTerminal }.count == 3)
    }

    @Test func tripMarkerSizeHierarchy() {
        for zoom in stride(from: 4.0, through: 18.0, by: 0.5) {
            let style = TripStyle.frameMetrics(atZoom: zoom)
            #expect(style.halfWidthSelectedCorePt == style.halfWidthUnselectedPt)
            #expect(style.passRadiusPt < style.callRadiusPt)
            #expect(style.callRadiusPt < style.terminalRadiusUnselectedPt)
            #expect(style.terminalRadiusUnselectedPt < style.terminalRadiusSelectedPt)
            #expect(style.terminalRadiusSelectedPt < 1.6 * style.callRadiusPt)
        }
    }

    // MARK: - Fixtures (conversion)

    /// Multi-ref trips with stops/passes/gaps, -1 and out-of-range stop
    /// refs, empty trips, kind/rgb clamping, empty-bounds sentinel, and
    /// a many-ref trip that forces several buffer reallocations.
    private func conversionFixtures() -> [CompiledTrip] {
        var trips: [CompiledTrip] = [
            CompiledTrip(
                id: 7, kind: 0, rgb: 0xE6_0012,
                bounds: CompiledBounds(minX: 800, minY: 1600, maxX: 1000, maxY: 1600),
                refs: [
                    CompiledRef(sec: 10, startCm: 100, endCm: 4000, n02Line: 501, startStation: 11, endStation: -1),
                    CompiledRef(sec: 10, startCm: 4000, endCm: 7900, n02Line: 501, startStation: -1, endStation: 12),
                    CompiledRef(sec: 20, startCm: 9000, endCm: 500, n02Line: 502, startStation: 12, endStation: 13),
                ],
                stops: [
                    CompiledStop(station: 11, role: 0, legInRef: -1, legOutRef: 0, fallbackQx: 8000, fallbackQy: 16_000),
                    CompiledStop(station: 12, role: 2, legInRef: 1, legOutRef: 2, fallbackQx: Int32.min, fallbackQy: 0),
                    CompiledStop(station: 13, role: 1, legInRef: 2, legOutRef: 99, fallbackQx: 5000, fallbackQy: 6000),
                    CompiledStop(station: 14, role: 2, legInRef: -7, legOutRef: 3, fallbackQx: 7000, fallbackQy: 8000),
                ],
                passes: [
                    CompiledPass(station: 15, sec: 10, cm: 4000, n02Line: 501, fallbackQx: 20_000, fallbackQy: 20_000),
                    CompiledPass(station: 16, sec: -1, cm: 0, n02Line: -1, fallbackQx: Int32.min, fallbackQy: 0),
                ],
                gaps: [CompiledGap(ax: 111, ay: 222, bx: 333, by: 444)]),
            CompiledTrip(
                id: 8, kind: 1, rgb: 0x00FF80, bounds: .empty,
                refs: [
                    CompiledRef(sec: 1_000_007, startCm: 300, endCm: 5700, n02Line: 503, startStation: 21, endStation: 22),
                ],
                stops: [
                    CompiledStop(station: 21, role: 3, legInRef: -1, legOutRef: 0, fallbackQx: 9000, fallbackQy: 10_000),
                    CompiledStop(station: 22, role: 1, legInRef: 0, legOutRef: -1, fallbackQx: 11_000, fallbackQy: 12_000),
                ],
                passes: [],
                gaps: [CompiledGap(ax: 1, ay: 2, bx: 3, by: 4), CompiledGap(ax: 5, ay: 6, bx: 7, by: 8)]),
            CompiledTrip(id: 9, kind: 0, rgb: 0, bounds: .empty, refs: [], stops: [], passes: [], gaps: []),
            CompiledTrip(
                id: 10, kind: -5, rgb: 0x1AB_CDEF,
                bounds: CompiledBounds(minX: 0, minY: 0, maxX: 10, maxY: 20),
                refs: [
                    CompiledRef(sec: 30, startCm: 0, endCm: 5000, n02Line: 501, startStation: 31, endStation: 32),
                ],
                stops: [
                    CompiledStop(station: 31, role: 0, legInRef: 0, legOutRef: -2, fallbackQx: 100, fallbackQy: 200),
                ],
                passes: [
                    CompiledPass(station: 33, sec: 30, cm: 2500, n02Line: 501, fallbackQx: 300, fallbackQy: 400),
                ],
                gaps: []),
            CompiledTrip(
                id: 11, kind: 300, rgb: 0,
                bounds: CompiledBounds(minX: -10.5, minY: 20.25, maxX: 30.75, maxY: 40.5),
                refs: [],
                stops: [
                    CompiledStop(station: 41, role: 1, legInRef: 0, legOutRef: 0, fallbackQx: Int32.min, fallbackQy: 0),
                ],
                passes: [], gaps: []),
        ]
        // Many-ref trip: 70 refs force repeated ≥2× reallocations on the
        // incremental path (bulk reserves exactly once).
        var manyRefs: [CompiledRef] = []
        manyRefs.reserveCapacity(70)
        for i in 0..<70 {
            let ref = CompiledRef(
                sec: 40, startCm: Int32(i * 100), endCm: Int32(i * 100 + 100),
                n02Line: 504, startStation: Int32(50 + i), endStation: Int32(51 + i))
            manyRefs.append(ref)
        }
        let manyStops: [CompiledStop] = [
            CompiledStop(station: 50, role: 0, legInRef: -1, legOutRef: 0, fallbackQx: 0, fallbackQy: 0),
            CompiledStop(station: 90, role: 1, legInRef: 69, legOutRef: -1, fallbackQx: 100, fallbackQy: 100),
            CompiledStop(station: 91, role: 2, legInRef: 70, legOutRef: 70, fallbackQx: 100, fallbackQy: 100),
        ]
        let manyPasses: [CompiledPass] = [
            CompiledPass(station: 60, sec: 40, cm: 500, n02Line: 504, fallbackQx: 1, fallbackQy: 2),
        ]
        trips.append(CompiledTrip(
            id: 12, kind: 0, rgb: 0x112233,
            bounds: CompiledBounds(minX: 0, minY: 0, maxX: 500, maxY: 500),
            refs: manyRefs,
            stops: manyStops,
            passes: manyPasses,
            gaps: []))
        return trips
    }

    /// Trips over the synthetic pack's section 1 (800,1600)→(1000,1600):
    /// two inside `meshBuildRect`, one far outside, one empty-bounds,
    /// one just outside the rect (inside any generous margin).
    private func meshTrip(id: Int32, rgb: UInt32, bounds: CompiledBounds) -> CompiledTrip {
        CompiledTrip(
            id: id, kind: 0, rgb: rgb, bounds: bounds,
            refs: [CompiledRef(sec: 1, startCm: 0, endCm: 2000, n02Line: 42, startStation: 0, endStation: 0)],
            stops: [
                CompiledStop(station: 0, role: 0, legInRef: -1, legOutRef: 0, fallbackQx: 800 * 8, fallbackQy: 1600 * 8),
                CompiledStop(station: 0, role: 1, legInRef: 0, legOutRef: -1, fallbackQx: 1000 * 8, fallbackQy: 1600 * 8),
            ],
            passes: [CompiledPass(station: 0, sec: 1, cm: 1000, n02Line: 42, fallbackQx: 900 * 8, fallbackQy: 1600 * 8)],
            gaps: [CompiledGap(ax: 800 * 8, ay: 1600 * 8, bx: 1000 * 8, by: 1600 * 8)])
    }

    private func meshTrips() -> [CompiledTrip] {
        [
            meshTrip(id: 1, rgb: 0xE60012, bounds: CompiledBounds(minX: 800, minY: 1600, maxX: 1000, maxY: 1600)),
            meshTrip(id: 2, rgb: 0x00A040, bounds: CompiledBounds(minX: 850, minY: 1550, maxX: 950, maxY: 1650)),
            meshTrip(id: 3, rgb: 0x2040C0, bounds: CompiledBounds(minX: 10_000, minY: 10_000, maxX: 10_100, maxY: 10_100)),
            meshTrip(id: 4, rgb: 0x808080, bounds: .empty),
            meshTrip(id: 5, rgb: 0xC06000, bounds: CompiledBounds(minX: 1250, minY: 1600, maxX: 1300, maxY: 1650)),
        ]
    }

    private var meshBuildRect: Rect2 { Rect2(minX: 600, minY: 1400, maxX: 1200, maxY: 1800) }
    private var meshCamera: CameraState {
        CameraState(center: Vec2(900, 1600), mapPointsPerPoint: 20,
                    axisX: Vec2(1, 0), viewportPt: Vec2(390, 844), contentScale: 3)
    }

    // MARK: - Element-wise source equality

    private func expectSourcesEqual(_ a: CompiledTripSource, _ b: CompiledTripSource) {
        #expect(a.trips.count == b.trips.count)
        for (x, y) in zip(a.trips, b.trips) {
            #expect(x.tripId == y.tripId && x.kind == y.kind && x.r == y.r && x.g == y.g && x.b == y.b)
            #expect(x.minX == y.minX && x.minY == y.minY && x.maxX == y.maxX && x.maxY == y.maxY)
            #expect(x.refsStart == y.refsStart && x.refsCount == y.refsCount)
            #expect(x.gapsStart == y.gapsStart && x.gapsCount == y.gapsCount)
            #expect(x.stopsStart == y.stopsStart && x.stopsCount == y.stopsCount)
            #expect(x.passesStart == y.passesStart && x.passesCount == y.passesCount)
            // Per-trip slices: same windows, same records (incl. globalRef).
            for (p, q) in zip(a.refs(of: x), b.refs(of: y)) {
                #expect(p.sec == q.sec && p.startCm == q.startCm && p.endCm == q.endCm
                    && p.n02Line == q.n02Line && p.startStation == q.startStation && p.endStation == q.endStation)
            }
            for (p, q) in zip(a.stops(of: x), b.stops(of: y)) {
                #expect(p.station == q.station && p.role == q.role
                    && p.legInRef == q.legInRef && p.legOutRef == q.legOutRef
                    && p.fallbackQx == q.fallbackQx && p.fallbackQy == q.fallbackQy)
            }
            for (p, q) in zip(a.passes(of: x), b.passes(of: y)) {
                #expect(p.station == q.station && p.sec == q.sec && p.cm == q.cm
                    && p.n02Line == q.n02Line && p.fallbackQx == q.fallbackQx && p.fallbackQy == q.fallbackQy)
            }
            for (p, q) in zip(a.gaps(of: x), b.gaps(of: y)) {
                #expect(p.ax == q.ax && p.ay == q.ay && p.bx == q.bx && p.by == q.by)
            }
        }
        #expect(a.refs.count == b.refs.count)
        for (p, q) in zip(a.refs, b.refs) {
            #expect(p.sec == q.sec && p.startCm == q.startCm && p.endCm == q.endCm
                && p.n02Line == q.n02Line && p.startStation == q.startStation && p.endStation == q.endStation)
        }
    }

    private func expectVerticesEqual(_ a: [TripVertex], _ b: [TripVertex]) {
        #expect(a.count == b.count, "vertex counts differ: \(a.count) vs \(b.count)")
        for (x, y) in zip(a, b) {
            #expect(x.x == y.x && x.y == y.y && x.r == y.r && x.g == y.g && x.b == y.b && x.a == y.a)
        }
    }

    // MARK: - (a) Incremental vs bulk source equivalence

    @Test("Append-one-by-one source equals bulk source element-wise")
    func incrementalEqualsBulk() throws {
        let pack = try syntheticTables()
        let trips = conversionFixtures()
        let bulk = CompiledTripSource(compiledTrips: trips, tables: pack)
        let incremental = CompiledTripSource(tables: pack)
        for trip in trips { incremental.append(trip) }
        expectSourcesEqual(bulk, incremental)
        // Totals are the flattened sums, incl. the 70-ref growth trip.
        #expect(incremental.trips.count == trips.count)
        #expect(incremental.refs.count == trips.reduce(0) { $0 + $1.refs.count })
    }

    @Test("Bulk-prefix plus appends equals full bulk; earlier prefix survives reallocations")
    func appendAfterBulkPrefix() throws {
        let pack = try syntheticTables()
        let trips = conversionFixtures()
        let full = CompiledTripSource(compiledTrips: trips, tables: pack)
        let partial = CompiledTripSource(compiledTrips: Array(trips.prefix(2)), tables: pack)
        let prefixSnapshot = Array(partial.trips)
        for trip in trips.dropFirst(2) { partial.append(trip) }
        expectSourcesEqual(full, partial)
        // The records read before the appends still match the prefix of
        // the finished source (growth copy-moved them intact).
        #expect(partial.trips.count >= prefixSnapshot.count)
        for (before, after) in zip(prefixSnapshot, partial.trips) {
            #expect(before.tripId == after.tripId && before.refsStart == after.refsStart
                && before.refsCount == after.refsCount && before.stopsStart == after.stopsStart
                && before.passesStart == after.passesStart && before.gapsStart == after.gapsStart)
        }
    }

    @Test("Empty incremental and empty bulk sources agree (zero counts, empty slices)")
    func emptySources() throws {
        let pack = try syntheticTables()
        let bulk = CompiledTripSource(compiledTrips: [], tables: pack)
        let incremental = CompiledTripSource(tables: pack)
        #expect(bulk.trips.isEmpty && incremental.trips.isEmpty)
        #expect(bulk.refs.isEmpty && incremental.refs.isEmpty)
        expectSourcesEqual(bulk, incremental)
        incremental.append(CompiledTrip(id: 1, kind: 0, rgb: 0, bounds: .empty,
                                        refs: [], stops: [], passes: [], gaps: []))
        #expect(incremental.trips.count == 1)
        #expect(incremental.refs(of: incremental.trips[0]).isEmpty)
        #expect(incremental.stops(of: incremental.trips[0]).isEmpty)
    }

    // MARK: - (b) Batch mesh equivalence (incremental source + host batch vs old bulk helper)

    @Test("TripScene mesh over incremental source equals mesh over bulk source")
    func tripSceneMeshIncrementalEqualsBulk() throws {
        let pack = try syntheticTables()
        let trips = meshTrips()
        let bulkScene = TripScene(pack: CompiledTripSource(compiledTrips: trips, tables: pack))
        let incrementalSource = CompiledTripSource(tables: pack)
        for trip in trips { incrementalSource.append(trip) }
        let incrementalScene = TripScene(pack: incrementalSource)
        for selected in [nil, 1, 2] as [Int?] {
            let want = bulkScene.buildMesh(
                buildRect: meshBuildRect, camera: meshCamera, dark: false,
                selected: selected, included: nil, middleStations: true)
            let got = incrementalScene.buildMesh(
                buildRect: meshBuildRect, camera: meshCamera, dark: false,
                selected: selected, included: nil, middleStations: true)
            #expect(got.originMp == want.originMp)
            expectVerticesEqual(want.vertices, got.vertices)
        }
    }

    private func makeInput(_ id: String) -> RiddenRouteStore.PackInput {
        let train = Train(id: id, number: "", origin: "A", destination: "B", stops: [], region: "jp")
        return RiddenRouteStore.PackInput(train: train, country: "jp")
    }

    @Test("Overnight dashes only mark unselected legs of a partially selected trip")
    func crossDayDateScope() throws {
        let first = "2026-07-29", second = "2026-07-30"
        let train = Train(id: "night", date: first, number: "", origin: "A", destination: "C",
                          stops: [Stop(name: "A", departure: "22:00"),
                                  Stop(name: "Pass", stopType: "pass_through"),
                                  Stop(name: "B", departure: "23:45"),
                                  Stop(name: "C", arrival: "25:00")], region: "jp")
        var trip = meshTrips()[0]
        trip.kind = 1
        trip.gaps = []
        trip.refs.append(trip.refs[0])
        trip.refs[0].endCm = 1000
        trip.refs[1].startCm = 1000
        trip.stops[1].legInRef = 1
        trip.stops.insert(CompiledStop(station: 0, role: 2, legInRef: 0, legOutRef: 1,
                                       fallbackQx: 900 * 8, fallbackQy: 1600 * 8), at: 1)
        let pack = try syntheticTables()
        let input = RiddenRouteStore.PackInput(train: train, country: "jp")
        let source = CompiledTripSource(compiledTrips: [trip], tables: pack)
        for dates: Set<String> in [[], [Dates.allDates], [first, second], [first, second, "2026-08-01"],
                                   ["2026-08-01"], [first], [second]] {
            let refs = MapDateScope.dashedRefs(train: train, trip: trip, selected: dates)
            let expected: Set<Int> = dates == [first] ? [1] : dates == [second] ? [0] : []
            #expect(refs == expected)
            let result = MetalRailHostView.buildTripMeshBatch(
                inputs: [input], outcomes: [train.id: .trip(trip)], tripPack: pack,
                buildRect: meshBuildRect, camera: meshCamera, dark: false, selectedTrainID: train.id,
                reusedSource: source, dashDates: dates)
            let codes = Set(result.mesh.vertices.map(\.dashKind))
            #expect(codes == (expected.isEmpty ? [0] : [0, 1]))
        }
    }

    @Test("Host batch builder equals old bulk helper; reused source path matches too")
    func hostBatchEqualsOldHelper() throws {
        let pack = try syntheticTables()
        let trips = meshTrips()
        let inputs = [makeInput("t1"), makeInput("t2"), makeInput("t3")]
        let outcomes: [String: CompiledTripOutcome?] = [
            "t1": .trip(trips[0]),
            "t2": .diagnostic(CompiledTripDiagnostic(trainID: "t2", reason: "test-diagnostic")),
            "t3": .trip(trips[2]),
        ]
        var second = trips[2]
        second.id = 2
        let expected = TripScene(pack: CompiledTripSource(compiledTrips: [trips[0], second], tables: pack))
            .buildMesh(buildRect: meshBuildRect, camera: meshCamera, dark: false, selected: 2)
        let batch = MetalRailHostView.buildTripMeshBatch(
            inputs: inputs, outcomes: outcomes, tripPack: pack,
            buildRect: meshBuildRect, camera: meshCamera, dark: false,
            selectedTrainID: "t3", reusedSource: nil)
        #expect(batch.emitted == 2)
        #expect(batch.source.trips.map(\.tripId) == [1, 2])
        #expect(!batch.reusedSource)
        expectVerticesEqual(expected.vertices, batch.mesh.vertices)

        // Pan/zoom reuse: same compiled set, cached source read-only.
        let reused = MetalRailHostView.buildTripMeshBatch(
            inputs: inputs, outcomes: outcomes, tripPack: pack,
            buildRect: meshBuildRect, camera: meshCamera, dark: true,
            selectedTrainID: "t3", reusedSource: batch.source)
        #expect(reused.reusedSource)
        #expect(reused.sourceBuildMs == 0)
        #expect(reused.emitted == batch.emitted)
        // dark only changes the selected casing colour; t3 is outside
        // the build rect, so no casing is drawn and meshes coincide.
        expectVerticesEqual(batch.mesh.vertices, reused.mesh.vertices)
    }

    // MARK: - (c) Bounds prefilter safety (TripScene cull + proposed margin superset)

    /// The deferred host-side rule (documented in `buildTripMeshBatch`):
    /// keep a trip when its bounds are empty, when it is selected, or
    /// when its raw bounds intersect `buildRect` expanded by 5% of the
    /// rect size + 4096 mp per side. ≥ TripScene's 32 mp widening, so
    /// the kept set is a superset of everything `TripScene` can draw.
    private func passesProposedPrefilter(_ trip: CompiledTrip, isSelected: Bool, buildRect: Rect2) -> Bool {
        if trip.bounds.isEmpty || isSelected { return true }
        let mx = buildRect.width * 0.05 + 4096
        let my = buildRect.height * 0.05 + 4096
        let expanded = Rect2(minX: buildRect.minX - mx, minY: buildRect.minY - my,
                             maxX: buildRect.maxX + mx, maxY: buildRect.maxY + my)
        let b = trip.bounds
        return b.maxX >= expanded.minX && b.minX <= expanded.maxX
            && b.maxY >= expanded.minY && b.minY <= expanded.maxY
    }

    @Test("Prefilter keeps inside/empty/selected, skips far-outside; mesh unchanged by skipping")
    func boundsPrefilterMeshEquivalence() throws {
        let pack = try syntheticTables()
        let trips = meshTrips()
        let rect = meshBuildRect
        // trips[0] inside, [1] inside, [2] far outside, [3] empty, [4] near-edge.
        #expect(passesProposedPrefilter(trips[0], isSelected: false, buildRect: rect))
        #expect(passesProposedPrefilter(trips[1], isSelected: false, buildRect: rect))
        #expect(!passesProposedPrefilter(trips[2], isSelected: false, buildRect: rect))
        #expect(passesProposedPrefilter(trips[2], isSelected: true, buildRect: rect))
        #expect(passesProposedPrefilter(trips[3], isSelected: false, buildRect: rect))
        #expect(passesProposedPrefilter(trips[4], isSelected: false, buildRect: rect))

        for selectedIndex in [nil, 2, 0] as [Int?] {  // nil, far-outside selected, inside selected
            let selectedID = selectedIndex.map { Int(trips[$0].id) }
            let full = TripScene(pack: CompiledTripSource(compiledTrips: trips, tables: pack))
            let want = full.buildMesh(
                buildRect: rect, camera: meshCamera, dark: false,
                selected: selectedID, included: nil, middleStations: true)

            var filtered: [CompiledTrip] = []
            var filteredSelected: Int?
            for (index, trip) in trips.enumerated() {
                let isSelected = selectedIndex == index
                guard passesProposedPrefilter(trip, isSelected: isSelected, buildRect: rect) else { continue }
                var copy = trip
                copy.id = Int32(filtered.count + 1)
                if isSelected { filteredSelected = Int(copy.id) }
                filtered.append(copy)
            }
            let filteredScene = TripScene(pack: CompiledTripSource(compiledTrips: filtered, tables: pack))
            let got = filteredScene.buildMesh(
                buildRect: rect, camera: meshCamera, dark: false,
                selected: filteredSelected, included: nil, middleStations: true)
            expectVerticesEqual(want.vertices, got.vertices)
        }
    }

    @Test("Proposed margin is a superset of TripScene's widened-bounds cull (grid property)")
    func prefilterMarginSuperset() {
        let rect = meshBuildRect
        for x in [-20_000.0, -6_000, -5_000, -4_500, -4_000, 0, 500, 600, 1_000, 1_200, 5_000, 5_300, 5_500, 20_000] {
            for y in [-4_500.0, 1_400, 1_600, 6_000] {
                let bounds = CompiledBounds(minX: x, minY: y, maxX: x + 100, maxY: y + 100)
                let trip = CompiledTrip(id: 1, kind: 0, rgb: 0, bounds: bounds,
                                        refs: [], stops: [], passes: [], gaps: [])
                // TripScene widening: TripPack.box expands raw floats by 32 mp.
                let widened = Rect2(minX: x - 32, minY: y - 32, maxX: x + 100 + 32, maxY: y + 100 + 32)
                let tripSceneWouldDraw = widened.intersects(rect)
                #expect(!tripSceneWouldDraw || passesProposedPrefilter(trip, isSelected: false, buildRect: rect),
                        "widened bounds at (\(x),\(y)) intersect buildRect but prefilter skips")
            }
        }
    }

    // MARK: - Synthetic TripPack (same in-memory TRPK as CompiledTripSourceTests)

    private struct Bytes {
        var d = Data()
        mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func i32(_ v: Int32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func f32(_ v: Float) { u32(v.bitPattern) }
        mutating func u8(_ v: UInt8) { d.append(v) }
        mutating func pad4() { while d.count % 4 != 0 { d.append(0) } }
    }

    private func syntheticTables() throws -> TripPack {
        var b = Bytes()
        for v: UInt32 in [2, 3, 1, 1, 1, 1, 1, 1, 2, 1, 1, 2, 1, 1, 2, 1, 1, 0] { b.u32(v) }
        b.u32(0); b.u32(0); b.i32(0); b.f32(1); b.f32(1); b.f32(0); b.f32(0)
        b.u32(0); b.u32(3); b.i32(2000); b.f32(800); b.f32(1600); b.f32(1000); b.f32(1600)
        for (x, c) in [(800, 0), (900, 1000), (1000, 2000)] { b.i32(Int32(x * 8)); b.i32(1600 * 8); b.i32(Int32(c)) }
        b.u8(0); b.u8(4); b.u8(0); b.pad4()
        b.u32(0); b.u32(1)
        b.i32(7); b.f32(10); b.f32(18); b.i32(800 * 8); b.i32(1600 * 8); b.u32(0); b.u16(1); b.u16(0)
        b.u16(3); b.pad4()
        b.i32(3); b.u32(0); b.u32(1)
        b.i32(42); b.i32(5)
        b.u32(0); b.u32(2)
        b.i32(0); b.i32(1000); b.u32(11); b.u16(0); b.u16(0); b.u16(65535); b.u16(0)
        b.i32(1000); b.i32(2000); b.u32(12); b.u16(0); b.u16(65535); b.u16(0); b.u16(0)
        b.u32(15); b.u32(1); b.u32(1); b.u32(0b10); b.u32(0); b.u32(0)
        b.i32(1_000_005); b.u32(0); b.u32(2); b.i32(500); b.f32(0); b.f32(0); b.f32(100); b.f32(0)
        b.i32(0); b.i32(0); b.i32(0); b.i32(800); b.i32(0); b.i32(500)
        b.u8(0); b.u8(0); b.pad4()
        b.i32(9); b.u8(1); b.u8(0xE6); b.u8(0x00); b.u8(0x12)
        b.f32(800); b.f32(1600); b.f32(1000); b.f32(1600)
        b.u32(0); b.u16(1); b.u16(1); b.u32(0); b.u32(0); b.u16(2); b.u16(1); b.u32(0)
        b.i32(1); b.i32(0); b.i32(2000); b.i32(42); b.i32(0); b.i32(0)
        b.i32(0); b.i32(0); b.i32(-1); b.i32(0); b.i32(800 * 8); b.i32(1600 * 8)
        b.i32(0); b.i32(1); b.i32(0); b.i32(-1); b.i32(Int32.min); b.i32(0)
        b.i32(0); b.i32(1); b.i32(1000); b.i32(42); b.i32(Int32.min); b.i32(0)
        b.i32(0); b.i32(0); b.i32(80); b.i32(80)

        var file = Bytes()
        file.d.append(contentsOf: Array("TRPK".utf8))
        file.u32(1); file.u32(0); file.u32(UInt32(b.d.count))
        return try TripPack(data: file.d + b.d)
    }
}
