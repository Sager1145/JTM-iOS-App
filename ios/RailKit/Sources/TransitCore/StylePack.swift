import Compression
import Foundation

// StylePack.swift (W1-C): Single binary style & artwork pack (`Resources/Style/style.pack`, STPK v1, LZFSE).
// Replaces runtime parsing of 9 JSON tables/art files and `multipoi-operator-art.bin` with zero runtime JSON or Base64.

public struct RawMask: Sendable {
    public let width: Int
    public let height: Int
    public let bytes: [UInt8]
    public init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width; self.height = height; self.bytes = bytes
    }
}

public enum StylePackError: Error, Equatable, CustomStringConvertible {
    case malformed(String)
    public var description: String {
        switch self { case .malformed(let m): return "StylePack: \(m)" }
    }
}

public final class StylePack: @unchecked Sendable {
    private static let magic: [UInt8] = [0x53, 0x54, 0x50, 0x4B] // "STPK"
    private static let supportedVersion: UInt16 = 1
    private static let algoLZFSE: UInt16 = 0x0801

    private static let secStrings: UInt32 = 1
    private static let secAttrSets: UInt32 = 2
    private static let secSheet1x: UInt32 = 3
    private static let secSheet2x: UInt32 = 4
    private static let secLogoMasks: UInt32 = 5
    private static let secDotArt: UInt32 = 6
    private static let secMPOIArt: UInt32 = 7

