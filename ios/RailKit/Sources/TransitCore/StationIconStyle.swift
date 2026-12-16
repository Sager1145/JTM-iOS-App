import Foundation

// U3b (CONTRACT §2.4, Amendment 1 D-1, D-2, D-18). Station icon style: VectorKit's own resolved values per decoded node
// attribute set, precomputed by RE's query harness (D-STATIONS.A.station_query.cpp) and loaded from
// Resources/Style/style.pack (tools/build_style_pack.py); the matcher tree and the conditional resolver are not ported
// (D-18). Artwork: Apple's own art from the IconManager probe (R-42 §5, R-43 §4.2), 1× art for contentScale ≤ 1,
// 2× art above (A2). Units: artwork sizes in px.

public final class StationIconStyleTable: @unchecked Sendable {
    public static let supportedFormat = "transit-style.station-icon-styles.v2"

    /// Zoom-keyed stops "value@firstZoom"; lookup = last stop ≤ n (CONTRACT §2.4).
    struct Stops<Value> {
        var zooms: [Int]
        var values: [Value]
        func value(at n: Int) -> Value {
            // zooms are ascending and start at 0 (checked at build/load); n is already clamped to 0…23.
            values[zooms.lastIndex { $0 <= n }!]
        }
    }

    /// One VectorKit answer: the resolved stops for one (attribute set, period, state, selected) query.
    struct Row {
        var id: Int
        var selected: Bool?              // 65538 of the query; nil = Browse query (no 65538)
        var iconStyle: Stops<UInt8>      // 0xaa
        var sizeModifier: Stops<UInt8>   // 0xbd   (VectorKit uint default 0xFFFFFFFF reads as u8 255)
        var shieldVariant: Stops<UInt8>  // 0x113
        var ring: Stops<RGBA8>           // 0xac
        var fillOverride: Stops<RGBA8>   // 0xd3
        var fillMode: Stops<UInt8>       // 0xd4
        var brightness: Stops<Float>     // 0x112
        var imageScale: Stops<Float>     // 0x1db LabelImageScale (R-43 A1)
    }

    struct Key: Hashable {
        var attributes: [Int: Int]
        var period: Period
        var state: ApplicationState
    }

    private let rows: [Key: [Row]]
    public let rowCount: Int
    /// Distinct style record ids the table reaches.
    public var recordIds: Set<Int> { Set(rows.values.flatMap { $0.map(\.id) }) }

    init(rows: [Key: [Row]], rowCount: Int) {
        self.rows = rows
        self.rowCount = rowCount
    }

    /// The ONE function that picks the station style row (D-2, D-18): the row VectorKit resolved for exactly this
    /// node attribute set, period and state, whose selected-branch is nil (Browse) or equals `q.selected`. A Feature
    /// Selection query with `selected == nil` therefore finds nothing; so does an attribute set the table lacks.
    private func matchRow(_ q: StationIconQuery) -> Row? {
        rows[Key(attributes: q.attributes, period: q.period, state: q.state)]?
            .first { $0.selected == nil || $0.selected == q.selected }
    }

    /// nil ⇒ no record matches ⇒ the station has no label and no dot in that state.
    public func style(_ q: StationIconQuery, zoom n: Int) -> StationIconStyle? {
        guard let r = matchRow(q) else { return nil }
        let z = min(max(n, 0), 23)                               // z = min(intZoom, 23)
        return StationIconStyle(recordId: r.id, iconStyle: r.iconStyle.value(at: z), sizeModifier: r.sizeModifier.value(at: z),
                                shieldVariant: r.shieldVariant.value(at: z), ring: r.ring.value(at: z),
                                fillOverride: r.fillOverride.value(at: z), fillMode: r.fillMode.value(at: z),
                                brightness: r.brightness.value(at: z), imageScale: r.imageScale.value(at: z))
    }

