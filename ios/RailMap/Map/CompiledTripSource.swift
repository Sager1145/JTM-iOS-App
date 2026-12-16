import Foundation
import RailCore
import TransitCore

// CompiledTripSource.swift — the app-side `TripDataSource` bridge (plan step 4 seam).
//
// Serves JTM's onboard-compiled trips (`RailCore.CompiledTrip`) through the
// demo `TripScene`'s data source: the trip-scoped tables are converted to
// `TripPack` records into owned buffers that mirror the `.trippack` file
// layout. The original pack owns all shared geometry.
//
// Conversion mirrors the file format exactly, because `TripScene` indexes
// the whole tables, not slices alone:
// - Trips keep input order; `refsStart`/`gapsStart`/`stopsStart`/
//   `passesStart` are cumulative offsets into the flattened tables, counts
//   are the compiled arrays' counts, `kind`/`rgb`/`bounds` map to
//   `kind`/`r`,`g`,`b`/`minX..maxY` (the `(1, 1, 0, 0)` empty-bounds
//   sentinel round-trips through the Float fields).
// - `Stop.legInRef`/`legOutRef` are trip-local in `CompiledTrip` (the pack
//   writer offsets them into whole-table indices); here each non-negative
//   index gains the trip's refs offset, and an index outside the trip's
//   own refs becomes -1 — the file's "none", which `TripScene`'s endpoint
//   lookup already treats as absent. -1 stays -1.
// - Conversion is total: counts and starts clamp into the record field
//   widths (`UInt16`/`UInt32`) instead of trapping, and `kind` clamps into
//   `UInt8`. `TripScene` only ever tests `kind == 0`, so clamping cannot
//   invent a cross-day trip. The per-trip accessors follow the file
//   reader's shapes but, unlike the reader (which validates ranges at
//   load and then slices unchecked), return an empty slice for any range
//   outside the synthesised table — the same empty result `TripPack`
//   gives for out-of-range stations/sections — rather than trapping.
//
// Incremental construction: the bulk `init(compiledTrips:tables:)` and
// `append(_:)` share one conversion path (`convertAppend`), so appending
// trips one by one produces exactly the buffers the bulk init produces
// for the same sequence (same cumulative offsets, same `globalRef`
// results). `append` grows each buffer by reallocation at ≥2× its
// previous capacity (amortised O(1) per record) and copy-moves the
// initialised prefix; capacities are tracked separately from the exposed
// counts. The host builds one source per compiled-set version with
// `append` and then reuses it read-only across pan/zoom rebuilds,
// instead of reconverting every trip on every rebuild.
//
// The wrapped pack is retained for the source's lifetime. The class is
// `@unchecked Sendable` (like `TripPack` itself) under a strict mutation
// discipline, documented here because the buffers are pointers:
// `append` must be serialised by the caller (the host's single compile
// loop is the only mutator), no reader may run concurrently with an
// `append`, and `UnsafeBufferPointer`s handed out by `trips`/`refs` and
// the per-trip accessors must not be retained across an `append` — a
// reallocation may move the base. `TripScene` honours this: it snapshots
// the buffers inside one synchronous `buildMesh` call, which the host
// runs only after appending is finished (or on a cached source it never
// appends to again).

final class CompiledTripSource: TripDataSource, @unchecked Sendable {
    let tables: TripPack

    /// One owned table: allocation base, exposed (initialised) count and
    /// allocated capacity, tracked separately so `append` can grow by
    /// reallocation without changing the exposed counts.
    private struct BufferStorage<T> {
        var base: UnsafeMutablePointer<T>?
        var count = 0
        var capacity = 0
    }

    private var tripStorage = BufferStorage<TripPack.Trip>()
    private var refStorage = BufferStorage<TripPack.Ref>()
    private var stopStorage = BufferStorage<TripPack.Stop>()
    private var passStorage = BufferStorage<TripPack.Pass>()
    private var gapStorage = BufferStorage<TripPack.Gap>()

    /// Empty source over `tables`, to be filled with `append(_:)` — one
    /// conversion per trip, in append order.
    init(tables: TripPack) {
        self.tables = tables
    }

