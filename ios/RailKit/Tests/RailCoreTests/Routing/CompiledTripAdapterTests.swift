import Foundation
import Testing
@testable import RailCore

/// Adapter tests over synthetic resolution results (built directly, the way
/// `RideRouteResolution` would return them) plus a stub pack-tables seam,
/// and one solver-wired test through the real `RideRouteResolution`.
/// The census test at the end is env-gated `COMPILED_TRIP_CENSUS=1` like
/// `SampleStoreCanonicalFormTests`, because it reads the bundled store.
struct CompiledTripAdapterTests {
    private let coordA = Coordinate(lon: 139, lat: 35)
    private let coordP = Coordinate(lon: 139.01, lat: 35.0008)
    private let coordB = Coordinate(lon: 139.02, lat: 35)
    private let coordC = Coordinate(lon: 139.03, lat: 35)
    private let coordD = Coordinate(lon: 139.04, lat: 35)

    // MARK: - Certified trip: coverage/order, cm rules, platform equality

    @Test("Certified sections emit ordered refs, contiguous stop chain, one pass, zero gaps")
    func certifiedCoverageAndPlatforms() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|P": 15, "jp|B": 12, "jp|C": 13]
        // Both L1 intervals ride the same pack slot 10, so consecutive refs
        // on that slot must abut at P's platform offset.
        tables.chains = ["L1@A:P": [pc(10, 501, 100, 4000)],
                         "L1@P:B": [pc(10, 501, 4000, 7900)],
                         "L2@B:C": [pc(20, 502, 9000, 500)]]
        tables.lengths = [10: 8000, 20: 10000]
        tables.bounds = [10: (0, 0, 100, 100), 20: (200, 200, 300, 300)]
        tables.lineInts = ["L1": 501, "L2": 502]
        tables.offsets = [
            PlatformKey(station: 11, slot: 10, line: 501): 100,
            PlatformKey(station: 15, slot: 10, line: 501): 4000,
            PlatformKey(station: 12, slot: 10, line: 501): 7900,
            PlatformKey(station: 12, slot: 20, line: 502): 9000,
            PlatformKey(station: 13, slot: 20, line: 502): 500,
        ]
        tables.fallbacks = [11: (1000, 2000), 12: (3000, 4000), 13: (5000, 6000), 15: (2500, 2500)]