    /// PHASE S: the SIZE-determining fields (sizeModifier 0xbd → sizeGroup, shieldVariant 0x113 → atlas
    /// key, imageScale 0x1db → drawn quad scale of modes 0/1) resolved as of min(zoom, logoThreshold−1)
    /// for this row. Below the threshold this is exactly the current-zoom resolution; at/above it the
    /// fields are identical to threshold−1, so an ordinary dot keeps the previous zoom level's size
    /// instead of stepping to the logo size group (shipped data e.g. modifier 8/group 5 at z14 →
    /// 3/group 2 at the z15 logo threshold; `ordinaryDotSizeGroup`'s shipped-group fallback therefore
    /// also picks the same group above the threshold as below). Non-size fields (ring/fill/brightness)
    /// are not frozen and stay at the current zoom; in the shipped pack none of them steps at/after the
    /// threshold anyway (shieldVariant never steps in any row). Scope: stationDotsOnly ordinary dots
    /// only — the faithful (non-dotsOnly) path keeps `style(_:zoom:)`.
    public func ordinaryDotSizeFields(_ q: StationIconQuery, zoom n: Int)
        -> (sizeModifier: UInt8, shieldVariant: UInt8, imageScale: Float)? {
        guard let r = matchRow(q) else { return nil }
        let z = min(max(n, 0), 23)
        var ez = z
        if let i = r.iconStyle.values.firstIndex(of: 7), r.iconStyle.zooms[i] > 0 {
            ez = min(z, r.iconStyle.zooms[i] - 1)
        }
        return (sizeModifier: r.sizeModifier.value(at: ez), shieldVariant: r.shieldVariant.value(at: ez),
                imageScale: r.imageScale.value(at: ez))
    }
}

// MARK: - Artwork (R-43 §2 steps 3–4, §4.2; art compiled into Resources/Style/style.pack by tools/build_style_pack.py)

/// One artwork as the GPU receives it: `size` px, RGBA8 row-major from the image's top row (value 0: R tint, G ring,
/// B disc, A = B; values 1–3: premultiplied; TRANSIT-Fallback: premultiplied linear).
public struct StationArt: Sendable {
    public var size: SIMD2<Int>
    public var rgba: [UInt8]
    public init(size: SIMD2<Int>, rgba: [UInt8]) {
        self.size = size; self.rgba = rgba
    }
}

extension StationArtwork {
    /// W9 (`newIconPart` 0x1cbad6ab4–0x1cbad6af0): `delta = (1…9) ? kDelta[m−1] : 0`; `clamp(base + delta, 0, 9)`,
    /// base = `LabelManager+0xd80` = the shield size: 4 for GEOMapTextSize 0 / 2, 5 for 1 (R-43 §3, A8). The app has no
    /// GEOMapTextSize setting (macOS default 0), so every caller passes the default 4.
    public static func sizeGroup(sizeModifier m: UInt8, base: Int = 4) -> Int {
        let delta = [-1, 2, -2, 3, -3, 4, 5, 1, -4]
        let d = (1...9).contains(Int(m)) ? delta[Int(m) - 1] : 0
        return min(max(base + d, 0), 9)
    }

    /// `infoForIcon` @0x1cbd1ba44: `shieldVariant == 2 ? 0x1004a : 0x10016`.
    public static func atlasKey(shieldVariant: UInt8) -> UInt32 { shieldVariant == 2 ? 0x1004a : 0x10016 }

    /// A2 (`imageForKeyValue` @0x1cbe9d914–18, `frintp`): the art variant is ceil(contentScale): 1× art for cs ≤ 1, 2× art
    /// for any cs > 1 (a 3× display draws the 2× art).
    public static func artScale(contentScale: Double) -> Int { contentScale > 1 ? 2 : 1 }

    /// Apple's dumped art (IconManager probe, R-42 §5 / R-43 §4.2), nil = no atlas entry: `infoForIcon` returns null and
    /// `initializeExternalIcon` makes no icon, so there is no dot (A7; never hit with shipped data).
    public static func art(key: UInt32, value: UInt8, sizeGroup: Int, contentScale: Double) -> StationArt? {
        StylePack.shared.dotArt("\(artScale(contentScale: contentScale))/0x\(String(key, radix: 16))/\(value)/\(sizeGroup)")
    }

    /// px, drawn × `0x1db` for modes 0/1 (R-43 A1); nil = no atlas entry.
    public static func size(key: UInt32, value: UInt8, sizeGroup: Int, contentScale: Double) -> SIMD2<Int>? {
        StylePack.shared.dotArtSize("\(artScale(contentScale: contentScale))/0x\(String(key, radix: 16))/\(value)/\(sizeGroup)")
    }

