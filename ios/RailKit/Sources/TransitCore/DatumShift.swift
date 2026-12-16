import Foundation
import RailCore

// DatumShift.swift (rules-compliance audit A4; docs/decisions/0004-wgs84-mapkit-datum-boundary.md,
// ios/docs/apple-rail-rendering-plan.md §Data): RLPK packs stay WGS84-canonical on disk; the GCJ-02
// display transform for TW/HK/MO is applied exactly once, in the pack readers at decode/accessor
// level (TilePack index tables + tile pieces, TripPack coordinate accessors) — never in the
// renderer, stats or caches. JP is never shifted. The shift is probe-gated: whether TW/HK/MO
// display in GCJ-02 is a per-device AppleMapDatum probe verdict (China MapKit service) vs WGS84
// (global service), so the readers shift only when the host opts in via `appliesGCJ02Shift`
// (see `appliesShift(requested:region:)`); the default is no shift.
public enum DatumShift {
    public static func isGCJ02Candidate(_ region: String?) -> Bool {
        guard let region else { return false }
        return GCJ02.candidateRegions.contains(region)
    }

    /// The one effective-shift decision shared by both pack readers: the host's opt-in
    /// (its saved probe verdict, e.g. `AppleMapDatum.gcj02Countries`) AND a GCJ-02
    /// candidate region. Either alone is not enough — `false` decodes bit-for-bit as packed.
    public static func appliesShift(requested: Bool, region: String?) -> Bool {
        requested && isGCJ02Candidate(region)
    }

    // MARK: - Region identification

    /// Region code from a pack filename stem ("japan"/"jp" → "jp", "taiwan"/"tw" → "tw",
    /// "hk"/"hongkong"/"hong-kong" → "hk", "mo"/"macau"/"macao" → "mo"); nil for any other stem
    /// (fixtures, combined packs), so the caller falls back to the pack bounds.
    public static func regionCode(filenameStem stem: String) -> String? {
        switch stem.lowercased() {
        case "japan", "jp": return "jp"
        case "taiwan", "tw": return "tw"
        case "hk", "hongkong", "hong-kong": return "hk"
        case "mo", "macau", "macao": return "mo"
        default: return nil
        }
    }

    /// Region code from a pack's (WGS84) bounds: the code whose box contains the bounds centre,
    /// else nil. Boxes are the tw/hk/mo boxes over which the legacy inverse transform was
    /// verified (GCJ02Tests); the per-region shipping packs (japan/taiwan/hk/mo.railpack) have
    /// centres strictly inside exactly one box, and Japan's centre is in none of them.
    public static func regionCode(bounds: Rect2) -> String? {
        guard !bounds.isNull else { return nil }
        let c = bounds.center
        let lon = c.x / Geo.worldMapPoints * 360 - 180
        let lat = Geo.latitudeDegrees(mapY: c.y)
        if (119.3...122.1).contains(lon), (21.8...25.4).contains(lat) { return "tw" }
        if (113.8...114.5).contains(lon), (22.1...22.6).contains(lat) { return "hk" }
        if (113.5...113.62).contains(lon), (22.1...22.25).contains(lat) { return "mo" }
        return nil
    }

    /// Filename hint wins; the bounds are the fallback (TilePack(data:) has no filename).
    public static func resolvedRegion(filenameStem stem: String?, bounds: Rect2) -> String? {
        if let stem, let code = regionCode(filenameStem: stem) { return code }
        return regionCode(bounds: bounds)
    }

    // MARK: - GCJ-02 on map points (the space TilePack stores)

    /// WGS84 map point → GCJ-02 display map point: mp → lon/lat (exact inverse of
    /// `Geo.mapPoint`), one `fromWGS84`, back to mp.
    public static func displayMapPoint(_ mp: Vec2) -> Vec2 {
        let lon = mp.x / Geo.worldMapPoints * 360 - 180
        let lat = Geo.latitudeDegrees(mapY: mp.y)
        let shifted = GCJ02.fromWGS84(Coordinate(lon: lon, lat: lat))
        return Geo.mapPoint(lon: shifted.lon, lat: shifted.lat)
    }

    /// Bounds rect shifted corner-wise (min/max of the four GCJ-02 corners).
    public static func shiftedBounds(_ bounds: Rect2) -> Rect2 {
        guard !bounds.isNull else { return bounds }
        let corners = [
            Vec2(bounds.minX, bounds.minY), Vec2(bounds.minX, bounds.maxY),
            Vec2(bounds.maxX, bounds.minY), Vec2(bounds.maxX, bounds.maxY),
        ].map(displayMapPoint)
        return Rect2.bounding(corners)
    }
}
