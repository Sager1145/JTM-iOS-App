import Foundation

// U3b (CONTRACT §2.3, Amendment 1 A-1, A-2, A-3, A-5, E-1, E-4, E-5). Line style: record matching, per-zoom-record
// sampling of the 854-stop export at the integer zoom, and the line-label keys.
//
// Evidence (CONTRACT §0.2, RE analysis/recheck/A-STYLE.md): matching = VectorKit matchAttributes (EXACT; route-type
// families from A-STYLE.leaf_paths.out.txt); sampling = zoom-indexed byte table at CartoStyle+0x10, absent key →
// gss::defaultValueForKey, never a value from another row (EXACT); `_resolveStyle` reads every key at the tile's
// integer zoom (EXACT, no zoom interpolation); row reconstruction from the sparse export = I-3. Conditional styles
// are not applied (D-15) except the attr-57 label conditional in `labelStyle` and the Increase Contrast (65671 = 1)
// conditionals of 0x5e / 0x61 / 0x5c / 0x5d (A6, compiled into `Resources/Style/style.pack` by tools/build_style_pack.py).
// Colours (§20, R-42 B1 / Sweep A4 / A5): sheet colours raw as linear; a missing 0x5c takes the feature RGBA linearised
// (TransitLine ctor); brightness in linear; stored as trunc(255·v) (`_processStylePixelsIfNecessary`).
// Units: widths and spacing in pt (1 raw unit = 1 pt, §0.3).

extension RailStyleTable {
    public static let supportedFormat = "transit-style.complete-zoom-stops.v1"
}

public final class RailStyleTable: @unchecked Sendable {
    // MARK: Storage

    /// 16-bit-per-channel colour, as VectorKit stores it (Color<uint16_t, 4>); `u16/65535` is used AS a linear value
    /// (the style texture is RGBA8Unorm, the target sRGB: R-42 §2 `0x5d` raw, no sRGB→linear step).
    struct Color16: Equatable {
        var r: Float, g: Float, b: Float, a: Float
        init(_ r: Float, _ g: Float, _ b: Float, _ a: Float) { self.r = r; self.g = g; self.b = b; self.a = a }
        var linear: SIMD4<Float> { SIMD4(r, g, b, a) / 65535 }
    }

    /// A feature (tile) RGBA as `TransitLine+0x24` holds it: sRGB colour channels linearised (TransitLine ctor curve,
    /// VALUE-001), alpha / 255. JR East #088946 → (0.0024, 0.2502, 0.0612) (R-42 §3).
    static func featureLinear(_ c: RGBA8) -> SIMD4<Float> {
        SIMD4(ColorSpace.linear(Float(c.r) / 255), ColorSpace.linear(Float(c.g) / 255), ColorSpace.linear(Float(c.b) / 255),
              Float(c.a) / 255)
    }

    /// Style-pixel bytes of a linear colour. A-6 (`fmla` @0x1cb3761b4–c8, on linear values, Sweep A4): `c' = 1 + (c − 1)·b`
    /// per colour channel, only when the key is present and the colour's alpha is > 0; alpha untouched. Then
    /// `trunc(255·v)` (Sweep A5, @0x1cb556d4c–54).
    static func styleBytes(_ c: SIMD4<Float>, brightness: Float?) -> RGBA8 {
        let k = c.w > 0 ? brightness ?? 1 : 1
        func ch(_ v: Float) -> UInt8 { ColorSpace.truncByte(1 + (v - 1) * k) }
        return RGBA8(r: ch(c.x), g: ch(c.y), b: ch(c.z), a: ColorSpace.truncByte(c.w))
    }

    /// One authored export stop = the per-zoom record of every zoom from `z` up to the next stop. A nil member is an
    /// ABSENT key: the sampler returns `defaultValueForKey` for it (ch27 §27.10).
    struct Row {
        var fill: Float?, stroke: Float?, spacing: Float?              // 0x5e 0x61 0x108
        var fillBrightness: Float?, strokeBrightness: Float?           // 0x114 0x115
        var dashInset: Float?                                          // 0x146
        var fillColor: Color16?, casingColor: Color16?, accentColor: Color16?   // 0x5c 0x5d 0x97
        var sortKey: UInt32?                                           // 0x68
        var sameSysColor: Bool?, sysThresh: UInt32?, group: Bool?, groupThresh: UInt32?   // 0x109 0x10b 0x10c 0x10d
        var visible: Bool?                                             // 0x5b
        var batchLayer: UInt8?                                         // 0x155
        var dash: [Float]?                                             // 0x12c
        static let empty = Row()
    }

    /// Context branch of one matching attribute (HB ch30 §30.10: exact child / default child / branch not in the tree).
    enum Branch: Equatable {
        case absent                // the record's path does not name the attribute: wildcard
        case any                   // "default": matches every query value, loses to an equal exact branch
        case value(Int)
    }

