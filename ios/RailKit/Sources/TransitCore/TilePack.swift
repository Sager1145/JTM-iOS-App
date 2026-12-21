import Compression
import Foundation
import simd

// TilePack.swift (unit TILE, docs/rebuild-spec/TILE-DESIGN.md §2, docs/jtm-fit/H-TILEPACK-DEDUPE.md):
// Memory-mapped deduplicated v7 tile pack.
// - Pack-level string pool, station template pool, attribute/placement pools, link signature pool,
//   and per-level node/link/station tables live in an LZFSE-compressed index decoded once at init.
// - Tile blobs carry only per-tile topology/piece deltas and context-piece tangent stubs, packed into 4×4 spatial LZFSE
//   blocks with a small thread-safe decoded-block LRU cache so every `decode(key)` is O(1), self-contained, and zero-DP.

// MARK: - Errors

public enum TilePackError: Error, CustomStringConvertible, Equatable {
    case notATilePack
    case unsupportedVersion(Int)
    case truncated(String)
    case corrupt(String)

    public var description: String {
        switch self {
        case .notATilePack: return "not a tile pack (magic ≠ RLPK)"
        case .unsupportedVersion(let v): return "unsupported tile pack version \(v) (expected \(TilePack.version))"
        case .truncated(let at): return "truncated tile pack (\(at))"
        case .corrupt(let m): return "corrupt tile pack: \(m)"
        }
    }
}

// MARK: - LZFSE framing

enum TilePackCodec {
    static func decompress(_ src: UnsafeRawBufferPointer, uncompressedCount: Int) throws -> Data {
        if uncompressedCount == 0 { return Data() }
        guard let srcBase = src.baseAddress, src.count > 0 else {
            throw TilePackError.truncated("compressed block empty for \(uncompressedCount) bytes")
        }
        // Provide 64 bytes of output slack so Apple's LZFSE decoder never hits exact-boundary early stop.
        let dstCap = uncompressedCount + 64
        var out = Data(count: dstCap)
        let decoded = out.withUnsafeMutableBytes { dstBuf -> Int in
            guard let dstBase = dstBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(dstBase, dstCap, srcBase.assumingMemoryBound(to: UInt8.self), src.count,
                                             nil, COMPRESSION_LZFSE)
        }
        guard decoded == uncompressedCount else {
            throw TilePackError.corrupt("LZFSE decode produced \(decoded) bytes (expected \(uncompressedCount))")
        }
        out.removeSubrange(uncompressedCount..<dstCap)
        return out
    }
}

// MARK: - Binary cursor

struct ByteReader {
    let base: UnsafeRawBufferPointer
    private(set) var pos = 0

    init(_ base: UnsafeRawBufferPointer, offset: Int = 0) { self.base = base; self.pos = offset }
    var remaining: Int { base.count - pos }
    var atEnd: Bool { pos == base.count }

    private mutating func need(_ n: Int) throws {
        guard n >= 0, pos + n <= base.count else {
            throw TilePackError.truncated("read of \(n) bytes at \(pos) of \(base.count)")
        }
    }

    mutating func u8() throws -> UInt8 { try need(1); defer { pos += 1 }; return base[pos] }
    mutating func u16() throws -> UInt16 { try need(2); defer { pos += 2 }; return loadLE(UInt16.self) }
    mutating func u32() throws -> UInt32 { try need(4); defer { pos += 4 }; return loadLE(UInt32.self) }
    mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    mutating func u64() throws -> UInt64 { try need(8); defer { pos += 8 }; return loadLE(UInt64.self) }
    mutating func f32() throws -> Float { Float(bitPattern: try u32()) }
    mutating func f64() throws -> Double { Double(bitPattern: try u64()) }

    mutating func varint() throws -> UInt64 {
        var out: UInt64 = 0, shift: UInt64 = 0
        while true {
            let b = try u8()
            out |= UInt64(b & 0x7f) << shift
            if b & 0x80 == 0 { return out }
            shift += 7
            guard shift < 64 else { throw TilePackError.corrupt("varint longer than 10 bytes at \(pos)") }
        }
    }

    mutating func count() throws -> Int {
        let v = try varint()
        guard v <= UInt64(Int32.max) else { throw TilePackError.corrupt("count \(v) at \(pos) out of range") }
        return Int(v)
    }

    mutating func count(minBytes: Int) throws -> Int {
        let n = try count()
        guard minBytes <= 0 || n <= remaining / minBytes else {
            throw TilePackError.corrupt("count \(n) exceeds remaining bytes at \(pos)")
        }
        return n
    }

    mutating func zigzag() throws -> Int64 {
        let u = try varint()
        return Int64(bitPattern: (u >> 1) ^ (0 &- (u & 1)))
    }

    mutating func string() throws -> String {
        let n = try count()
        try need(n)
        let slice = UnsafeRawBufferPointer(rebasing: base[pos..<(pos + n)])
        pos += n
        guard let s = String(bytes: slice, encoding: .utf8) else { throw TilePackError.corrupt("invalid UTF-8 at \(pos)") }
        return s
    }

    mutating func slice(_ n: Int) throws -> UnsafeRawBufferPointer {
        try need(n)
        defer { pos += n }
        return UnsafeRawBufferPointer(rebasing: base[pos..<(pos + n)])
    }

    private func loadLE<T: FixedWidthInteger>(_ type: T.Type) -> T {
        var v: T = 0
        withUnsafeMutableBytes(of: &v) { dst in
            for i in 0..<MemoryLayout<T>.size { dst[i] = base[pos + i] }
        }
        return T(littleEndian: v)
    }
}

// MARK: - Pack

public final class TilePack: @unchecked Sendable {
    public static let magic: [UInt8] = Array("RLPK".utf8)
    /// Version 7: pack-level deduplicated string/node/link/station/signature tables (dead N02 & provenance stripped) + context-piece stubs + 4×4 spatial LZFSE blocks.
    public static let version = 7
    public static let quantumLog2 = 16
    public static let quantum = Double(1 << quantumLog2)
    static let headerSize = 32
    static let languages = ["ja", "en", "zh-Hans", "zh-Hant"]

