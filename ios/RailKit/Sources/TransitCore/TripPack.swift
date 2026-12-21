import Compression
import Foundation
import simd

// TripPack.swift — reader of `<dataset>.trippack` (`TRPK` v1/v2, written by tools/build_trip_alignment.py).
// One file replaces the runtime `rail-f6.db` + `trips.db` + `hist.db` + `hist_geom.bin` + `*.tripalign.bin`: the solved
// trips (refs, stops, passes, gaps), the z15 fallback polylines, the era (closed line) polylines, and per tile zoom the
// section → level link chains. Links and stations are joined to the `.railpack` by integer level ordinals
// (`ChainPiece.levelLinkOrd` = `PackTile.linkOrder`, `StRec.stationOrd` = `PackTile.stationOrder`): no strings.
//
// File: 16 B header `<4sIII` (magic "TRPK", version 1 | 2, compFlag 0 raw | 1 LZFSE, rawLen), then the payload. The payload
// is 4-byte aligned throughout; it is decoded once into one aligned allocation and every table below is a typed pointer
// into it (no per-record parsing, no copies). v2 appends the string-keyed compiler tables (interval codes, platforms,
// station codes, line ids, era history ids, station fallbacks) after the v1 tables; payload-header word 17 is the
// extension's byte length. v1 packs carry no extension (word 17 = 0) and still load: the v2-only accessors then
// return nil/-1, except `sectionLengthCm`, whose data is in the v1 tables. v2.1 additionally appends an
// interval-code -> section-chain sub-table (`ICH1` header) after the extension's string pool; readers accept a
// v2 extension without it as an empty chain (`intervalChain(forCode:)` returns `[]`).
// v2.2 additionally appends an old-curated-data sub-table (`ODT1` header, own string
// pool) after the v2.1 chains: limited-express patterns, through services, per-line
// direction ordCm rows, paired tracks, and station names/aliases (built by
// tools/pack_old_data.py). Readers accept a v2/v2.1 extension without it as empty
// everywhere (`oldDataPatterns()`/`throughServices()`/`pairedTracks()` return [],
// `lineDirection(lineInt:stationOrd:)` returns nil, `stationNames(ord:)` returns []),
// so pre-v2.2 packs are unchanged. A sub-table directly after the string pool (no
// `ICH1`) is also accepted.
//
// Datum seam (see DatumShift.swift): the packed coordinates are WGS84. The coordinate
// ACCESSORS (`alignedPoint`, `alignedSubPolyline`, `stationAnchor`, `sectionBounds`,
// `eraBounds`, `eraSubPolyline`, `tripBounds`, `stationFallbackMP`, `displayMapPoint`) return display-datum
// points when the host opted in (`appliesGCJ02Shift` at init, from its saved AppleMapDatum
// probe verdict) AND the filename region is a TW/HK/MO candidate; JP and opted-out packs
// return the packed values bit-for-bit. The static `mp(qx:qy:)` scale and the raw record
// buffers (`stationRecords`, `trips`/`refs`/`stops`/`passes`/`gaps`, with their quantised
// fallback/gap/bounds fields) intentionally stay raw packed values.

public enum TripPackError: Error, CustomStringConvertible {
    case unreadable(String), badHeader(String), corrupt(String)
    public var description: String {
        switch self {
        case .unreadable(let s): return "trip pack unreadable: \(s)"
        case .badHeader(let s): return "trip pack header: \(s)"
        case .corrupt(let s): return "trip pack corrupt: \(s)"
        }
    }
}

public final class TripPack: @unchecked Sendable {
    /// Section ids ≥ this are era sections (closed lines; geometry in `eraSecMeta` / `eraVerts`).
    public static let eraMin = 1_000_000
    /// Vertex LOD tags are 0 ..< lodCount; a vertex is kept at `lod` when `tag <= lod`.
    public static let lodCount = 5
    /// `Int32.min` in a fallback `qx` = no fallback point.
    public static let noFallback = Int32.min
    /// Quantised MapPoints: `mp = q · 0.125`.
    public static let mpPerUnit = 0.125

    // MARK: Record layouts (exact byte layouts of the payload sections)

    public struct SecMeta {                 // 28 B
        public var firstVert: UInt32, count: UInt32
        public var lenCm: Int32
        public var minX: Float, minY: Float, maxX: Float, maxY: Float
    }
    public struct Vert {                    // 12 B
        public var qx: Int32, qy: Int32, cumCm: Int32
    }
    public struct StRec {                   // 28 B
        public var stationOrd: Int32        // level station ordinal in the `.railpack`; -1 = no drawn record
        public var minZ: Float, maxZ: Float
        public var qx: Int32, qy: Int32
        public var linesStart: UInt32
        public var linesCount: UInt16, pad: UInt16
    }
    public struct SigDef {                  // 12 B
        public var defLine: Int32
        public var lmapStart: UInt32, lmapCount: UInt32
    }
    public struct LmapEntry {               // 8 B, sorted by n02LineId within a signature
        public var n02LineId: Int32, drawnLineIdx: Int32
    }
    public struct ChainPiece {              // 20 B
        public var loCm: Int32, hiCm: Int32
        public var levelLinkOrd: UInt32     // level link ordinal in the `.railpack`
        public var sigIdx: UInt16
        public var u0: UInt16, u1: UInt16   // link parameter ·65535
        public var pad: UInt16
        @inline(__always) public var uStart: Double { Double(u0) / 65535.0 }
        @inline(__always) public var uEnd: Double { Double(u1) / 65535.0 }
    }
    public struct EraSecMeta {              // 32 B, ascending secId
        public var secId: Int32
        public var firstVert: UInt32, count: UInt32
        public var lenCm: Int32
        public var minX: Float, minY: Float, maxX: Float, maxY: Float
    }
    public struct Trip {                    // 48 B
        public var tripId: Int32
        public var kind: UInt8              // 0 solid, 1 crossDay
        public var r: UInt8, g: UInt8, b: UInt8
        public var minX: Float, minY: Float, maxX: Float, maxY: Float
        public var refsStart: UInt32
        public var refsCount: UInt16, gapsCount: UInt16
        public var gapsStart: UInt32
        public var stopsStart: UInt32
        public var stopsCount: UInt16, passesCount: UInt16
        public var passesStart: UInt32

        // Public memberwise init: the synthesised one is module-internal, and
        // synthesised records (the app's compiled-trip bridge) live outside
        // TransitCore. No reader code constructs these records.
        public init(tripId: Int32, kind: UInt8, r: UInt8, g: UInt8, b: UInt8,
                    minX: Float, minY: Float, maxX: Float, maxY: Float,
                    refsStart: UInt32, refsCount: UInt16, gapsCount: UInt16, gapsStart: UInt32,
                    stopsStart: UInt32, stopsCount: UInt16, passesCount: UInt16, passesStart: UInt32) {
            self.tripId = tripId; self.kind = kind; self.r = r; self.g = g; self.b = b
            self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
            self.refsStart = refsStart; self.refsCount = refsCount; self.gapsCount = gapsCount
            self.gapsStart = gapsStart; self.stopsStart = stopsStart
            self.stopsCount = stopsCount; self.passesCount = passesCount; self.passesStart = passesStart
        }
    }
    public struct Ref {                     // 24 B
        public var sec: Int32, startCm: Int32, endCm: Int32
        public var n02Line: Int32
        public var startStation: Int32, endStation: Int32   // JTM station ids; -1 inside a leg

        public init(sec: Int32, startCm: Int32, endCm: Int32, n02Line: Int32,
                    startStation: Int32, endStation: Int32) {
            self.sec = sec; self.startCm = startCm; self.endCm = endCm; self.n02Line = n02Line
            self.startStation = startStation; self.endStation = endStation
        }
    }
    public struct Stop {                    // 24 B
        public var station: Int32
        public var role: Int32              // 0 origin, 1 destination, 2 call, 3 dayBreak
        public var legInRef: Int32, legOutRef: Int32        // indices into `refs` (whole table); -1 = none
        public var fallbackQx: Int32, fallbackQy: Int32

        public init(station: Int32, role: Int32, legInRef: Int32, legOutRef: Int32,
                    fallbackQx: Int32, fallbackQy: Int32) {
            self.station = station; self.role = role
            self.legInRef = legInRef; self.legOutRef = legOutRef
            self.fallbackQx = fallbackQx; self.fallbackQy = fallbackQy
        }
    }
    public struct Pass {                    // 24 B
        public var station: Int32
        public var sec: Int32               // -1 = no platform on the leg
        public var cm: Int32
        public var n02Line: Int32
        public var fallbackQx: Int32, fallbackQy: Int32

        public init(station: Int32, sec: Int32, cm: Int32, n02Line: Int32,
                    fallbackQx: Int32, fallbackQy: Int32) {
            self.station = station; self.sec = sec; self.cm = cm; self.n02Line = n02Line
            self.fallbackQx = fallbackQx; self.fallbackQy = fallbackQy
        }
    }
    public struct Gap {                     // 16 B
        public var ax: Int32, ay: Int32, bx: Int32, by: Int32

        public init(ax: Int32, ay: Int32, bx: Int32, by: Int32) {
            self.ax = ax; self.ay = ay; self.bx = bx; self.by = by
        }
    }

    // MARK: v2 extension record layouts (appended after the v1 tables)

    /// `(poolOff, poolLen, value)`, sorted by string bytes (then value). The
    /// pool is the extension's trailing UTF-8 blob.
    private struct StrEntry {               // 12 B
        var off: UInt32, len: UInt32
        var value: Int32
    }
    private struct PlatformEntry {          // 16 B, sorted by (station, slot, line)
        var station: Int32, slot: Int32, line: Int32, offCm: Int32
    }
    private struct FallbackDefault {        // 8 B, one per station slot
        var qx: Int32, qy: Int32            // qx == noFallback: no point
    }
    private struct FallbackOverride {       // 36 B, sorted by station
        var station: Int32
        var fromInt: Int32, toInt: Int32    // YYYYMMDD, 0 = open bound
        var eraSec: Int32
        var nameOff: UInt32
        var nameLen: UInt16, pad: UInt16
        var qx: Int32, qy: Int32
        var distCm: Int32
    }
    private struct EraValidityEntry {       // 12 B, sorted by sec
        var sec: Int32
        var fromInt: Int32, toInt: Int32
    }
    private struct NameEntry {              // 8 B, sorted by string bytes
        var off: UInt32, len: UInt32
    }
    private struct IntervalChainPiece {     // 16 B, concatenated in entry order
        var slot: Int32, line: Int32, startCm: Int32, endCm: Int32
    }

    // MARK: v2.2 old-curated-data (ODT1) record layouts — see tools/pack_old_data.py

