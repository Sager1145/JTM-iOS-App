import Foundation
import RailCore
import Testing
import TransitCore
@testable import RailMap

/// `CompiledTripSource` (the app-side `TripDataSource` bridge): conversion of
/// `RailCore.CompiledTrip` records to `TripPack` records, cumulative `*Start`
/// offsets, trip-local → whole-table `legInRef`/`legOutRef` offsetting with
/// -1 preserved and out-of-range indices collapsed to -1, kind/RGB/bounds
/// mapping, empty-slice totality for out-of-range ranges, and delegation of
/// every shared-table accessor to the wrapped demo `TripPack`.
///
/// The wrapped pack is a tiny synthetic `TRPK` built byte-for-byte in memory
/// (adapted from `transit-style-test-app`'s `TripPackTests` synthetic pack:
/// one 3-vertex section in slot 1, one station record, a z15 chain with two
/// pieces, one era section), so delegation can be checked against concrete
/// expected values, not only against the pack itself.
struct CompiledTripSourceTests {
    // MARK: - Fixtures

    /// Five trips in order: A (refs+passes+a gap, one out-of-range stop ref,
    /// one negative-other-than--1 stop ref, one boundary ==count stop ref),
    /// B (cross-day, era ref, two gaps, empty bounds sentinel), C (fully
    /// empty, sentinel bounds), D (negative kind, rgb high bits masked off,
    /// a -2 stop ref), E (kind 300, no refs but one stop, fractional bounds).
    private func fixtures() -> [CompiledTrip] {
        [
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
    }

    private func makeSource() throws -> (source: CompiledTripSource, pack: TripPack, trips: [CompiledTrip]) {
        let pack = try syntheticTables()
        let trips = fixtures()
        return (CompiledTripSource(compiledTrips: trips, tables: pack), pack, trips)
    }

    // MARK: - Field-by-field record equality

    private func expectEqual(_ got: TripPack.Ref, _ want: CompiledRef) {
        #expect(got.sec == want.sec)
        #expect(got.startCm == want.startCm)
        #expect(got.endCm == want.endCm)
        #expect(got.n02Line == want.n02Line)
        #expect(got.startStation == want.startStation)
        #expect(got.endStation == want.endStation)
    }

    private func expectEqual(_ got: TripPack.Stop, _ want: CompiledStop,
                             legInRef: Int32, legOutRef: Int32) {
        #expect(got.station == want.station)
        #expect(got.role == want.role)
        #expect(got.legInRef == legInRef)
        #expect(got.legOutRef == legOutRef)
        #expect(got.fallbackQx == want.fallbackQx)
        #expect(got.fallbackQy == want.fallbackQy)
    }

    private func expectEqual(_ got: TripPack.Pass, _ want: CompiledPass) {
        #expect(got.station == want.station)
        #expect(got.sec == want.sec)
        #expect(got.cm == want.cm)
        #expect(got.n02Line == want.n02Line)
        #expect(got.fallbackQx == want.fallbackQx)
        #expect(got.fallbackQy == want.fallbackQy)
    }

    private func expectEqual(_ got: TripPack.Gap, _ want: CompiledGap) {
        #expect(got.ax == want.ax)
        #expect(got.ay == want.ay)
        #expect(got.bx == want.bx)
        #expect(got.by == want.by)
    }

    // MARK: - Trip records: count, order, cumulative starts, kind/rgb/bounds

    @Test("Trip records keep input order with cumulative starts and counts")
    func tripRecords() throws {
        let (source, _, _) = try makeSource()
        #expect(source.trips.count == 5)
        #expect(source.trips.map(\.tripId) == [7, 8, 9, 10, 11])
        // (refsStart, refsCount, gapsStart, gapsCount, stopsStart, stopsCount, passesStart, passesCount)
        let expected: [(UInt32, UInt16, UInt32, UInt16, UInt32, UInt16, UInt32, UInt16)] = [
            (0, 3, 0, 1, 0, 4, 0, 2),   // A
            (3, 1, 1, 2, 4, 2, 2, 0),   // B
            (4, 0, 3, 0, 6, 0, 2, 0),   // C (empty: starts are the running totals)
            (4, 1, 3, 0, 6, 1, 2, 1),   // D
            (5, 0, 3, 0, 7, 1, 3, 0),   // E
        ]
        for (record, want) in zip(source.trips, expected) {
            #expect(record.refsStart == want.0 && record.refsCount == want.1)
            #expect(record.gapsStart == want.2 && record.gapsCount == want.3)
            #expect(record.stopsStart == want.4 && record.stopsCount == want.5)
            #expect(record.passesStart == want.6 && record.passesCount == want.7)
        }
        // Whole-table totals are the flattened sums.
        #expect(source.refs.count == 5)
    }

    @Test("Kind clamps to UInt8 and rgb unpacks/masks to r,g,b bytes")
    func kindAndRGB() throws {
        let (source, _, _) = try makeSource()
        let trips = Array(source.trips)
        #expect(trips.map(\.kind) == [0, 1, 0, 0, 255])  // -5 -> 0, 300 -> 255
        #expect([trips[0].r, trips[0].g, trips[0].b] == [0xE6, 0x00, 0x12])
        #expect([trips[1].r, trips[1].g, trips[1].b] == [0x00, 0xFF, 0x80])
        // High bits above 0xRRGGBB are masked off, not shifted through.
        #expect([trips[3].r, trips[3].g, trips[3].b] == [0xAB, 0xCD, 0xEF])
        #expect([trips[4].r, trips[4].g, trips[4].b] == [0, 0, 0])
    }

    @Test("Bounds map Double to Float including the (1,1,0,0) empty sentinel")
    func boundsMapping() throws {
        let (source, _, _) = try makeSource()
        let trips = Array(source.trips)
        #expect(trips[0].minX == 800 && trips[0].minY == 1600 && trips[0].maxX == 1000 && trips[0].maxY == 1600)
        // B and the empty trip C round-trip the sentinel unchanged.
        for index in [1, 2] {
            #expect(trips[index].minX == 1 && trips[index].minY == 1 && trips[index].maxX == 0 && trips[index].maxY == 0)
        }
        #expect(trips[3].minX == 0 && trips[3].minY == 0 && trips[3].maxX == 10 && trips[3].maxY == 20)
        #expect(trips[4].minX == -10.5 && trips[4].minY == 20.25 && trips[4].maxX == 30.75 && trips[4].maxY == 40.5)
    }

    // MARK: - Per-trip slices

    @Test("refs(of:) slices equal the input refs field-by-field, in whole-table order")
    func refsSlices() throws {
        let (source, _, trips) = try makeSource()
        for (record, input) in zip(source.trips, trips) {
            let slice = source.refs(of: record)
            #expect(slice.count == input.refs.count)
            for (got, want) in zip(slice, input.refs) { expectEqual(got, want) }
            // The slice is the trip's window of the whole converted table.
            for offset in 0..<slice.count {
                #expect(slice[offset].sec == source.refs[Int(record.refsStart) + offset].sec)
            }
        }
        // Whole table = flattened inputs in trip order.
        let flat = trips.flatMap(\.refs)
        #expect(source.refs.count == flat.count)
        for (got, want) in zip(source.refs, flat) { expectEqual(got, want) }
    }

    @Test("stops(of:) slices offset leg refs; -1 preserved, out-of-range becomes -1")
    func stopsSlicesAndLegOffsetting() throws {
        let (source, _, trips) = try makeSource()
        // Expected (station, legInRef, legOutRef) after conversion, per trip:
        // A (offset 0, 3 refs): -1 stays, 99 and ==count (3) and -7 all become -1.
        // B (offset 3, 1 ref): local 0 -> global 3. D (offset 4): local 0 -> 4, -2 -> -1.
        // E (0 refs): local 0 is out of range -> -1.
        let expectedLegs: [[(Int32, Int32)]] = [
            [(-1, 0), (1, 2), (2, -1), (-1, -1)],
            [(-1, 3), (3, -1)],
            [],
            [(4, -1)],
            [(-1, -1)],
        ]
        for (tripIndex, (record, input)) in zip(source.trips, trips).enumerated() {
            let slice = source.stops(of: record)
            #expect(slice.count == input.stops.count)
            for (stopIndex, (got, want)) in zip(slice, input.stops).enumerated() {
                let legs = expectedLegs[tripIndex][stopIndex]
                expectEqual(got, want, legInRef: legs.0, legOutRef: legs.1)
            }
        }
        // Converted global leg indices address the intended whole-table ref:
        // A stop 1 in=1/out=2 address A's 2nd/3rd refs; B stop 0 out=3 is B's
        // only ref; D stop 0 in=4 is D's only ref.
        let aStops = source.stops(of: source.trips[0])
        expectEqual(source.refs[Int(aStops[1].legInRef)], trips[0].refs[1])
        expectEqual(source.refs[Int(aStops[1].legOutRef)], trips[0].refs[2])
        let bStops = source.stops(of: source.trips[1])
        expectEqual(source.refs[Int(bStops[0].legOutRef)], trips[1].refs[0])
        let dStops = source.stops(of: source.trips[3])
        expectEqual(source.refs[Int(dStops[0].legInRef)], trips[3].refs[0])
        // And a -1 leg index is the file's "none" (never a valid table index here).
        #expect(aStops[0].legInRef == -1 && bStops[1].legOutRef == -1)
    }

    @Test("passes(of:) and gaps(of:) slices equal the input records field-by-field")
    func passesAndGapsSlices() throws {
        let (source, _, trips) = try makeSource()
        for (record, input) in zip(source.trips, trips) {
            let passes = source.passes(of: record)
            #expect(passes.count == input.passes.count)
            for (got, want) in zip(passes, input.passes) { expectEqual(got, want) }
            let gaps = source.gaps(of: record)
            #expect(gaps.count == input.gaps.count)
            for (got, want) in zip(gaps, input.gaps) { expectEqual(got, want) }
        }
    }

    @Test("Empty trip slices are empty; out-of-range ranges return empty, never trap")
    func emptyAndOutOfRangeSlices() throws {
        let (source, _, _) = try makeSource()
        let empty = source.trips[2]
        #expect(source.refs(of: empty).isEmpty)
        #expect(source.stops(of: empty).isEmpty)
        #expect(source.passes(of: empty).isEmpty)
        #expect(source.gaps(of: empty).isEmpty)

        // A hand-built record pointing outside the synthesised tables:
        // start beyond the end, count overrunning the end, and count 0 at a
        // valid start must all yield the empty slice.
        let bogus = TripPack.Trip(
            tripId: 99, kind: 0, r: 0, g: 0, b: 0,
            minX: 0, minY: 0, maxX: 0, maxY: 0,
            refsStart: 999, refsCount: 5, gapsCount: 0, gapsStart: 0,
            stopsStart: 999, stopsCount: 2, passesCount: 9, passesStart: 0)
        #expect(source.refs(of: bogus).isEmpty)
        #expect(source.stops(of: bogus).isEmpty)
        #expect(source.passes(of: bogus).isEmpty)   // start 0, count 9 > 3 passes
        #expect(source.gaps(of: bogus).isEmpty)     // count 0

        let overrun = TripPack.Trip(
            tripId: 100, kind: 0, r: 0, g: 0, b: 0,
            minX: 0, minY: 0, maxX: 0, maxY: 0,
            refsStart: 4, refsCount: 2, gapsCount: 4, gapsStart: 2,
            stopsStart: 7, stopsCount: 2, passesCount: 1, passesStart: 3)
        #expect(source.refs(of: overrun).isEmpty)   // 4+2 > 5 refs
        #expect(source.gaps(of: overrun).isEmpty)   // 2+4 > 3 gaps
        #expect(source.stops(of: overrun).isEmpty)  // 7+2 > 8 stops
        #expect(source.passes(of: overrun).isEmpty) // 3+1 > 3 passes
    }

    @Test("Sentinel bounds round-trip through tripBounds; real bounds widen like the pack")
    func tripBoundsSentinel() throws {
        let (source, pack, _) = try makeSource()
        // Empty sentinel collapses to the pack box's empty rect.
        #expect(source.tables.tripBounds(source.trips[1]) == Rect2(minX: 1, minY: 1, maxX: 0, maxY: 0))
        #expect(source.tables.tripBounds(source.trips[2]) == Rect2(minX: 1, minY: 1, maxX: 0, maxY: 0))
        // Non-empty bounds widen by 32mp exactly as TripPack.box does.
        #expect(source.tables.tripBounds(source.trips[0]) == Rect2(minX: 768, minY: 1568, maxX: 1032, maxY: 1632))
        #expect(source.tables === pack)
    }

    @Test("Compiled trips use the original pack for geometry")
    func sharedTables() throws {
        let (source, pack, _) = try makeSource()
        #expect(source.tables === pack)
        let tables = source.tables

        // Sections.
        #expect(tables.hasSection(1) && !tables.hasSection(0) && !tables.hasSection(2) && !tables.hasSection(-1))
        #expect(tables.sectionBounds(1) == Rect2(minX: 768, minY: 1568, maxX: 1032, maxY: 1632))
        #expect(tables.sectionBounds(0) == Rect2(minX: 1, minY: 1, maxX: 0, maxY: 0))
        #expect(tables.alignedPoint(sec: 1, cm: 500) == Vec2(850, 1600))
        #expect(tables.alignedPoint(sec: 1, cm: 99_999) == Vec2(1000, 1600))
        #expect(tables.alignedPoint(sec: 0, cm: 0) == .zero)
        #expect(tables.alignedSubPolyline(sec: 1, loCm: 0, hiCm: 2000, reversed: false, lod: 0)
                == [Vec2(800, 1600), Vec2(1000, 1600)])
        #expect(tables.alignedSubPolyline(sec: 1, loCm: 0, hiCm: 2000, reversed: true, lod: 4)
                == [Vec2(1000, 1600), Vec2(900, 1600), Vec2(800, 1600)])