        let train = makeTrain(stops: [
            stop("A", type: "origin", dep: "08:00"),
            stop("P", type: "pass_through", ride: false),
            stop("B", arr: "08:20", dep: "08:20"),
            stop("C", type: "destination", arr: "08:40"),
        ], color: "#00ff80")
        let sections = consecutiveSections(train.stops)
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordP],
                route: phys("A", "P", [iv("L1", "L1@A:P", 1)], lines: [railLine("L1", "Line One")])),
            seg(1, coords: [coordP, coordB],
                route: phys("P", "B", [iv("L1", "L1@P:B", 1)], lines: [railLine("L1", "Line One")])),
            seg(2, coords: [coordB, coordC],
                route: phys("B", "C", [iv("L2", "L2@B:C", -1)], lines: [railLine("L2", "Line Two")])),
        ], expected: sections, keys: [0: ["k0"], 1: ["k1"], 2: ["k2"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.id == 1)
        #expect(trip.kind == 0)
        #expect(trip.rgb == 0x00FF80)
        #expect(trip.gaps.isEmpty)
        // Refs partition the three section indices in order, leg-end
        // stations carried only by each leg's first/last ref.
        #expect(trip.refs == [
            CompiledRef(sec: 10, startCm: 100, endCm: 4000, n02Line: 501, startStation: 11, endStation: -1),
            CompiledRef(sec: 10, startCm: 4000, endCm: 7900, n02Line: 501, startStation: -1, endStation: 12),
            CompiledRef(sec: 20, startCm: 9000, endCm: 500, n02Line: 502, startStation: 12, endStation: 13),
        ])
        // Same-slot consecutive refs abut; the reversed (direction -1) ref
        // runs startCm > endCm; every cm lies within its slot's length.
        #expect(trip.refs[0].endCm == trip.refs[1].startCm)
        #expect(trip.refs[2].startCm > trip.refs[2].endCm)
        for ref in trip.refs {
            let length = tables.lengths[ref.sec] ?? -1
            #expect(ref.startCm >= 0 && ref.startCm <= length)
            #expect(ref.endCm >= 0 && ref.endCm <= length)
        }
        // Stop endpoints meet the platform offsets exactly.
        #expect(trip.refs[0].startCm == PlatformKey(station: 11, slot: 10, line: 501).value(in: tables))
        #expect(trip.refs[1].startCm == PlatformKey(station: 15, slot: 10, line: 501).value(in: tables))
        #expect(trip.refs[2].endCm == PlatformKey(station: 13, slot: 20, line: 502).value(in: tables))
        // Roles origin → call → destination; leg chain contiguous, -1 at ends.
        #expect(trip.stops.map(\.station) == [11, 12, 13])
        #expect(trip.stops.map(\.role) == [0, 2, 1])
        #expect(trip.stops.map(\.legInRef) == [-1, 1, 2])
        #expect(trip.stops.map(\.legOutRef) == [0, 2, -1])
        #expect(trip.stops[1].legOutRef == trip.stops[1].legInRef + 1)
        #expect(trip.stops[0].fallbackQx == 8000 && trip.stops[0].fallbackQy == 16000)
        // The pass-through matches P's platform offset on leg slot 10.
        #expect(trip.passes == [
            CompiledPass(station: 15, sec: 10, cm: 4000, n02Line: 501, fallbackQx: 20000, fallbackQy: 20000),
        ])
        // Bounds cover slot boxes and stop fallbacks.
        #expect(trip.bounds == CompiledBounds(minX: 0, minY: 0, maxX: 5000, maxY: 6000))
    }

    @Test("Multi-piece chain reverses piece order and cm when travelling against stored direction")
    func multiPieceChainReversed() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12]
        // Stored A -> B over three pack slots (JP sub-interval pieces).
        tables.chains = ["L1@A:B": [pc(10, 501, 100, 4000), pc(20, 501, 0, 2000), pc(30, 501, 6000, 9000)]]
        tables.lengths = [10: 8000, 20: 2000, 30: 10000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 10, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 9000,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (3000, 3000)]

        let train = makeTrain(stops: [
            stop("B", type: "origin"), stop("A", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordB, coordA],
                route: phys("B", "A", [iv("L1", "L1@A:B", -1)])),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.gaps.isEmpty)
        #expect(trip.refs == [
            CompiledRef(sec: 30, startCm: 9000, endCm: 6000, n02Line: 501, startStation: 12, endStation: -1),
            CompiledRef(sec: 20, startCm: 2000, endCm: 0, n02Line: 501, startStation: -1, endStation: -1),
            CompiledRef(sec: 10, startCm: 4000, endCm: 100, n02Line: 501, startStation: -1, endStation: 11),
        ])
        #expect(trip.stops.map(\.legOutRef) == [0, -1])
        #expect(trip.stops.map(\.legInRef) == [-1, 2])
    }

    @Test("Chain end platform mismatch gaps the section; absent platforms trust the chain cm; empty chain gaps")
    func chainPlatformValidation() throws {
        func run(_ tables: StubTables) throws -> CompiledTrip {
            tables.ords = ["jp|A": 11, "jp|B": 12]
            tables.lengths = [30: 5000]
            tables.lineInts = ["L1": 501]
            tables.fallbacks = [11: (1000, 1000), 12: (3000, 3000)]
            let train = makeTrain(stops: [
                stop("A", type: "origin"), stop("B", type: "destination"),
            ])
            let result = makeResult(segments: [
                seg(0, coords: [coordA, coordB],
                    route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
            ], expected: consecutiveSections(train.stops), keys: [0: ["k0"]])
            return try requireTrip(CompiledTripAdapter(tables: tables)
                .compile(train: train, result: result, region: "jp"))
        }

        // B's platform on the last piece disagrees with the chain end cm:
        // the whole section gaps, never a partial ref.
        let mismatch = StubTables()
        mismatch.chains = ["L1@A:B": [pc(30, 501, 100, 4900)]]
        mismatch.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 1234,
        ]
        let mismatched = try run(mismatch)
        #expect(mismatched.refs.isEmpty)
        #expect(mismatched.gaps.count == 1)

        // No platform rows at either end: the chain cm is trusted as-is.
        let trust = StubTables()
        trust.chains = ["L1@A:B": [pc(30, 501, 100, 4900)]]
        let trusted = try run(trust)
        #expect(trusted.gaps.isEmpty)
        #expect(trusted.refs == [
            CompiledRef(sec: 30, startCm: 100, endCm: 4900, n02Line: 501, startStation: 11, endStation: 12),
        ])

        // No chain at all for the interval code: the section gaps.
        let missing = try run(StubTables())
        #expect(missing.refs.isEmpty)
        #expect(missing.gaps.count == 1)
    }

    // MARK: - Gaps

    @Test("Unproven section yields exactly one drawn-coords gap and no ref")
    func unprovenSectionGaps() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12, "jp|C": 13]
        tables.chains = ["L2@B:C": [pc(20, 502, 200, 9800)]]
        tables.lengths = [20: 10000]
        tables.lineInts = ["L2": 502]
        tables.offsets = [
            PlatformKey(station: 12, slot: 20, line: 502): 200,
            PlatformKey(station: 13, slot: 20, line: 502): 9800,
        ]
        tables.fallbacks = [11: (1000, 2000), 12: (3000, 4000), 13: (5000, 6000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin", dep: "08:00"),
            stop("B", arr: "08:20"),
            stop("C", type: "destination", arr: "08:40"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB]), // unproven: no physical route, no path key
            seg(1, coords: [coordB, coordC],
                route: phys("B", "C", [iv("L2", "L2@B:C", 1)], lines: [railLine("L2", "Line Two")])),
        ], gaps: [.init(segmentIndex: 0, isBoundary: false)],
           expected: consecutiveSections(train.stops), keys: [1: ["k1"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.refs == [
            CompiledRef(sec: 20, startCm: 200, endCm: 9800, n02Line: 502, startStation: 12, endStation: 13),
        ])
        let qa = CompiledTripPack.quantize(coordA)
        let qb = CompiledTripPack.quantize(coordB)
        #expect(trip.gaps == [CompiledGap(ax: qa.qx, ay: qa.qy, bx: qb.qx, by: qb.qy)])
        #expect(trip.stops.map(\.legInRef) == [-1, -1, 0])
        #expect(trip.stops.map(\.legOutRef) == [-1, 0, -1])
    }

    @Test("Missing section gaps from leg-endpoint fallback points")
    func missingSectionGapsFromFallbacks() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12, "jp|C": 13, "jp|D": 14]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)], "L1@C:D": [pc(31, 501, 100, 4900)]]
        tables.lengths = [30: 5000, 31: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
            PlatformKey(station: 13, slot: 31, line: 501): 100,
            PlatformKey(station: 14, slot: 31, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (12000, 13000), 13: (14000, 15000), 14: (16000, 16000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B"), stop("C"),
            stop("D", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB],
                route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
            // section 1 (B→C): no segment at all
            seg(2, coords: [coordC, coordD],
                route: phys("C", "D", [iv("L1", "L1@C:D", 1)])),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"], 2: ["k2"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.refs.count == 2)
        #expect(trip.gaps == [CompiledGap(ax: 96000, ay: 104000, bx: 112000, by: 120000)])
        #expect(trip.stops.map(\.legInRef) == [-1, 0, -1, 1])
        #expect(trip.stops.map(\.legOutRef) == [0, -1, 1, -1])
    }

    @Test("Boundary gap emits refs on both sides, no gap record, one-sided stop refs")
    func boundarySplitsStopRefs() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12, "jp|C": 13]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)], "L1@B:C": [pc(31, 501, 100, 4900)]]
        tables.lengths = [30: 5000, 31: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
            PlatformKey(station: 12, slot: 31, line: 501): 100,
            PlatformKey(station: 13, slot: 31, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (3000, 3000), 13: (5000, 5000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B"), stop("C", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB], route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
            seg(1, coords: [coordB, coordC], route: phys("B", "C", [iv("L1", "L1@B:C", 1)])),
        ], gaps: [.init(segmentIndex: 1, isBoundary: true)],
           expected: consecutiveSections(train.stops), keys: [0: ["k0"], 1: ["k1"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.refs.count == 2)
        #expect(trip.gaps.isEmpty)
        #expect(trip.stops.map(\.legInRef) == [-1, 0, 1])
        #expect(trip.stops.map(\.legOutRef) == [0, -1, -1])
    }

    @Test("Unridden leg endpoints suppress all leg refs; its sections gap once each")
    func unriddenLegGaps() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12, "jp|C": 13, "jp|D": 14]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)], "L1@B:C": [pc(31, 501, 100, 4900)],
                         "L1@C:D": [pc(32, 501, 100, 4900)]]
        tables.lengths = [30: 5000, 31: 5000, 32: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
            PlatformKey(station: 12, slot: 31, line: 501): 100,
            PlatformKey(station: 13, slot: 31, line: 501): 4900,
            PlatformKey(station: 13, slot: 32, line: 501): 100,
            PlatformKey(station: 14, slot: 32, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (3000, 3000), 13: (5000, 5000), 14: (7000, 7000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B"),
            stop("C", ride: false), // both legs touching C are unridden
            stop("D", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB], route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
            seg(1, coords: [coordB, coordC], route: phys("B", "C", [iv("L1", "L1@B:C", 1)])),
            seg(2, coords: [coordC, coordD], route: phys("C", "D", [iv("L1", "L1@C:D", 1)])),
        ], expected: consecutiveSections(train.stops),
           keys: [0: ["k0"], 1: ["k1"], 2: ["k2"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.refs == [
            CompiledRef(sec: 30, startCm: 100, endCm: 4900, n02Line: 501, startStation: 11, endStation: 12),
        ])
        #expect(trip.gaps.count == 2)
        #expect(trip.stops.map(\.legInRef) == [-1, 0, -1, -1])
        #expect(trip.stops.map(\.legOutRef) == [0, -1, -1, -1])
    }

    // MARK: - Era, overnight, colour, unresolved station

    private func eraFixture(eraSlot: Int32?) throws -> CompiledTrip {
        let tables = StubTables()
        tables.era = eraSlot
        tables.ords = ["jp|A": 11, "jp|B": 12]
        tables.lengths = [1_000_007: 6000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 1_000_007, line: 501): 300,
            PlatformKey(station: 12, slot: 1_000_007, line: 501): 5700,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (2000, 2000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB],
                route: phys("A", "B", [iv("L1", "L1@A:B", 1)]),
                temporal: .relocatedOld, history: ["hist-1"]),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"]])
        return try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))
    }

    @Test("Era segment takes the era slot; without one it gaps")
    func eraSlotOrGap() throws {
        let withEra = try eraFixture(eraSlot: 1_000_007)
        #expect(withEra.refs.map(\.sec) == [1_000_007])
        #expect(withEra.refs.first?.sec ?? 0 >= CompiledTripPack.eraMin)
        #expect(withEra.gaps.isEmpty)

        let without = try eraFixture(eraSlot: nil)
        #expect(without.refs.isEmpty)
        #expect(without.gaps.count == 1)
    }

    @Test("Overnight trip is cross-day with exactly one day-break stop after midnight")
    func overnightDayBreak() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|M": 16, "jp|C": 13]
        // Stored in sorted-code direction: `L1@C:M` runs C(4900) -> M(100);
        // the trip travels M -> C, so the adapter reverses the piece.
        tables.chains = ["L1@A:M": [pc(40, 501, 100, 4900)], "L1@C:M": [pc(41, 501, 4900, 100)]]
        tables.lengths = [40: 5000, 41: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 40, line: 501): 100,
            PlatformKey(station: 16, slot: 40, line: 501): 4900,
            PlatformKey(station: 16, slot: 41, line: 501): 100,
            PlatformKey(station: 13, slot: 41, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 16: (3000, 3000), 13: (5000, 5000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin", dep: "23:57"),
            stop("M", arr: "24:10", dep: "24:12"),
            stop("C", type: "destination", arr: "24:53"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB], route: phys("A", "M", [iv("L1", "L1@A:M", 1)])),
            seg(1, coords: [coordB, coordC], route: phys("M", "C", [iv("L1", "L1@C:M", 1)])),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"], 1: ["k1"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))

        #expect(trip.kind == 1)
        #expect(trip.stops.map(\.role) == [0, 3, 1])
        #expect(trip.stops.filter { $0.role == 3 }.map(\.station) == [16])
    }

    @Test("Invalid colour falls back to the default #d9364f")
    func invalidColorDefaults() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)]]
        tables.lengths = [30: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (2000, 2000)]

        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ], color: "red")
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB], route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"]])

        let trip = try requireTrip(CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp"))
        #expect(trip.rgb == 0xD9364F)
    }

    @Test("User stop unresolved by code skips the whole trip with a diagnostic")
    func unresolvedUserStationSkipsTrip() {
        let tables = StubTables()
        tables.ords = ["jp|A": 11] // B deliberately unresolved
        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])
        let result = makeResult(segments: [
            seg(0, coords: [coordA, coordB], route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
        ], expected: consecutiveSections(train.stops), keys: [0: ["k0"]])

        let outcome = CompiledTripAdapter(tables: tables)
            .compile(train: train, result: result, region: "jp")
        #expect(outcome == .diagnostic(.init(trainID: train.id, reason: "unresolvedStation:B")))
    }

    @Test("Batch ids are sequential over emitted trips only")
    func batchSequentialIDs() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12, "jp|C": 13]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)], "L1@B:C": [pc(31, 501, 100, 4900)]]
        tables.lengths = [30: 5000, 31: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
            PlatformKey(station: 12, slot: 31, line: 501): 100,
            PlatformKey(station: 13, slot: 31, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (3000, 3000), 13: (5000, 5000)]

        func certifiedResult(_ stops: [Stop]) -> RideRouteResolution.Result {
            makeResult(segments: [
                seg(0, coords: [coordA, coordB], route: phys("A", "B", [iv("L1", "L1@A:B", 1)])),
            ], expected: consecutiveSections(stops), keys: [0: ["k0"]])
        }
        let good1 = makeTrain(id: "good-1", stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])
        var skipped = makeTrain(id: "skipped", stops: [
            stop("A", type: "origin"), stop("X", type: "destination"),
        ])
        skipped.routeSections = consecutiveSections(skipped.stops)
        let good2 = makeTrain(id: "good-2", stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])

        let (trips, diagnostics) = CompiledTripAdapter(tables: tables).compile(
            trains: [good1, skipped, good2],
            results: [certifiedResult(good1.stops), certifiedResult(skipped.stops), certifiedResult(good2.stops)],
            region: "jp")
        #expect(trips.map(\.id) == [1, 2])
        #expect(diagnostics == [.init(trainID: "skipped", reason: "unresolvedStation:X")])
    }

    @Test("Pre-resolved entry accepts a Result rebuilt from cache-loaded payloads")
    func preResolvedFromCachePayload() throws {
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12]
        tables.chains = ["L1@A:B": [pc(30, 501, 100, 4900)]]
        tables.lengths = [30: 5000]
        tables.lineInts = ["L1": 501]
        tables.offsets = [
            PlatformKey(station: 11, slot: 30, line: 501): 100,
            PlatformKey(station: 12, slot: 30, line: 501): 4900,
        ]
        tables.fallbacks = [11: (1000, 1000), 12: (2000, 2000)]
        let train = makeTrain(stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])

        // The persisted segment payload (coordinate pairs, physical route,
        // per-section path keys), round-tripped through JSON the way a
        // cache hit is, then rebuilt into a Result for the pre-resolved
        // batch entry.
        struct CachedPayload: Codable {
            var segmentIndex: Int
            var coordinates: [[Double]]
            var drawnCoordinates: [[Double]]
            var physicalRoute: RideRouteResolution.PhysicalRouteSelection?
            var sourcePhysicalPathKeys: [String]?
        }
        func rebuiltResult(keys: [String]?) throws -> RideRouteResolution.Result {
            let payload = CachedPayload(
                segmentIndex: 0,
                coordinates: [coordA, coordB].map(\.pair),
                drawnCoordinates: [coordA, coordB].map(\.pair),
                physicalRoute: phys("A", "B", [iv("L1", "L1@A:B", 1)]),
                sourcePhysicalPathKeys: keys)
            let decoded = try JSONDecoder().decode(CachedPayload.self,
                                                   from: JSONEncoder().encode(payload))
            let segment = RideRouteResolution.Segment(
                segmentIndex: decoded.segmentIndex, partIndex: 0, from: "A", to: "B",
                coordinates: decoded.drawnCoordinates.compactMap(Coordinate.init(pair:)),
                sourceCoordinates: decoded.coordinates.compactMap(Coordinate.init(pair:)),
                country: "jp", physicalRoute: decoded.physicalRoute)
            return RideRouteResolution.Result(
                disposition: .geometry, segments: [segment], physicalGaps: [],
                expectedSections: consecutiveSections(train.stops),
                requiresPrecomputedRejection: false,
                sourcePhysicalPathKeys: decoded.sourcePhysicalPathKeys.map { [0: $0] } ?? [:])
        }

        let adapter = CompiledTripAdapter(tables: tables)
        let (trips, diagnostics) = adapter.compile(
            trains: [train], results: [try rebuiltResult(keys: ["k0"])], region: "jp")
        #expect(diagnostics.isEmpty)
        #expect(trips.first?.refs == [
            CompiledRef(sec: 30, startCm: 100, endCm: 4900, n02Line: 501, startStation: 11, endStation: 12),
        ])
        #expect(trips.first?.gaps.isEmpty == true)

        // A legacy cache entry (no keys field) retains no result: the same
        // geometry and physical route now gap instead of emitting refs.
        let (legacyTrips, legacyDiagnostics) = adapter.compile(
            trains: [train], results: [try rebuiltResult(keys: nil)], region: "jp")
        #expect(legacyDiagnostics.isEmpty)
        #expect(legacyTrips.first?.refs.isEmpty == true)
        #expect(legacyTrips.first?.gaps.count == 1)
    }

    // MARK: - Through the real solver (step 1 wiring)

    @Test("Solver path diagnoses pending, no-sections and unavailable trains")
    func solverPathDiagnostics() throws {
        let a = coordA, bend = coordP, b = coordB
        let inputs = RideRouteResolution.SourceInputs(
            sections: [railFeature([a, bend, b])],
            stationCollection: .init(features: [
                stationFeature(a, code: "A"), stationFeature(b, code: "B"),
            ]))
        var resolver = RideRouteResolution(inputs: inputs, country: "jp")

        var pending = solverTrain(from: "A", to: "B")
        pending.routeConfirmation = .pending
        var noSections = solverTrain(from: "A", to: "B")
        noSections.routeSections = nil
        let unavailable = solverTrain(from: "A", to: "Z")

        let (trips, diagnostics) = try CompiledTripAdapter(tables: StubTables())
            .compile(trains: [pending, noSections, unavailable], resolver: &resolver, region: "jp")
        #expect(trips.isEmpty)
        #expect(diagnostics.map(\.trainID) == [pending.id, noSections.id, unavailable.id])
        #expect(diagnostics.map(\.reason) == ["awaitingConfirmation", "noSections", "unavailable"])
    }

    @Test("Solver geometry without a physical route compiles to drawn-coords gaps")
    func solverGeometryWithoutPhysicalRouteGaps() throws {
        let a = coordA, bend = coordP, b = coordB
        let inputs = RideRouteResolution.SourceInputs(
            sections: [railFeature([a, bend, b])],
            stationCollection: .init(features: [
                stationFeature(a, code: "A"), stationFeature(b, code: "B"),
            ]))
        var resolver = RideRouteResolution(inputs: inputs, country: "jp")
        let tables = StubTables()
        tables.ords = ["jp|A": 11, "jp|B": 12]
        tables.fallbacks = [11: (1000, 1000), 12: (2000, 2000)]

        let (trips, diagnostics) = try CompiledTripAdapter(tables: tables)
            .compile(trains: [solverTrain(from: "A", to: "B")], resolver: &resolver, region: "jp")
        #expect(diagnostics.isEmpty)
        let trip = try #require(trips.first)
        #expect(trip.refs.isEmpty)
        let qa = CompiledTripPack.quantize(a)
        let qb = CompiledTripPack.quantize(b)
        #expect(trip.gaps == [CompiledGap(ax: qa.qx, ay: qa.qy, bx: qb.qx, by: qb.qy)])
        #expect(trip.stops.map(\.legInRef) == [-1, -1])
        #expect(trip.stops.map(\.legOutRef) == [-1, -1])
    }

    // MARK: - Census over the bundled jp store (env-gated)

    /// Census honesty note: the resolution here is fabricated per train
    /// (one certified interval per recorded section, built from the
    /// section's own endpoint codes) and the pack tables are permissive
    /// assign-on-demand stubs, because the real solver inputs and pack
    /// tables are app-side. What this census actually proves is that the
    /// adapter runs cleanly over every bundled train shape: emitted +
    /// diagnosed == input count, every train emits, and the emitted stops
    /// account for all bundled user stops. The bundled store's verified
    /// counts (201 trains, 1275 user stops, 262 pass-throughs; checked
    /// directly against `app/data/train-store.json`) are asserted as
    /// inputs, not assumed from the demo dataset's 286/1714.
    @Test("Bundled jp store compiles end to end under permissive tables",
          .enabled(if: ProcessInfo.processInfo.environment["COMPILED_TRIP_CENSUS"] == "1"))
    func bundledStoreCensus() throws {
        let root = try PortFixtures.repositoryRoot()
        let data = try Data(contentsOf: root.appending(path: "app/data/train-store.json"))
        let store = try JSONDecoder().decode(TrainStore.self, from: data)
        let inputUserStops = store.trains.reduce(0) {
            $0 + $1.stops.filter { $0.stopType != "pass_through" }.count
        }
        #expect(store.trains.count == 201)
        #expect(inputUserStops == 1275)

        let tables = CensusTables()
        let adapter = CompiledTripAdapter(tables: tables)
        let (trips, diagnostics) = try adapter.compile(trains: store.trains, region: "jp") { train in
            fabricateCertifiedResult(train)
        }

        #expect(trips.count + diagnostics.count == store.trains.count)
        #expect(diagnostics.isEmpty)
        #expect(trips.count == store.trains.count)
        #expect(trips.map(\.id) == (1...store.trains.count).map(Int32.init))
        #expect(trips.reduce(0) { $0 + $1.stops.count } == inputUserStops)
        for (trip, train) in zip(trips, store.trains) {
            #expect(trip.refs.count + trip.gaps.count == (train.routeSections?.count ?? 0),
                    "partition for \(train.id)")
        }
        #expect(tables.stationOrdLookups > 0)
    }

    /// One certified segment per recorded section: a single interval over
    /// the section's endpoint codes, a dummy source path key, no gaps.
    private func fabricateCertifiedResult(_ train: Train) -> RideRouteResolution.Result {
        let sections = train.routeSections ?? []
        var segments: [RideRouteResolution.Segment] = []
        var keys: [Int: [String]] = [:]
        for (index, section) in sections.enumerated() {
            let fromStopCode: String? = train.stops.indices.contains(index)
                ? train.stops[index].n02StationCode : nil
            let toStopCode: String? = train.stops.indices.contains(index + 1)
                ? train.stops[index + 1].n02StationCode : nil
            let fromCode = section.fromN02StationCode ?? fromStopCode ?? "?"
            let toCode = section.toN02StationCode ?? toStopCode ?? "?"
            let lineID = section.lineIDs?.first ?? "census-line"
            let pair = [fromCode, toCode].sorted().joined(separator: ":")
            let route = RideRouteResolution.PhysicalRouteSelection(
                fromStationCode: fromCode, toStationCode: toCode,
                intervals: [.init(lineID: lineID, code: "\(lineID)@\(pair)", direction: 1)],
                lines: [ResolvedRailLine(lineID: lineID,
                                         name: section.lineNames?.first ?? lineID,
                                         operatorName: nil, km: 0)],
                provenance: .explicit)
            segments.append(seg(index, coords: [coordA, coordB], route: route))
            keys[index] = ["census-key"]
        }
        return makeResult(segments: segments, expected: sections, keys: keys)
    }

    // MARK: - Fixture helpers

    private func pc(_ slot: Int32, _ line: Int32, _ startCm: Int32, _ endCm: Int32) -> SectionChainPiece {
        SectionChainPiece(slot: slot, line: line, startCm: startCm, endCm: endCm)
    }

    private func requireTrip(_ outcome: CompiledTripOutcome) throws -> CompiledTrip {
        switch outcome {
        case .trip(let trip): return trip
        case .diagnostic(let diagnostic):
            Issue.record("expected a trip, got diagnostic \(diagnostic.reason) for \(diagnostic.trainID)")
            throw CancellationError()
        }
    }

    private func stop(_ name: String, code: String? = nil, type: String = "passenger_stop",
                      ride: Bool = true, arr: String? = nil, dep: String? = nil) -> Stop {
        Stop(name: name, n02StationCode: code ?? name, arrival: arr, departure: dep,
             stopType: type, rideSegment: ride)
    }

    private func makeTrain(id: String = "fixture", stops: [Stop], color: String? = nil) -> Train {
        var train = Train(id: id, date: "2026-07-01", number: "Local", company: "Operator",
                          origin: stops.first?.name ?? "", destination: stops.last?.name ?? "",
                          style: color.map { TrainStyle(color: $0) },
                          routeSections: consecutiveSections(stops),
                          stops: stops, region: "jp")
        train.routeSections = consecutiveSections(stops)
        return train
    }

    private func solverTrain(from: String, to: String) -> Train {
        makeTrain(id: "solver-\(from)-\(to)", stops: [
            stop(from, type: "origin", dep: "08:00"),
            stop(to, type: "destination", arr: "08:20"),
        ])
    }

    private func consecutiveSections(_ stops: [Stop]) -> [RouteSection] {
        guard stops.count >= 2 else { return [] }
        return (0..<(stops.count - 1)).map { index in
            RouteSection(from: stops[index].name, to: stops[index + 1].name,
                         fromN02StationCode: stops[index].n02StationCode,
                         toN02StationCode: stops[index + 1].n02StationCode,
                         lineNames: ["Rail"], operatorNames: ["Operator"])
        }
    }

    private func seg(_ index: Int, coords: [Coordinate],
                     route: RideRouteResolution.PhysicalRouteSelection? = nil,
                     temporal: RouteGraph.TemporalKind = .current,
                     history: [String] = []) -> RideRouteResolution.Segment {
        .init(segmentIndex: index, partIndex: 0, from: nil, to: nil, coordinates: coords,
              sourceCoordinates: coords, country: "jp", historyIDs: history,
              validFrom: nil, validTo: nil, temporalKind: temporal, physicalRoute: route)
    }

    private func makeResult(disposition: RideRouteResolution.Result.Disposition = .geometry,
                            segments: [RideRouteResolution.Segment],
                            gaps: [RideRouteResolution.PhysicalGap] = [],
                            expected: [RouteSection],
                            keys: [Int: [String]]) -> RideRouteResolution.Result {
        .init(disposition: disposition, segments: segments, physicalGaps: gaps,
              expectedSections: expected, requiresPrecomputedRejection: false,
              sourcePhysicalPathKeys: keys)
    }

    private func phys(_ from: String, _ to: String,
                      _ intervals: [StationIntervalResolver.DirectedInterval],
                      lines: [ResolvedRailLine] = []) -> RideRouteResolution.PhysicalRouteSelection {
        .init(fromStationCode: from, toStationCode: to, intervals: intervals,
              lines: lines, provenance: .explicit)
    }

    private func iv(_ line: String, _ code: String, _ direction: Int) -> StationIntervalResolver.DirectedInterval {
        .init(lineID: line, code: code, direction: direction)
    }

    private func railLine(_ id: String, _ name: String) -> ResolvedRailLine {
        ResolvedRailLine(lineID: id, name: name, operatorName: "Operator", km: 1)
    }

    private func railFeature(_ coordinates: [Coordinate]) -> RouteGraph.SectionFeature {
        .init(properties: .init(lineName: "Rail", operator: "Operator", institutionTypeCode: "1"),
              lines: [coordinates])
    }

    private func stationFeature(_ coordinate: Coordinate, code: String) -> Stations.Feature {
        .init(properties: ["n02_station_code": .string(code), "station_name": .string(code),
                           "line_name": .string("Rail"), "operator": .string("Operator"),
                           "institution_type_code": .string("1")],
              geometry: .init(type: "Point",
                              coordinates: .array([.number(coordinate.lon), .number(coordinate.lat)])))
    }
}