    /// One train number of an old-data pattern, with its [fromInt, toInt) window.
    public struct OldDataPatternNumber: Equatable, Sendable {
        public var number: Int32, fromInt: Int32, toInt: Int32
        public init(number: Int32, fromInt: Int32, toInt: Int32) {
            self.number = number; self.fromInt = fromInt; self.toInt = toInt
        }
    }
    /// One limited-express pattern converted from the legacy catalog: matching
    /// tokens (name/service/company), validity, line keys (+ pack ints, parallel,
    /// -1 unresolved), required/optional stop ords, via ords, train numbers.
    public struct OldDataPattern: Equatable, Sendable {
        public var name: String, serviceId: String, company: String
        public var fromInt: Int32, toInt: Int32
        public var lineKeys: [String], lineInts: [Int32]
        public var stopOrds: [Int32], optionalStopOrds: [Int32], viaOrds: [Int32]
        public var numbers: [OldDataPatternNumber]
        public init(name: String, serviceId: String, company: String,
                    fromInt: Int32, toInt: Int32, lineKeys: [String], lineInts: [Int32],
                    stopOrds: [Int32], optionalStopOrds: [Int32], viaOrds: [Int32],
                    numbers: [OldDataPatternNumber]) {
            self.name = name; self.serviceId = serviceId; self.company = company
            self.fromInt = fromInt; self.toInt = toInt
            self.lineKeys = lineKeys; self.lineInts = lineInts
            self.stopOrds = stopOrds; self.optionalStopOrds = optionalStopOrds
            self.viaOrds = viaOrds; self.numbers = numbers
        }
    }
    /// One through-service join (consecutive legs at a shared station, or a
    /// connector with distinct endpoint stations), with [fromInt, toInt) validity.
    public struct OldDataThroughService: Equatable, Sendable {
        public var fromLineKey: String, fromLineInt: Int32
        public var toLineKey: String, toLineInt: Int32
        public var fromStationOrd: Int32, toStationOrd: Int32
        public var fromInt: Int32, toInt: Int32
        public init(fromLineKey: String, fromLineInt: Int32, toLineKey: String, toLineInt: Int32,
                    fromStationOrd: Int32, toStationOrd: Int32, fromInt: Int32, toInt: Int32) {
            self.fromLineKey = fromLineKey; self.fromLineInt = fromLineInt
            self.toLineKey = toLineKey; self.toLineInt = toLineInt
            self.fromStationOrd = fromStationOrd; self.toStationOrd = toStationOrd
            self.fromInt = fromInt; self.toInt = toInt
        }
    }
    /// One reviewed paired-track row (paired line row + parent, per-direction
    /// track assignment, seam station ords, confirmation flags).
    public struct OldDataPairedTrack: Equatable, Sendable {
        public var pairedLineKey: String, parentLineKey: String
        public var upLineKey: String?, downLineKey: String?, sharedLineKey: String?
        public var fromStationOrd: Int32, toStationOrd: Int32
        public var pairConfirmed: Bool, directionConfirmed: Bool
        public init(pairedLineKey: String, parentLineKey: String,
                    upLineKey: String?, downLineKey: String?, sharedLineKey: String?,
                    fromStationOrd: Int32, toStationOrd: Int32,
                    pairConfirmed: Bool, directionConfirmed: Bool) {
            self.pairedLineKey = pairedLineKey; self.parentLineKey = parentLineKey
            self.upLineKey = upLineKey; self.downLineKey = downLineKey; self.sharedLineKey = sharedLineKey
            self.fromStationOrd = fromStationOrd; self.toStationOrd = toStationOrd
            self.pairConfirmed = pairConfirmed; self.directionConfirmed = directionConfirmed
        }
    }

    private struct OldDataPatternRec {       // 64 B
        var nameOff: UInt32, nameLen: UInt32
        var serviceOff: UInt32, serviceLen: UInt32
        var companyOff: UInt32, companyLen: UInt32
        var fromInt: Int32, toInt: Int32
        var lineFirst: UInt32, lineCount: UInt32
        var stopFirst: UInt32, stopCount: UInt32
        var viaFirst: UInt32, viaCount: UInt32
        var numFirst: UInt32, numCount: UInt32
    }
    private struct OldDataLineRef {          // 12 B
        var off: UInt32, len: UInt32
        var lineInt: Int32
    }
    private struct OldDataStopRef {          // 8 B
        var stationOrd: Int32, optional: Int32
    }
    private struct OldDataNumberRec {        // 12 B
        var number: Int32, fromInt: Int32, toInt: Int32
    }
    private struct OldDataThroughRec {       // 40 B
        var fromOff: UInt32, fromLen: UInt32
        var fromLineInt: Int32
        var toOff: UInt32, toLen: UInt32
        var toLineInt: Int32
        var fromStationOrd: Int32, toStationOrd: Int32
        var fromInt: Int32, toInt: Int32
    }
    private struct OldDataDirectionRec {     // 20 B, sorted by (lineInt, stationOrd)
        var lineInt: Int32, stationOrd: Int32, ordCm: Int32, originOrd: Int32, sourceCode: Int32
    }
    private struct OldDataPairedRec {        // 52 B
        var pairedOff: UInt32, pairedLen: UInt32
        var parentOff: UInt32, parentLen: UInt32
        var upOff: UInt32, upLen: UInt32
        var downOff: UInt32, downLen: UInt32
        var sharedOff: UInt32, sharedLen: UInt32
        var fromStationOrd: Int32, toStationOrd: Int32, flags: Int32
    }
    private struct OldDataStationNameEntry { // 12 B, sorted by stationOrd
        var stationOrd: Int32, first: Int32, count: Int32
    }
    private struct OldDataNameStringRef {    // 8 B
        var off: UInt32, len: UInt32
    }

    private struct SparseLevel {
        var nWords: Int
        var words: UnsafePointer<UInt32>
        var rankPrefix: UnsafePointer<UInt32>
        var chainIndices: UnsafePointer<UInt32>
    }

    // MARK: Storage

    private let raw: UnsafeMutableRawPointer
    public let rawByteCount: Int

    public let nSecSlots: Int, nVerts: Int, nStSlots: Int, nChains: Int, nPieces: Int
    public let nEraSecs: Int, nEraVerts: Int
    private let nSigs: Int, nLmap: Int, stLinesCount: Int

    private let secMeta: UnsafePointer<SecMeta>
    private let verts: UnsafePointer<Vert>
    private let vertTags: UnsafePointer<UInt8>
    private let stOffsets: UnsafePointer<UInt32>
    private let stRecs: UnsafePointer<StRec>
    private let stLines: UnsafePointer<UInt16>
    private let sigs: UnsafePointer<SigDef>
    private let lmap: UnsafePointer<LmapEntry>
    private let chainOffsets: UnsafePointer<UInt32>
    private let piecePool: UnsafePointer<ChainPiece>
    private let levels: [Int: SparseLevel]
    private let eraSecMeta: UnsafePointer<EraSecMeta>
    private let eraVerts: UnsafePointer<Vert>
    private let eraVertTags: UnsafePointer<UInt8>

    /// File-format version (1: v1 tables only; 2: + string-keyed compiler tables).
    public let packVersion: Int
    /// Region from the pack filename stem ("japan"→"jp", "taiwan"→"tw", "hk", "mo") via
    /// `DatumShift.regionCode`, for `init(url:)` packs; nil for `init(data:)` packs (no
    /// filename to identify), unrecognised stems, and combined packs.
    public let datumRegion: String?
    /// The EFFECTIVE GCJ-02 display shift (`DatumShift.appliesShift`): the init flag AND a
    /// TW/HK/MO `datumRegion`, so `init(data:)` packs (region nil) never shift. Only the
    /// coordinate accessors listed in the file header are shifted; raw records are not.
    public let appliesGCJ02Shift: Bool
    private let intervalCodes: UnsafePointer<StrEntry>?
    private let nIntervalCodes: Int
    private let platforms: UnsafePointer<PlatformEntry>?
    private let nPlatforms: Int
    private let stationCodes: UnsafePointer<StrEntry>?
    private let nStationCodes: Int
    private let lineIDs: UnsafePointer<StrEntry>?
    private let nLineIDs: Int
    private let eraHist: UnsafePointer<StrEntry>?
    private let nEraHist: Int
    private let fallbackDefaults: UnsafePointer<FallbackDefault>?
    private let nFallbackDefaults: Int
    private let fallbackOverrides: UnsafePointer<FallbackOverride>?
    private let nFallbackOverrides: Int
    private let eraValidity: UnsafePointer<EraValidityEntry>?
    private let nEraValidity: Int
    private let curLineNames: UnsafePointer<NameEntry>?
    private let nCurLineNames: Int
    private let stringPool: UnsafeRawPointer?
    private let stringPoolBytes: Int
    // v2.1 interval-chain sub-table (absent on v1 and pre-v2.1 v2 packs).
    private let intervalChainEntries: UnsafePointer<StrEntry>?
    private let nIntervalChainEntries: Int
    private let intervalChainPieces: UnsafePointer<IntervalChainPiece>?
    private let nIntervalChainPieces: Int
    // v2.2 old-curated-data sub-table (absent on v1 and pre-v2.2 v2 packs).
    private let oldPatterns: UnsafePointer<OldDataPatternRec>?
    private let nOldPatterns: Int
    private let oldPatternLines: UnsafePointer<OldDataLineRef>?
    private let nOldPatternLines: Int
    private let oldPatternStops: UnsafePointer<OldDataStopRef>?
    private let nOldPatternStops: Int
    private let oldPatternVia: UnsafePointer<Int32>?
    private let nOldPatternVia: Int
    private let oldPatternNumbers: UnsafePointer<OldDataNumberRec>?
    private let nOldPatternNumbers: Int
    private let oldThrough: UnsafePointer<OldDataThroughRec>?
    private let nOldThrough: Int
    private let oldDirection: UnsafePointer<OldDataDirectionRec>?
    private let nOldDirection: Int
    private let oldPaired: UnsafePointer<OldDataPairedRec>?
    private let nOldPaired: Int
    private let oldStationNameEntries: UnsafePointer<OldDataStationNameEntry>?
    private let nOldStationNameEntries: Int
    private let oldNameStrings: UnsafePointer<OldDataNameStringRef>?
    private let nOldNameStrings: Int
    private let odtPool: UnsafeRawPointer?
    private let odtPoolBytes: Int

    public let trips: UnsafeBufferPointer<Trip>
    public let refs: UnsafeBufferPointer<Ref>
    public let stops: UnsafeBufferPointer<Stop>
    public let passes: UnsafeBufferPointer<Pass>
    public let gaps: UnsafeBufferPointer<Gap>
    /// Tile zooms that have a section → link chain table.
    public var levelZooms: [Int] { levels.keys.sorted() }

    // MARK: Loading

    /// `appliesGCJ02Shift` is the host's saved probe verdict for this pack's region; the
    /// effective shift additionally requires a TW/HK/MO filename region (see `DatumShift`).
    public convenience init(url: URL, appliesGCJ02Shift: Bool = false) throws {
        let file: Data
        do { file = try Data(contentsOf: url, options: .mappedIfSafe) } catch { throw TripPackError.unreadable("\(url.path): \(error)") }
        try self.init(data: file,
                      regionCodeHint: DatumShift.regionCode(filenameStem: url.deletingPathExtension().lastPathComponent),
                      appliesGCJ02Shift: appliesGCJ02Shift)
    }

    /// Data init has no filename, hence no region, hence NEVER shifts (even with
    /// `appliesGCJ02Shift: true`): construct via `init(url:)` for a datum-shifted pack.
    /// All accessors return the packed WGS84 values.
    public convenience init(data file: Data, appliesGCJ02Shift: Bool = false) throws {
        try self.init(data: file, regionCodeHint: nil, appliesGCJ02Shift: appliesGCJ02Shift)
    }

