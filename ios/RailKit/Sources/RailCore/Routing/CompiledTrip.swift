import Foundation

/// Quantised-MapPoint arithmetic and layout constants shared by the compiled
/// trip records, mirroring the demo `TripPack` reader (`mp = q · 0.125`,
/// `TripPack.swift:33-34`) and its offline builder (`quant_mp8` in
/// `build_trip_alignment.py`, `q = round(mp · 8)` clamped to `Int32.max`).
public enum CompiledTripPack {
    /// Section ids at or above this are era (closed-line) sections.
    public static let eraMin: Int32 = 1_000_000
    /// Map points per quantised unit; a quantised coordinate is `q · mpPerUnit`.
    public static let mpPerUnit = 0.125
    /// `Int32.min` in a fallback `qx` means "no fallback point" (the demo's
    /// `NONE_FALLBACK_QX`); the paired `qy` is then 0, as the builder emits.
    public static let noFallbackQX: Int32 = Int32.min

    /// `round(mp / 0.125)`, clamped to `±Int32.max` exactly as the demo
    /// builder clamps, so the sentinel `Int32.min` can never be produced by
    /// quantising a real point. Ties round to even, matching Python's
    /// `round` in `quant_mp8`.
    public static func quantize(_ mp: Double) -> Int32 {
        let scaled = (mp / mpPerUnit).rounded(.toNearestOrEven)
        if scaled >= Double(Int32.max) { return Int32.max }
        if scaled <= -Double(Int32.max) { return -Int32.max }
        return Int32(scaled)
    }

    /// The map point a quantised coordinate stands for: `q · 0.125`.
    public static func mp(_ q: Int32) -> Double { Double(q) * mpPerUnit }

    /// Map points of a WGS84 coordinate, quantised. The demo builder converts
    /// lon/lat with the Web-Mercator formula into the `2^28`-point world;
    /// ``StrokeProjection/point(_:)`` is the same maths (equal to
    /// `MKMapPoint(coordinate)`), so quantised values agree bit-for-bit at
    /// the `1/8 mp` grid except for sub-ulp projection differences.
    public static func quantize(_ coordinate: Coordinate) -> (qx: Int32, qy: Int32) {
        let point = StrokeProjection.point(coordinate)
        return (quantize(point.x), quantize(point.y))
    }
}

/// Axis-aligned bounds in map points, the compiled form of the demo `Trip`
/// record's `minX/minY/maxX/maxY` floats. The empty sentinel is
/// `(1, 1, 0, 0)` (`maxX < minX`), as the builder emits for a trip with no
/// contributing bounds.
public struct CompiledBounds: Equatable, Sendable, Codable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
    }

    /// The empty bounds sentinel (`1, 1, 0, 0`).
    public static let empty = CompiledBounds(minX: 1, minY: 1, maxX: 0, maxY: 0)

    public var isEmpty: Bool { maxX < minX || maxY < minY }

    /// The smallest bounds covering both boxes; an empty box contributes
    /// nothing, mirroring the builder's `expand_bb` skip.
    public func union(_ other: CompiledBounds) -> CompiledBounds {
        guard !other.isEmpty else { return self }
        guard !isEmpty else { return other }
        return CompiledBounds(minX: min(minX, other.minX), minY: min(minY, other.minY),
                              maxX: max(maxX, other.maxX), maxY: max(maxY, other.maxY))
    }

    public func union(x: Double, y: Double) -> CompiledBounds {
        union(CompiledBounds(minX: x, minY: y, maxX: x, maxY: y))
    }
}

/// One compiled trip: the Swift value form of the demo `Trip` record plus its
/// four record tables (`TripPack.swift:75-107`). Field order and meaning
/// mirror the pack layouts; `legInRef`/`legOutRef` index this trip's own
/// `refs` array (the pack writer offsets them into the whole-table indices
/// the demo file stores).
public struct CompiledTrip: Equatable, Sendable, Codable {
    /// Sequential 1-based id over emitted trips, in input order.
    public var id: Int32
    /// 0 = solid, 1 = cross-day (the trip has a day break).
    public var kind: Int32
    /// sRGB colour as `0xRRGGBB`.
    public var rgb: UInt32
    /// Map-point bounds over section/era bounds, gap endpoints and stop
    /// fallbacks; ``CompiledBounds/empty`` when none contribute.
    public var bounds: CompiledBounds
    public var refs: [CompiledRef]
    public var stops: [CompiledStop]
    public var passes: [CompiledPass]
    public var gaps: [CompiledGap]
    /// The same directed walk that produced refs. Older records have geometry only.
    public var routeLegs: [PackTripLegOutcome]?

