import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for the coordinator's remaining stroke selection
/// (trip-loading plan, unit U5, trimmed Step 4a). The off-main MK ride
/// polyline builder and its coordinator wiring retired with the MK ride
/// overlays: Metal's trip pass is the only ride display now, while frame
/// stroke selection still backs markers and the tap index. They read app
/// sources, so they live in RailKit: the hosted app tests cannot read the
/// repository folder.
@Suite("RegressionGuardRideStrokeStructure")
struct RegressionGuardRideStrokeStructure {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }

    private static func body(from start: String, to end: String) throws -> Substring {
        let source = coordinator
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    /// Step 4a: no MK ride-overlay path remains in the coordinator, and the
    /// marker lookups it shared with the overlay builder survived in
    /// `MapRideMarkers` (relocated from the retired incremental-update file).
    @Test func noMKLineStrokePathOrEnvSwitchRemains() {
        let full = Self.coordinator
        for gone in ["RideStrokeBuilder", "prepareRideStrokes(", "ridePolylines(",
                     "appendSelectedRideOverlays(", "RideStationOverlay",
                     "RAILMAP_RIDE_STROKES", "mainActorRidePolyline"] {
            #expect(!full.contains(gone), "\(gone) retired with the MK ride overlays")
        }
        let markers = SourceFiles.textRecording("RailMap/Map/MapRideMarkers.swift")
        #expect(markers.contains("struct MarkerSetupCache"))
        #expect(markers.contains("struct RideDeckState"))
    }

    /// Trips and lines share one area: strokes are selected with the trip
    /// area, never the smaller build rect.
    @Test func lineStrokesUseTheTripArea() throws {
        let full = Self.coordinator
        #expect(!full.contains("insetBy(dx: -256"))
        let select = try Self.body(
            from: "for id in result.neededLineIDs where result.strokes[id] == nil",
            to: "return result")
        #expect(select.contains("intersects(rideBuildRect)"))
    }
}