    init(data file: Data, regionCodeHint: String?, appliesGCJ02Shift: Bool) throws {
        precondition(MemoryLayout<SecMeta>.stride == 28 && MemoryLayout<Vert>.stride == 12 && MemoryLayout<StRec>.stride == 28
                     && MemoryLayout<SigDef>.stride == 12 && MemoryLayout<LmapEntry>.stride == 8
                     && MemoryLayout<ChainPiece>.stride == 20 && MemoryLayout<EraSecMeta>.stride == 32
                     && MemoryLayout<Trip>.stride == 48 && MemoryLayout<Ref>.stride == 24 && MemoryLayout<Stop>.stride == 24
                     && MemoryLayout<Pass>.stride == 24 && MemoryLayout<Gap>.stride == 16
                     && MemoryLayout<StrEntry>.stride == 12 && MemoryLayout<PlatformEntry>.stride == 16
                     && MemoryLayout<FallbackDefault>.stride == 8 && MemoryLayout<FallbackOverride>.stride == 36
                     && MemoryLayout<EraValidityEntry>.stride == 12 && MemoryLayout<NameEntry>.stride == 8
                     && MemoryLayout<IntervalChainPiece>.stride == 16
                     && MemoryLayout<OldDataPatternRec>.stride == 64 && MemoryLayout<OldDataLineRef>.stride == 12
                     && MemoryLayout<OldDataStopRef>.stride == 8 && MemoryLayout<OldDataNumberRec>.stride == 12
                     && MemoryLayout<OldDataThroughRec>.stride == 40 && MemoryLayout<OldDataDirectionRec>.stride == 20
                     && MemoryLayout<OldDataPairedRec>.stride == 52 && MemoryLayout<OldDataStationNameEntry>.stride == 12
                     && MemoryLayout<OldDataNameStringRef>.stride == 8, "TRPK record layout")
        guard file.count >= 16 else { throw TripPackError.badHeader("\(file.count) bytes") }
        let (magic, version, compFlag, rawLen): (UInt32, UInt32, UInt32, Int) = file.withUnsafeBytes { p in
            (p.loadUnaligned(fromByteOffset: 0, as: UInt32.self), p.loadUnaligned(fromByteOffset: 4, as: UInt32.self),
             p.loadUnaligned(fromByteOffset: 8, as: UInt32.self), Int(p.loadUnaligned(fromByteOffset: 12, as: UInt32.self)))
        }
        guard magic == 0x4B50_5254 else { throw TripPackError.badHeader("magic \(String(magic, radix: 16))") }   // "TRPK"
        guard version == 1 || version == 2 else { throw TripPackError.badHeader("version \(version)") }
        guard rawLen >= 72, rawLen % 4 == 0 else { throw TripPackError.badHeader("rawLen \(rawLen)") }

        let buf = UnsafeMutableRawPointer.allocate(byteCount: rawLen, alignment: 16)
        var owned = false                    // once `raw` is set, `deinit` frees the buffer (also when `validate` throws)
        defer { if !owned { buf.deallocate() } }
        let bodyLen = file.count - 16
        switch compFlag {
        case 0:
            guard bodyLen == rawLen else { throw TripPackError.corrupt("raw body \(bodyLen) ≠ \(rawLen)") }
            file.withUnsafeBytes { buf.copyMemory(from: $0.baseAddress!.advanced(by: 16), byteCount: rawLen) }
        case 1:
            let n: Int = file.withUnsafeBytes { p in
                compression_decode_buffer(buf.assumingMemoryBound(to: UInt8.self), rawLen,
                                          p.baseAddress!.advanced(by: 16).assumingMemoryBound(to: UInt8.self), bodyLen,
                                          nil, COMPRESSION_LZFSE)
            }
            guard n == rawLen else { throw TripPackError.corrupt("LZFSE decoded \(n) of \(rawLen)") }
        default:
            throw TripPackError.badHeader("compFlag \(compFlag)")
        }

        // Payload header: 18 × UInt32.
        let h = UnsafeRawPointer(buf).assumingMemoryBound(to: UInt32.self)
        func hv(_ i: Int) -> Int { Int(h[i]) }
        let nSecSlots = hv(0), nVerts = hv(1), nStSlots = hv(2), stRecCount = hv(3), stLinesCount = hv(4)
        let nSigs = hv(5), nLmap = hv(6), nChains = hv(7), nPieces = hv(8), nLevels = hv(9)
        let nEraSecs = hv(10), nEraVerts = hv(11), nTrips = hv(12), nRefs = hv(13), nStops = hv(14)
        let nPasses = hv(15), nGaps = hv(16)
        let extLen = version == 2 ? hv(17) : 0   // v2 extension byte length (payload-header word 17)
        guard version == 1 || extLen > 0 else { throw TripPackError.corrupt("v2 extension length \(extLen)") }

        var off = 72
        func take<T>(_: T.Type, _ count: Int, _ what: String) throws -> UnsafePointer<T> {
            let bytes = count * MemoryLayout<T>.stride
            guard count >= 0, off % 4 == 0, off + bytes <= rawLen else {
                throw TripPackError.corrupt("\(what): \(count) records at \(off) exceed \(rawLen)")
            }
            defer { off += bytes }
            return UnsafeRawPointer(buf).advanced(by: off).assumingMemoryBound(to: T.self)
        }
        func pad4() { off = (off + 3) & ~3 }

        secMeta = try take(SecMeta.self, nSecSlots, "secMeta")
        verts = try take(Vert.self, nVerts, "verts")
        vertTags = try take(UInt8.self, nVerts, "vertTags"); pad4()
        stOffsets = try take(UInt32.self, nStSlots + 1, "stOffsets")
        stRecs = try take(StRec.self, stRecCount, "stRecs")
        stLines = try take(UInt16.self, stLinesCount, "stLines"); pad4()
        sigs = try take(SigDef.self, nSigs, "sigs")
        lmap = try take(LmapEntry.self, nLmap, "lmap")
        chainOffsets = try take(UInt32.self, nChains + 1, "chainOffsets")
        piecePool = try take(ChainPiece.self, nPieces, "piecePool")
        var lv: [Int: SparseLevel] = [:]
        for _ in 0..<nLevels {
            let head = try take(UInt32.self, 3, "level header")
            let nWords = Int(head[1]), present = Int(head[2])
            guard nWords * 32 >= nSecSlots else { throw TripPackError.corrupt("level \(head[0]) bitmap \(nWords) words") }
            let words = try take(UInt32.self, nWords, "level words")
            let rank = try take(UInt32.self, nWords, "level rankPrefix")
            let chains = try take(UInt32.self, present, "level chainIndices")
            lv[Int(head[0])] = SparseLevel(nWords: nWords, words: words, rankPrefix: rank, chainIndices: chains)
        }
        levels = lv
        eraSecMeta = try take(EraSecMeta.self, nEraSecs, "eraSecMeta")
        eraVerts = try take(Vert.self, nEraVerts, "eraVerts")
        eraVertTags = try take(UInt8.self, nEraVerts, "eraVertTags"); pad4()
        trips = UnsafeBufferPointer(start: try take(Trip.self, nTrips, "trips"), count: nTrips)
        refs = UnsafeBufferPointer(start: try take(Ref.self, nRefs, "refs"), count: nRefs)
        stops = UnsafeBufferPointer(start: try take(Stop.self, nStops, "stops"), count: nStops)
        passes = UnsafeBufferPointer(start: try take(Pass.self, nPasses, "passes"), count: nPasses)
        gaps = UnsafeBufferPointer(start: try take(Gap.self, nGaps, "gaps"), count: nGaps)
        guard off == rawLen - extLen else { throw TripPackError.corrupt("payload ends at \(off), rawLen \(rawLen), ext \(extLen)") }

        // v2 extension: 10-count header, the string-keyed tables, then the pool.
        var intervalCodesT: UnsafePointer<StrEntry>? = nil
        var platformsT: UnsafePointer<PlatformEntry>? = nil
        var stationCodesT: UnsafePointer<StrEntry>? = nil
        var lineIDsT: UnsafePointer<StrEntry>? = nil
        var eraHistT: UnsafePointer<StrEntry>? = nil
        var fallbackDefaultsT: UnsafePointer<FallbackDefault>? = nil
        var fallbackOverridesT: UnsafePointer<FallbackOverride>? = nil
        var eraValidityT: UnsafePointer<EraValidityEntry>? = nil
        var curLineNamesT: UnsafePointer<NameEntry>? = nil
        var stringPoolT: UnsafeRawPointer? = nil
        var intervalChainEntriesT: UnsafePointer<StrEntry>? = nil
        var intervalChainPiecesT: UnsafePointer<IntervalChainPiece>? = nil
        var oldPatternsT: UnsafePointer<OldDataPatternRec>? = nil
        var oldPatternLinesT: UnsafePointer<OldDataLineRef>? = nil
        var oldPatternStopsT: UnsafePointer<OldDataStopRef>? = nil
        var oldPatternViaT: UnsafePointer<Int32>? = nil
        var oldPatternNumbersT: UnsafePointer<OldDataNumberRec>? = nil
        var oldThroughT: UnsafePointer<OldDataThroughRec>? = nil
        var oldDirectionT: UnsafePointer<OldDataDirectionRec>? = nil
        var oldPairedT: UnsafePointer<OldDataPairedRec>? = nil
        var oldStationNameEntriesT: UnsafePointer<OldDataStationNameEntry>? = nil
        var oldNameStringsT: UnsafePointer<OldDataNameStringRef>? = nil
        var odtPoolT: UnsafeRawPointer? = nil
        var cN = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var chN = [0, 0]
        var oN = [Int](repeating: 0, count: 16)   // ODT1 header words (see pack_old_data.py)
        if version == 2 {
            let counts = try take(UInt32.self, 10, "v2 counts")
            cN = (0..<10).map { Int(counts[$0]) }
            intervalCodesT = try take(StrEntry.self, cN[0], "v2 intervalCodes")
            platformsT = try take(PlatformEntry.self, cN[1], "v2 platforms")
            stationCodesT = try take(StrEntry.self, cN[2], "v2 stationCodes")
            lineIDsT = try take(StrEntry.self, cN[3], "v2 lineIDs")
            eraHistT = try take(StrEntry.self, cN[4], "v2 eraHist")
            fallbackDefaultsT = try take(FallbackDefault.self, cN[5], "v2 fallbackDefaults")
            fallbackOverridesT = try take(FallbackOverride.self, cN[6], "v2 fallbackOverrides")
            eraValidityT = try take(EraValidityEntry.self, cN[7], "v2 eraValidity")
            curLineNamesT = try take(NameEntry.self, cN[8], "v2 curLineNames")
            stringPoolT = UnsafeRawPointer(try take(UInt8.self, cN[9], "v2 stringPool")); pad4()
            // v2.1: optional interval-chain sub-table after the pool. A v2
            // extension that ends at the pool (no sub-table) is accepted and
            // its chains read as empty. v2.2: optional old-data sub-table
            // (`ODT1`) after the v2.1 chains (or directly after the pool);
            // absent reads as empty everywhere.
            if off < rawLen {
                guard off + 4 <= rawLen else { throw TripPackError.corrupt("v2.1/v2.2 sub-table magic at \(off)") }
                let subMagic = UnsafeRawPointer(buf).advanced(by: off).loadUnaligned(as: UInt32.self)
                if subMagic == 0x3148_4349 {   // "ICH1"
                    let head = try take(UInt32.self, 3, "v2.1 chain header")
                    chN = [Int(head[1]), Int(head[2])]
                    intervalChainEntriesT = try take(StrEntry.self, chN[0], "v2.1 intervalChains")
                    intervalChainPiecesT = try take(IntervalChainPiece.self, chN[1], "v2.1 chainPieces")
                    pad4()
                }
                if off < rawLen {
                    let odtHead = try take(UInt32.self, 16, "v2.2 oldData header")
                    guard odtHead[0] == 0x3154_444F else { throw TripPackError.corrupt("v2.2 oldData magic \(String(odtHead[0], radix: 16))") }   // "ODT1"
                    guard odtHead[1] == 1 else { throw TripPackError.corrupt("v2.2 oldData version \(odtHead[1])") }
                    oN = (0..<16).map { Int(odtHead[$0]) }
                    oldPatternsT = try take(OldDataPatternRec.self, oN[2], "v2.2 patterns")
                    oldPatternLinesT = try take(OldDataLineRef.self, oN[3], "v2.2 patternLines")
                    oldPatternStopsT = try take(OldDataStopRef.self, oN[4], "v2.2 patternStops")
                    oldPatternViaT = try take(Int32.self, oN[5], "v2.2 patternVia")
                    oldPatternNumbersT = try take(OldDataNumberRec.self, oN[6], "v2.2 patternNumbers")
                    oldThroughT = try take(OldDataThroughRec.self, oN[7], "v2.2 through")
                    oldDirectionT = try take(OldDataDirectionRec.self, oN[8], "v2.2 direction")
                    oldPairedT = try take(OldDataPairedRec.self, oN[9], "v2.2 paired")
                    oldStationNameEntriesT = try take(OldDataStationNameEntry.self, oN[10], "v2.2 stationNames")
                    oldNameStringsT = try take(OldDataNameStringRef.self, oN[11], "v2.2 stationNameStrings")
                    odtPoolT = UnsafeRawPointer(try take(UInt8.self, oN[12], "v2.2 pool")); pad4()
                }
            }
            guard off == rawLen else { throw TripPackError.corrupt("v2 extension ends at \(off), rawLen \(rawLen)") }
        }

        self.raw = buf; self.rawByteCount = rawLen; owned = true
        self.nSecSlots = nSecSlots; self.nVerts = nVerts; self.nStSlots = nStSlots
        self.nChains = nChains; self.nPieces = nPieces; self.nEraSecs = nEraSecs; self.nEraVerts = nEraVerts
        self.nSigs = nSigs; self.nLmap = nLmap; self.stLinesCount = stLinesCount
        self.packVersion = Int(version)
        self.datumRegion = regionCodeHint
        self.appliesGCJ02Shift = DatumShift.appliesShift(requested: appliesGCJ02Shift, region: regionCodeHint)
        self.intervalCodes = intervalCodesT; self.nIntervalCodes = cN[0]
        self.platforms = platformsT; self.nPlatforms = cN[1]
        self.stationCodes = stationCodesT; self.nStationCodes = cN[2]
        self.lineIDs = lineIDsT; self.nLineIDs = cN[3]
        self.eraHist = eraHistT; self.nEraHist = cN[4]
        self.fallbackDefaults = fallbackDefaultsT; self.nFallbackDefaults = cN[5]
        self.fallbackOverrides = fallbackOverridesT; self.nFallbackOverrides = cN[6]
        self.eraValidity = eraValidityT; self.nEraValidity = cN[7]
        self.curLineNames = curLineNamesT; self.nCurLineNames = cN[8]
        self.stringPool = stringPoolT; self.stringPoolBytes = cN[9]
        self.intervalChainEntries = intervalChainEntriesT; self.nIntervalChainEntries = chN[0]
        self.intervalChainPieces = intervalChainPiecesT; self.nIntervalChainPieces = chN[1]
        self.oldPatterns = oldPatternsT; self.nOldPatterns = oN[2]
        self.oldPatternLines = oldPatternLinesT; self.nOldPatternLines = oN[3]
        self.oldPatternStops = oldPatternStopsT; self.nOldPatternStops = oN[4]
        self.oldPatternVia = oldPatternViaT; self.nOldPatternVia = oN[5]
        self.oldPatternNumbers = oldPatternNumbersT; self.nOldPatternNumbers = oN[6]
        self.oldThrough = oldThroughT; self.nOldThrough = oN[7]
        self.oldDirection = oldDirectionT; self.nOldDirection = oN[8]
        self.oldPaired = oldPairedT; self.nOldPaired = oN[9]
        self.oldStationNameEntries = oldStationNameEntriesT; self.nOldStationNameEntries = oN[10]
        self.oldNameStrings = oldNameStringsT; self.nOldNameStrings = oN[11]
        self.odtPool = odtPoolT; self.odtPoolBytes = oN[12]
        try validate(stRecCount: stRecCount)
    }