        // Chains and drawn lines.
        let pieces = try #require(tables.chainPieces(tileZoom: 15, sec: 1))
        #expect(pieces.map(\.levelLinkOrd) == [11, 12])
        #expect(pieces[0].uStart == 0 && pieces[0].uEnd == 1 && pieces[1].uStart == 1)
        #expect(tables.chainPieces(tileZoom: 14, sec: 1) == nil)
        #expect(tables.chainPieces(tileZoom: 15, sec: 0) == nil)
        #expect(pieces.map(\.levelLinkOrd) == (pack.chainPieces(tileZoom: 15, sec: 1)?.map(\.levelLinkOrd) ?? []))
        #expect(tables.resolveDrawnLine(sigIdx: 0, n02LineId: 42) == 5)
        #expect(tables.resolveDrawnLine(sigIdx: 0, n02LineId: 43) == 3)  // signature default line

        // Stations.
        let records = tables.stationRecords(0)
        #expect(records.count == 1)
        #expect(records[0].stationOrd == 7)
        #expect(tables.stationRecords(1).isEmpty && tables.stationRecords(99).isEmpty)
        #expect(tables.stationRecordHasLine(records[0], lineIdx: 3))
        #expect(!tables.stationRecordHasLine(records[0], lineIdx: 4))
        #expect(tables.stationAnchor(0, preferredLineIdx: nil, styleZoom: 14) == Vec2(800, 1600))
        #expect(tables.stationAnchor(5, preferredLineIdx: nil, styleZoom: 14) == nil)