    struct Record {
        var id: Int
        var type: Int              // attr 37 of the export's first path = the route-type family (A-1)
        var period: Int            // attr 65537
        var state: Int             // attr 65550
        var selected: Branch       // attr 65538
        var system: Branch         // attr 10
        var mergeType: Branch      // attr 65557 (0x10015)
        var stops: [(z: Int, row: Row)]
        /// Reconstruction of the zoom-indexed byte table `style+0x10` (I-3): zoom n → index of the stop with the
        /// greatest z ≤ n, nil before the first stop. 24 entries (zoom clamps to 23).
        var rowIndex: [Int?]

        init(id: Int, type: Int, period: Int, state: Int,
             selected: Branch = .absent, system: Branch = .absent, mergeType: Branch = .absent,
             stops: [(z: Int, row: Row)]) {
            let sorted = stops.sorted { $0.z < $1.z }
            var index: [Int?] = Array(repeating: nil, count: 24)
            for n in 0...23 { index[n] = sorted.lastIndex { $0.z <= n } }
            self.id = id; self.type = type; self.period = period; self.state = state
            self.selected = selected; self.system = system; self.mergeType = mergeType
            self.stops = sorted; self.rowIndex = index
        }

        func row(_ n: Int) -> Row {
            let z = min(max(n, 0), 23)
            return rowIndex[z].map { stops[$0].row } ?? .empty
        }
    }

    struct IncreaseContrastRow {
        var fill: [Float?] = Array(repeating: nil, count: 24), stroke: [Float?] = Array(repeating: nil, count: 24)
        var fillColor: [Color16?] = Array(repeating: nil, count: 24), casingColor: [Color16?] = Array(repeating: nil, count: 24)
    }

    private struct BucketKey: Hashable {
        let type: Int
        let period: Int
        let state: Int
    }

    private let records: [Record]
    private let recordBuckets: [BucketKey: [Int]]
    private let contrast: [Int: IncreaseContrastRow]
    public let recordCount: Int
    public let stopCount: Int
    /// Record ids in file order.
    public var recordIds: [Int] { records.map(\.id) }

    init(records: [Record], contrast: [Int: IncreaseContrastRow] = [:]) {
        self.records = records
        var buckets: [BucketKey: [Int]] = [:]
        for idx in records.indices {
            let r = records[idx]
            buckets[BucketKey(type: r.type, period: r.period, state: r.state), default: []].append(idx)
        }
        self.recordBuckets = buckets
        self.contrast = contrast
        self.recordCount = records.count
        self.stopCount = records.reduce(0) { $0 + $1.stops.count }
    }

    // MARK: Record matching — the ONE place that decides which style record a line's attributes match

    /// overlayType: the leaf chain of every line record requires 65549 = 2 (Transit); implied by every query (A-1).
    static let overlayAttribute = 65549, overlayTransit = 2

    /// Record id for a line's style query; nil = the route type is in no family (no record, line not drawn).
    public func match(_ q: LineStyleQuery) -> Int? { matchRecord(q)?.id }

    /// A-1 (EXACT, `A-STYLE.leaf_paths.out.txt`): attr 37 is the GTFS (extended) route type; the matcher has an exact
    /// branch per value, and each value reaches one family of records. Returns the family's `37:` value in the
    /// export's record paths (rail 2, HSR 101, urban 0, ferry 4, bus 3); nil = no branch → no record.
    static func family(routeType t: Int) -> Int? {
        switch t {
        case 2, 100, 102...107, 109...115, 117, 300: return 2
        case 101: return 101
        case 0, 1, 5, 6, 7, 108, 116, 400...405, 500, 600, 900...906, 1300...1307, 1400...1402, 1800: return 0
        case 4, 1000...1021, 1200: return 4
        case 3, 200...209, 700...716, 800: return 3
        default: return nil
        }
    }

    private func matchRecord(_ q: LineStyleQuery) -> Record? {
        guard let type = Self.family(routeType: q.routeType),
              let bucket = recordBuckets[BucketKey(type: type, period: q.period.rawValue, state: q.state.rawValue)]
        else { return nil }
        let selectedQuery = q.selected.map { $0 ? 1 : 0 }
        let mergeQuery = Int(q.mergeType)
        var bestIdx: Int?
        var bestScore = -1
        for idx in bucket {
            // ch30 §30.10: an attribute absent from the query follows the default branch only; a value in the
            // query follows the exact branch and the default branch, exact wins; a record that does not name the
            // attribute is a wildcard.
            guard let s = Self.branchScore(records[idx].selected, query: selectedQuery, weight: 2),
                  let y = Self.branchScore(records[idx].system, query: q.attr10, weight: 4),
                  let m = Self.branchScore(records[idx].mergeType, query: mergeQuery, weight: 1) else { continue }
            let score = s + y + m
            if bestIdx == nil || score > bestScore { bestIdx = idx; bestScore = score }
        }
        return bestIdx.map { records[$0] }
    }

    /// nil = the record's branch rejects the query value; else the specificity score.
    private static func branchScore(_ branch: Branch, query: Int?, weight: Int) -> Int? {
        switch branch {
        case .absent, .any: return 0
        case .value(let v): return query == v ? weight : nil
        }
    }