    deinit { raw.deallocate() }

    /// Every index the accessors follow without a check is inside its table.
    private func validate(stRecCount: Int) throws {
        for s in 0..<nSecSlots where secMeta[s].count >= 2 {
            guard Int(secMeta[s].firstVert) + Int(secMeta[s].count) <= nVerts else { throw TripPackError.corrupt("section \(s) vertices") }
        }
        for e in 0..<nEraSecs {
            guard Int(eraSecMeta[e].firstVert) + Int(eraSecMeta[e].count) <= nEraVerts else { throw TripPackError.corrupt("era section \(e) vertices") }
            guard e == 0 || eraSecMeta[e - 1].secId < eraSecMeta[e].secId else { throw TripPackError.corrupt("era sections not ascending") }
        }
        for i in 0...nStSlots {
            guard Int(stOffsets[i]) <= stRecCount, i == 0 || stOffsets[i - 1] <= stOffsets[i] else { throw TripPackError.corrupt("stOffsets[\(i)]") }
        }
        for i in 0..<stRecCount {
            guard Int(stRecs[i].linesStart) + Int(stRecs[i].linesCount) <= stLinesCount else { throw TripPackError.corrupt("stRec \(i) lines") }
        }
        for i in 0..<nSigs {
            guard Int(sigs[i].lmapStart) + Int(sigs[i].lmapCount) <= nLmap else { throw TripPackError.corrupt("sig \(i) lmap") }
        }
        for i in 0...nChains {
            guard Int(chainOffsets[i]) <= nPieces, i == 0 || chainOffsets[i - 1] <= chainOffsets[i] else { throw TripPackError.corrupt("chainOffsets[\(i)]") }
        }
        for i in 0..<nPieces {
            guard Int(piecePool[i].sigIdx) < nSigs else { throw TripPackError.corrupt("piece \(i) sig") }
        }
        for (z, l) in levels {
            var pop = 0
            for w in 0..<l.nWords {
                guard Int(l.rankPrefix[w]) == pop else { throw TripPackError.corrupt("level \(z) rankPrefix[\(w)]") }
                pop += l.words[w].nonzeroBitCount
            }
            for i in 0..<pop {
                guard Int(l.chainIndices[i]) < nChains else { throw TripPackError.corrupt("level \(z) chain \(i)") }
            }
        }
        for t in trips {
            guard Int(t.refsStart) + Int(t.refsCount) <= refs.count, Int(t.gapsStart) + Int(t.gapsCount) <= gaps.count,
                  Int(t.stopsStart) + Int(t.stopsCount) <= stops.count, Int(t.passesStart) + Int(t.passesCount) <= passes.count else {
                throw TripPackError.corrupt("trip \(t.tripId) ranges")
            }
        }
        for s in stops {
            guard s.legInRef < Int32(refs.count), s.legOutRef < Int32(refs.count) else { throw TripPackError.corrupt("stop ref index") }
        }
        if packVersion == 2 {
            func poolOK(_ off: UInt32, _ len: UInt32) -> Bool { Int(off) + Int(len) <= stringPoolBytes }
            func cmpEntry(_ aOff: UInt32, _ aLen: UInt32, _ bOff: UInt32, _ bLen: UInt32) -> Int {
                let pa = stringPool!.advanced(by: Int(aOff)), pb = stringPool!.advanced(by: Int(bOff))
                let n = min(Int(aLen), Int(bLen))
                if n > 0 {
                    let c = memcmp(pa, pb, n)
                    if c != 0 { return c < 0 ? -1 : 1 }
                }
                return aLen == bLen ? 0 : (aLen < bLen ? -1 : 1)
            }
            func checkStrTable(_ t: UnsafePointer<StrEntry>?, _ n: Int, _ what: String) throws {
                guard let t else { return }
                for i in 0..<n {
                    guard poolOK(t[i].off, t[i].len) else { throw TripPackError.corrupt("\(what)[\(i)] pool range") }
                    if i > 0 {
                        guard cmpEntry(t[i - 1].off, t[i - 1].len, t[i].off, t[i].len) <= 0 else {
                            throw TripPackError.corrupt("\(what) not sorted at \(i)")
                        }
                    }
                }
            }
            try checkStrTable(intervalCodes, nIntervalCodes, "v2 intervalCodes")
            try checkStrTable(stationCodes, nStationCodes, "v2 stationCodes")
            try checkStrTable(lineIDs, nLineIDs, "v2 lineIDs")
            try checkStrTable(eraHist, nEraHist, "v2 eraHist")
            if let platforms {
                for i in stride(from: 1, to: nPlatforms, by: 1) {
                    let a = platforms[i - 1], b = platforms[i]
                    guard (a.station, a.slot, a.line) < (b.station, b.slot, b.line) else {
                        throw TripPackError.corrupt("v2 platforms not sorted at \(i)")
                    }
                }
            }
            if let fallbackOverrides {
                for i in 0..<nFallbackOverrides {
                    guard poolOK(fallbackOverrides[i].nameOff, UInt32(fallbackOverrides[i].nameLen)) else {
                        throw TripPackError.corrupt("v2 fallbackOverrides[\(i)] pool range")
                    }
                    if i > 0 {
                        guard fallbackOverrides[i - 1].station <= fallbackOverrides[i].station else {
                            throw TripPackError.corrupt("v2 fallbackOverrides not sorted at \(i)")
                        }
                    }
                }
            }
            if let eraValidity {
                for i in stride(from: 1, to: nEraValidity, by: 1) {
                    guard eraValidity[i - 1].sec <= eraValidity[i].sec else {
                        throw TripPackError.corrupt("v2 eraValidity not sorted at \(i)")
                    }
                }
            }
            if let curLineNames {
                for i in 0..<nCurLineNames {
                    guard poolOK(curLineNames[i].off, curLineNames[i].len) else {
                        throw TripPackError.corrupt("v2 curLineNames[\(i)] pool range")
                    }
                    if i > 0 {
                        guard cmpEntry(curLineNames[i - 1].off, curLineNames[i - 1].len, curLineNames[i].off, curLineNames[i].len) <= 0 else {
                            throw TripPackError.corrupt("v2 curLineNames not sorted at \(i)")
                        }
                    }
                }
            }
            if let intervalChainEntries {
                var prevFirst: Int32 = 0
                for i in 0..<nIntervalChainEntries {
                    let e = intervalChainEntries[i]
                    guard poolOK(e.off, e.len) else {
                        throw TripPackError.corrupt("v2.1 intervalChains[\(i)] pool range")
                    }
                    guard e.value >= prevFirst, e.value <= Int32(nIntervalChainPieces) else {
                        throw TripPackError.corrupt("v2.1 intervalChains[\(i)] piece range")
                    }
                    prevFirst = e.value
                    if i > 0 {
                        let p = intervalChainEntries[i - 1]
                        guard cmpEntry(p.off, p.len, e.off, e.len) <= 0 else {
                            throw TripPackError.corrupt("v2.1 intervalChains not sorted at \(i)")
                        }
                    }
                }
                if let intervalChainPieces {
                    for i in 0..<nIntervalChainPieces {
                        let p = intervalChainPieces[i]
                        guard p.slot >= 0, Int(p.slot) < nSecSlots, p.startCm >= 0, p.endCm >= 0 else {
                            throw TripPackError.corrupt("v2.1 chainPieces[\(i)] range")
                        }
                    }
                }
            }
            // v2.2 ODT1: present iff any of its tables/pool is non-empty.
            if nOldPatterns > 0 || nOldPatternLines > 0 || nOldPatternStops > 0 || nOldPatternVia > 0
                || nOldPatternNumbers > 0 || nOldThrough > 0 || nOldDirection > 0 || nOldPaired > 0
                || nOldStationNameEntries > 0 || nOldNameStrings > 0 || odtPoolBytes > 0 {
                func odtPoolOK(_ off: UInt32, _ len: UInt32) -> Bool {
                    odtPool != nil && Int(off) + Int(len) <= odtPoolBytes
                }
                func windowOK(_ from: Int32, _ to: Int32) -> Bool {
                    from == 0 || to == 0 || from < to
                }
                guard let oldPatterns, let oldPatternLines, let oldPatternStops, oldPatternVia != nil,
                      let oldPatternNumbers, let oldThrough, let oldDirection, let oldPaired,
                      let oldStationNameEntries, let oldNameStrings else {
                    throw TripPackError.corrupt("v2.2 oldData tables missing")
                }
                var lineEnd = 0, stopEnd = 0, viaEnd = 0, numEnd = 0
                for i in 0..<nOldPatterns {
                    let p = oldPatterns[i]
                    guard odtPoolOK(p.nameOff, p.nameLen), odtPoolOK(p.serviceOff, p.serviceLen),
                          odtPoolOK(p.companyOff, p.companyLen), windowOK(p.fromInt, p.toInt),
                          Int(p.lineFirst) == lineEnd, Int(p.stopFirst) == stopEnd,
                          Int(p.viaFirst) == viaEnd, Int(p.numFirst) == numEnd,
                          lineEnd + Int(p.lineCount) <= nOldPatternLines,
                          stopEnd + Int(p.stopCount) <= nOldPatternStops,
                          viaEnd + Int(p.viaCount) <= nOldPatternVia,
                          numEnd + Int(p.numCount) <= nOldPatternNumbers else {
                        throw TripPackError.corrupt("v2.2 patterns[\(i)] range")
                    }
                    lineEnd += Int(p.lineCount); stopEnd += Int(p.stopCount)
                    viaEnd += Int(p.viaCount); numEnd += Int(p.numCount)
                }
                guard lineEnd == nOldPatternLines, stopEnd == nOldPatternStops,
                      viaEnd == nOldPatternVia, numEnd == nOldPatternNumbers else {
                    throw TripPackError.corrupt("v2.2 pattern sub-ranges do not partition their tables")
                }
                for i in 0..<nOldPatternLines {
                    guard odtPoolOK(oldPatternLines[i].off, oldPatternLines[i].len) else {
                        throw TripPackError.corrupt("v2.2 patternLines[\(i)] pool range")
                    }
                }
                for i in 0..<nOldPatternStops {
                    guard oldPatternStops[i].optional == 0 || oldPatternStops[i].optional == 1 else {
                        throw TripPackError.corrupt("v2.2 patternStops[\(i)] kind")
                    }
                }
                for i in 0..<nOldPatternNumbers {
                    let n = oldPatternNumbers[i]
                    guard n.number >= 0, windowOK(n.fromInt, n.toInt) else {
                        throw TripPackError.corrupt("v2.2 patternNumbers[\(i)] range")
                    }
                }
                for i in 0..<nOldThrough {
                    let t = oldThrough[i]
                    guard odtPoolOK(t.fromOff, t.fromLen), odtPoolOK(t.toOff, t.toLen),
                          t.fromStationOrd >= 0, t.toStationOrd >= 0, windowOK(t.fromInt, t.toInt) else {
                        throw TripPackError.corrupt("v2.2 through[\(i)] range")
                    }
                }
                for i in 0..<nOldDirection {
                    let d = oldDirection[i]
                    guard d.sourceCode >= 0, d.sourceCode <= 4 else {
                        throw TripPackError.corrupt("v2.2 direction[\(i)] source")
                    }
                    if i > 0 {
                        let a = oldDirection[i - 1]
                        guard (a.lineInt, a.stationOrd) < (d.lineInt, d.stationOrd) else {
                            throw TripPackError.corrupt("v2.2 direction not sorted at \(i)")
                        }
                    }
                }
                for i in 0..<nOldPaired {
                    let p = oldPaired[i]
                    guard odtPoolOK(p.pairedOff, p.pairedLen), odtPoolOK(p.parentOff, p.parentLen),
                          odtPoolOK(p.upOff, p.upLen), odtPoolOK(p.downOff, p.downLen),
                          odtPoolOK(p.sharedOff, p.sharedLen), p.flags & ~Int32(3) == 0 else {
                        throw TripPackError.corrupt("v2.2 paired[\(i)] range")
                    }
                }
                var nameEnd = 0
                for i in 0..<nOldStationNameEntries {
                    let e = oldStationNameEntries[i]
                    guard e.count >= 1, Int(e.first) == nameEnd,
                          nameEnd + Int(e.count) <= nOldNameStrings else {
                        throw TripPackError.corrupt("v2.2 stationNames[\(i)] range")
                    }
                    if i > 0 {
                        guard oldStationNameEntries[i - 1].stationOrd < e.stationOrd else {
                            throw TripPackError.corrupt("v2.2 stationNames not sorted at \(i)")
                        }
                    }
                    nameEnd += Int(e.count)
                }
                guard nameEnd == nOldNameStrings else {
                    throw TripPackError.corrupt("v2.2 stationNameStrings do not partition")
                }
                for i in 0..<nOldNameStrings {
                    guard odtPoolOK(oldNameStrings[i].off, oldNameStrings[i].len) else {
                        throw TripPackError.corrupt("v2.2 stationNameStrings[\(i)] pool range")
                    }
                }
            }
        }
        // Only the legacy Osaka geometry has these two coincident bridge decks.
        // Leave renumbered packs and future surveyed alignments alone.
        if sectionLengthCm(8965) == 329020, sectionLengthCm(21867) == 351272,
           hasSection(8965), hasSection(21867) {
            let east = rawAlignedPoint(sec: 8965, cm: 142100)
            let west = rawAlignedPoint(sec: 21867, cm: 120000)
            separatesYodoDecks = simd_distance(east, Geo.mapPoint(lon: 135.5034, lat: 34.72009)) < 20
                && simd_distance(east, west) < 4
        }
    }

