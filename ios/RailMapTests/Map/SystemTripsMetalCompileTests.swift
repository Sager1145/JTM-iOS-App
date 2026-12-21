import Foundation
import MapKit
import MetalKit
import RailCore
import RailPresentation
import Testing
import TransitCore

@testable import RailMap

@MainActor
@Suite(.serialized)
struct SystemTripsMetalCompileTests {
    @Test func draftPinsAvoidClippedEndpointsAndSuppressCrowdedStops() throws {
        let area = CGRect(x: 10, y: 24, width: 224, height: 86)
        let size = CGSize(width: 110, height: 80)
        let origin = CGPoint(x: area.midX, y: area.minY + 1)
        let destination = CGPoint(x: area.midX + 2, y: area.minY + 2)
        let frames = DraftStopAnnotationView.placements(
            [(origin, size, true), (destination, size, true), (origin, size, false)], in: area)
        let first = try #require(frames[0])
        let last = try #require(frames[1])
        #expect(area.contains(first))
        #expect(area.contains(last))
        #expect(!first.intersects(last))
        #expect(frames[2] == nil)
        let tall = CGRect(x: 10, y: 24, width: 140, height: 300)
        let expanded = DraftStopAnnotationView.placements(
            [(origin, size, true), (destination, size, true), (origin, size, false)], in: tall)
        #expect(expanded.compactMap { $0 }.count == 3)
    }

    @Test func rejectsOldRailDrawableAfterResize() throws {
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        view.isPaused = true
        view.autoResizeDrawable = false
        let layer = try #require(view.layer as? CAMetalLayer)
        let retina = CGSize(width: 2048, height: 1536)
        view.drawableSize = retina
        layer.drawableSize = view.bounds.size
        #expect(MetalRailHostView.syncDrawableSize(of: view, pixels: retina))
        #expect(layer.drawableSize == retina)
        #expect(view.drawableSize == retina)
        #expect(!MetalRailHostView.syncDrawableSize(of: view, pixels: retina))
        #expect(MetalRailHostView.syncDrawableSize(of: view, pixels: view.bounds.size))
        #expect(layer.drawableSize == view.bounds.size)

        let camera = CameraState(center: .zero, mapPointsPerPoint: 100,
                                 viewportPt: Vec2(756.25, 470), contentScale: 2)
        #expect(!MetalRailHostView.matchesViewport(camera, width: 2048, height: 1536))
        #expect(!MetalRailHostView.matchesViewport(camera, width: 756, height: 470))
        #expect(MetalRailHostView.matchesViewport(camera, width: 1513, height: 940))
    }

    @Test func cityTripMeshCoversCrossScreenPanButNotDistantViewports() {
        for viewport in [Vec2(440, 956), Vec2(1366, 1024)] {
            let camera = CameraState(center: .zero, mapPointsPerPoint: 96,
                                     viewportPt: viewport, contentScale: 2)
            let rect = camera.visibleMapRect.insetBy(-28 * camera.mapPointsPerPoint)
            let held = MetalRailHostView.tripBuildRect(visible: rect, camera: camera)
            for direction in [Vec2(1, 0), Vec2(-1, 0), Vec2(0, 1), Vec2(0, -1)] {
                let drag = direction * viewport * camera.mapPointsPerPoint
                let moved = Rect2(center: camera.center + drag * 0.8,
                                  halfWidth: rect.width / 2, halfHeight: rect.height / 2)
                #expect(held.union(moved) == held)
                #expect(!held.contains(camera.center + drag * 2))
            }
        }
    }

    @Test func tripMeshCoversOffCenterPinchAcrossTokyoAndJapan() {
        // Camera pairs from the 286-trip pinch trace. The pinch target
        // above the drawer shifts the centre as well as doubling the span.
        func camera(_ lat: Double, _ lon: Double, _ scale: Double) -> CameraState {
            CameraState(center: Geo.mapPoint(lon: lon, lat: lat), mapPointsPerPoint: scale,
                        viewportPt: Vec2(440, 956), contentScale: 3)
        }
        for (start, end) in [
            (camera(35.702450, 139.749906, 103.3064), camera(35.679272, 139.749997, 206.6047)),
            (camera(41.285315, 137.981124, 20661.2750), camera(36.856693, 138.000571, 41320.9422))
        ] {
            let initial = start.visibleMapRect.insetBy(-28 * start.mapPointsPerPoint)
            let held = MetalRailHostView.tripBuildRect(visible: initial, camera: start)
            let exposed = end.visibleMapRect.insetBy(-28 * end.mapPointsPerPoint)
            #expect(held.union(exposed) == held)
        }
    }