    /// Grid size of a level zoom (Z-4): 4095 for zoom ≤ 11, else 8191.
    public static func grid(zoom: Int) -> Int { zoom <= 11 ? 4095 : 8191 }

    public struct LevelInfo: Equatable, Sendable {
        public let zoom: Int
        public let grid: Int
        public let x0: Int32, y0: Int32, x1: Int32, y1: Int32
        public let tileCount: Int
        public let nodes: Int
        public let links: Int
        public let pieces: Int
        public let homeStations: Int
        public let vertices: Int
    }

    public struct Entry: Equatable, Sendable {
        public let key: TileKey
        public let offset: UInt64
        public let length: Int
        public let pieces: Int
        public let stations: Int
    }

    struct LinkSignature: Sendable {
        let relations: [LineIndex]
        let mergeGroups: [[LineIndex]]
        let appleOrder: [LineIndex]
    }

    struct LevelLinkDef: Sendable {
        let id: String
        let from: Int
        let to: Int
        let sigIndex: Int
    }

    struct StationTemplate: Sendable {
        let id: String
        let transitId: String?
        let name: String
        let nameEn: String
        let point: Vec2
        let lines: [LineIndex]
        let attributes: [Int: Int]
        let minZoomRank: Float
        let maxZoomRank: Float
        let specialFlag: Bool
        let labelSuppressed: Bool
        let labelPlacements: [Int: [LabelAnchor]]
        let ownLabel: Bool
        let mod2: Bool
        let nameRef: Int32
    }

    struct LevelStationDef: Sendable {
        let templateIndex: Int
        let parent: Int?
    }

    struct BlockMeta: Sendable {
        let fileOffset: UInt64
        let storedLength: Int
        let rawLength: Int
        let compressed: Bool
    }

    struct TileMeta: Sendable {
        let x: Int32
        let y: Int32
        let blockIndex: Int
        let offsetInBlock: Int
        let length: Int
        let ownPieces: Int
        let homeStations: Int
    }

    final class LevelContext: @unchecked Sendable {
        let zoom: Int
        let grid: Int
        let nodes: [GraphNode]
        let links: [LevelLinkDef]
        let signatures: [LinkSignature]
        let templates: [StationTemplate]
        let stations: [LevelStationDef]
        let blocks: [BlockMeta]
        let tiles: [TileMeta]

        init(zoom: Int, grid: Int, nodes: [GraphNode], links: [LevelLinkDef], signatures: [LinkSignature],
             templates: [StationTemplate], stations: [LevelStationDef], blocks: [BlockMeta], tiles: [TileMeta]) {
            self.zoom = zoom
            self.grid = grid
            self.nodes = nodes
            self.links = links
            self.signatures = signatures
            self.templates = templates
            self.stations = stations
            self.blocks = blocks
            self.tiles = tiles
        }
    }

    private final class BlockCache: @unchecked Sendable {
        private let lru: TileCache<Int, Data>
        init(budgetBytes: Int = 32 << 20) { lru = TileCache(budget: budgetBytes) }
        func get(_ key: Int) -> Data? { lru.value(for: key) }
        func put(_ key: Int, _ data: Data) { lru.insert(data, for: key, cost: max(1, data.count)) }
    }

    public let levels: [LevelInfo]
    public let offered: [Int]
    /// Display-space bounds: GCJ-02-shifted only when the host opted in for a TW/HK/MO pack
    /// (`appliesGCJ02Shift`), WGS84 packed bounds otherwise.
    public let bounds: Rect2
    public let lines: [GraphLine]
    /// Region resolved for this pack ("jp"/"tw"/"hk"/"mo") from the filename (`init(url:)`)
    /// or, failing that, from the pack bounds; nil when neither identifies it (audit A4).
    /// This identification is unchanged by the probe gate: a TW pack reports "tw" whether
    /// or not the host asked for the shift.
    public let datumRegion: String?
    /// The EFFECTIVE GCJ-02 display shift: the init flag AND a TW/HK/MO region
    /// (`DatumShift.appliesShift`). True only when decoded coordinates carry the one-time
    /// shift; Japan, unidentified and opted-out packs decode bit-for-bit as packed.
    /// See DatumShift.swift.
    public let appliesGCJ02Shift: Bool
    public var fileBytes: Int { data.count }

    private let data: Data
    private let strings: [String]
    private let nameEntries: [(mask: UInt8, refs: [Int32])]
    private let levelContexts: [LevelContext]
    private let levelByZoom: [Int: Int]
    private let blockCache = BlockCache()