    private(set) var separatesYodoDecks = false

    // MapPoint y increases southward. Ease the west (Umekita) track back
    // into its original approaches, leaving both station anchors untouched.
    private static let yodoLimits = [34.7259, 34.7236, 34.7169, 34.7146].map {
        Geo.mapPoint(lon: 135.5034, lat: $0).y
    }

    static func yodoWeight(_ y: Double) -> Double {
        let b = yodoLimits
        let t = max(0, min(1, (y - b[0]) / (b[1] - b[0]), (b[3] - y) / (b[3] - b[2])))
        return t * t * (3 - 2 * t)
    }

    private func sectionVertex(_ index: Int, sec: Int) -> Vec2 {
        var point = Self.mp(verts[index])
        if sec == 21867 && separatesYodoDecks {
            // About 16 m at Osaka, independent of zoom, bearing and direction.
            point.x -= 128 * Self.yodoWeight(point.y)
        }
        return point
    }

    // MARK: Sections (z15 fallback polylines)

    @inline(__always) static func mp(_ v: Vert) -> Vec2 { Vec2(Double(v.qx) * mpPerUnit, Double(v.qy) * mpPerUnit) }
    /// Pure quantised scale — intentionally NOT datum-shifted (it has no pack instance to
    /// carry the host's opt-in). Callers needing display-datum points use the shifted
    /// accessors below, never this scale directly.
    @inline(__always) public static func mp(qx: Int32, qy: Int32) -> Vec2 { Vec2(Double(qx) * mpPerUnit, Double(qy) * mpPerUnit) }

    /// Display-datum form of a decoded (packed WGS84) map point: the one accessor-level
    /// shift, applied after quantised decode. Identity unless `appliesGCJ02Shift`.
    @inline(__always) private func shifted(_ p: Vec2) -> Vec2 {
        appliesGCJ02Shift ? DatumShift.displayMapPoint(p) : p
    }

    @inline(__always) private func shifted(_ r: Rect2) -> Rect2 {
        appliesGCJ02Shift ? DatumShift.shiftedBounds(r) : r
    }

    /// Display-datum form of a raw quantised point (`Stop`/`Pass.fallbackQx/fallbackQy`,
    /// `Gap.ax..by`): the quantised decode shifted by `DatumShift` when
    /// `appliesGCJ02Shift`, the packed `mp(qx:qy:)` otherwise. The `noFallback`
    /// sentinel (`qx == Int32.min`) is the caller's to reject, as with the static
    /// scale — this accessor never sees it.
    @inline(__always) public func displayMapPoint(qx: Int32, qy: Int32) -> Vec2 {
        shifted(Self.mp(qx: qx, qy: qy))
    }

    /// Float bounds are stored rounded to nearest (≤ 16 mp at 2^28): widened so a cull never drops a touching section.
    @inline(__always) private static func box(_ minX: Float, _ minY: Float, _ maxX: Float, _ maxY: Float) -> Rect2 {
        guard maxX >= minX else { return Rect2(minX: 1, minY: 1, maxX: 0, maxY: 0) }
        return Rect2(minX: Double(minX) - 32, minY: Double(minY) - 32, maxX: Double(maxX) + 32, maxY: Double(maxY) + 32)
    }

    @inline(__always) public func hasSection(_ sec: Int) -> Bool {
        sec >= 0 && sec < nSecSlots && secMeta[sec].count >= 2
    }

    /// Bounds of a current section (display datum when `appliesGCJ02Shift`); empty
    /// (`maxX < minX`) when it has no polyline.
    public func sectionBounds(_ sec: Int) -> Rect2 {
        guard hasSection(sec) else { return Rect2(minX: 1, minY: 1, maxX: 0, maxY: 0) }
        let m = secMeta[sec]
        return shifted(Self.box(m.minX, m.minY, m.maxX, m.maxY))
    }