    @Test func railProjectionFollowsMapViewport() throws {
        let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        map.isPitchEnabled = false
        let station = CLLocationCoordinate2D(latitude: 34.60, longitude: 135.47)
        let point = MKMapPoint(station)
        for (width, height, span) in [(1024, 768, 0.6), (756, 470, 0.3), (1024, 768, 0.8)] {
            map.frame = CGRect(x: 55, y: 21, width: width, height: height)
            map.layoutIfNeeded()
            map.setRegion(MKCoordinateRegion(center: .init(latitude: 34.58, longitude: 135.42),
                span: .init(latitudeDelta: span, longitudeDelta: span)), animated: false)
            let camera = try #require(MetalRailHostView.railCamera(on: map, scale: 2))
            let projected = camera.view(Vec2(point.x, point.y))
            let expected = map.convert(station, toPointTo: map)
            #expect(abs(projected.x - expected.x) < 1)
            #expect(abs(projected.y - expected.y) < 1)
        }
    }

    @Test func heldMeshMustNotIncludeRemovedTrips() {
        var train = StoreOperations.createBlankTrain(country: "jp")
        train.id = "first"
        let a = RiddenRouteStore.PackInput(train: train, country: "jp")
        train.id = "second"
        let b = RiddenRouteStore.PackInput(train: train, country: "jp")
        #expect(MetalRailHostView.dropsVisibleTrips(previous: [a], next: [b]))
        #expect(MetalRailHostView.dropsVisibleTrips(previous: [a, b], next: [b]))
        #expect(!MetalRailHostView.dropsVisibleTrips(previous: [a], next: [a, b]))
        #expect(!MetalRailHostView.dropsVisibleTrips(previous: [a, b], next: [b, a]))
    }

    @Test func coldLoadPublishesEarlyAndPrioritizesNewSelection() {
        var train = StoreOperations.createBlankTrain(country: "jp")
        let inputs = (0..<201).map { index in
            train.id = "sample-\(index)"
            return RiddenRouteStore.PackInput(train: train, country: "jp")
        }
        var pending = inputs
        var published: [String] = []
        var batches = 0
        while !pending.isEmpty && batches < 9 {
            let next = MetalRailHostView.automaticBatch(stale: pending, total: inputs.count, selectedID: nil)
            if batches == 0 { #expect(next.count == 4) }
            published.append(contentsOf: next.map(\.trainID))
            pending.removeFirst(next.count)
            batches += 1
        }
        #expect(published == inputs.map(\.trainID))
        let selected = MetalRailHostView.automaticBatch(
            stale: Array(inputs.dropFirst(4)), total: inputs.count, selectedID: "sample-200")
        #expect(selected.map(\.trainID) == ["sample-200"])
    }

    @Test func thermalGateDrainsFreshTripsBeforeDisplayLinkSleeps() {
        #expect(MetalRailHostView.mayStageOverlay(throttled: false, stationaryFor: 0))
        #expect(!MetalRailHostView.mayStageOverlay(throttled: true, stationaryFor: 0.1))
        #expect(MetalRailHostView.mayStageOverlay(throttled: true, stationaryFor: 0.15))
        #expect(MetalRailHostView.mayStageOverlay(throttled: true, stationaryFor: 1))
    }

    private static let sampleResources = [
        "train-store", "new-year-grand-loop", "tokyo-limited-express-loop",
        "train-store-tw", "train-store-hk", "train-store-mo",
    ]
    private static let packNameByCountry = ["jp": "japan", "tw": "taiwan", "hk": "hk", "mo": "mo"]

    private static var repositoryRoot: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()  // Map
            .deletingLastPathComponent()  // RailMapTests
            .deletingLastPathComponent()  // ios
    }