    public static let shared: StylePack = {
        // Repo fallbacks for host (SwiftPM) runs, where Bundle.main has no
        // style.pack. This file lives at two depths: demo
        // `Sources/RailCore/StylePack.swift` (checkout root 3 levels up,
        // pack at `<root>/Resources/Style/style.pack`) and RailKit
        // `Sources/TransitCore/StylePack.swift` (no pack in this repo; the
        // sibling demo checkout holds it). The single 3-level fallback was
        // correct for the demo and wrong for RailKit, so host contexts
        // fatal-errored. Try every ancestor's `Resources/Style/style.pack`
        // plus the sibling transit-style-test-app pack; first existing wins.
        var repoFallbacks: [URL] = []
        var ancestor = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 {
            ancestor = ancestor.deletingLastPathComponent()
            repoFallbacks.append(ancestor.appendingPathComponent("Resources/Style/style.pack"))
            repoFallbacks.append(ancestor.appendingPathComponent("transit-style-test-app/Resources/Style/style.pack"))
        }
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "style", withExtension: "pack"),
            Bundle.main.url(forResource: "style", withExtension: "pack", subdirectory: "Style"),
            Bundle.main.resourceURL?.appendingPathComponent("Style/style.pack"),
            Bundle.main.resourceURL?.appendingPathComponent("style.pack"),
        ] + repoFallbacks.map { Optional($0) }
        guard let url = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            fatalError("Resources/Style/style.pack not found (run python3 tools/build_style_pack.py)")
        }
        do {
            return try StylePack(url: url)
        } catch {
            fatalError("Failed to load Resources/Style/style.pack: \(error)")
        }
    }()

    private struct SectionRange {
        var offset: Int
        var length: Int
    }

    private struct ImageSlice {
        var width: Int
        var height: Int
        var pixelStart: Int
    }

    private struct MPOIEntry {
        var scale: UInt8
        var kind: UInt8
        var sg: UInt8
        var val: UInt32
        var imgId: UInt16
    }

    private let payload: [UInt8]
    private let sections: [UInt32: SectionRange]
    private let strings: [String]
    private let logoMaskMap: [String: ImageSlice]
    private let dotArtMap: [String: ImageSlice]
    private let dotArtList: [(key: String, slice: ImageSlice)]
    private let mpoiImages: [ImageSlice]
    private let mpoiEntries: [MPOIEntry]
    private let mpoiLookup: [UInt64: UInt16]

    private let lock = NSLock()
    private var cachedAttrSets: [[Int: Int]]?
    private var cachedSheet1x: RailStyleSheet?
    private var cachedSheet2x: RailStyleSheet?

    public convenience init(url: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw StylePackError.malformed("cannot read \(url.path): \(error.localizedDescription)")
        }
        try self.init(data: data)
    }

    public init(data: Data) throws {
        guard data.count > 20 else {
            throw StylePackError.malformed("file too short (\(data.count) bytes)")
        }
        let header = [UInt8](data.prefix(20))
        guard Array(header[0..<4]) == Self.magic else {
            throw StylePackError.malformed("invalid magic")
        }
        var hc = BinaryCursor(bytes: header, offset: 4, end: 20)
        let version = try hc.u16()
        let algorithm = try hc.u16()
        let uncompressedSize = Int(try hc.u32())
        let compressedSize = Int(try hc.u32())
        _ = try hc.u32() // crc32

        guard version == Self.supportedVersion else {
            throw StylePackError.malformed("unsupported version \(version)")
        }
        guard algorithm == Self.algoLZFSE else {
            throw StylePackError.malformed("unsupported compression algorithm 0x\(String(algorithm, radix: 16))")
        }
        guard uncompressedSize > 28, compressedSize > 0, 20 + compressedSize == data.count else {
            throw StylePackError.malformed("invalid header sizes")
        }

        var decompressed = [UInt8](repeating: 0, count: uncompressedSize + 16)
        let decodedCount = decompressed.withUnsafeMutableBufferPointer { dstBuf -> Int in
            data.withUnsafeBytes { srcRaw -> Int in
                guard let dstPtr = dstBuf.baseAddress,
                      let srcPtr = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(
                    dstPtr, uncompressedSize + 16,
                    srcPtr.advanced(by: 20), compressedSize,
                    nil, COMPRESSION_LZFSE
                )
            }
        }
        guard decodedCount == uncompressedSize else {
            throw StylePackError.malformed("decompression failed (\(decodedCount) != \(uncompressedSize))")
        }
        decompressed.removeLast(16)
        self.payload = decompressed

        var dirCursor = BinaryCursor(bytes: decompressed, offset: 0, end: decompressed.count)
        let sectionCount = Int(try dirCursor.u32())
        guard sectionCount >= 7, 4 + sectionCount * 12 <= decompressed.count else {
            throw StylePackError.malformed("invalid section directory")
        }
        var secMap: [UInt32: SectionRange] = [:]
        for _ in 0..<sectionCount {
            let sid = try dirCursor.u32()
            let off = Int(try dirCursor.u32())
            let len = Int(try dirCursor.u32())
            guard off >= 0, len >= 0, off + len <= decompressed.count else {
                throw StylePackError.malformed("section \(sid) out of bounds")
            }
            secMap[sid] = SectionRange(offset: off, length: len)
        }
        for req in [Self.secStrings, Self.secAttrSets, Self.secSheet1x, Self.secSheet2x,
                    Self.secLogoMasks, Self.secDotArt, Self.secMPOIArt] where secMap[req] == nil {
            throw StylePackError.malformed("missing required section \(req)")
        }
        self.sections = secMap

        // Decode string table
        let strSec = secMap[Self.secStrings]!
        var strCursor = BinaryCursor(bytes: decompressed, offset: strSec.offset, end: strSec.offset + strSec.length)
        let strCount = Int(try strCursor.u32())
        var decodedStrings: [String] = []
        decodedStrings.reserveCapacity(strCount)
        for _ in 0..<strCount {
            let byteLen = Int(try strCursor.u16())
            let start = try strCursor.advance(byteLen)
            decodedStrings.append(String(decoding: decompressed[start..<(start + byteLen)], as: UTF8.self))
        }
        guard strCursor.remaining == 0 else {
            throw StylePackError.malformed("trailing bytes in string table")
        }
        self.strings = decodedStrings

        // Index logo masks (1-channel grayscale)
        let maskSec = secMap[Self.secLogoMasks]!
        let (maskMap, _) = try Self.indexImageSection(
            bytes: decompressed, range: maskSec, strings: decodedStrings, bytesPerPixel: 1
        )
        self.logoMaskMap = maskMap

        // Index station dot art (RGBA8)
        let dotSec = secMap[Self.secDotArt]!
        let (dMap, dList) = try Self.indexImageSection(
            bytes: decompressed, range: dotSec, strings: decodedStrings, bytesPerPixel: 4
        )
        self.dotArtMap = dMap
        self.dotArtList = dList

        // Index MultiPOI operator art (RGBA8)
        let mpoiSec = secMap[Self.secMPOIArt]!
        let (imgs, entries, lookup) = try Self.indexMPOISection(bytes: decompressed, range: mpoiSec)
        self.mpoiImages = imgs
        self.mpoiEntries = entries
        self.mpoiLookup = lookup
    }

    // MARK: Public API

    public func sheet(contentScale: Double) -> RailStyleSheet {
        sheet(retina: RailStyleResources.isRetina(contentScale: contentScale))
    }

    public func sheet(retina: Bool) -> RailStyleSheet {
        lock.lock()
        defer { lock.unlock() }
        if retina, let s = cachedSheet2x { return s }
        if !retina, let s = cachedSheet1x { return s }

        do {
            let attrs: [[Int: Int]]
            if let existing = cachedAttrSets {
                attrs = existing
            } else {
                let parsed = try decodeAttrSets()
                cachedAttrSets = parsed
                attrs = parsed
            }
            let sec = sections[retina ? Self.secSheet2x : Self.secSheet1x]!
            let decoded = try decodeSheet(range: sec, attrSets: attrs)
            if retina { cachedSheet2x = decoded } else { cachedSheet1x = decoded }
            return decoded
        } catch {
            fatalError("Corrupt style.pack sheet (\(retina ? "2x" : "1x")): \(error)")
        }
    }

    public func logoMask(_ key: String) -> RawMask? {
        guard let slice = logoMaskMap[key] else { return nil }
        let count = slice.width * slice.height
        let bytes = Array(payload[slice.pixelStart..<(slice.pixelStart + count)])
        return RawMask(width: slice.width, height: slice.height, bytes: bytes)
    }

    // MARK: Internal Artwork Helpers (used by StationArtwork)

    func dotArt(_ key: String) -> StationArt? {
        guard let slice = dotArtMap[key] else { return nil }
        return readRGBA(slice)
    }

    func dotArtSize(_ key: String) -> SIMD2<Int>? {
        guard let slice = dotArtMap[key] else { return nil }
        return SIMD2(slice.width, slice.height)
    }

    func allDotArt(scale: Int) -> [(name: String, art: StationArt)] {
        let prefix = "\(scale)/"
        var out: [(name: String, art: StationArt)] = []
        for entry in dotArtList where entry.key.hasPrefix(prefix) {
            out.append((entry.key, readRGBA(entry.slice)))
        }
        return out
    }

    func hasOperatorArt(scale: Int, kind: Int, value: Int, sizeGroup: Int) -> Bool {
        guard scale >= 0, scale <= 255, kind >= 0, kind <= 255, sizeGroup >= 0, sizeGroup <= 255,
              value >= 0, let uVal = UInt32(exactly: value) else { return false }
        let packed = Self.packMPOIKey(scale: UInt8(scale), kind: UInt8(kind), sg: UInt8(sizeGroup), val: uVal)
        return mpoiLookup[packed] != nil
    }

    func operatorArt(_ fullKey: String) -> StationArt? {
        // Expected format: "<scale>/k<kind>/<val>/<sg>"
        let parts = fullKey.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let scale = UInt8(parts[0]),
              parts[1].first == "k",
              let kind = UInt8(parts[1].dropFirst()),
              let val = UInt32(parts[2]),
              let sg = UInt8(parts[3]) else { return nil }
        let packed = Self.packMPOIKey(scale: scale, kind: kind, sg: sg, val: val)
        guard let imgId = mpoiLookup[packed] else { return nil }
        return readRGBA(mpoiImages[Int(imgId)])
    }

    func allOperatorGroups(scale: Int) -> [(keys: [String], art: StationArt)] {
        guard let uScale = UInt8(exactly: scale) else { return [] }
        var byImage: [Int: [String]] = [:]
        for e in mpoiEntries where e.scale == uScale {
            byImage[Int(e.imgId), default: []].append("k\(e.kind)/\(e.val)/\(e.sg)")
        }
        return byImage.keys.sorted().map { id in
            (keys: byImage[id]!.sorted(), art: readRGBA(mpoiImages[id]))
        }
    }

    private func readRGBA(_ slice: ImageSlice) -> StationArt {
        let count = slice.width * slice.height * 4
        return StationArt(size: SIMD2(slice.width, slice.height),
                          rgba: Array(payload[slice.pixelStart..<(slice.pixelStart + count)]))
    }

    private static func packMPOIKey(scale: UInt8, kind: UInt8, sg: UInt8, val: UInt32) -> UInt64 {
        (UInt64(scale) << 48) | (UInt64(kind) << 40) | (UInt64(sg) << 32) | UInt64(val)
    }

    // MARK: Section Indexing & Decoding

    private static func indexImageSection(
        bytes: [UInt8],
        range: SectionRange,
        strings: [String],
        bytesPerPixel: Int
    ) throws -> ([String: ImageSlice], [(key: String, slice: ImageSlice)]) {
        let secEnd = range.offset + range.length
        var c = BinaryCursor(bytes: bytes, offset: range.offset, end: secEnd)
        let count = Int(try c.u32())
        let pixelBase = range.offset + 4 + count * 12
        guard pixelBase <= secEnd else {
            throw StylePackError.malformed("image directory exceeds section")
        }
        var map: [String: ImageSlice] = [:]
        map.reserveCapacity(count)
        var list: [(key: String, slice: ImageSlice)] = []
        list.reserveCapacity(count)
        for _ in 0..<count {
            let keyId = Int(try c.u32())
            let w = Int(try c.u16())
            let h = Int(try c.u16())
            let off = Int(try c.u32())
            guard keyId < strings.count else {
                throw StylePackError.malformed("bad string id \(keyId) in image section")
            }
            let p0 = pixelBase + off
            let byteCount = w * h * bytesPerPixel
            guard p0 >= pixelBase, p0 + byteCount <= secEnd else {
                throw StylePackError.malformed("image pixel slice out of bounds")
            }
            let slice = ImageSlice(width: w, height: h, pixelStart: p0)
            let k = strings[keyId]
            map[k] = slice
            list.append((k, slice))
        }
        return (map, list)
    }

    private static func indexMPOISection(
        bytes: [UInt8],
        range: SectionRange
    ) throws -> ([ImageSlice], [MPOIEntry], [UInt64: UInt16]) {
        let secEnd = range.offset + range.length
        var c = BinaryCursor(bytes: bytes, offset: range.offset, end: secEnd)
        let imgCount = Int(try c.u32())
        let entryCount = Int(try c.u32())
        let imgTableStart = range.offset + 8
        let entryTableStart = imgTableStart + imgCount * 8
        let pixelBase = entryTableStart + entryCount * 9
        guard pixelBase <= secEnd else {
            throw StylePackError.malformed("MPOI directory exceeds section")
        }

        var images: [ImageSlice] = []
        images.reserveCapacity(imgCount)
        for _ in 0..<imgCount {
            let w = Int(try c.u16())
            let h = Int(try c.u16())
            let byteOff = Int(try c.u32())
            let p0 = pixelBase + byteOff
            let byteCount = w * h * 4
            guard p0 >= pixelBase, p0 + byteCount <= secEnd else {
                throw StylePackError.malformed("MPOI pixel slice out of bounds")
            }
            images.append(ImageSlice(width: w, height: h, pixelStart: p0))
        }

        var entries: [MPOIEntry] = []
        entries.reserveCapacity(entryCount)
        var lookup: [UInt64: UInt16] = [:]
        lookup.reserveCapacity(entryCount)
        for _ in 0..<entryCount {
            let scale = try c.u8()
            let kind = try c.u8()
            let val = try c.u32()
            let sg = try c.u8()
            let imgId = try c.u16()
            guard Int(imgId) < imgCount else {
                throw StylePackError.malformed("MPOI bad image id \(imgId)")
            }
            entries.append(MPOIEntry(scale: scale, kind: kind, sg: sg, val: val, imgId: imgId))
            lookup[packMPOIKey(scale: scale, kind: kind, sg: sg, val: val)] = imgId
        }
        return (images, entries, lookup)
    }

    private func decodeAttrSets() throws -> [[Int: Int]] {
        let sec = sections[Self.secAttrSets]!
        var c = BinaryCursor(bytes: payload, offset: sec.offset, end: sec.offset + sec.length)
        let count = Int(try c.u32())
        var out: [[Int: Int]] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            let pairCount = Int(try c.u16())
            var dict: [Int: Int] = [:]
            dict.reserveCapacity(pairCount)
            for _ in 0..<pairCount {
                let k = Int(try c.i32())
                let v = Int(try c.i32())
                dict[k] = v
            }
            out.append(dict)
        }
        guard c.remaining == 0 else {
            throw StylePackError.malformed("trailing bytes in attrSets section")
        }
        return out
    }

    private func decodeSheet(range: SectionRange, attrSets: [[Int: Int]]) throws -> RailStyleSheet {
        var c = BinaryCursor(bytes: payload, offset: range.offset, end: range.offset + range.length)
        let lineTable = try decodeLineStyles(&c)
        let iconTable = try decodeIconStyles(&c, attrSets: attrSets)
        let textTable = try decodeTextStyles(&c, attrSets: attrSets)
        guard c.remaining == 0 else {
            throw StylePackError.malformed("trailing bytes in sheet section (\(c.remaining))")
        }
        return RailStyleSheet(lineStyles: lineTable, iconStyles: iconTable, textStyles: textTable)
    }

    private func decodeLineStyles(_ c: inout BinaryCursor) throws -> RailStyleTable {
        func readBranch(_ c: inout BinaryCursor) throws -> RailStyleTable.Branch {
            let tag = try c.u8()
            switch tag {
            case 0: return .absent
            case 1: return .any
            case 2: return .value(Int(try c.i32()))
            default: throw StylePackError.malformed("bad branch tag \(tag)")
            }
        }

        let recordCount = Int(try c.u16())
        var records: [RailStyleTable.Record] = []
        records.reserveCapacity(recordCount)
        for _ in 0..<recordCount {
            let id = Int(try c.i32())
            let type = Int(try c.i32())
            let period = Int(try c.i32())
            let state = Int(try c.i32())
            let selected = try readBranch(&c)
            let system = try readBranch(&c)
            let mergeType = try readBranch(&c)
            let stopCount = Int(try c.u16())
            var stops: [(z: Int, row: RailStyleTable.Row)] = []
            stops.reserveCapacity(stopCount)
            for _ in 0..<stopCount {
                let z = Int(try c.u8())
                let mask = try c.u16()
                var row = RailStyleTable.Row()
                if (mask & (1 << 0)) != 0 { row.fill = try c.f32() }
                if (mask & (1 << 1)) != 0 { row.stroke = try c.f32() }
                if (mask & (1 << 2)) != 0 { row.spacing = try c.f32() }
                if (mask & (1 << 3)) != 0 { row.fillBrightness = try c.f32() }
                if (mask & (1 << 4)) != 0 { row.strokeBrightness = try c.f32() }
                if (mask & (1 << 5)) != 0 { row.dashInset = try c.f32() }
                if (mask & (1 << 6)) != 0 { row.fillColor = try c.color16() }
                if (mask & (1 << 7)) != 0 { row.casingColor = try c.color16() }
                if (mask & (1 << 8)) != 0 { row.accentColor = try c.color16() }
                if (mask & (1 << 9)) != 0 { row.sortKey = try c.u32() }
                if (mask & (1 << 10)) != 0 { row.sameSysColor = (try c.u8()) != 0 }
                if (mask & (1 << 11)) != 0 { row.sysThresh = try c.u32() }
                if (mask & (1 << 12)) != 0 { row.group = (try c.u8()) != 0 }
                if (mask & (1 << 13)) != 0 { row.groupThresh = try c.u32() }
                if (mask & (1 << 14)) != 0 { row.visible = (try c.u8()) != 0 }
                if (mask & (1 << 15)) != 0 { row.batchLayer = try c.u8() }

                let dashTag = try c.u8()
                if dashTag != 0xFF {
                    let dashLen = Int(dashTag)
                    var dash: [Float] = []
                    dash.reserveCapacity(dashLen)
                    for _ in 0..<dashLen { dash.append(try c.f32()) }
                    row.dash = dash
                }
                stops.append((z, row))
            }
            records.append(RailStyleTable.Record(
                id: id, type: type, period: period, state: state,
                selected: selected, system: system, mergeType: mergeType, stops: stops
            ))
        }

        let icCount = Int(try c.u16())
        var contrast: [Int: RailStyleTable.IncreaseContrastRow] = [:]
        contrast.reserveCapacity(icCount)
        for _ in 0..<icCount {
            let rid = Int(try c.i32())
            var icRow = RailStyleTable.IncreaseContrastRow()
            let fillMask = try c.u32()
            for z in 0..<24 where ((fillMask >> z) & 1) != 0 { icRow.fill[z] = try c.f32() }
            let strokeMask = try c.u32()
            for z in 0..<24 where ((strokeMask >> z) & 1) != 0 { icRow.stroke[z] = try c.f32() }
            let fcMask = try c.u32()
            for z in 0..<24 where ((fcMask >> z) & 1) != 0 { icRow.fillColor[z] = try c.color16() }
            let ccMask = try c.u32()
            for z in 0..<24 where ((ccMask >> z) & 1) != 0 { icRow.casingColor[z] = try c.color16() }
            contrast[rid] = icRow
        }

        return RailStyleTable(records: records, contrast: contrast)
    }

    private func decodeIconStyles(_ c: inout BinaryCursor, attrSets: [[Int: Int]]) throws -> StationIconStyleTable {
        struct StopBundle {
            var iconStyle: StationIconStyleTable.Stops<UInt8>
            var sizeModifier: StationIconStyleTable.Stops<UInt8>
            var shieldVariant: StationIconStyleTable.Stops<UInt8>
            var ring: StationIconStyleTable.Stops<RGBA8>
            var fillOverride: StationIconStyleTable.Stops<RGBA8>
            var fillMode: StationIconStyleTable.Stops<UInt8>
            var brightness: StationIconStyleTable.Stops<Float>
            var imageScale: StationIconStyleTable.Stops<Float>
        }

        func readStops<V>(_ c: inout BinaryCursor, _ val: (inout BinaryCursor) throws -> V) throws -> StationIconStyleTable.Stops<V> {
            let count = Int(try c.u8())
            var zooms: [Int] = []
            zooms.reserveCapacity(count)
            for _ in 0..<count { zooms.append(Int(try c.u8())) }
            var values: [V] = []
            values.reserveCapacity(count)
            for _ in 0..<count { values.append(try val(&c)) }
            return StationIconStyleTable.Stops(zooms: zooms, values: values)
        }

        let bundleCount = Int(try c.u16())
        var bundles: [StopBundle] = []
        bundles.reserveCapacity(bundleCount)
        for _ in 0..<bundleCount {
            bundles.append(StopBundle(
                iconStyle: try readStops(&c) { try $0.u8() },
                sizeModifier: try readStops(&c) { try $0.u8() },
                shieldVariant: try readStops(&c) { try $0.u8() },
                ring: try readStops(&c) { try $0.rgba8() },
                fillOverride: try readStops(&c) { try $0.rgba8() },
                fillMode: try readStops(&c) { try $0.u8() },
                brightness: try readStops(&c) { try $0.f32() },
                imageScale: try readStops(&c) { try $0.f32() }
            ))
        }

        let rowCount = Int(try c.u32())
        var table: [StationIconStyleTable.Key: [StationIconStyleTable.Row]] = [:]
        table.reserveCapacity(rowCount / 6)
        for _ in 0..<rowCount {
            let recId = Int(try c.i32())
            let attrId = Int(try c.u32())
            let rawPeriod = Int(try c.u8())
            let rawState = Int(try c.u8())
            let selCode = try c.u8()
            let bIdx = Int(try c.u16())
            guard attrId < attrSets.count, bIdx < bundles.count,
                  let period = Period(rawValue: rawPeriod),
                  let state = ApplicationState(rawValue: rawState) else {
                throw StylePackError.malformed("bad icon row entry")
            }
            let selected: Bool?
            switch selCode {
            case 0: selected = nil
            case 1: selected = false
            case 2: selected = true
            default: throw StylePackError.malformed("bad icon selected code \(selCode)")
            }
            let b = bundles[bIdx]
            let row = StationIconStyleTable.Row(
                id: recId, selected: selected,
                iconStyle: b.iconStyle, sizeModifier: b.sizeModifier, shieldVariant: b.shieldVariant,
                ring: b.ring, fillOverride: b.fillOverride, fillMode: b.fillMode,
                brightness: b.brightness, imageScale: b.imageScale
            )
            let key = StationIconStyleTable.Key(attributes: attrSets[attrId], period: period, state: state)
            table[key, default: []].append(row)
        }
        return StationIconStyleTable(rows: table, rowCount: rowCount)
    }

    private func decodeTextStyles(_ c: inout BinaryCursor, attrSets: [[Int: Int]]) throws -> TextStyleTable {
        func str(_ id: UInt32) throws -> String {
            let idx = Int(id)
            guard idx < strings.count else { throw StylePackError.malformed("bad string id \(idx)") }
            return strings[idx]
        }
        var fontCache: [UInt32: FontKey] = [:]
        func font(_ id: UInt32) throws -> FontKey {
            if let f = fontCache[id] { return f }
            let s = try str(id)
            guard let fk = FontKey(s) else { throw StylePackError.malformed("bad FontKey \(s)") }
            fontCache[id] = fk
            return fk
        }
        func readStops<V>(_ c: inout BinaryCursor, _ val: (inout BinaryCursor) throws -> V) throws -> TextStyleTable.Stops<V> {
            let count = Int(try c.u8())
            var zooms: [Int] = []
            zooms.reserveCapacity(count)
            for _ in 0..<count { zooms.append(Int(try c.u8())) }
            var values: [V] = []
            values.reserveCapacity(count)
            for _ in 0..<count { values.append(try val(&c)) }
            return TextStyleTable.Stops(zooms: zooms, values: values)
        }

        let sheet = try str(try c.u32())
        let contentScale = try c.f64()
        let scaleCount = Int(try c.u8())
        var textScale: [Double] = []
        var haloScale: [Double] = []
        for _ in 0..<scaleCount { textScale.append(try c.f64()) }
        for _ in 0..<scaleCount { haloScale.append(try c.f64()) }
        let maxDynamicTextScale = try c.f64()
        let layoutCount = Int(try c.u8())
        var layouts = Set<Int>()
        for _ in 0..<layoutCount { layouts.insert(Int(try c.i32())) }
        let haloMaxDistancePt = try c.f64()

        let kinds: [TextElementKind] = [.stationName, .stationSecondaryText, .lineName]
        var wrapMaxChars: [TextElementKind: Int] = [:]
        for k in kinds {
            wrapMaxChars[k] = Int(try c.i32())
        }

        let stateRowCount = Int(try c.u16())
        var rows: [TextStyleTable.StateRow] = []
        rows.reserveCapacity(stateRowCount)
        for _ in 0..<stateRowCount {
            rows.append(TextStyleTable.StateRow(
                font: try readStops(&c) { try font(try $0.u32()) },
                size: try readStops(&c) { try $0.f64() },
                interp: try readStops(&c) { (try $0.u8()) != 0 },
                text16: try readStops(&c) { [try $0.u16(), try $0.u16(), try $0.u16(), try $0.u16()] },
                halo16: try readStops(&c) { [try $0.u16(), try $0.u16(), try $0.u16(), try $0.u16()] },
                lumText: try readStops(&c) { try $0.f32() },
                lumHalo: try readStops(&c) { try $0.f32() },
                haloWidth: try readStops(&c) { try $0.f64() },
                opacity: try readStops(&c) { try $0.f64() },
                colorSource: try readStops(&c) { Int(try $0.i32()) },
                layout: try readStops(&c) { Int(try $0.i32()) },
                visibility: try readStops(&c) { Int(try $0.i32()) },
                textSource: try readStops(&c) { Int(try $0.i32()) },
                tracking: try readStops(&c) { try $0.f64() },
                marginTop: try readStops(&c) { try $0.f64() },
                marginLeft: try readStops(&c) { try $0.f64() },
                marginBottom: try readStops(&c) { try $0.f64() },
                marginRight: try readStops(&c) { try $0.f64() },
                imageScale: try readStops(&c) { try $0.f64() },
                lineHeight: try readStops(&c) { try $0.f64() },
                secondaryGap: try readStops(&c) { try $0.f64() }
            ))
        }

        let elemCount = Int(try c.u32())
        var elements: [TextStyleTable.Element] = []
        elements.reserveCapacity(elemCount)
        var index: [TextElementKind: [[Int: Int]: Int]] = [:]
        for _ in 0..<elemCount {
            let id = try str(try c.u32())
            let kindIdx = Int(try c.u8())
            let cls = try str(try c.u32())
            let attrIdx = Int(try c.u32())
            let stateCount = Int(try c.u8())
            guard kindIdx < kinds.count, attrIdx < attrSets.count else {
                throw StylePackError.malformed("bad text element header")
            }
            let kind = kinds[kindIdx]
            let attrs = attrSets[attrIdx]
            var records: [String: Int] = [:]
            var rowOf: [String: Int] = [:]
            records.reserveCapacity(stateCount)
            rowOf.reserveCapacity(stateCount)
            for _ in 0..<stateCount {
                let stKey = try str(try c.u32())
                let recId = Int(try c.i32())
                let rIdx = Int(try c.u16())
                guard rIdx < rows.count else { throw StylePackError.malformed("bad text row index \(rIdx)") }
                records[stKey] = recId
                rowOf[stKey] = rIdx
            }
            index[kind, default: [:]][attrs] = elements.count
            elements.append(TextStyleTable.Element(
                id: id, kind: kind, cls: cls, attributes: attrs, records: records, rows: rowOf
            ))
        }

        let families: [LogoFamily] = [.bus, .ferry, .hsr, .metro_57_2, .metro_57_4, .rail_57_2, .rail_JR, .tram]
        var logoGroups: [LogoFamily: [String: TextStyleTable.Stops<Int>]] = [:]
        for fam in families {
            let stCount = Int(try c.u8())
            var famMap: [String: TextStyleTable.Stops<Int>] = [:]
            for _ in 0..<stCount {
                let stName = try str(try c.u32())
                famMap[stName] = try readStops(&c) { Int(try $0.i32()) }
            }
            logoGroups[fam] = famMap
        }

        let shapes: [LogoShape] = [
            .letterDisc, .codeSquare, .pill,
            .osakaDisc, .kyotoDisc, .sapporoSubwayDisc,
            .nagoyaRing, .sendaiRing, .todenRing,
            .sapporoTramPill,
        ]
        var logoArtworks: [LogoShape: [Int: TextStyleTable.LogoArtwork]] = [:]
        for shape in shapes {
            let artName = try str(try c.u32())
            let grpCount = Int(try c.u8())
            var grpMap: [Int: TextStyleTable.LogoArtwork] = [:]
            for _ in 0..<grpCount {
                let gi = Int(try c.i32())
                let fk = try font(try c.u32())
                let fontPx = try c.f64()
                let tc = try c.rgba8()
                let layerCount = Int(try c.u8())
                var layers: [(fill: RGBA8, lineColour: Bool)] = []
                layers.reserveCapacity(layerCount)
                for _ in 0..<layerCount {
                    let fill = try c.rgba8()
                    let isLine = (try c.u8()) != 0
                    layers.append((fill, isLine))
                }
                let varCount = Int(try c.u8())
                var variants: [LogoVariant] = []
                variants.reserveCapacity(varCount)
                for _ in 0..<varCount {
                    let chars = Int(try c.i32())
                    let stretched = (try c.u8()) != 0
                    let wPx = Int(try c.i32())
                    let hPx = Int(try c.i32())
                    let capsCount = Int(try c.u8())
                    var caps: [Int] = []
                    caps.reserveCapacity(capsCount)
                    for _ in 0..<capsCount { caps.append(Int(try c.i32())) }
                    let pad = try c.f64()
                    let tx = try c.f64()
                    let bl = try c.f64()
                    variants.append(LogoVariant(
                        chars: chars, stretched: stretched, widthPx: wPx, heightPx: hPx,
                        capsPx: caps, paddingPx: pad, textXPx: tx, baselinePx: bl
                    ))
                }
                grpMap[gi] = TextStyleTable.LogoArtwork(
                    artwork: artName, font: fk, fontPx: fontPx, textColor: tc, layers: layers, variants: variants
                )
            }
            logoArtworks[shape] = grpMap
        }

        let modes: [BreakMode] = [.latin, .zhHans, .ja, .zhTW]
        var breakSets: [BreakMode: BreakSets] = [:]
        for mode in modes {
            let a = try str(try c.u32())
            let b = try str(try c.u32())
            breakSets[mode] = BreakSets(noBreakBefore: Set(a.unicodeScalars), noBreakAfter: Set(b.unicodeScalars))
        }

        let icRefCount = Int(try c.u16())
        var icReference: [(rgba16: [UInt16], adjustment: Float, rgba8: RGBA8)] = []
        icReference.reserveCapacity(icRefCount)
        for _ in 0..<icRefCount {
            let c16 = [try c.u16(), try c.u16(), try c.u16(), try c.u16()]
            let adj = try c.f32()
            let rgba = try c.rgba8()
            icReference.append((c16, adj, rgba))
        }

        return TextStyleTable(
            sheet: sheet, contentScale: contentScale, elements: elements, rows: rows, index: index,
            textScale: textScale, haloScale: haloScale, maxDynamicTextScale: maxDynamicTextScale,
            textLayouts: layouts, haloMaxDistancePt: haloMaxDistancePt, wrapMaxChars: wrapMaxChars,
            logoGroups: logoGroups, logoArtworks: logoArtworks, breakSets: breakSets, icReference: icReference
        )
    }
}