    /// Point at `cm` along a current section (clamped to its ends), in display datum
    /// when `appliesGCJ02Shift`.
    public func alignedPoint(sec: Int, cm: Int) -> Vec2 {
        guard hasSection(sec) else { return .zero }   // the no-polyline sentinel is never shifted
        return shifted(rawAlignedPoint(sec: sec, cm: cm))
    }

    /// `alignedPoint` before the datum shift (packed WGS84 map points).
    private func rawAlignedPoint(sec: Int, cm: Int) -> Vec2 {
        guard hasSection(sec) else { return .zero }
        let meta = secMeta[sec]
        let f = Int(meta.firstVert), last = f + Int(meta.count) - 1
        if cm <= Int(verts[f].cumCm) { return Self.mp(verts[f]) }
        if cm >= Int(verts[last].cumCm) { return Self.mp(verts[last]) }
        var lo = f, hi = last
        while lo + 1 < hi {
            let mid = (lo + hi) >> 1
            if Int(verts[mid].cumCm) <= cm { lo = mid } else { hi = mid }
        }
        let c0 = Int(verts[lo].cumCm), c1 = Int(verts[lo + 1].cumCm)
        let p0 = sectionVertex(lo, sec: sec), p1 = sectionVertex(lo + 1, sec: sec)
        guard c1 > c0 else { return p0 }
        return p0 + (p1 - p0) * (Double(cm - c0) / Double(c1 - c0))
    }

    /// The section between `loCm` and `hiCm` with its interior vertices thinned to `lod`;
    /// every point in display datum when `appliesGCJ02Shift`.
    public func alignedSubPolyline(sec: Int, loCm: Int, hiCm: Int, reversed: Bool, lod: Int) -> [Vec2] {
        guard hasSection(sec), hiCm > loCm else { return [] }
        let meta = secMeta[sec]
        let n = Int(meta.count), f = Int(meta.firstVert), last = f + n - 1
        // Endpoints come from the RAW point and are shifted once with the interior
        // points below (`alignedPoint` would shift them a second time).
        // Keep the same bends on both decks even in the coarsest mesh.
        let retainDeck = (sec == 8965 || sec == 21867) && separatesYodoDecks
        let pStart = rawAlignedPoint(sec: sec, cm: loCm), pEnd = rawAlignedPoint(sec: sec, cm: hiCm)
        var out: [Vec2] = [pStart]
        out.reserveCapacity(min(n + 2, 64))
        if n > 2 {
            for v in (f + 1)..<last {
                let c = Int(verts[v].cumCm)
                if c <= loCm { continue }
                if c >= hiCm { break }
                if retainDeck || lod >= Self.lodCount || Int(vertTags[v]) <= lod {
                    let p = sectionVertex(v, sec: sec)
                    if simd_length_squared(p - out[out.count - 1]) > 1e-8 { out.append(p) }
                }
            }
        }
        if simd_length_squared(pEnd - out[out.count - 1]) > 1e-8 || out.count == 1 { out.append(pEnd) }
        let display = out.map { shifted($0) }
        return reversed ? display.reversed() : display
    }

    // MARK: Section → level link chains

    /// The chain of a section at a tile zoom: its pieces in ascending cm, each on one level link. nil = not on the level.
    @inline(__always)
    public func chainPieces(tileZoom: Int, sec: Int) -> UnsafeBufferPointer<ChainPiece>? {
        guard sec >= 0 && sec < nSecSlots, let l = levels[tileZoom] else { return nil }
        let w = sec >> 5, bit = UInt32(1) << UInt32(sec & 31)
        let word = l.words[w]
        guard word & bit != 0 else { return nil }
        let c = Int(l.chainIndices[Int(l.rankPrefix[w]) + (word & (bit - 1)).nonzeroBitCount])
        let p0 = Int(chainOffsets[c]), p1 = Int(chainOffsets[c + 1])
        guard p1 > p0 else { return nil }
        return UnsafeBufferPointer(start: piecePool.advanced(by: p0), count: p1 - p0)
    }

    /// Drawn line of an N02 line on a link signature: its mapped line, else the signature's default line.
    @inline(__always)
    public func resolveDrawnLine(sigIdx: UInt16, n02LineId: Int) -> LineIndex? {
        let sig = sigs[Int(sigIdx)]
        let count = Int(sig.lmapCount)
        if count > 0 && n02LineId >= 0 {
            let base = Int(sig.lmapStart)
            var lo = 0, hi = count - 1
            while lo <= hi {
                let mid = (lo + hi) >> 1
                let e = lmap[base + mid]
                if Int(e.n02LineId) == n02LineId { return e.drawnLineIdx >= 0 ? Int(e.drawnLineIdx) : nil }
                if Int(e.n02LineId) < n02LineId { lo = mid + 1 } else { hi = mid - 1 }
            }
        }
        return sig.defLine >= 0 ? Int(sig.defLine) : nil
    }

    // MARK: Stations

    /// The drawn station records of a JTM station (`stationOrd` -1: no record, only the anchor point).
    @inline(__always)
    public func stationRecords(_ jtmStation: Int) -> UnsafeBufferPointer<StRec> {
        guard jtmStation >= 0 && jtmStation < nStSlots else { return UnsafeBufferPointer(start: nil, count: 0) }
        let a = Int(stOffsets[jtmStation]), b = Int(stOffsets[jtmStation + 1])
        return UnsafeBufferPointer(start: stRecs.advanced(by: a), count: b - a)
    }

    @inline(__always)
    public func stationRecordHasLine(_ rec: StRec, lineIdx: LineIndex) -> Bool {
        let start = Int(rec.linesStart)
        for i in 0..<Int(rec.linesCount) where Int(stLines[start + i]) == lineIdx { return true }
        return false
    }

    /// Drawn lines of a station record (ascending).
    public func lines(of rec: StRec) -> [LineIndex] {
        (0..<Int(rec.linesCount)).map { Int(stLines[Int(rec.linesStart) + $0]) }
    }

    /// Locate the packed station vertex by its exact quantised identity, before
    /// applying any datum shift. Keep searches local even on very long sections.
    public func stationVertex(_ record: StRec, section: Int, near cm: Int32, interpolate: Bool) -> Int32? {
        guard hasSection(section) else { return nil }
        let meta = secMeta[section]
        var lo = Int(meta.firstVert)
        let end = lo + Int(meta.count)
        var hi = end
        let lower = Int(cm) - 30_000, upper = Int(cm) + 30_000
        while lo < hi {
            let mid = (lo + hi) / 2
            if verts[mid].cumCm < lower { lo = mid + 1 } else { hi = mid }
        }
        var best: Int32?
        for index in lo..<end {
            let vertex = verts[index]
            if vertex.cumCm > upper { break }
            if vertex.qx == record.qx, vertex.qy == record.qy,
               best.map({ abs(Int($0) - Int(cm)) > abs(Int(vertex.cumCm) - Int(cm)) }) ?? true {
                best = vertex.cumCm
            }
        }
        // A line-matched station can fall between two retained vertices.
        // Permit sub-metre simplification error on that section only.
        guard best == nil, interpolate else { return best }
        let target = Self.mp(qx: record.qx, qy: record.qy)
        var tolerance = Geo.worldMapPoints * Geo.worldUnitsPerMetre(latitudeDegrees: Geo.latitudeDegrees(mapY: target.y))
        for i in max(Int(meta.firstVert) + 1, lo)..<end {
            let a = verts[i - 1], b = verts[i]
            if a.cumCm > upper { break }
            let start = Self.mp(a), delta = Self.mp(b) - start
            let length2 = simd_length_squared(delta)
            // Vertices spanning a platform can share its mileage even
            // though the displayed coordinates are distinct.
            guard length2 > 0, b.cumCm >= a.cumCm else { continue }
            let t = max(0, min(1, simd_dot(target - start, delta) / length2))
            let distance = simd_distance(start + t * delta, target)
            let offset = Int(a.cumCm) + Int((t * Double(Int(b.cumCm) - Int(a.cumCm))).rounded())
            if distance < tolerance, lower <= offset, offset <= upper {
                tolerance = distance
                best = Int32(offset)
            }
        }
        return best
    }

    /// The offline anchor of a JTM station: the record on `preferredLineIdx`, in its zoom window, with lines, in that order.
    /// Display datum when `appliesGCJ02Shift` (the record choice itself is datum-free).
    public func stationAnchor(_ jtmStation: Int, preferredLineIdx: LineIndex?, styleZoom: Double) -> Vec2? {
        let recs = stationRecords(jtmStation)
        guard !recs.isEmpty else { return nil }
        var bestIdx = 0, bestScore = -1
        let zF = Float(styleZoom)
        for i in 0..<recs.count {
            let r = recs[i]
            var sc = 0
            if let l = preferredLineIdx, stationRecordHasLine(r, lineIdx: l) { sc += 8 }
            if zF >= r.minZ && zF < r.maxZ { sc += 4 }
            if r.linesCount > 0 { sc += 1 }
            if sc > bestScore { bestScore = sc; bestIdx = i }
        }
        return shifted(Self.mp(qx: recs[bestIdx].qx, qy: recs[bestIdx].qy))
    }

    // MARK: Era sections (closed lines)

    private func eraIndex(_ sec: Int) -> Int? {
        var lo = 0, hi = nEraSecs - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1, id = Int(eraSecMeta[mid].secId)
            if id == sec { return mid }
            if id < sec { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    /// Bounds of an era section (display datum when `appliesGCJ02Shift`); nil when the
    /// pack has no such section.
    public func eraBounds(_ sec: Int) -> Rect2? {
        eraIndex(sec).map { let m = eraSecMeta[$0]; return shifted(Self.box(m.minX, m.minY, m.maxX, m.maxY)) }
    }

    /// Vertices of an era section covering `[loCm, hiCm]` (whole vertices, not interpolated), thinned to `lod`;
    /// every point in display datum when `appliesGCJ02Shift`.
    public func eraSubPolyline(sec: Int, loCm: Int, hiCm: Int, reversed: Bool, lod: Int) -> [Vec2] {
        guard let e = eraIndex(sec) else { return [] }
        let meta = eraSecMeta[e]
        let n = Int(meta.count), f = Int(meta.firstVert)
        guard n >= 2 else { return [] }
        let i0: Int, i1: Int
        if loCm <= 0 && hiCm >= Int(meta.lenCm) {
            i0 = 0; i1 = n - 1
        } else {
            var l = 0, h = n
            while l < h { let m = (l + h) >> 1; if loCm < Int(eraVerts[f + m].cumCm) { h = m } else { l = m + 1 } }
            let right = l
            l = 0; h = n
            while l < h { let m = (l + h) >> 1; if Int(eraVerts[f + m].cumCm) < hiCm { l = m + 1 } else { h = m } }
            let left = l
            var a = max(0, min(n - 1, right - 1)), b = max(0, min(n - 1, left))
            if b <= a { b = min(a + 1, n - 1); a = b - 1 }
            i0 = a; i1 = b
        }
        var out: [Vec2] = []
        out.reserveCapacity(i1 - i0 + 1)
        for v in (f + i0)...(f + i1) where v == f + i0 || v == f + i1 || lod >= Self.lodCount || Int(eraVertTags[v]) <= lod {
            out.append(Self.mp(eraVerts[v]))
        }
        let display = out.map { shifted($0) }
        return reversed ? display.reversed() : display
    }

    // MARK: Trips

    /// Bounds of a trip from its record's packed fields, shifted corner-wise to display
    /// datum when `appliesGCJ02Shift` (the record fields themselves stay packed).
    public func tripBounds(_ t: Trip) -> Rect2 { shifted(Self.box(t.minX, t.minY, t.maxX, t.maxY)) }
    public func refs(of t: Trip) -> UnsafeBufferPointer<Ref> {
        UnsafeBufferPointer(rebasing: refs[Int(t.refsStart)..<Int(t.refsStart) + Int(t.refsCount)])
    }
    public func gaps(of t: Trip) -> UnsafeBufferPointer<Gap> {
        UnsafeBufferPointer(rebasing: gaps[Int(t.gapsStart)..<Int(t.gapsStart) + Int(t.gapsCount)])
    }
    public func stops(of t: Trip) -> UnsafeBufferPointer<Stop> {
        UnsafeBufferPointer(rebasing: stops[Int(t.stopsStart)..<Int(t.stopsStart) + Int(t.stopsCount)])
    }
    public func passes(of t: Trip) -> UnsafeBufferPointer<Pass> {
        UnsafeBufferPointer(rebasing: passes[Int(t.passesStart)..<Int(t.passesStart) + Int(t.passesCount)])
    }

    // MARK: Compiler tables (v2; section lengths read the v1 tables)

    /// Length along a section slot in centimetres (`SecMeta.lenCm`, or
    /// `EraSecMeta.lenCm` for era slots ≥ `eraMin`); 0 for an unknown slot.
    /// Works on v1 packs too — the lengths were always stored there.
    public func sectionLengthCm(_ slot: Int32) -> Int32 {
        if slot >= Int32(Self.eraMin) { return eraIndex(Int(slot)).map { eraSecMeta[$0].lenCm } ?? 0 }
        guard slot >= 0, Int(slot) < nSecSlots else { return 0 }
        return secMeta[Int(slot)].lenCm
    }

    /// Pool bytes of a string entry (v2 packs only).
    private func poolSlice(_ off: UInt32, _ len: UInt32) -> [UInt8] {
        guard let stringPool, Int(off) + Int(len) <= stringPoolBytes else { return [] }
        let p = stringPool.advanced(by: Int(off)).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: p, count: Int(len)))
    }