    /// Bundled sample Trains from the app bundle (the test host's bundle),
    /// falling back to the repository copies SampleStoreCanonicalFormTests
    /// reads (`app/data/...`).
    func sampleTrains() throws -> [Train] {
        var trains: [Train] = []
        for resource in Self.sampleResources {
            let data: Data
            if let url = Bundle.main.url(forResource: resource, withExtension: "json") {
                data = try Data(contentsOf: url)
            } else {
                let repoPath = resource == "new-year-grand-loop" || resource == "tokyo-limited-express-loop"
                    ? "app/data/special-samples/\(resource).json"
                    : "app/data/\(resource).json"
                data = try Data(contentsOf: Self.repositoryRoot.appending(path: repoPath))
            }
            trains.append(contentsOf: try JSONDecoder().decode(TrainStore.self, from: data).trains)
        }
        return trains
    }

    /// Real demo `.trippack` for a pack name: bundle root first (06-packs.sh
    /// copies it into the .app, and tests run in the app bundle context),
    /// then the sibling demo checkout the build script copies from.
    func tripPack(named name: String) throws -> TripPack {
        if let url = Bundle.main.url(forResource: name, withExtension: "trippack") {
            return try TripPack(url: url)
        }
        let sibling = Self.repositoryRoot
            .deletingLastPathComponent()
            .appending(path: "transit-style-test-app/build/japan/\(name).trippack")
        return try TripPack(url: sibling)
    }

    @Test("Kaohsiung closing interval follows the surveyed section in either direction")
    func kaohsiungLoopClosure() throws {
        let pack = try tripPack(named: "taiwan")
        let solver = PackTripSolver(tables: pack, region: "tw")
        var loop = try #require(sampleTrains().first { $0.stops.contains { $0.n02StationCode == "KLRT-C37" } })
        let first = try #require(loop.stops.first { $0.n02StationCode == "KLRT-C1" })
        let last = try #require(loop.stops.first { $0.n02StationCode == "KLRT-C37" })
        loop.routeSections = nil
        for (from, to) in [(first, last), (last, first)] {
            loop.stops = [from, to]
            let result: CompiledTripOutcome = solver.compile(train: loop)
            guard case .trip(let trip) = result else { Issue.record("Missing KLRT closure"); return }
            #expect(trip.gaps.isEmpty)
            try #require(trip.refs.count == 1)
            let ref = trip.refs[0]
            #expect((40_000...50_000).contains(abs(ref.endCm - ref.startCm)))
            #expect(pack.riddenPolyline(ref, lod: 4).count >= 4)
        }
    }

