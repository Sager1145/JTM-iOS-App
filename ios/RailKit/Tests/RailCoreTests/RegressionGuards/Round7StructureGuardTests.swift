import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for map-lock round 7. The pure rules are tested in
/// RailPresentation; these pin that the app still uses them.
@Suite("RegressionGuardRound7")
struct RegressionGuardRound7 {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }

    private static func body(_ source: String, from start: String, to end: String) throws -> Substring {
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    // MARK: A. continuous zoom

    @Test func theMapDiffsTheRideDateThroughTheEraRule() {
        #expect(Self.coordinator.contains("display.networkEra.effectiveRideDate(networkRideDate)"))
    }

    @Test func theLevelProbeReadsTheLevelJustInstalledAndOldStateIsGone() throws {
        let c = Self.coordinator
        let commit = try Self.body(c, from: "networkBuildState.commit(", to: "A cold display-network request")
        #expect(commit.contains(
            "MapRenderProbe.geometryLevels.wanted = GeometryZoomLevels.wantedLevel(\n                    zoom: zoom, installed: strokeFrame.bucket)"))
        for gone in ["pendingInstallLevel", "pendingInstallRect", "lastObservedZoom", "var lastZoomDirection"] {
            #expect(!c.contains(gone), "\(gone) was replaced by PendingInstall / ZoomTravel")
        }
    }

    // MARK: C. selection

    @Test func selectionChangesRebuildInsteadOfRestackingOverlays() throws {
        let c = Self.coordinator
        #expect(!c.contains("private func updateSelection("))
        #expect(!c.contains("appendSelectedRideOverlays("))
        let dispatch = try Self.body(c, from: "case .selectionOnly:", to: "case .rebuild:")
        #expect(dispatch.contains("rebuildOwed(on: mapView)"))
        // The update that SwiftUI queued behind a gesture is replaced by any
        // newer update before it can apply an older id.
        #expect(c.contains("// A newer normal update supersedes any queued gesture update.\n                pendingViewUpdate = nil"))
    }

    @Test func aFocusFitIsStoppedByANewerCameraIntentAndEndsWithTheSettledRegion() throws {
        let controller = SourceFiles.textRecording("RailMap/Map/RailMapController.swift")
        #expect(controller.contains("if olderFitRunning, autoFocusRequest != nil { stopFocusFit() }"))
        #expect(controller.contains("if cameraPolicy.cancelFocus() { stopFocusFit() }"))
        #expect(controller.contains("if cameraPolicy.claimCamera() { stopFocusFit() }"))
        #expect(controller.contains("mapView.setVisibleMapRect(mapView.visibleMapRect, animated: false)"))
        // The mark is raised before the call, only for an animated fit that moves.
        let fit = try Self.body(controller, from: "func fit(_ rect: MKMapRect", to: "func fitIfNeeded(")
        let begin = try #require(fit.range(of: "cameraPolicy.beginFocusFit()"))
        let set = try #require(fit.range(of: "mapView.setVisibleMapRect(\n            rect,"))
        #expect(begin.lowerBound < set.lowerBound)
        #expect(fit.contains("if startedByFocus, isAnimated {"))
        let settled = try Self.body(
            Self.coordinator, from: "func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {",
            to: "if controller?.tripNotePickTrainID")
        #expect(settled.contains("controller?.endFocusFit()"))
    }

    // MARK: B. station election

    @Test func labelWidthsAreMemoisedAndInvalidatedOnNamingChange() {
        let c = Self.coordinator
        let labels = SourceFiles.textRecording("RailMap/Map/MapStationLabelCoordinator.swift")
        #expect(labels.contains("private var labelWidths: [LabelWidthKey: CGFloat]"))
        #expect(labels.contains("func invalidateLabelWidths()"))
        #expect(c.contains("if namingChanged { stationLabels.invalidateLabelWidths() }"))
    }
}