    /// Zero-copy lexicographic UTF-8 comparison of a string-pool slice against `target`.
    @inline(__always)
    private func cmpPoolBytes(off: UInt32, len: UInt32, against target: UnsafeBufferPointer<UInt8>) -> Int {
        guard let stringPool, Int(off) + Int(len) <= stringPoolBytes else { return target.isEmpty ? 0 : -1 }
        let p = stringPool.advanced(by: Int(off))
        let aLen = Int(len), bLen = target.count
        let n = min(aLen, bLen)
        if n > 0, let base = target.baseAddress {
            let c = memcmp(p, base, n)
            if c != 0 { return c < 0 ? -1 : 1 }
        }
        return aLen == bLen ? 0 : (aLen < bLen ? -1 : 1)
    }

    /// Lexicographic UTF-8 byte comparison of an entry against `target`.
    @inline(__always)
    private func cmpStrEntry(_ e: StrEntry, _ target: UnsafeBufferPointer<UInt8>) -> Int {
        cmpPoolBytes(off: e.off, len: e.len, against: target)
    }

    /// First entry whose string ≥ `target` (entries sorted by string bytes).
    private func strLowerBound(_ table: UnsafePointer<StrEntry>?, _ n: Int, _ target: UnsafeBufferPointer<UInt8>) -> Int {
        guard let table else { return 0 }
        var lo = 0, hi = n
        while lo < hi {
            let mid = (lo + hi) >> 1
            if cmpStrEntry(table[mid], target) < 0 { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private func lookupStr(_ table: UnsafePointer<StrEntry>?, _ n: Int, _ s: String) -> Int32? {
        guard let table, n > 0 else { return nil }
        var copy = s
        return copy.withUTF8 { buf in
            let i = strLowerBound(table, n, buf)
            guard i < n, cmpStrEntry(table[i], buf) == 0 else { return nil }
            return table[i].value
        }
    }

    /// Pack slot for a source interval code (`lineID@stationA:stationB`).
    /// Exact match only: codes carrying a `~n` occurrence suffix (the same
    /// station pair twice on one line) miss unless the builder emitted them.
    /// nil on v1 packs and on a miss.
    public func slot(forIntervalCode code: String) -> Int32? {
        lookupStr(intervalCodes, nIntervalCodes, code)
    }

    /// Ordered section-chain pieces for a source interval code, in the
    /// code's sorted-endpoint (A→B) direction; a caller travelling B→A
    /// reverses the pieces and swaps each piece's cm. JP intervals span
    /// several sub-interval pack sections, so a chain usually has more
    /// than one piece; TW/HK/MO chains are single-piece. Exact match only
    /// (including any `~n` occurrence suffix). Empty on v1 packs, on
    /// pre-v2.1 v2 packs without the sub-table, and on a miss.
    public func intervalChain(forCode code: String) -> [(slot: Int32, line: Int32, startCm: Int32, endCm: Int32)] {
        guard let entries = intervalChainEntries, let pieces = intervalChainPieces,
              nIntervalChainEntries > 0 else { return [] }
        var copy = code
        let i: Int = copy.withUTF8 { buf in
            let idx = strLowerBound(entries, nIntervalChainEntries, buf)
            return (idx < nIntervalChainEntries && cmpStrEntry(entries[idx], buf) == 0) ? idx : -1
        }
        guard i >= 0 else {
            return code == Self.umekitaCode ? umekitaChain() : []
        }
        let start = Int(entries[i].value)
        let end = i + 1 < nIntervalChainEntries ? Int(entries[i + 1].value) : nIntervalChainPieces
        guard start >= 0, end >= start, end <= nIntervalChainPieces else { return [] }
        return (start..<end).map { j in
            let p = pieces[j]
            return (slot: p.slot, line: p.line, startCm: p.startCm, endCm: p.endCm)
        }
    }

    // The JP pack contains the Umeda freight approach but its interval
    // index stops at Osaka. Use only the reviewed section layout, and let
    // an indexed chain supersede this compatibility entry in newer packs.
    private static let umekitaCode = "jp-西日本旅客鉄道-東海道線-2@006911:007068"

    private func umekitaChain() -> [(slot: Int32, line: Int32, startCm: Int32, endCm: Int32)] {
        guard let north = intervalChain(forCode: "jp-西日本旅客鉄道-東海道線@006911:007068").first,
              let south = intervalChain(forCode: "jp-西日本旅客鉄道-東海道線-2@007068:007091").first,
              north.slot == 8968, north.endCm == 0, south.slot == 21868,
              north.line == south.line, sectionLengthCm(21874) == 22311,
              sectionLengthCm(21867) == 351272 else { return [] }
        let line = north.line
        return [north, (21874, line, 22311, 0), (21867, line, 0, 351272),
                (south.slot, line, 0, south.startCm)]
    }

    // MARK: Enumeration (pack-native solver graph builds)

    private func poolString(_ e: StrEntry) -> String {
        String(decoding: poolSlice(e.off, e.len), as: UTF8.self)
    }

    /// Every interval-chain code in the pack (`lineID@stationA:stationB[~n]`,
    /// sorted-endpoint form), in table order (sorted by code bytes). Empty on
    /// v1 packs and pre-v2.1 v2 packs without the chain sub-table.
    public func allIntervalChainCodes() -> [String] {
        guard let entries = intervalChainEntries, nIntervalChainEntries > 0 else { return [] }
        var codes = (0..<nIntervalChainEntries).map { poolString(entries[$0]) }
        if !umekitaChain().isEmpty {
            var key = Self.umekitaCode
            let index = key.withUTF8 { strLowerBound(entries, nIntervalChainEntries, $0) }
            if index == codes.count || codes[index] != Self.umekitaCode {
                codes.insert(Self.umekitaCode, at: index)
            }
        }
        return codes
    }

    /// Every (`lineID` string, pack line int) pair in the v2 `lineIDs` table,
    /// in table order. Empty on v1 packs.
    public func allLineIDs() -> [(lineID: String, lineInt: Int32)] {
        guard let table = lineIDs, nLineIDs > 0 else { return [] }
        return (0..<nLineIDs).map { (lineID: poolString(table[$0]), lineInt: table[$0].value) }
    }

    /// Every current line name in the v2 `curLineNames` table: the pack's
    /// sorted set of NFKC-normalised display line names. The table is sorted
    /// by name and carries no line-int column (builder `cur_line_names`), so
    /// names cannot be indexed by line int; membership/similarity only.
    public func allCurLineNames() -> [String] {
        guard let table = curLineNames, nCurLineNames > 0 else { return [] }
        return (0..<nCurLineNames).map {
            String(decoding: poolSlice(table[$0].off, table[$0].len), as: UTF8.self)
        }
    }

    /// Every platform row for one station slot, in table order (sorted by
    /// (station, slot, line)): `(slot, line, offCm)` with `offCm` in the
    /// slot's canonical orientation. Empty on v1 packs / unknown station.
    public func platformEntries(station: Int32) -> [(slot: Int32, line: Int32, offCm: Int32)] {
        guard let table = platforms, nPlatforms > 0, station >= 0 else { return [] }
        var lo = 0, hi = nPlatforms
        while lo < hi {
            let mid = (lo + hi) >> 1
            if table[mid].station < station { lo = mid + 1 } else { hi = mid }
        }
        var out: [(slot: Int32, line: Int32, offCm: Int32)] = []
        while lo < nPlatforms, table[lo].station == station {
            let e = table[lo]
            out.append((slot: e.slot, line: e.line, offCm: e.offCm))
            lo += 1
        }
        return out
    }

    /// Era-validity windows `[fromInt, toInt)` (YYYYMMDD ints, 0 = open
    /// bound) for one era slot. Empty for current slots and on v1 packs.
    public func eraValidity(slot: Int32) -> [(fromInt: Int32, toInt: Int32)] {
        guard let table = eraValidity, nEraValidity > 0 else { return [] }
        var lo = 0, hi = nEraValidity
        while lo < hi {
            let mid = (lo + hi) >> 1
            if table[mid].sec < slot { lo = mid + 1 } else { hi = mid }
        }
        var out: [(fromInt: Int32, toInt: Int32)] = []
        while lo < nEraValidity, table[lo].sec == slot {
            out.append((fromInt: table[lo].fromInt, toInt: table[lo].toInt))
            lo += 1
        }
        return out
    }

    /// Platform offset (cm, slot-canonical orientation) of a station on a
    /// slot under one line; nil when the station has no platform there.
    /// Era slots are covered by the builder's era-station rows. nil on v1.
    public func platformOffsetCm(station: Int32, slot: Int32, line: Int32) -> Int32? {
        guard let platforms else { return nil }
        var lo = 0, hi = nPlatforms
        while lo < hi {
            let mid = (lo + hi) >> 1
            let e = platforms[mid]
            if (e.station, e.slot, e.line) < (station, slot, line) { lo = mid + 1 } else { hi = mid }
        }
        guard lo < nPlatforms else { return nil }
        let e = platforms[lo]
        return (e.station, e.slot, e.line) == (station, slot, line) ? e.offCm : nil
    }

    /// Station slot (the `nStSlots` index `stationRecords(_:)` takes) for a
    /// source station code. `region` is accepted for the caller's benefit
    /// and ignored: a pack is built per region, and in the combined pack the
    /// regional code spaces are disjoint (JP numeric vs prefixed ids).
    /// nil on v1 packs and on a miss.
    public func stationSlot(forN02Code code: String, region: String = "") -> Int32? {
        lookupStr(stationCodes, nStationCodes, code)
    }

    /// Integer pack line id for a source line id string; -1 on a miss
    /// (including v1 packs), matching the compiled-trip adapter's fallback.
    public func n02LineInt(forLineID lineID: String) -> Int32 {
        lookupStr(lineIDs, nLineIDs, lineID) ?? -1
    }

    /// Era slot (≥ `eraMin`) for a section's history ids: the lowest era
    /// section id registered for the first id (in argument order) that has
    /// one. Several era sections can share one history id (consecutive
    /// pieces of one closed line); a single slot cannot represent all of
    /// them, so intervals reaching past the first piece fail their platform
    /// lookup and degrade to a gap in the adapter. nil on v1 / no match.
    public func eraSlot(forHistoryIDs historyIDs: [String]) -> Int32? {
        for id in historyIDs {
            if let v = lookupStr(eraHist, nEraHist, id) { return v }
        }
        return nil
    }

    private static func dateInt(_ s: String) -> Int32? {
        var digits = ""
        for ch in s where ch.isNumber {
            digits.append(ch)
            if digits.count == 8 { break }
        }
        guard digits.count == 8 else { return nil }
        return Int32(digits)
    }

    /// Fallback map point of a station slot, optionally dated / line-scoped —
    /// the builder's `resolve_station_point` rule, evaluated over the pack's
    /// pre-matched era overrides: with no date the current point; with a
    /// date, the best override whose validity window covers it (era-section
    /// rows rank before relocated rows, then by distance ≤ 1500 m), skipping
    /// rows scoped to a different current line; else the current point.
    /// nil on v1 packs, for an unknown slot, or a slot with no point.
    /// The returned point is in display datum when `appliesGCJ02Shift` (both the current
    /// point and any chosen override); the override ranking itself is datum-free.
    public func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)? {
        guard packVersion == 2, let fallbackDefaults, ord >= 0, Int(ord) < nFallbackDefaults else { return nil }
        let dft = fallbackDefaults[Int(ord)]
        let current: Vec2? = dft.qx == Self.noFallback ? nil : shifted(Self.mp(qx: dft.qx, qy: dft.qy))
        guard let date, let day = Self.dateInt(date) else {
            return current.map { (x: $0.x, y: $0.y) }
        }
        guard let fallbackOverrides, nFallbackOverrides > 0 else {
            return current.map { (x: $0.x, y: $0.y) }
        }
        // Override range for this station (sorted by station).
        var lo = 0, hi = nFallbackOverrides
        while lo < hi {
            let mid = (lo + hi) >> 1
            if fallbackOverrides[mid].station < ord { lo = mid + 1 } else { hi = mid }
        }
        var end = lo
        while end < nFallbackOverrides && fallbackOverrides[end].station == ord { end += 1 }
        let queryName = lineName.map { ($0 as NSString).precomposedStringWithCompatibilityMapping }
        var best: (rank: Int32, dist: Int32, row: FallbackOverride)?
        for i in lo..<end {
            let row = fallbackOverrides[i]
            if row.fromInt != 0 && day < row.fromInt { continue }
            if row.toInt != 0 && day >= row.toInt { continue }
            if row.eraSec < Int32(Self.eraMin) {
                // Relocated rows need era validity covering the date (binary search on sorted eraValidity).
                var ok = false
                if let eraValidity, nEraValidity > 0 {
                    var vlo = 0, vhi = nEraValidity
                    while vlo < vhi {
                        let mid = (vlo + vhi) >> 1
                        if eraValidity[mid].sec < row.eraSec { vlo = mid + 1 } else { vhi = mid }
                    }
                    while vlo < nEraValidity, eraValidity[vlo].sec == row.eraSec {
                        let v = eraValidity[vlo]
                        if (v.fromInt == 0 || v.fromInt <= day) && (v.toInt == 0 || day < v.toInt) { ok = true; break }
                        vlo += 1
                    }
                }
                if !ok { continue }
            }
            if let queryName {
                let rowName = String(decoding: poolSlice(row.nameOff, UInt32(row.nameLen)), as: UTF8.self)
                if rowName != queryName && curLineNameInPool(rowName) { continue }
            }
            let rank: Int32 = row.eraSec >= Int32(Self.eraMin) ? 0 : 1
            if best == nil || (rank, row.distCm) < (best!.rank, best!.dist) { best = (rank, row.distCm, row) }
        }
        if let best {
            let p = shifted(Self.mp(qx: best.row.qx, qy: best.row.qy))
            return (x: p.x, y: p.y)
        }
        return current.map { (x: $0.x, y: $0.y) }
    }

    // MARK: Old curated data (v2.2 ODT1; empty/nil on packs without the sub-table)

    private func odtSlice(_ off: UInt32, _ len: UInt32) -> [UInt8] {
        guard let odtPool, Int(off) + Int(len) <= odtPoolBytes else { return [] }
        let p = odtPool.advanced(by: Int(off)).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: p, count: Int(len)))
    }