    @Test("All 286 system trips compile against real packs and reload for batch display")
    func systemTripsCompileOneByOne() throws {
        let trains = try sampleTrains()
        try #require(trains.count == 286)
        let retained = try trains.map { train in
            RiddenRouteStore.PackInput(train: train, country: try #require(train.region))
        }
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let tiles = UserTripTileStore(url: url)
        var totalEmitted = 0
        var totalTripsWithRefs = 0
        var totalRefs = 0
        var jpRetainedEmitted: [CompiledTrip] = []
        for country in ["jp", "tw", "hk", "mo"] {
            let regionInputs = retained.filter { $0.country == country }
            guard !regionInputs.isEmpty else { continue }
            let pack = try tripPack(named: try #require(Self.packNameByCountry[country]))
            let solver = PackTripSolver(tables: pack, region: country)
            let started = Date()
            var emitted: [CompiledTrip] = []
            var reasons: [String: Int] = [:]
            // One-by-one, the host loop's shape: solve one, keep its outcome.
            for input in regionInputs {
                let outcome: CompiledTripOutcome = solver.compile(train: input.train)
                switch outcome {
                case .trip(let trip):
                    try tiles.append(kind: .trip, trainID: input.trainID, fingerprint: input.fingerprint,
                                     country: country, trip: trip)
                    if !trip.gaps.isEmpty {
                        for leg in trip.routeLegs ?? [] where leg.status != "ok" {
                            print("Route gap \(input.trainID) stops \(leg.fromStopIndex)...\(leg.toStopIndex) "
                                + "\(leg.status) \(leg.reason ?? leg.method) \(leg.notes) \(leg.competingIntervals ?? [])")
                        }
                    }
                    #expect(trip.gaps.isEmpty, "\(country) \(input.trainID) has gaps: \(trip.gaps)")
                    if country == "tw", input.train.operatorID == "op:tw:6" {
                        let tra = Set(pack.allLineIDs().filter { $0.lineID.hasPrefix("tw-tra-") }.map(\.lineInt))
                        #expect(trip.refs.allSatisfy { tra.contains($0.n02Line) })
                    }
                    emitted.append(trip)
                case .diagnostic(let diagnostic):
                    try tiles.append(kind: .diagnostic, trainID: input.trainID, fingerprint: input.fingerprint,
                                     country: country, reason: diagnostic.reason)
                    reasons[diagnostic.reason, default: 0] += 1
                }
            }
            let elapsed = Date().timeIntervalSince(started)
            print("[SystemTrips] retained compile \(country): inputs=\(regionInputs.count) emitted=\(emitted.count) diagnostics=\(reasons.values.reduce(0, +)) elapsed=\(String(format: "%.3f", elapsed))s reasons=\(reasons.sorted { $0.value > $1.value }.prefix(5).map { "\($0.key)x\($0.value)" }.joined(separator: ","))")
            if country == "jp" {
                #expect(elapsed < 120, "jp 256 pack compile took \(elapsed)s (limit 120s)")
                jpRetainedEmitted = emitted
            }
            totalEmitted += emitted.count
            totalTripsWithRefs += emitted.filter { !$0.refs.isEmpty }.count
            totalRefs += emitted.reduce(0) { $0 + $1.refs.count }
        }
        print("[SystemTrips] retained total emitted=\(totalEmitted)/286 tripsWithRefs=\(totalTripsWithRefs) totalRefs=\(totalRefs)")
        #expect(totalEmitted == trains.count)
        #expect(jpRetainedEmitted.count == 256)
        #expect(jpRetainedEmitted.allSatisfy { $0.gaps.isEmpty && !$0.refs.isEmpty })
        #expect(jpRetainedEmitted.allSatisfy { $0.stops.count >= 2 })
        #expect(totalTripsWithRefs == totalEmitted)

        let records = try UserTripTileStore(url: url).load()
        let combined = try sampleTrains().map { train in
            RiddenRouteStore.PackInput(train: train, country: try #require(train.region))
        }
        for input in combined {
            #expect(records[input.trainID]?.fingerprint == input.fingerprint)
        }
        let jpInputs = combined.filter { $0.country == "jp" }
        #expect(jpInputs.count == 256)
        let japanPack = try tripPack(named: "japan")

        // Camera/build rect from the union of the retained jp bounds.
        var union = CompiledBounds.empty
        for trip in jpRetainedEmitted where trip.bounds.maxX >= trip.bounds.minX {
            union = union.union(trip.bounds)
        }
        #expect(union.maxX >= union.minX, "no non-empty jp trip bounds")
        let buildRect = Rect2(
            minX: union.minX - 100_000, minY: union.minY - 100_000,
            maxX: union.maxX + 100_000, maxY: union.maxY + 100_000)
        let camera = CameraState(
            center: Vec2((union.minX + union.maxX) / 2, (union.minY + union.maxY) / 2),
            mapPointsPerPoint: max((union.maxX - union.minX) / 390, (union.maxY - union.minY) / 844),
            axisX: Vec2(1, 0), viewportPt: Vec2(390, 844), contentScale: 3)

        let publishStart = Date()
        var outcomes: [String: CompiledTripOutcome?] = [:]
        for input in jpInputs {
            if let trip = records[input.trainID]?.trip { outcomes[input.trainID] = .trip(trip) }
        }
        let built = MetalRailHostView.buildTripMeshBatch(
            inputs: jpInputs, outcomes: outcomes, tripPack: japanPack,
            buildRect: buildRect, camera: camera, dark: false,
            selectedTrainID: nil, reusedSource: nil)
        let publishElapsed = Date().timeIntervalSince(publishStart)
        print("[SystemTrips] jp batch inputs=\(jpInputs.count) emitted=\(built.emitted) vertices=\(built.mesh.vertices.count) elapsed=\(publishElapsed)s")
        #expect(built.emitted >= 150)
        #expect(!built.mesh.vertices.isEmpty)
        try checkTokyoView(source: built.source)
    }

    @Test("Sunrise follows conventional rails and expands only intermediate visits")
    func sunrisePasses() throws {
        let train = try #require(try sampleTrains().first { $0.id == "journey_F29762068C2DDB4CD79CF4AF30B29529" })
        let pack = try tripPack(named: "japan")
        let solver = PackTripSolver(tables: pack, region: "jp")
        let result: (outcome: CompiledTripOutcome, legs: [PackTripLegOutcome]) = solver.compile(train: train)
        guard case .trip(let compiled) = result.outcome else {
            Issue.record("Sunrise did not compile")
            return
        }
        let restored = try JSONDecoder().decode(CompiledTrip.self, from: JSONEncoder().encode(compiled))
        let legs = try #require(restored.routeLegs)
        let sequence = RiddenLineSequence.detected(train: train, trip: restored, lineIDs: [:])
        let boundaries = sequence.summary.boundaries.compactMap(\.stationCode)
        #expect(boundaries.contains("007224"))
        #expect(boundaries.contains("004738"))
        #expect(JourneyLineText.summary(sequence).contains("伯備線 · 井原線"))
        let rows = TripTimelineVisit.expanding(train: train, legs: legs, tables: pack, region: "jp")
        #expect(rows.count == 217)
        #expect(rows.compactMap(\.recordedIndex) == Array(train.stops.indices))
        #expect(result.legs.allSatisfy { $0.status == "ok" })
        #expect(!rows.contains { $0.outgoing?.name.contains("新幹線") == true })
        #expect(!rows.contains { $0.outgoing?.name == "湖西線" })
        for station in ["彦根", "手柄山平和公園", "相生"] {
            #expect(rows.contains { $0.stop.name == station && $0.recordedIndex == nil })
        }
        #expect(rows.filter { $0.recordedIndex == nil }.allSatisfy {
            $0.stop.stopType == "pass_through" && $0.stop.arrival == nil && $0.stop.departure == nil
        })
        for (name, before, after) in [("神戸", "東海道線", "山陽線"), ("伯耆大山", "伯備線", "山陰線")] {
            let i = try #require(rows.firstIndex { $0.stop.name == name })
            try #require(i > 0)
            #expect(rows[i - 1].outgoing?.name == before)
            #expect(rows[i].outgoing?.name == after)
        }
    }

    @Test("Dated JP service eligibility and scoped route overrides")
    func datedJapanRoutes() throws {
        let solver = PackTripSolver(tables: try tripPack(named: "japan"), region: "jp")
        func leg(_ from: String, _ to: String, _ kind: String, _ number: String = "test",
                 date: String = "2026-07-29", section: RouteSection? = nil) throws -> PackTripLegOutcome {
            var t = Train(id: "example", number: number, origin: from, destination: to, stops: [
                Stop(name: from, n02StationCode: from, stopType: "origin", rideSegment: true),
                Stop(name: to, n02StationCode: to, stopType: "destination", rideSegment: true)])
            t.trainType = kind
            t.date = date
            t.routeSections = section.map { [$0] }
            let result: (CompiledTripOutcome, [PackTripLegOutcome]) = solver.compile(train: t)
            return try #require(result.1.first)
        }
        let fast = try leg("007059", "006509", "新幹線")
        #expect(!fast.codes.isEmpty && fast.codes.allSatisfy { $0.contains("新幹線") })
        for type in ["普通", "快速", "特急", "寝台特急"] {
            let local = try leg("007059", "006509", type)
            #expect(!local.codes.isEmpty && !local.codes.contains { $0.contains("新幹線") })
        }
        var choice = RouteSection(sectionCodes: fast.codes, sectionCodesOrigin: .packageInference)
        let inferred = try leg("007059", "006509", "普通", section: choice)
        #expect(inferred.notes.contains("staleInference"))
        #expect(inferred.status == "ok" && !inferred.codes.contains { $0.contains("新幹線") })
        choice.sectionCodesOrigin = nil
        #expect(try leg("007059", "006509", "普通", section: choice).codes == fast.codes)
        #expect(try leg("007059", "006509", "").reason == "ambiguousNetwork")
        let manual = RouteSection(lineIDs: ["jp-東日本旅客鉄道-東北新幹線"])
        #expect(try leg("003769", "003505", "普通", section: manual).method == "manualLineIDs")
        #expect(try leg("000792", "000783", "新幹線", "こまち").codes.count == 25)
        #expect(try leg("000783", "000792", "新幹線", "こまち").codes.count == 25)
        #expect(try leg("000792", "000783", "新幹線", "はやぶさ").status == "failed")
        #expect(try leg("000854", "000783", "普通").status == "ok")
        #expect(try leg("000854", "000783", "新幹線", "こまち").status == "ok")
        #expect(try leg("003769", "001004", "新幹線", "つばさ").status == "ok")
        #expect(try leg("001373", "001004", "新幹線", "つばさ", date: "1998-07-02").status == "failed")
    }

    @Test("Shinkansen share their trunk but stay separate from conventional rail")
    func parallelShinkansen() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let pack = try TilePack(url: url)
        let coordinator = RenderCoordinator(store: PackTileStore(pack: pack),
                                            retina: StylePack.shared.sheet(contentScale: 2),
                                            oneX: StylePack.shared.sheet(contentScale: 1))
        var sawConventional = false, sawMergedTrunk = false
        for zoom in [9.4, 12.4, 15.4] {
            let camera = CameraState(center: Geo.mapPoint(lon: 139.623, lat: 35.906),
                                     mapPointsPerPoint: Geo.worldMapPoints / (256 * pow(2.0, zoom)),
                                     axisX: Vec2(1, 0), viewportPt: Vec2(1366, 877), contentScale: 2)
            let frame = coordinator.styleFrame(for: camera)
            for link in frame.layout.links where link.records.count > 1 {
                let drawn = link.records.filter { link.slotIndex[$0] != nil }
                for line in drawn where pack.lines[line].routeType == 101 {
                    for other in drawn where other != line {
                        if pack.lines[other].routeType == 101 {
                            if link.slotIndex[line] == link.slotIndex[other] { sawMergedTrunk = true }
                        } else {
                            sawConventional = true
                            #expect(link.slotIndex[line] != link.slotIndex[other])
                            #expect(link.slotOffset[line] != link.slotOffset[other])
                        }
                    }
                }
                if drawn.count == 5 && drawn.allSatisfy({ pack.lines[$0].routeType == 101 }) {
                    #expect(link.slots.count == 1)
                }
            }
        }
        #expect(sawConventional && sawMergedTrunk)
    }