// MARK: - Stub pack tables

private struct PlatformKey: Hashable {
    let station: Int32
    let slot: Int32
    let line: Int32

    func value(in tables: StubTables) -> Int32 { tables.offsets[self] ?? -1 }
}

private final class StubTables: CompiledTripPackTables {
    var chains: [String: [SectionChainPiece]] = [:]
    var lengths: [Int32: Int32] = [:]
    var bounds: [Int32: (minX: Double, minY: Double, maxX: Double, maxY: Double)] = [:]
    var offsets: [PlatformKey: Int32] = [:]
    var ords: [String: Int32] = [:]
    var fallbacks: [Int32: (x: Double, y: Double)] = [:]
    var lineInts: [String: Int32] = [:]
    var era: Int32?

    func sectionChain(intervalCode: String) -> [SectionChainPiece] { chains[intervalCode] ?? [] }
    func sectionLengthCm(slot: Int32) -> Int32 { lengths[slot] ?? 0 }
    func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        bounds[slot] ?? (1, 1, 0, 0)
    }
    func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32? {
        offsets[PlatformKey(station: stationOrd, slot: slot, line: line)]
    }
    func stationOrd(region: String, n02Code: String) -> Int32? { ords["\(region)|\(n02Code)"] }
    func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)? {
        fallbacks[ord]
    }
    func n02LineInt(lineID: String) -> Int32 { lineInts[lineID] ?? -1 }
    func eraSlot(historyIDs: [String]) -> Int32? { era }
}