    private func odtString(_ off: UInt32, _ len: UInt32) -> String {
        len == 0 ? "" : String(decoding: odtSlice(off, len), as: UTF8.self)
    }

    /// Every limited-express pattern converted from the legacy catalog, in
    /// pack order. Empty on v1 packs and packs without the v2.2 sub-table.
    public func oldDataPatterns() -> [OldDataPattern] {
        guard let table = oldPatterns, let lines = oldPatternLines, let stops = oldPatternStops,
              let via = oldPatternVia, let numbers = oldPatternNumbers, nOldPatterns > 0 else { return [] }
        return (0..<nOldPatterns).map { i in
            let p = table[i]
            let lineRange = Int(p.lineFirst)..<(Int(p.lineFirst) + Int(p.lineCount))
            let stopRange = Int(p.stopFirst)..<(Int(p.stopFirst) + Int(p.stopCount))
            let viaRange = Int(p.viaFirst)..<(Int(p.viaFirst) + Int(p.viaCount))
            let numRange = Int(p.numFirst)..<(Int(p.numFirst) + Int(p.numCount))
            return OldDataPattern(
                name: odtString(p.nameOff, p.nameLen),
                serviceId: odtString(p.serviceOff, p.serviceLen),
                company: odtString(p.companyOff, p.companyLen),
                fromInt: p.fromInt, toInt: p.toInt,
                lineKeys: lineRange.map { odtString(lines[$0].off, lines[$0].len) },
                lineInts: lineRange.map { lines[$0].lineInt },
                stopOrds: stopRange.filter { stops[$0].optional == 0 }.map { stops[$0].stationOrd },
                optionalStopOrds: stopRange.filter { stops[$0].optional != 0 }.map { stops[$0].stationOrd },
                viaOrds: viaRange.map { via[$0] },
                numbers: numRange.map {
                    OldDataPatternNumber(number: numbers[$0].number,
                                         fromInt: numbers[$0].fromInt, toInt: numbers[$0].toInt)
                })
        }
    }

    /// Every through-service join in the pack, in table order. Empty without ODT1.
    public func throughServices() -> [OldDataThroughService] {
        guard let table = oldThrough, nOldThrough > 0 else { return [] }
        return (0..<nOldThrough).map { i in
            let t = table[i]
            return OldDataThroughService(
                fromLineKey: odtString(t.fromOff, t.fromLen), fromLineInt: t.fromLineInt,
                toLineKey: odtString(t.toOff, t.toLen), toLineInt: t.toLineInt,
                fromStationOrd: t.fromStationOrd, toStationOrd: t.toStationOrd,
                fromInt: t.fromInt, toInt: t.toInt)
        }
    }

    /// Every reviewed paired-track row in the pack, in table order. Empty without ODT1.
    public func pairedTracks() -> [OldDataPairedTrack] {
        guard let table = oldPaired, nOldPaired > 0 else { return [] }
        func opt(_ off: UInt32, _ len: UInt32) -> String? { len == 0 ? nil : odtString(off, len) }
        return (0..<nOldPaired).map { i in
            let p = table[i]
            return OldDataPairedTrack(
                pairedLineKey: odtString(p.pairedOff, p.pairedLen),
                parentLineKey: odtString(p.parentOff, p.parentLen),
                upLineKey: opt(p.upOff, p.upLen), downLineKey: opt(p.downOff, p.downLen),
                sharedLineKey: opt(p.sharedOff, p.sharedLen),
                fromStationOrd: p.fromStationOrd, toStationOrd: p.toStationOrd,
                pairConfirmed: p.flags & 1 != 0, directionConfirmed: p.flags & 2 != 0)
        }
    }

    /// Direction row for one station on one pack line: signed cm from the
    /// component origin (down = increasing; negative = behind an interior
    /// origin), the origin station ord, and the evidence source code
    /// (0 signage, 1 infobox, 2 calibration, 3 package order, 4 JR-toward-Tokyo).
    /// nil on v1 packs, without ODT1, and when the station has no row.
    public func lineDirection(lineInt: Int32, stationOrd: Int32) -> (ordCm: Int32, originOrd: Int32, sourceCode: Int32)? {
        guard let table = oldDirection, nOldDirection > 0 else { return nil }
        var lo = 0, hi = nOldDirection
        while lo < hi {
            let mid = (lo + hi) >> 1
            let e = table[mid]
            if (e.lineInt, e.stationOrd) < (lineInt, stationOrd) { lo = mid + 1 } else { hi = mid }
        }
        guard lo < nOldDirection, table[lo].lineInt == lineInt, table[lo].stationOrd == stationOrd else { return nil }
        let e = table[lo]
        return (e.ordCm, e.originOrd, e.sourceCode)
    }

    /// Canonical name + aliases for one station ord (canonical first).
    /// Empty on v1 packs, without ODT1, and for stations with no names.
    public func stationNames(ord: Int32) -> [String] {
        guard let entries = oldStationNameEntries, let strings = oldNameStrings,
              nOldStationNameEntries > 0 else { return [] }
        var lo = 0, hi = nOldStationNameEntries
        while lo < hi {
            let mid = (lo + hi) >> 1
            if entries[mid].stationOrd < ord { lo = mid + 1 } else { hi = mid }
        }
        guard lo < nOldStationNameEntries, entries[lo].stationOrd == ord else { return [] }
        let e = entries[lo]
        return (0..<Int(e.count)).map {
            let r = strings[Int(e.first) + $0]
            return odtString(r.off, r.len)
        }
    }

    private func curLineNameInPool(_ name: String) -> Bool {
        guard let curLineNames, nCurLineNames > 0 else { return false }
        var copy = name
        return copy.withUTF8 { buf in
            var lo = 0, hi = nCurLineNames
            while lo < hi {
                let mid = (lo + hi) >> 1
                let e = curLineNames[mid]
                let c = cmpPoolBytes(off: e.off, len: e.len, against: buf)
                if c < 0 { lo = mid + 1 } else if c > 0 { hi = mid } else { return true }
            }
            return false
        }
    }
}