    init(compiledTrips: [RailCore.CompiledTrip], tables: TripPack) {
        self.tables = tables
        var trips = BufferStorage<TripPack.Trip>()
        var refs = BufferStorage<TripPack.Ref>()
        var stops = BufferStorage<TripPack.Stop>()
        var passes = BufferStorage<TripPack.Pass>()
        var gaps = BufferStorage<TripPack.Gap>()
        // Reserve the exact totals up front so the bulk path allocates
        // once per table; the appends below then never reallocate.
        Self.ensureCapacity(&trips, needed: compiledTrips.count)
        Self.ensureCapacity(&refs, needed: compiledTrips.reduce(0) { $0 + $1.refs.count })
        Self.ensureCapacity(&stops, needed: compiledTrips.reduce(0) { $0 + $1.stops.count })
        Self.ensureCapacity(&passes, needed: compiledTrips.reduce(0) { $0 + $1.passes.count })
        Self.ensureCapacity(&gaps, needed: compiledTrips.reduce(0) { $0 + $1.gaps.count })
        for ct in compiledTrips {
            Self.convertAppend(ct, trips: &trips, refs: &refs, stops: &stops,
                               passes: &passes, gaps: &gaps)
        }
        tripStorage = trips
        refStorage = refs
        stopStorage = stops
        passStorage = passes
        gapStorage = gaps
    }

    deinit {
        Self.free(tripStorage)
        Self.free(refStorage)
        Self.free(stopStorage)
        Self.free(passStorage)
        Self.free(gapStorage)
    }

    /// Converts and appends one compiled trip at the current table ends.
    /// The caller owns the trip's sequential `id` (the host renumbers
    /// emitted trips 1…N in input order before appending, exactly as the
    /// bulk path's callers did). Serialise all calls from one thread and
    /// do not retain buffers handed out before the call (see the header
    /// discipline): a growth reallocation may move a table's base.
    func append(_ ct: RailCore.CompiledTrip) {
        Self.convertAppend(ct, trips: &tripStorage, refs: &refStorage,
                           stops: &stopStorage, passes: &passStorage, gaps: &gapStorage)
    }

    // MARK: - Trip-scoped tables (synthesised above)

    var trips: UnsafeBufferPointer<TripPack.Trip> { Self.buffer(from: tripStorage) }
    /// Whole converted refs table; converted stops index it globally.
    var refs: UnsafeBufferPointer<TripPack.Ref> { Self.buffer(from: refStorage) }