    @Test("Fractional zoom reuses styles and reversals match a fresh Tokyo view")
    func fractionalZoomReuse() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let pack = try TilePack(url: url)
        func makeCoordinator() -> RenderCoordinator {
            RenderCoordinator(store: PackTileStore(pack: pack),
                              retina: StylePack.shared.sheet(contentScale: 2),
                              oneX: StylePack.shared.sheet(contentScale: 1))
        }
        let coordinator = makeCoordinator()
        for zoom in [12.9, 13.1, 13.4, 13.8, 14.1, 13.8, 13.1, 12.9] {
            let camera = CameraState(center: Geo.mapPoint(lon: 139.7671, lat: 35.6812),
                                     mapPointsPerPoint: Geo.worldMapPoints / (256 * pow(2.0, zoom)),
                                     axisX: Vec2(1, 0), viewportPt: Vec2(1366, 877), contentScale: 2)
            let frame = coordinator.styleFrame(for: camera)
            let fresh = makeCoordinator().styleFrame(for: camera)
            #expect(coordinator.hasCompleteView)
            #expect(frame.lineStyles.map { $0 != nil } == fresh.lineStyles.map { $0 != nil })
            #expect(frame.tiles.keys == fresh.tiles.keys)
            #expect(frame.drawItems.count == fresh.drawItems.count)
        }
        #expect(coordinator.stats.restyles == 5)
    }

    @Test("Ginza stays visible across cold and cached tile zoom changes")
    func ginzaZoomContinuity() async throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let coordinator = RenderCoordinator(
            store: PackTileStore(pack: try TilePack(url: url)),
            retinaLoader: { StylePack.shared.sheet(contentScale: 2) },
            oneXLoader: { StylePack.shared.sheet(contentScale: 1) },
            profile: HostLabelProfile(stationDotsOnly: true))
        func camera(_ zoom: Double) -> CameraState {
            CameraState(center: Geo.mapPoint(lon: 139.7639, lat: 35.6713),
                        mapPointsPerPoint: Geo.worldMapPoints / (256 * pow(2.0, zoom)),
                        axisX: Vec2(1, 0), viewportPt: Vec2(1024, 768), contentScale: 2)
        }
        let key = "st:2180765779891788663" // Marunouchi Line
        let initial = camera(15.96)
        var frame = coordinator.styleFrame(for: initial)
        _ = coordinator.tick(dt: 0.5, zoom: initial.styleZoom)
        #expect(coordinator.alpha(key) == 1)
        // Phase Z extension: 4th crossing (cached down-cast), per-crossing traces, and a deterministic
        // stale-async check — an async label pass staged on a holdingDots frame must complete nil and
        // leave dot alpha untouched (RenderCoordinator.labels discard guard, !frame.holdingDots).
        var traces: [String] = []
        var staleChecked = false
        for (zoom, target) in [(16.03, 15), (15.96, 14), (16.03, 15), (15.96, 14)] {
            let next = camera(zoom)
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            repeat {
                if let update = coordinator.frame(camera: next, now: ProcessInfo.processInfo.systemUptime) {
                    frame = update
                    let ginza = try #require(frame.displayMarkers.first { $0.key == key })
                    #expect(ginza.labelKey == key)
                    _ = coordinator.labels(frame: frame, camera: next, measurer: FixedAdvanceMeasurer())
                    let trace = "z=\(zoom) tile=\(String(describing: frame.tileZoom)) holding=\(frame.holdingDots) disp=\(frame.displayMarkers.count) markers=\(frame.markers.count) alpha=\(coordinator.alpha(key))"
                    if traces.last != trace { traces.append(trace) }
                    if frame.holdingDots && !staleChecked {
                        staleChecked = true
                        let discarded: Bool = await withCheckedContinuation { cont in
                            coordinator.labels(frame: frame, camera: next, measurer: FixedAdvanceMeasurer()) { result in
                                cont.resume(returning: result == nil)
                            }
                        }
                        #expect(discarded)
                        #expect(coordinator.alpha(key) == 1)
                    }
                }
                _ = coordinator.tick(dt: 0.016, zoom: next.styleZoom)
                #expect(coordinator.alpha(key) == 1)
                if frame.tileZoom == target && !frame.holdingDots { break }
                try await Task.sleep(for: .milliseconds(16))
            } while ProcessInfo.processInfo.systemUptime < deadline
            #expect(frame.tileZoom == target && !frame.holdingDots)
            #expect(frame.markers.contains { $0.key == key })
            #expect(frame.displayMarkers.count > 0)
        }
        print("[GinzaDots] traces (deduped):\n" + traces.joined(separator: "\n"))
        print("[GinzaDots] staleAsyncChecked=\(staleChecked) crossings=4")
    }

    private func checkTokyoView(source: CompiledTripSource) throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let coordinator = RenderCoordinator(
            store: PackTileStore(pack: try TilePack(url: url)),
            retinaLoader: { StylePack.shared.sheet(contentScale: 2) },
            oneXLoader: { StylePack.shared.sheet(contentScale: 1) },
            profile: HostLabelProfile(stationDotsOnly: true))
        let scene = TripScene(pack: source)
        for scale in [10.0, 10.25, 100.0] {
            let camera = CameraState(center: Geo.mapPoint(lon: 139.7671, lat: 35.6812),
                                     mapPointsPerPoint: scale, axisX: Vec2(1, 0),
                                     viewportPt: Vec2(390, 844), contentScale: 3)
            let frame = coordinator.styleFrame(for: camera)
            let labels = coordinator.labels(frame: frame, camera: camera, measurer: FixedAdvanceMeasurer())
            #expect(!labels.lineLabels.isEmpty)
            #expect(labels.lineLabels.allSatisfy { $0.shields.isEmpty })
            let icons = frame.markers.filter { $0.icon != .none }
            #expect(icons.allSatisfy { $0.icon == .transitPill && $0.mode == .separateDots && !$0.dots.isEmpty })
            if scale == 10 { #expect(!icons.isEmpty) }
            #expect(coordinator.ribbonCache(for: frame) != nil)
            #expect(coordinator.level(for: frame) != nil)
            // Trips retain their pack geometry independently of displaced lanes.
            let rect = camera.visibleMapRect
            let mesh = scene.buildMesh(buildRect: rect, camera: camera, dark: false, selected: nil)
            #expect(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count })
            #expect(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            let terminals = mesh.markers.filter { $0.role == TripMarkerInstance.roleTerminal }
            #expect(terminals.allSatisfy { $0.minZoom == 0 })
            #expect(!mesh.vertices.isEmpty)
        }
    }
}