/// Permissive assign-on-demand tables for the census: every code resolves,
/// offsets are a deterministic hash inside the (large) slot length.
private final class CensusTables: CompiledTripPackTables {
    private var ordByCode: [String: Int32] = [:]
    private var slotByCode: [String: Int32] = [:]
    private var lineByID: [String: Int32] = [:]
    private(set) var stationOrdLookups = 0

    func sectionChain(intervalCode: String) -> [SectionChainPiece] {
        let slot: Int32
        if let value = slotByCode[intervalCode] {
            slot = value
        } else {
            slot = Int32(slotByCode.count + 1)
            slotByCode[intervalCode] = slot
        }
        // Single-piece chain whose cm are exactly this stub's platform
        // offsets for the code's sorted endpoints, so the adapter's
        // end-platform validation passes in either travel direction.
        guard let at = intervalCode.lastIndex(of: "@") else { return [] }
        let lineID = String(intervalCode[..<at])
        let codes = String(intervalCode[intervalCode.index(after: at)...])
            .split(separator: ":")
            .map { $0.split(separator: "~").first.map(String.init) ?? String($0) }
        guard codes.count == 2,
              let ordA = stationOrd(region: "jp", n02Code: codes[0]),
              let ordB = stationOrd(region: "jp", n02Code: codes[1])
        else { return [] }
        let line = n02LineInt(lineID: lineID)
        return [SectionChainPiece(slot: slot, line: line,
                                  startCm: platformOffset(stationOrd: ordA, slot: slot, line: line) ?? 0,
                                  endCm: platformOffset(stationOrd: ordB, slot: slot, line: line) ?? 0)]
    }
    func sectionLengthCm(slot: Int32) -> Int32 { 1_000_000 }
    func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        (Double(slot), 0, Double(slot) + 1, 1)
    }
    func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32? {
        let meter = Int64(stationOrd) * 7919 + Int64(slot) * 104_729 + Int64(line) * 1_299_709
        return Int32(meter % 900_000)
    }
    func stationOrd(region: String, n02Code: String) -> Int32? {
        stationOrdLookups += 1
        let key = "\(region)|\(n02Code)"
        if let value = ordByCode[key] { return value }
        let value = Int32(ordByCode.count + 1)
        ordByCode[key] = value
        return value
    }
    func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)? {
        (Double(ord) * 1000, Double(ord) * 2000)
    }
    func n02LineInt(lineID: String) -> Int32 {
        if let value = lineByID[lineID] { return value }
        let value = Int32(lineByID.count + 1)
        lineByID[lineID] = value
        return value
    }
    func eraSlot(historyIDs: [String]) -> Int32? { nil }
}