        // Era sections.
        #expect(tables.eraBounds(1_000_005) == Rect2(minX: -32, minY: -32, maxX: 132, maxY: 32))
        #expect(tables.eraBounds(1_000_006) == nil)
        #expect(tables.eraSubPolyline(sec: 1_000_005, loCm: 0, hiCm: 500, reversed: true, lod: 0)
                == [Vec2(100, 0), Vec2(0, 0)])
    }

    // MARK: - Synthetic TripPack (TRPK v1 table, written byte-for-byte)

    private struct Bytes {
        var d = Data()
        mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func i32(_ v: Int32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        mutating func f32(_ v: Float) { u32(v.bitPattern) }
        mutating func u8(_ v: UInt8) { d.append(v) }
        mutating func pad4() { while d.count % 4 != 0 { d.append(0) } }
    }

    /// One section (slot 1; slot 0 empty) of three vertices, one station with
    /// one record, one level (zoom 15) whose chain has two pieces, one era
    /// section, one trip with one ref, two stops, one pass and one gap.
    /// (The wrapped pack's own trip is inert here — only its shared tables
    /// are exercised, through the bridge's delegation.)
    private func syntheticTables() throws -> TripPack {
        var b = Bytes()
        for v: UInt32 in [2, 3, 1, 1, 1, 1, 1, 1, 2, 1, 1, 2, 1, 1, 2, 1, 1, 0] { b.u32(v) }
        // secMeta
        b.u32(0); b.u32(0); b.i32(0); b.f32(1); b.f32(1); b.f32(0); b.f32(0)
        b.u32(0); b.u32(3); b.i32(2000); b.f32(800); b.f32(1600); b.f32(1000); b.f32(1600)
        // verts (q = mp · 8) + tags
        for (x, c) in [(800, 0), (900, 1000), (1000, 2000)] { b.i32(Int32(x * 8)); b.i32(1600 * 8); b.i32(Int32(c)) }
        b.u8(0); b.u8(4); b.u8(0); b.pad4()
        // stations: offsets, recs, lines
        b.u32(0); b.u32(1)
        b.i32(7); b.f32(10); b.f32(18); b.i32(800 * 8); b.i32(1600 * 8); b.u32(0); b.u16(1); b.u16(0)
        b.u16(3); b.pad4()
        // sigs + lmap
        b.i32(3); b.u32(0); b.u32(1)
        b.i32(42); b.i32(5)
        // chains
        b.u32(0); b.u32(2)
        b.i32(0); b.i32(1000); b.u32(11); b.u16(0); b.u16(0); b.u16(65535); b.u16(0)
        b.i32(1000); b.i32(2000); b.u32(12); b.u16(0); b.u16(65535); b.u16(0); b.u16(0)
        // level 15: bitmap (section 1 present), rank prefix, chain indices
        b.u32(15); b.u32(1); b.u32(1); b.u32(0b10); b.u32(0); b.u32(0)
        // era section + verts + tags
        b.i32(1_000_005); b.u32(0); b.u32(2); b.i32(500); b.f32(0); b.f32(0); b.f32(100); b.f32(0)
        b.i32(0); b.i32(0); b.i32(0); b.i32(800); b.i32(0); b.i32(500)
        b.u8(0); b.u8(0); b.pad4()
        // trip
        b.i32(9); b.u8(1); b.u8(0xE6); b.u8(0x00); b.u8(0x12)
        b.f32(800); b.f32(1600); b.f32(1000); b.f32(1600)
        b.u32(0); b.u16(1); b.u16(1); b.u32(0); b.u32(0); b.u16(2); b.u16(1); b.u32(0)
        // ref, stops, pass, gap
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
