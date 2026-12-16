import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for the map-lock zoom fixes: the pure rules are
/// tested in RailPresentation; these pin that the app still uses them.
@Suite("RegressionGuardZoomPreparation")
struct RegressionGuardZoomPreparation {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }
    private static var store: String { SourceFiles.textRecording("RailMap/Infrastructure/Network/RailNetworkStore.swift") }
    private static var interaction: String { SourceFiles.textRecording("RailMap/Map/MapInteractionCoordinator.swift") }
    private static var host: String { SourceFiles.textRecording("RailMap/Diagnostics/AppControl/AppControlHost.swift") }

    private static func body(_ source: String, from start: String, to end: String) throws -> Substring {
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    @Test func aMatchWithNewGeometryButEqualRefsStillCountsAsChanged() {
        #expect(Self.coordinator.contains("private func strokeMatchUnchanged("))
        #expect(!Self.coordinator.contains("strokeRefCache[ride.id]?.refs == pending.refs[ride.id]?.refs"))
        #expect(Self.coordinator.contains("if !self.strokeMatchingPending, let map = self.mapView"))
    }

    @Test func memoryWarningRelievesTheMallocZone() {
        #expect(Self.coordinator.contains("malloc_zone_pressure_relief(nil, 0)"))
    }

    @Test func displayStoreSkipsIdenticalRequestsAndSignpostsItsHotPaths() {
        #expect(Self.store.contains("displayRequestMemo.shouldSkip("))
        for name in ["store.activateDisplayLines", "store.publishDisplayNetwork"] {
            #expect(Self.store.contains("\"\(name)\""), "\(name)")
        }
        for name in ["map.update"] {
            #expect(Self.coordinator.contains("\"\(name)\""), "\(name)")
        }
    }

    @Test func stationLookupMapsAreBuiltLazily() throws {
        let replace = try Self.body(
            Self.interaction, from: "func replaceStations(", to: "private func buildStationIndexesIfNeeded()")
        #expect(!replace.contains("stationsByCode[station"))
        #expect(Self.interaction.contains("buildStationIndexesIfNeeded()"))
    }

    @Test func diagnosticsWalkNeverTouchesTheUserLibraryOnCatalyst() {
        #expect(Self.host.contains("targetEnvironment(macCatalyst)"))
        #expect(Self.host.contains("routeSolveAttemptsThisLaunch"))
        #expect(!Self.host.contains("routesSolvedThisLaunch"))
    }

}
