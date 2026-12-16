import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for map-lock round 8 (continuous zoom-out). The
/// pure rules are tested in RailPresentation; these pin that the app uses them.
@Suite("RegressionGuardRound8")
struct RegressionGuardRound8 {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }

    private static func body(_ source: String, from start: String, to end: String) throws -> Substring {
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    @Test func travelIsGatedOnZoomMotionNotRecognisers() {
        let c = Self.coordinator
        #expect(!c.contains("if isManipulating { startTravelPreparation"))
        #expect(c.contains("private var cameraTravelling: Bool"))
        #expect(c.contains("zoomTravel.isTravelling(at:"))
        #expect(!c.contains("installedCoversView"))
        #expect(!c.contains("let installedCovers"))
    }

    @Test func tripsDrawnSignpostExists() {
        #expect(Self.coordinator.contains("\"map.trips.drawn\""))
    }

}