    func refs(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Ref> {
        Self.slice(Self.buffer(from: refStorage), start: Int(t.refsStart), count: Int(t.refsCount))
    }

    func stops(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Stop> {
        Self.slice(Self.buffer(from: stopStorage), start: Int(t.stopsStart), count: Int(t.stopsCount))
    }

    func passes(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Pass> {
        Self.slice(Self.buffer(from: passStorage), start: Int(t.passesStart), count: Int(t.passesCount))
    }

    func gaps(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Gap> {
        Self.slice(Self.buffer(from: gapStorage), start: Int(t.gapsStart), count: Int(t.gapsCount))
    }

    // MARK: - Conversion helpers

    /// The one conversion path shared by the bulk init and `append(_:)`:
    /// appends `ct`'s refs/stops/passes/gaps at the current table ends
    /// (offsets are the counts before appending), then the trip record.
    /// Keeping a single path is what makes incremental and bulk sources
    /// element-identical for the same trip sequence.
    private static func convertAppend(
        _ ct: RailCore.CompiledTrip,
        trips: inout BufferStorage<TripPack.Trip>,
        refs: inout BufferStorage<TripPack.Ref>,
        stops: inout BufferStorage<TripPack.Stop>,
        passes: inout BufferStorage<TripPack.Pass>,
        gaps: inout BufferStorage<TripPack.Gap>
    ) {
        let refsStart = refs.count
        let gapsStart = gaps.count
        let stopsStart = stops.count
        let passesStart = passes.count
        for r in ct.refs {
            appendElement(&refs, TripPack.Ref(sec: r.sec, startCm: r.startCm, endCm: r.endCm,
                                              n02Line: r.n02Line, startStation: r.startStation,
                                              endStation: r.endStation))
        }
        for s in ct.stops {
            appendElement(&stops, TripPack.Stop(
                station: s.station, role: s.role,
                legInRef: Self.globalRef(s.legInRef, tripLocalCount: ct.refs.count, offset: refsStart),
                legOutRef: Self.globalRef(s.legOutRef, tripLocalCount: ct.refs.count, offset: refsStart),
                fallbackQx: s.fallbackQx, fallbackQy: s.fallbackQy))
        }
        for p in ct.passes {
            appendElement(&passes, TripPack.Pass(station: p.station, sec: p.sec, cm: p.cm,
                                                 n02Line: p.n02Line, fallbackQx: p.fallbackQx,
                                                 fallbackQy: p.fallbackQy))
        }
        for g in ct.gaps {
            appendElement(&gaps, TripPack.Gap(ax: g.ax, ay: g.ay, bx: g.bx, by: g.by))
        }
        appendElement(&trips, TripPack.Trip(
            tripId: ct.id, kind: UInt8(clamping: ct.kind),
            r: UInt8((ct.rgb >> 16) & 0xFF), g: UInt8((ct.rgb >> 8) & 0xFF), b: UInt8(ct.rgb & 0xFF),
            minX: Float(ct.bounds.minX), minY: Float(ct.bounds.minY),
            maxX: Float(ct.bounds.maxX), maxY: Float(ct.bounds.maxY),
            refsStart: UInt32(clamping: refsStart), refsCount: UInt16(clamping: ct.refs.count),
            gapsCount: UInt16(clamping: ct.gaps.count), gapsStart: UInt32(clamping: gapsStart),
            stopsStart: UInt32(clamping: stopsStart), stopsCount: UInt16(clamping: ct.stops.count),
            passesCount: UInt16(clamping: ct.passes.count), passesStart: UInt32(clamping: passesStart)))
    }

    /// Trip-local ref index → whole-table index: in-trip indices gain the
    /// trip's refs offset; -1 (and anything outside the trip's own refs)
    /// becomes the file's -1 "none".
    private static func globalRef(_ local: Int32, tripLocalCount: Int, offset: Int) -> Int32 {
        guard local >= 0, Int(local) < tripLocalCount else { return -1 }
        return Int32(clamping: offset + Int(local))
    }

    /// TripPack-shaped slice with the range checked: any start/count that
    /// is not wholly inside `buffer` (empty counts included) is the empty
    /// buffer, never a trap.
    private static func slice<T>(_ buffer: UnsafeBufferPointer<T>, start: Int, count: Int) -> UnsafeBufferPointer<T> {
        guard start >= 0, start <= buffer.count, count > 0, count <= buffer.count - start else {
            return UnsafeBufferPointer(start: nil, count: 0)
        }
        return UnsafeBufferPointer(rebasing: buffer[start..<(start + count)])
    }

    /// The exposed buffer for a storage: the file reader's stable-pointer
    /// shape over the initialised prefix. Empty tables keep the reader's
    /// nil-base empty buffer. The pointer is only valid until the next
    /// mutating `append` (see the header discipline).
    private static func buffer<T>(from storage: BufferStorage<T>) -> UnsafeBufferPointer<T> {
        guard let base = storage.base, storage.count > 0 else {
            return UnsafeBufferPointer(start: nil, count: 0)
        }
        return UnsafeBufferPointer(start: UnsafePointer(base), count: storage.count)
    }

    /// Grows `storage` so it can hold `needed` elements, by reallocation
    /// at ≥2× the previous capacity (or exactly `needed` from empty, then
    /// doubling from there), copy-moving the initialised prefix.
    private static func ensureCapacity<T>(_ storage: inout BufferStorage<T>, needed: Int) {
        guard needed > storage.capacity else { return }
        var newCapacity = storage.capacity > 0 ? storage.capacity * 2 : needed
        while newCapacity < needed { newCapacity *= 2 }
        let base = UnsafeMutablePointer<T>.allocate(capacity: newCapacity)
        if let old = storage.base, storage.count > 0 {
            base.initialize(from: old, count: storage.count)
            old.deinitialize(count: storage.count)
            old.deallocate()
        } else {
            storage.base?.deallocate()
        }
        storage.base = base
        storage.capacity = newCapacity
    }

    private static func appendElement<T>(_ storage: inout BufferStorage<T>, _ value: T) {
        ensureCapacity(&storage, needed: storage.count + 1)
        storage.base!.advanced(by: storage.count).initialize(to: value)
        storage.count += 1
    }

    private static func free<T>(_ storage: BufferStorage<T>) {
        guard let base = storage.base else { return }
        if storage.count > 0 { base.deinitialize(count: storage.count) }
        base.deallocate()
    }
}