    // MARK: Sampling (A-2: integer zoom, one row; A-3: gss defaults)

    /// No record ⇒ every key is absent ⇒ every default (recordId −1, fill 0 = not drawn). Every key is read at
    /// `min(n, 23)` (`_resolveStyle(int z)`, A-2).
    public func resolve(_ q: LineStyleQuery, zoom n: Int, feature: RGBA8) -> ResolvedLineStyle {
        sample(matchRecord(q), zoom: n, feature: feature, increaseContrast: q.increaseContrast)
    }

    /// Samples a record by id (records of application states the app never queries, e.g. 3574 / 3575, are only
    /// reachable this way). Test entry point; the app goes through `resolve(_:zoom:feature:)`.
    func resolve(recordId id: Int, zoom n: Int, feature: RGBA8, increaseContrast: Bool = false) -> ResolvedLineStyle? {
        guard let record = records.first(where: { $0.id == id }) else { return nil }
        return sample(record, zoom: n, feature: feature, increaseContrast: increaseContrast)
    }

    /// `gss::defaultValueForKey` (A-STYLE defaults row, EXACT): floats 0, 0x114 / 0x115 1.0, uints 0, bools false,
    /// 0x5b true, 0x5d `kDefaultStrokeColor` #FFFFFFFF in both periods, 0x97 #000000FF, 0x155 1, dash empty.
    /// 0x5c is the exception: `_resolveStyle` replaces a miss with the feature RGBA (`TransitLine+0x24`).
    private static let defaultCasing = Color16(65535, 65535, 65535, 65535)
    private static let defaultAccent = Color16(0, 0, 0, 65535)

    private func sample(_ record: Record?, zoom n: Int, feature: RGBA8, increaseContrast: Bool) -> ResolvedLineStyle {
        var row = record?.row(min(n, 23)) ?? .empty
        if increaseContrast, let id = record?.id, let ic = contrast[id] {     // A6: the 65671 conditional wins per key
            let z = min(max(n, 0), 23)
            row.fill = ic.fill[z] ?? row.fill
            row.stroke = ic.stroke[z] ?? row.stroke
            row.fillColor = ic.fillColor[z] ?? row.fillColor
            row.casingColor = ic.casingColor[z] ?? row.casingColor
        }
        let fill = row.fill ?? 0
        let stroke = row.stroke ?? 0
        return ResolvedLineStyle(
            recordId: record?.id ?? -1,
            fill: fill,
            stroke: stroke,
            outer: fill.addingProduct(stroke, 2),               // fmadd @0x1cb376410
            spacing: row.spacing ?? 0,
            sortKey: row.sortKey ?? 0,
            sameSysColor: row.sameSysColor ?? false,
            sysThresh: row.sysThresh ?? 0,
            group: row.group ?? false,
            groupThresh: row.groupThresh ?? 0,
            batchLayer: row.batchLayer ?? 1,
            visible: row.visible ?? true,
            fillColor: Self.styleBytes(row.fillColor?.linear ?? Self.featureLinear(feature), brightness: row.fillBrightness),
            casingColor: Self.styleBytes((row.casingColor ?? Self.defaultCasing).linear, brightness: row.strokeBrightness),
            accentColor: Self.styleBytes((row.accentColor ?? Self.defaultAccent).linear, brightness: nil),
            dash: row.dash ?? [],
            dashInset: row.dashInset ?? 0)
    }

    // MARK: Line-label keys (E-1, E-4, E-5)

    /// Label keys of the record a line matches; nil ⇔ `match(q) == nil`. Constant over zoom. Values per family
    /// (EXACT, Amendment 1 §9 query run): `0x78` name min zoom, `0x79` logo min zoom, `0x80` logo flag of the record
    /// (bus leaves it unset → default 1); `0x7a` unset on every record → `kDefaultLabelSpacing` 250 pt; `0xe4` 10 pt,
    /// `0xe3` 2.5 pt on every record. The attr-57 conditional rewrites `0x80`: 57 ∈ {3, 4} → 1, 57 = 2 → 0.
    public func labelStyle(_ q: LineStyleQuery) -> LineLabelStyle? {
        guard let record = matchRecord(q) else { return nil }
        let (nameMinZoom, shieldMinZoom, recordShields): (Int, Int, Bool)
        switch record.type {
        case 2, 101: (nameMinZoom, shieldMinZoom, recordShields) = (5, 7, false)
        case 0: (nameMinZoom, shieldMinZoom, recordShields) = (11, 11, false)
        case 3: (nameMinZoom, shieldMinZoom, recordShields) = (13, 13, true)
        default: (nameMinZoom, shieldMinZoom, recordShields) = (0, 0, false)     // ferry (4): 0x78 / 0x79 absent
        }
        let shields: Bool
        switch q.attr57 {
        case 3?, 4?: shields = true
        case 2?: shields = false
        default: shields = recordShields
        }
        return LineLabelStyle(nameMinZoom: nameMinZoom, shieldMinZoom: shieldMinZoom, shields: shields,
                              nameShieldGap: 10, shieldGap: 2.5, spacing: 250)
    }
}