    /// `appliesGCJ02Shift` is the host's saved probe verdict for this pack's region
    /// (China-service MapKit returns GCJ-02 for TW/HK/MO; global returns WGS84): the
    /// shift is applied only when it is true AND the pack is a TW/HK/MO candidate.
    public convenience init(url: URL, appliesGCJ02Shift: Bool = false) throws {
        // Region from the pack filename ("taiwan.railpack" → "tw", "japan.railpack" → "jp", …);
        // an unrecognised stem falls back to the pack bounds inside the designated init.
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe),
                      regionCodeHint: DatumShift.regionCode(filenameStem: url.deletingPathExtension().lastPathComponent),
                      appliesGCJ02Shift: appliesGCJ02Shift)
    }

    public convenience init(data: Data, appliesGCJ02Shift: Bool = false) throws {
        try self.init(data: data, regionCodeHint: nil, appliesGCJ02Shift: appliesGCJ02Shift)
    }

    init(data: Data, regionCodeHint: String?, appliesGCJ02Shift: Bool) throws {
        self.data = data
        var parsedLevels: [LevelInfo] = []
        var parsedBounds = Rect2.null
        var parsedLines: [GraphLine] = []
        var parsedStrings: [String] = []
        var parsedNames: [(mask: UInt8, refs: [Int32])] = []
        var parsedContexts: [LevelContext] = []
        var parsedRegion: String?
        var parsedShift = false

        let indexData: Data = try data.withUnsafeBytes { raw in
            guard raw.count >= Self.headerSize else { throw TilePackError.notATilePack }
            var h = ByteReader(raw)
            for m in Self.magic where try h.u8() != m { throw TilePackError.notATilePack }
            let version = Int(try h.u16())
            guard version == Self.version else { throw TilePackError.unsupportedVersion(version) }
            let _ = Int(try h.u16()) // levelCount (read again below)
            let indexOffset = Int(try h.u64())
            let indexLength = Int(try h.u64())
            guard try h.u64() == 0 else { throw TilePackError.corrupt("non-zero header flags") }
            guard indexOffset >= Self.headerSize, indexLength >= 5, indexOffset + indexLength <= raw.count else {
                throw TilePackError.truncated("index \(indexOffset)+\(indexLength) of \(raw.count)")
            }
            var ir = ByteReader(UnsafeRawBufferPointer(start: raw.baseAddress?.advanced(by: indexOffset), count: indexLength))
            let compFlag = try ir.u8()
            let rawLen = Int(try ir.u32())
            let payload = try ir.slice(ir.remaining)
            if compFlag == 1 {
                return try TilePackCodec.decompress(payload, uncompressedCount: rawLen)
            } else if compFlag == 0 {
                guard payload.count == rawLen else { throw TilePackError.corrupt("index raw length mismatch") }
                return Data(payload)
            } else {
                throw TilePackError.corrupt("unknown index compression flag \(compFlag)")
            }
        }

        let fileLen = data.count
        try indexData.withUnsafeBytes { idxRaw in
            var r = ByteReader(idxRaw)
            guard Int(try r.u8()) == Self.quantumLog2 else { throw TilePackError.corrupt("quantum") }
            parsedBounds = Rect2(minX: try r.f64(), minY: try r.f64(), maxX: try r.f64(), maxY: try r.f64())
            // Datum seam (A4), decided before any coordinate is stored: filename hint wins,
            // bounds centre is the fallback. The shift then applies exactly once to every
            // coordinate decoded below (bounds here, station templates, level nodes) and, per
            // tile, to piece vertices in PackTile.decode — but only when the host opted in
            // (its probe verdict) AND the region is a TW/HK/MO candidate; otherwise the pack
            // decodes bit-for-bit as packed. Tile keys/indexes are pack addresses, not
            // coordinates, and stay as packed either way.
            parsedRegion = regionCodeHint ?? DatumShift.regionCode(bounds: parsedBounds)
            parsedShift = DatumShift.appliesShift(requested: appliesGCJ02Shift, region: parsedRegion)
            if parsedShift { parsedBounds = DatumShift.shiftedBounds(parsedBounds) }
            let expectedLevels = Int(data.withUnsafeBytes { ByteReader($0, offset: 6) }.base[6]) | (Int(data.withUnsafeBytes { ByteReader($0, offset: 6) }.base[7]) << 8)

            // 1. Global string pool: count, varint lengths, concatenated UTF-8 bytes.
            let strCount = try r.count(minBytes: 1)
            var strLengths = [Int]()
            strLengths.reserveCapacity(strCount)
            var totalStrBytes = 0
            for _ in 0..<strCount {
                let len = try r.count()
                totalStrBytes += len
                strLengths.append(len)
            }
            let utf8Slice = try r.slice(totalStrBytes)
            parsedStrings.reserveCapacity(strCount)
            var uPos = 0
            for len in strLengths {
                let sub = UnsafeRawBufferPointer(rebasing: utf8Slice[uPos..<(uPos + len)])
                uPos += len
                guard let s = String(bytes: sub, encoding: .utf8) else {
                    throw TilePackError.corrupt("invalid UTF-8 in string pool")
                }
                parsedStrings.append(s)
            }
            func str(_ idx: Int) throws -> String {
                guard (0..<parsedStrings.count).contains(idx) else {
                    throw TilePackError.corrupt("string ref \(idx) out of \(parsedStrings.count)")
                }
                return parsedStrings[idx]
            }

            // 2. Multilingual name entries (used by lines and stations).
            let nameCount = try r.count(minBytes: 1)
            parsedNames.reserveCapacity(nameCount)
            for _ in 0..<nameCount {
                let mask = try r.u8()
                guard mask >> Self.languages.count == 0 else {
                    throw TilePackError.corrupt("name language mask \(mask)")
                }
                var refs: [Int32] = []
                refs.reserveCapacity(mask.nonzeroBitCount)
                for bit in 0..<Self.languages.count where mask & (1 << bit) != 0 {
                    let sIdx = try r.count()
                    guard (0..<parsedStrings.count).contains(sIdx) else {
                        throw TilePackError.corrupt("name string ref \(sIdx)")
                    }
                    refs.append(Int32(sIdx))
                }
                parsedNames.append((mask, refs))
            }
            func decodeLineNames(_ ref: Int) throws -> [String: String] {
                guard (0..<parsedNames.count).contains(ref) else {
                    throw TilePackError.corrupt("name ref \(ref)")
                }
                let entry = parsedNames[ref]
                var d: [String: String] = [:]
                d.reserveCapacity(entry.refs.count)
                var k = 0
                for (i, lang) in Self.languages.enumerated() where entry.mask & (1 << i) != 0 {
                    d[lang] = parsedStrings[Int(entry.refs[k])]
                    k += 1
                }
                return d
            }

            // 3. Attribute dictionary pool (shared across lines & stations).
            let attrPoolCount = try r.count(minBytes: 1)
            var attrPool: [[Int: Int]] = []
            attrPool.reserveCapacity(attrPoolCount)
            for _ in 0..<attrPoolCount {
                let ac = try r.count(minBytes: 2)
                var dict: [Int: Int] = [:]
                dict.reserveCapacity(ac)
                for _ in 0..<ac {
                    let k = Int(try r.zigzag()), v = Int(try r.zigzag())
                    dict[k] = v
                }
                attrPool.append(dict)
            }
            func attrSet(_ idx: Int) throws -> [Int: Int] {
                guard (0..<attrPool.count).contains(idx) else {
                    throw TilePackError.corrupt("attr pool ref \(idx)")
                }
                return attrPool[idx]
            }

            // 4. Lines.
            let lineCount = try r.count(minBytes: 8)
            parsedLines.reserveCapacity(lineCount)
            for _ in 0..<lineCount {
                let id = try str(try r.count())
                let name = try str(try r.count())
                let nameEn = try str(try r.count())
                let badgeIdx = try r.count()
                let badge = badgeIdx == 0 ? nil : try str(badgeIdx - 1)
                let system = try r.count()
                let rgba = RGBA8(r: try r.u8(), g: try r.u8(), b: try r.u8(), a: try r.u8())
                let group53 = Int32(try r.zigzag())
                let a10 = try r.zigzag(), a57 = try r.zigzag()
                let routeType = Int(try r.zigzag())
                let minZoom = try r.f32()
                let namesDict = try decodeLineNames(try r.count())
                let flags = try r.u8()
                let attrs = try attrSet(try r.count())
                parsedLines.append(GraphLine(
                    id: id, name: name, nameEn: nameEn, badge: badge, system: system, rgba: rgba,
                    group53: group53, attr10: a10 < 0 ? nil : Int(a10), attr57: a57 < 0 ? nil : Int(a57),
                    routeType: routeType, minZoom: minZoom, attributes: attrs,
                    names: namesDict, isService: flags & 1 != 0))
            }

            // 5. Placement dictionary pool (for R-41 station labelPlacements).
            let allAnchors = LabelAnchor.allCases
            let placementPoolCount = try r.count(minBytes: 1)
            var placementPool: [[Int: [LabelAnchor]]] = []
            placementPool.reserveCapacity(placementPoolCount)
            for _ in 0..<placementPoolCount {
                let zc = try r.count(minBytes: 2)
                var map: [Int: [LabelAnchor]] = [:]
                map.reserveCapacity(zc)
                for _ in 0..<zc {
                    let z = try r.count()
                    let ac = try r.count(minBytes: 1)
                    var list: [LabelAnchor] = []
                    list.reserveCapacity(ac)
                    for _ in 0..<ac {
                        let ai = Int(try r.u8())
                        guard allAnchors.indices.contains(ai) else {
                            throw TilePackError.corrupt("label anchor \(ai)")
                        }
                        list.append(allAnchors[ai])
                    }
                    map[z] = list
                }
                placementPool.append(map)
            }

            // 6. Global station template pool.
            let templateCount = try r.count(minBytes: 16)
            var templates: [StationTemplate] = []
            templates.reserveCapacity(templateCount)
            for _ in 0..<templateCount {
                let flags = try r.u8()
                let id = try str(try r.count())
                let tidIdx = try r.count()
                let tid = tidIdx == 0 ? nil : try str(tidIdx - 1)
                let nameRef = Int32(try r.count())
                guard (0..<parsedNames.count).contains(Int(nameRef)) else {
                    throw TilePackError.corrupt("station nameRef \(nameRef)")
                }
                let nmMap = try decodeLineNames(Int(nameRef))
                let px = try r.f64(), py = try r.f64()
                let minZ = try r.f32(), maxZ = try r.f32()
                let lc = try r.count(minBytes: 1)
                var sLines: [LineIndex] = []
                sLines.reserveCapacity(lc)
                for _ in 0..<lc {
                    let li = try r.count()
                    guard (0..<lineCount).contains(li) else { throw TilePackError.corrupt("station line \(li)") }
                    sLines.append(li)
                }
                let attrs = try attrSet(try r.count())
                let pIdx = try r.count()
                guard (0..<placementPool.count).contains(pIdx) else {
                    throw TilePackError.corrupt("placement pool ref \(pIdx)")
                }
                templates.append(StationTemplate(
                    id: id, transitId: tid,
                    name: nmMap["ja"] ?? nmMap["en"] ?? "",
                    nameEn: nmMap["en"] ?? "",
                    point: parsedShift ? DatumShift.displayMapPoint(Vec2(px, py)) : Vec2(px, py),
                    lines: sLines, attributes: attrs,
                    minZoomRank: minZ, maxZoomRank: maxZ,
                    specialFlag: flags & PackTile.Flag.special != 0,
                    labelSuppressed: flags & PackTile.Flag.suppressed != 0,
                    labelPlacements: placementPool[pIdx],
                    ownLabel: flags & PackTile.Flag.ownLabel != 0,
                    mod2: flags & PackTile.Flag.mod2 != 0,
                    nameRef: nameRef))
            }

            // 7. Global LinkSignature pool: deduplicates (relations, mergeGroups, appleOrder).
            let sigCount = try r.count(minBytes: 3)
            var signatures: [LinkSignature] = []
            signatures.reserveCapacity(sigCount)
            for _ in 0..<sigCount {
                let rc = try r.count(minBytes: 1)
                var rels: [LineIndex] = []
                rels.reserveCapacity(rc)
                for _ in 0..<rc {
                    let li = try r.count()
                    guard (0..<lineCount).contains(li) else { throw TilePackError.corrupt("sig relation \(li)") }
                    rels.append(li)
                }
                let gc = try r.count(minBytes: 1)
                var groups: [[LineIndex]] = []
                groups.reserveCapacity(gc)
                for _ in 0..<gc {
                    let mc = try r.count(minBytes: 1)
                    var g: [LineIndex] = []
                    g.reserveCapacity(mc)
                    for _ in 0..<mc { g.append(try r.count()) }
                    groups.append(g)
                }
                let oc = try r.count(minBytes: 1)
                var order: [LineIndex] = []
                order.reserveCapacity(oc)
                for _ in 0..<oc { order.append(try r.count()) }
                signatures.append(LinkSignature(relations: rels, mergeGroups: groups, appleOrder: order))
            }

            // 8. Per-level tables: metadata, nodes, links, station mappings, 4×4 blocks, and tiles.
            parsedLevels.reserveCapacity(expectedLevels)
            parsedContexts.reserveCapacity(expectedLevels)
            for _ in 0..<expectedLevels {
                let zoom = Int(try r.u8())
                let grid = Int(try r.u16())
                let x0 = try r.i32(), y0 = try r.i32(), x1 = try r.i32(), y1 = try r.i32()
                let tileCount = try r.count()
                let lvVertices = try r.count()
                if tileCount > 0 {
                    guard x0 <= x1, y0 <= y1 else { throw TilePackError.corrupt("level \(zoom) bbox") }
                }
                if let prev = parsedLevels.last, zoom <= prev.zoom {
                    throw TilePackError.corrupt("level zooms not ascending")
                }

                // Level nodes (delta-coded grid coordinates when on-grid, exact f64 when off-grid).
                let nCount = try r.count(minBytes: 2)
                let tileSize = TileKey.size(zoom: zoom), gridD = Double(grid)
                var lvNodes: [GraphNode] = []
                lvNodes.reserveCapacity(nCount)
                var prevGx: Int64 = 0, prevGy: Int64 = 0
                for _ in 0..<nCount {
                    let id = try str(try r.count())
                    let mode = try r.u8()
                    let mp: Vec2
                    if mode == 0 {
                        prevGx += try r.zigzag()
                        prevGy += try r.zigzag()
                        mp = Vec2(Double(prevGx) * tileSize / gridD, Double(prevGy) * tileSize / gridD)
                    } else if mode == 1 {
                        mp = Vec2(try r.f64(), try r.f64())
                    } else {
                        throw TilePackError.corrupt("node coord mode \(mode)")
                    }
                    lvNodes.append(GraphNode(id: id, mapPoint: parsedShift ? DatumShift.displayMapPoint(mp) : mp))
                }

                // Level links.
                let lCount = try r.count(minBytes: 4)
                var lvLinks: [LevelLinkDef] = []
                lvLinks.reserveCapacity(lCount)
                for _ in 0..<lCount {
                    let id = try str(try r.count())
                    let from = try r.count(), to = try r.count()
                    guard (0..<nCount).contains(from), (0..<nCount).contains(to) else {
                        throw TilePackError.corrupt("level \(zoom) link endpoint out of range")
                    }
                    let sigIdx = try r.count()
                    guard (0..<signatures.count).contains(sigIdx) else {
                        throw TilePackError.corrupt("level \(zoom) link sig \(sigIdx)")
                    }
                    lvLinks.append(LevelLinkDef(id: id, from: from, to: to, sigIndex: sigIdx))
                }

                // Level stations (commonly 1:1 with templates).
                let stMode = try r.u8()
                var lvStations: [LevelStationDef] = []
                if stMode == 0 {
                    // Shared station count == templates.count; only parent indices follow.
                    lvStations.reserveCapacity(templates.count)
                    for tIdx in 0..<templates.count {
                        let pRef = try r.count()
                        let p = pRef == 0 ? nil : pRef - 1
                        if let p, !(0..<templates.count).contains(p) {
                            throw TilePackError.corrupt("level \(zoom) station parent \(p)")
                        }
                        lvStations.append(LevelStationDef(templateIndex: tIdx, parent: p))
                    }
                } else if stMode == 1 {
                    let sc = try r.count(minBytes: 2)
                    lvStations.reserveCapacity(sc)
                    var prevT = 0
                    for k in 0..<sc {
                        let dt = Int(try r.zigzag())
                        prevT = k == 0 ? dt : prevT + dt
                        guard (0..<templates.count).contains(prevT) else {
                            throw TilePackError.corrupt("level \(zoom) station template \(prevT)")
                        }
                        let pRef = try r.count()
                        let p = pRef == 0 ? nil : pRef - 1
                        if let p, !(0..<sc).contains(p) {
                            throw TilePackError.corrupt("level \(zoom) station parent \(p)")
                        }
                        lvStations.append(LevelStationDef(templateIndex: prevT, parent: p))
                    }
                } else {
                    throw TilePackError.corrupt("station table mode \(stMode)")
                }

                // Spatial 4×4 blocks.
                let blockCount = try r.count(minBytes: 1)
                var blocks: [BlockMeta] = []
                blocks.reserveCapacity(blockCount)
                var blockOffset = try r.u64()
                for _ in 0..<blockCount {
                    let tag = try r.count()
                    let compressed = (tag & 1) != 0
                    let storedLen = tag >> 1
                    let rawLen = compressed ? try r.count() : storedLen
                    guard Int(blockOffset) + storedLen <= fileLen else {
                        throw TilePackError.truncated("block at \(blockOffset)+\(storedLen) of \(fileLen)")
                    }
                    blocks.append(BlockMeta(fileOffset: blockOffset, storedLength: storedLen,
                                            rawLength: rawLen, compressed: compressed))
                    blockOffset += UInt64(storedLen)
                }

                // Sorted (y, x) tile directory; per-block cursor tracks exact concatenated offsets inside 4×4 spatial cells.
                var tiles: [TileMeta] = []
                tiles.reserveCapacity(tileCount)
                var prevY: Int32 = y0, prevX: Int32 = x0
                var prevBlk = 0
                var blockNextOffset = [Int](repeating: 0, count: blockCount)
                for ti in 0..<tileCount {
                    let dy = Int32(try r.count())
                    if ti == 0 {
                        prevY = y0 + dy
                        prevX = x0 + Int32(try r.zigzag())
                        prevBlk = Int(try r.zigzag())
                    } else if dy == 0 {
                        prevX += Int32(try r.count())
                        prevBlk += Int(try r.zigzag())
                    } else {
                        prevY += dy
                        prevX = x0 + Int32(try r.zigzag())
                        prevBlk += Int(try r.zigzag())
                    }
                    guard (0..<blocks.count).contains(prevBlk) else {
                        throw TilePackError.corrupt("tile block \(prevBlk) out of \(blocks.count)")
                    }
                    let len = try r.count()
                    let ownP = try r.count()
                    let homeS = try r.count()
                    let inBlockPos = blockNextOffset[prevBlk]
                    guard inBlockPos + len <= blocks[prevBlk].rawLength else {
                        throw TilePackError.corrupt("tile slice \(inBlockPos)+\(len) > block raw \(blocks[prevBlk].rawLength)")
                    }
                    blockNextOffset[prevBlk] = inBlockPos + len
                    tiles.append(TileMeta(x: prevX, y: prevY, blockIndex: prevBlk, offsetInBlock: inBlockPos,
                                          length: len, ownPieces: ownP, homeStations: homeS))
                }

                let totalPieces = tiles.reduce(0) { $0 + $1.ownPieces }
                let totalHome = tiles.reduce(0) { $0 + $1.homeStations }
                parsedLevels.append(LevelInfo(zoom: zoom, grid: grid, x0: x0, y0: y0, x1: x1, y1: y1,
                                              tileCount: tileCount, nodes: nCount, links: lCount,
                                              pieces: totalPieces, homeStations: totalHome, vertices: lvVertices))
                parsedContexts.append(LevelContext(zoom: zoom, grid: grid, nodes: lvNodes, links: lvLinks,
                                                   signatures: signatures, templates: templates, stations: lvStations,
                                                   blocks: blocks, tiles: tiles))
            }
            guard r.atEnd else { throw TilePackError.corrupt("trailing index bytes (\(r.remaining))") }
        }

        self.levels = parsedLevels
        self.offered = parsedLevels.map(\.zoom)
        self.bounds = parsedBounds
        self.datumRegion = parsedRegion
        self.appliesGCJ02Shift = parsedShift
        self.lines = parsedLines
        self.strings = parsedStrings
        self.nameEntries = parsedNames
        self.levelContexts = parsedContexts
        self.levelByZoom = Dictionary(uniqueKeysWithValues: parsedLevels.enumerated().map { ($1.zoom, $0) })
    }

    // MARK: Names

    public func names(_ ref: Int) throws -> [String: String] {
        guard (0..<nameEntries.count).contains(ref) else { throw TilePackError.corrupt("name ref \(ref)") }
        let entry = nameEntries[ref]
        var d: [String: String] = [:]
        d.reserveCapacity(entry.refs.count)
        var k = 0
        for (i, lang) in Self.languages.enumerated() where entry.mask & (1 << i) != 0 {
            d[lang] = strings[Int(entry.refs[k])]
            k += 1
        }
        return d
    }

    // MARK: Index lookup

    private func makeEntry(zoom: UInt8, _ t: TileMeta, _ b: BlockMeta) -> Entry {
        Entry(key: TileKey(x: t.x, y: t.y, z: zoom),
              offset: b.fileOffset + UInt64(t.offsetInBlock),
              length: t.length, pieces: t.ownPieces, stations: t.homeStations)
    }

    private func findTileIndex(_ tiles: [TileMeta], x: Int32, y: Int32) -> Int? {
        var lo = 0, hi = tiles.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let tm = tiles[mid]
            if tm.y == y && tm.x == x { return mid }
            if (tm.y, tm.x) < (y, x) { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    /// Station records of a level: the range of `PackTile.stationOrder` (and of `TripPack.StRec.stationOrd`).
    public func stationCount(zoom: Int) -> Int? { levelByZoom[zoom].map { levelContexts[$0].stations.count } }

    /// Resolve a TripPack station ordinal in the same level as the displayed marker.
    /// An ordinal is not a tile-local station index.
    public func stationRecordID(zoom: Int, ordinal: Int) -> String? {
        guard let index = levelByZoom[zoom] else { return nil }
        let level = levelContexts[index]
        guard level.stations.indices.contains(ordinal) else { return nil }
        return level.templates[level.stations[ordinal].templateIndex].id
    }

    public func entry(_ key: TileKey) -> Entry? {
        guard let li = levelByZoom[Int(key.z)] else { return nil }
        let ctx = levelContexts[li]
        guard let ti = findTileIndex(ctx.tiles, x: key.x, y: key.y) else { return nil }
        let tm = ctx.tiles[ti]
        return makeEntry(zoom: key.z, tm, ctx.blocks[tm.blockIndex])
    }

    public func entries(zoom: Int) -> [Entry] {
        guard let li = levelByZoom[zoom] else { return [] }
        let ctx = levelContexts[li]
        let z = UInt8(zoom)
        return ctx.tiles.map { makeEntry(zoom: z, $0, ctx.blocks[$0.blockIndex]) }
    }

    private func decodedBlock(levelIndex: Int, blockIndex: Int) throws -> Data {
        let cacheKey = (levelIndex << 20) | blockIndex
        if let hit = blockCache.get(cacheKey) { return hit }
        let blk = levelContexts[levelIndex].blocks[blockIndex]
        let start = Int(blk.fileOffset), end = start + blk.storedLength
        guard end <= data.count else {
            throw TilePackError.truncated("block \(start)..<\(end) of \(data.count)")
        }
        let plain: Data
        if blk.compressed {
            plain = try data.withUnsafeBytes { raw in
                try TilePackCodec.decompress(
                    UnsafeRawBufferPointer(start: raw.baseAddress?.advanced(by: start), count: blk.storedLength),
                    uncompressedCount: blk.rawLength)
            }
        } else {
            plain = data.subdata(in: start..<end)
        }
        blockCache.put(cacheKey, plain)
        return plain
    }

    public func bytes(_ key: TileKey) -> Data? {
        guard let li = levelByZoom[Int(key.z)] else { return nil }
        let ctx = levelContexts[li]
        guard let ti = findTileIndex(ctx.tiles, x: key.x, y: key.y) else { return nil }
        let tm = ctx.tiles[ti]
        guard let block = try? decodedBlock(levelIndex: li, blockIndex: tm.blockIndex) else { return nil }
        return block.subdata(in: tm.offsetInBlock..<(tm.offsetInBlock + tm.length))
    }

    public func decode(_ key: TileKey) throws -> PackTile? {
        guard let li = levelByZoom[Int(key.z)] else { return nil }
        let ctx = levelContexts[li]
        guard let ti = findTileIndex(ctx.tiles, x: key.x, y: key.y) else { return nil }
        let tm = ctx.tiles[ti]
        let block = try decodedBlock(levelIndex: li, blockIndex: tm.blockIndex)
        return try block.withUnsafeBytes { raw in
            let slice = UnsafeRawBufferPointer(start: raw.baseAddress?.advanced(by: tm.offsetInBlock), count: tm.length)
            return try PackTile.decode(slice, key: key, grid: ctx.grid, lines: lines,
                                       names: { try self.names($0) }, level: ctx,
                                       appliesGCJ02Shift: appliesGCJ02Shift)
        }
    }
}

// MARK: - Decoded tile

public final class PackTile: @unchecked Sendable {
    public let key: TileKey
    public let graph: RailGraph
    public let network: TileNetwork
    public let ownPieces: [PieceIndex]
    public let homeStations: [StationIndex]
    public let stationNameRefs: [Int32]
    public let byteCost: Int
    let nodeOrder: [Int]
    let linkOrder: [Int]
    let pieceOrdinal: [Int]
    let stationOrder: [Int]
    public let mergeGroups: [[[LineIndex]]]

    enum Flag {
        static let home: UInt8 = 1
        static let special: UInt8 = 2
        static let suppressed: UInt8 = 4
        static let ownLabel: UInt8 = 8
        static let mod2: UInt8 = 16
    }

    enum PieceFlag {
        static let sharedStart: UInt8 = 1
        static let sharedEnd: UInt8 = 2
        static let ownTile: UInt8 = 4
        static let stub: UInt8 = 8
    }

    init(key: TileKey, graph: RailGraph, network: TileNetwork, ownPieces: [PieceIndex], homeStations: [StationIndex],
         stationNameRefs: [Int32], nodeOrder: [Int], linkOrder: [Int], pieceOrdinal: [Int], stationOrder: [Int],
         mergeGroups: [[[LineIndex]]], byteCost: Int) {
        self.key = key; self.graph = graph; self.network = network
        self.ownPieces = ownPieces; self.homeStations = homeStations; self.stationNameRefs = stationNameRefs
        self.nodeOrder = nodeOrder; self.linkOrder = linkOrder; self.pieceOrdinal = pieceOrdinal
        self.stationOrder = stationOrder; self.mergeGroups = mergeGroups; self.byteCost = byteCost
    }

    @inline(__always)
    private static func binarySearch(_ sorted: [Int], _ target: Int) -> Int? {
        var lo = 0, hi = sorted.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let v = sorted[mid]
            if v == target { return mid }
            if v < target { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    static func decode(_ raw: UnsafeRawBufferPointer, key: TileKey, grid: Int, lines: [GraphLine],
                       names: (Int) throws -> [String: String], level: TilePack.LevelContext? = nil,
                       appliesGCJ02Shift: Bool = false) throws -> PackTile {
        guard raw.count >= 4 else {
            throw TilePackError.truncated("tile \(key) has only \(raw.count) bytes")
        }
        var r = ByteReader(raw)

        // 1. Nodes: delta-coded level node ordinals.
        let nodeCount = try r.count(minBytes: 1)
        var nodeOrder: [Int] = []
        nodeOrder.reserveCapacity(nodeCount)
        var prevNode = 0
        for i in 0..<nodeCount {
            let d = try r.count()
            prevNode = i == 0 ? d : prevNode + d
            nodeOrder.append(prevNode)
        }

        // 2. Links: delta-coded level link ordinals.
        let linkCount = try r.count(minBytes: 1)
        var linkOrder: [Int] = []
        linkOrder.reserveCapacity(linkCount)
        var prevLink = 0
        for i in 0..<linkCount {
            let d = try r.count()
            prevLink = i == 0 ? d : prevLink + d
            linkOrder.append(prevLink)
        }

        // 3. Pieces: compact header + sparse sharedRun + derived breakpoints + context tangent stubs.
        let pieceCount = try r.count(minBytes: 5)
        let invQ = Float(1 / TilePack.quantum)
        var pieces: [LinkPiece] = []
        pieces.reserveCapacity(pieceCount)
        var pieceOrdinal: [Int] = []
        pieceOrdinal.reserveCapacity(pieceCount)
        var ownPieces: [PieceIndex] = []
        var piecesOfLink: [[PieceIndex]] = Array(repeating: [], count: linkCount)
        var incoming: [[PieceIndex]] = Array(repeating: [], count: nodeCount)
        var outgoing: [[PieceIndex]] = Array(repeating: [], count: nodeCount)
        var piecesInTile: [TileKey: [PieceIndex]] = [:]
        var pointCount = 0

        func decodeEnd(_ v: Int) throws -> PieceEnd {
            if v < 4 { return .tileEdge(UInt8(v)) }
            let n = v - 4
            guard (0..<nodeCount).contains(n) else { throw TilePackError.corrupt("piece node \(n)") }
            return .junction(n)
        }

        let ownR25 = Geo.tileUnits(metres: TileNetwork.rampMetres, tile: key)
        for pi in 0..<pieceCount {
            let pFlags = try r.u8()
            let link = try r.count()
            guard (0..<linkCount).contains(link) else { throw TilePackError.corrupt("piece link \(link)") }
            pieceOrdinal.append(try r.count())
            let tk: TileKey
            let r25: Float
            if pFlags & PieceFlag.ownTile != 0 {
                tk = key
                r25 = ownR25
            } else {
                let dx = Int32(try r.zigzag()), dy = Int32(try r.zigzag())
                tk = TileKey(x: key.x + dx, y: key.y + dy, z: key.z)
                r25 = dy == 0 ? ownR25 : Geo.tileUnits(metres: TileNetwork.rampMetres, tile: tk)
            }
            let start = try decodeEnd(try r.count())
            let end = try decodeEnd(try r.count())
            let sharedX: Float = (pFlags & PieceFlag.sharedStart != 0) ? try r.f32() : 0
            let sharedY: Float = (pFlags & PieceFlag.sharedEnd != 0) ? try r.f32() : 0
            let explicitLen: Float? = (pFlags & PieceFlag.stub != 0) ? try r.f32() : nil
            let vc = try r.count(minBytes: 2)
            guard vc >= 2 else { throw TilePackError.corrupt("piece has \(vc) vertices") }
            var points: [Vec2f] = []
            points.reserveCapacity(vc)
            var x: Int64 = 0, y: Int64 = 0
            for _ in 0..<vc {
                x += try r.zigzag()
                y += try r.zigzag()
                points.append(Vec2f(Float(x) * invQ, Float(y) * invQ))
            }
            pointCount += vc
            let len = explicitLen ?? TileNetwork.length(points)
            let bp = TileNetwork.linkBreakpoints(length: len, a: sharedX + r25, b: sharedY + r25, sectionLengths: [len])
            // Datum seam (A4): the piece's one GCJ-02 shift. Vertices are stored tile-local, so
            // shift in absolute mp and convert back against the same (packed) tile — absolute
            // points (tile.origin + local·size) are then display coords, while lengths,
            // breakpoints and sharedRun above stay the packed values (display geometry never
            // feeds mileage). GraphLink.mapPoints below are rebuilt from these points, so link
            // polylines inherit the shift; nodes/stations were shifted once in TilePack.init.
            let displayPoints: [Vec2f] = appliesGCJ02Shift ? points.map { q in
                let absolute = tk.origin + Vec2(Double(q.x), Double(q.y)) * tk.size
                let shifted = DatumShift.displayMapPoint(absolute)
                return Vec2f(Float((shifted.x - tk.origin.x) / tk.size),
                             Float((shifted.y - tk.origin.y) / tk.size))
            } : points
            pieces.append(LinkPiece(link: link, tile: tk, points: displayPoints, length: len, start: start, end: end,
                                    sharedRun: Vec2f(sharedX, sharedY), breakpoints: bp))
            piecesOfLink[link].append(pi)
            piecesInTile[tk, default: []].append(pi)
            if tk == key { ownPieces.append(pi) }
            if start != end {
                if case .junction(let n) = start { outgoing[n].append(pi) }
                if case .junction(let n) = end { incoming[n].append(pi) }
            }
        }

        // 4. Stations: delta-coded (stationOrd * 2 + isHome) + nodeRef.
        let stCount = try r.count(minBytes: 2)
        var stationOrder: [Int] = []
        stationOrder.reserveCapacity(stCount)
        var homeStations: [StationIndex] = []
        var nodeRefs: [Int] = []
        nodeRefs.reserveCapacity(stCount)
        var prevSt = 0
        for i in 0..<stCount {
            let packed = try r.count()
            let isHome = (packed & 1) != 0
            let delta = packed >> 1
            prevSt = i == 0 ? delta : prevSt + delta
            stationOrder.append(prevSt)
            if isHome { homeStations.append(i) }
            let nr = try r.count()
            guard nr == 0 || (0..<nodeCount).contains(nr - 1) else {
                throw TilePackError.corrupt("station nodeRef \(nr)")
            }
            nodeRefs.append(nr)
        }

        guard r.atEnd else { throw TilePackError.corrupt("trailing tile bytes (\(r.remaining))") }
        guard let level else { throw TilePackError.corrupt("missing v7 level context") }

        // Materialize GraphNodes from level table.
        var builtNodes: [GraphNode] = []
        builtNodes.reserveCapacity(nodeCount)
        for ord in nodeOrder {
            guard (0..<level.nodes.count).contains(ord) else {
                throw TilePackError.corrupt("node ordinal \(ord) out of \(level.nodes.count)")
            }
            builtNodes.append(level.nodes[ord])
        }

        // Materialize GraphLinks & mergeGroups from level table (sharing COW arrays).
        var builtLinks: [GraphLink] = []
        builtLinks.reserveCapacity(linkCount)
        var mergeGroups: [[[LineIndex]]] = []
        mergeGroups.reserveCapacity(linkCount)
        for (li, ord) in linkOrder.enumerated() {
            guard (0..<level.links.count).contains(ord) else {
                throw TilePackError.corrupt("link ordinal \(ord) out of \(level.links.count)")
            }
            let def = level.links[ord]
            guard let localFrom = binarySearch(nodeOrder, def.from),
                  let localTo = binarySearch(nodeOrder, def.to) else {
                throw TilePackError.corrupt("link \(def.id) endpoint missing in tile nodes")
            }
            let sig = level.signatures[def.sigIndex]
            var pts: [Vec2] = []
            for pi in piecesOfLink[li] {
                let p = pieces[pi], o = p.tile.origin, sz = p.tile.size
                for q in p.points {
                    let m = o + Vec2(Double(q.x), Double(q.y)) * sz
                    if pts.last != m { pts.append(m) }
                }
            }
            if pts.count < 2 { pts = [builtNodes[localFrom].mapPoint, builtNodes[localTo].mapPoint] }
            builtLinks.append(GraphLink(id: def.id, from: localFrom, to: localTo, mapPoints: pts,
                                        relations: sig.relations, appleOrder: sig.appleOrder))
            mergeGroups.append(sig.mergeGroups)
        }

        // Materialize StationRecords from templates (sharing COW arrays/dicts).
        var stations: [StationRecord] = []
        stations.reserveCapacity(stCount)
        var nameRefs: [Int32] = []
        nameRefs.reserveCapacity(stCount)
        for (si, stOrd) in stationOrder.enumerated() {
            guard (0..<level.stations.count).contains(stOrd) else {
                throw TilePackError.corrupt("station ordinal \(stOrd) out of \(level.stations.count)")
            }
            let stDef = level.stations[stOrd]
            let tpl = level.templates[stDef.templateIndex]
            let nr = nodeRefs[si]
            let localParent = stDef.parent.flatMap { binarySearch(stationOrder, $0) }
            stations.append(StationRecord(
                id: tpl.id, transitId: tpl.transitId, name: tpl.name, nameEn: tpl.nameEn,
                point: tpl.point, node: nr == 0 ? nil : nr - 1,
                lines: tpl.lines, parent: localParent, children: [],
                attributes: tpl.attributes,
                minZoomRank: tpl.minZoomRank, maxZoomRank: tpl.maxZoomRank,
                specialFlag: tpl.specialFlag, labelSuppressed: tpl.labelSuppressed,
                labelPlacements: tpl.labelPlacements,
                ownLabel: tpl.ownLabel, mod2: tpl.mod2))
            nameRefs.append(tpl.nameRef)
        }
        for i in stations.indices {
            if let p = stations[i].parent { stations[p].children.append(i) }
        }

        let graph = RailGraph(uncheckedLines: lines, nodes: builtNodes, links: builtLinks, stations: stations,
                              tileZoom: Int(key.z))
        let network = TileNetwork(pieces: pieces, piecesOfLink: piecesOfLink, incoming: incoming,
                                  outgoing: outgoing, piecesInTile: piecesInTile)
        // Accurate retained heap footprint (lines, sigs, station dicts/arrays are shared via COW with LevelContext).
        let cost = 384 + pointCount * 16 + pieces.count * 64 + builtLinks.count * 72
            + builtNodes.count * 48 + stations.count * 80
        return PackTile(key: key, graph: graph, network: network, ownPieces: ownPieces, homeStations: homeStations,
                        stationNameRefs: nameRefs, nodeOrder: nodeOrder, linkOrder: linkOrder,
                        pieceOrdinal: pieceOrdinal, stationOrder: stationOrder, mergeGroups: mergeGroups, byteCost: cost)
    }
}