private struct BinaryCursor {
    let bytes: [UInt8]
    var offset: Int
    let end: Int

    var remaining: Int { end - offset }

    mutating func advance(_ count: Int) throws -> Int {
        guard count >= 0, offset + count <= end else {
            throw StylePackError.malformed("unexpected EOF at \(offset)+\(count) > \(end)")
        }
        let start = offset
        offset += count
        return start
    }

    mutating func u8() throws -> UInt8 {
        let p = try advance(1)
        return bytes[p]
    }

    mutating func u16() throws -> UInt16 {
        let p = try advance(2)
        return UInt16(bytes[p]) | (UInt16(bytes[p + 1]) << 8)
    }

    mutating func u32() throws -> UInt32 {
        let p = try advance(4)
        return UInt32(bytes[p])
            | (UInt32(bytes[p + 1]) << 8)
            | (UInt32(bytes[p + 2]) << 16)
            | (UInt32(bytes[p + 3]) << 24)
    }

    mutating func i32() throws -> Int32 {
        Int32(bitPattern: try u32())
    }

    mutating func u64() throws -> UInt64 {
        let lo = UInt64(try u32())
        let hi = UInt64(try u32())
        return lo | (hi << 32)
    }

    mutating func f32() throws -> Float {
        Float(bitPattern: try u32())
    }

    mutating func f64() throws -> Double {
        Double(bitPattern: try u64())
    }

    mutating func rgba8() throws -> RGBA8 {
        let p = try advance(4)
        return RGBA8(r: bytes[p], g: bytes[p + 1], b: bytes[p + 2], a: bytes[p + 3])
    }

    mutating func color16() throws -> RailStyleTable.Color16 {
        let r = Float(try u16())
        let g = Float(try u16())
        let b = Float(try u16())
        let a = Float(try u16())
        return RailStyleTable.Color16(r, g, b, a)
    }
}