    /// The size group to draw an ordinary (value-0) station dot with: `sizeGroup` when its value-0 art ships,
    /// else the first shipped value-0 group (2, then 3…5). Groups 0/1 ship no value-0 art for either shield
    /// (0x10016/0x1004a, 1×/2× — the probe table in StationIconStyleTests), which would otherwise drop the dot
    /// under stationDotsOnly. Non-dotsOnly modes keep the resolved group (Apple parity, no fallback).
    public static func ordinaryDotSizeGroup(key: UInt32, sizeGroup: Int, contentScale: Double) -> Int {
        for g in [sizeGroup, 2, 3, 4, 5] where size(key: key, value: 0, sizeGroup: g, contentScale: contentScale) != nil {
            return g
        }
        return sizeGroup
    }

    /// Horizontal gap between side-by-side MultiPOI operator icons in points (`BalloonLabelPart`, 2 * cs px).
    public static let multiPOIGapPt = 2
    /// Maximum side-by-side operator icons drawn on one MultiPOI station node.
    public static let multiPOIMaxIcons = 3

    /// A6 (R-43 §6): the MultiPOI fallback icon from Z15, "TRANSIT-Fallback" at `sizeGroup` (same formula as the dot):
    /// 1× 16 / 18 / 22 px, 2× 30 / 34 / 42 px for groups 2 / 3 / 4. nil when not shipped for `sizeGroup`.
    public static func multiPOI(sizeGroup: Int, contentScale: Double) -> StationArt? {
        StylePack.shared.dotArt("\(artScale(contentScale: contentScale))/TRANSIT-Fallback/\(sizeGroup)")
    }

    /// VectorKit's exact `TransitNodeLabelFeature::newIconPart` (`0x1cbad5ec4–0x1cbad6750`) fallback chain:
    /// `attr 50 (TransitLine) → attr 49 (TransitOperator) → attr 37 (TransitRouteType) → "TRANSIT-Fallback"`.
    /// Returns the scale-independent key (e.g. `"k49/174/2"`, `"k37/101/2"`, `"TRANSIT-Fallback/2"`) or nil when unavailable.
    public static func multiPOIKey(attr50: Int?, attr49: Int?, attr37: Int?, sizeGroup: Int, contentScale: Double) -> String? {
        let scale = artScale(contentScale: contentScale)
        let opSG = sizeGroup >= 5 ? 4 : sizeGroup
        let pack = StylePack.shared
        if let v50 = attr50, pack.hasOperatorArt(scale: scale, kind: 50, value: v50, sizeGroup: opSG) {
            return "k50/\(v50)/\(opSG)"
        }
        if let v49 = attr49, pack.hasOperatorArt(scale: scale, kind: 49, value: v49, sizeGroup: opSG) {
            return "k49/\(v49)/\(opSG)"
        }
        if let v37 = attr37, pack.hasOperatorArt(scale: scale, kind: 37, value: v37, sizeGroup: opSG) {
            return "k37/\(v37)/\(opSG)"
        }
        if pack.dotArtSize("\(scale)/TRANSIT-Fallback/\(sizeGroup)") != nil {
            return "TRANSIT-Fallback/\(sizeGroup)"
        }
        return nil
    }

    /// Artwork for a key returned by `multiPOIKey(...)` at `contentScale`.
    public static func multiPOIArt(key: String, contentScale: Double) -> StationArt? {
        let scale = artScale(contentScale: contentScale)
        let fullKey = "\(scale)/\(key)"
        let pack = StylePack.shared
        return pack.dotArt(fullKey) ?? pack.operatorArt(fullKey)
    }

    /// Every dot + fallback artwork entry (atlas packing): key `"<scale>/<name>/…"`.
    public static func allArt(contentScale: Double) -> [(name: String, art: StationArt)] {
        StylePack.shared.allDotArt(scale: artScale(contentScale: contentScale))
    }

    /// Deduplicated MultiPOI operator/routeType artwork groups for `contentScale`: each group holds one unique
    /// `StationArt` and every scale-stripped key (`"k49/174/2"`, `"k37/100/2"`, …) that maps to it.
    public static func allMultiPOIOperatorGroups(contentScale: Double) -> [(keys: [String], art: StationArt)] {
        StylePack.shared.allOperatorGroups(scale: artScale(contentScale: contentScale))
    }

    /// Node point of modes 0 / 1 in the art (R-43 §2.1, R-44 §7): `(⌊W/2⌋, min(⌊W/2⌋, ⌊H/2⌋))` px from the art's
    /// top-left (y down). The quad spans `−anchor … size − anchor` around the snapped station pixel.
    public static func anchor(size: SIMD2<Int>) -> SIMD2<Int> {
        SIMD2(size.x / 2, min(size.x / 2, size.y / 2))
    }
}