    public init(id: Int32, kind: Int32, rgb: UInt32, bounds: CompiledBounds,
                refs: [CompiledRef], stops: [CompiledStop], passes: [CompiledPass],
                gaps: [CompiledGap]) {
        self.id = id; self.kind = kind; self.rgb = rgb; self.bounds = bounds
        self.refs = refs; self.stops = stops; self.passes = passes; self.gaps = gaps
    }
}

/// The demo `Ref` record: one pack section traversed between two platform
/// offsets, in travel direction (a reversed traversal has
/// `startCm > endCm`).
public struct CompiledRef: Equatable, Sendable, Codable {
    /// Pack section slot; era sections are at or above
    /// ``CompiledTripPack/eraMin``.
    public var sec: Int32
    public var startCm: Int32
    public var endCm: Int32
    public var n02Line: Int32
    /// Station ordinals at the leg ends; `-1` inside a leg. Only the first
    /// ref of a leg carries `startStation` and only the last `endStation`.
    public var startStation: Int32
    public var endStation: Int32

    public init(sec: Int32, startCm: Int32, endCm: Int32, n02Line: Int32,
                startStation: Int32 = -1, endStation: Int32 = -1) {
        self.sec = sec; self.startCm = startCm; self.endCm = endCm
        self.n02Line = n02Line; self.startStation = startStation; self.endStation = endStation
    }
}

/// One piece of a pack interval's section chain (`TRPK` v2.1): a pack
/// section slot traversed between two centimetre offsets in the interval
/// code's sorted-endpoint (A→B) direction. A caller travelling B→A emits
/// the pieces reversed, swapping `startCm`/`endCm` within each piece.
/// JP intervals span several sub-interval pack sections (multi-piece
/// chains); TW/HK/MO chains are single-piece.
public struct SectionChainPiece: Equatable, Sendable {
    /// Pack section slot.
    public var slot: Int32
    /// Pack line int this piece was derived under.
    public var line: Int32
    /// Centimetre offsets along `slot` in stored (A→B) direction; a piece
    /// traversed against the slot's canonical orientation has
    /// `startCm > endCm`.
    public var startCm: Int32
    public var endCm: Int32

    public init(slot: Int32, line: Int32, startCm: Int32, endCm: Int32) {
        self.slot = slot; self.line = line
        self.startCm = startCm; self.endCm = endCm
    }
}

/// The demo `Stop` record: one user (non-pass-through) stop of the trip.
public struct CompiledStop: Equatable, Sendable, Codable {
    /// Pack station ordinal.
    public var station: Int32
    /// 0 origin, 1 destination, 2 call, 3 dayBreak. Day-break takes
    /// precedence over the stop's own type, as in the demo builder.
    public var role: Int32
    /// Index into the trip's `refs`: last ref of the incoming leg / first
    /// ref of the outgoing leg; `-1` at the trip ends and at boundary
    /// splits.
    public var legInRef: Int32
    public var legOutRef: Int32
    /// Quantised fallback map point; `qx == Int32.min` (with `qy == 0`)
    /// when the pack has no fallback point for the station.
    public var fallbackQx: Int32
    public var fallbackQy: Int32

    public init(station: Int32, role: Int32, legInRef: Int32, legOutRef: Int32,
                fallbackQx: Int32, fallbackQy: Int32) {
        self.station = station; self.role = role
        self.legInRef = legInRef; self.legOutRef = legOutRef
        self.fallbackQx = fallbackQx; self.fallbackQy = fallbackQy
    }
}

/// The demo `Pass` record: one pass-through station inside a leg.
public struct CompiledPass: Equatable, Sendable, Codable {
    /// Pack station ordinal.
    public var station: Int32
    /// Pack section slot the station's platform sits on, or `-1` when no
    /// platform on the leg matches (`cm` is then 0 and `n02Line` -1).
    public var sec: Int32
    public var cm: Int32
    public var n02Line: Int32
    public var fallbackQx: Int32
    public var fallbackQy: Int32

    public init(station: Int32, sec: Int32, cm: Int32, n02Line: Int32,
                fallbackQx: Int32, fallbackQy: Int32) {
        self.station = station; self.sec = sec; self.cm = cm
        self.n02Line = n02Line; self.fallbackQx = fallbackQx; self.fallbackQy = fallbackQy
    }
}

/// The demo `Gap` record: a straight quantised chord between the first and
/// last drawn points of an uncertified section (or, when the section drew
/// nothing, its leg-endpoint fallback points).
public struct CompiledGap: Equatable, Sendable, Codable {
    public var ax: Int32
    public var ay: Int32
    public var bx: Int32
    public var by: Int32

    public init(ax: Int32, ay: Int32, bx: Int32, by: Int32) {
        self.ax = ax; self.ay = ay; self.bx = bx; self.by = by
    }
}
