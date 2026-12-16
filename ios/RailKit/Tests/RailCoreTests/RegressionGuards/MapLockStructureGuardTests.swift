import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for the map-lock wiring: the pure RailKit rules are
/// tested on their own; these pin that the app still uses them.
@Suite("RegressionGuardMapLock")
struct RegressionGuardMapLock {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }
    private static var rendering: String { SourceFiles.textRecording("RailMap/Map/MapNetworkRendering.swift") }

    private static func body(_ source: String, from start: String, to end: String) throws -> Substring {
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    @Test func cameraMovesNeverCancelAPreparation() throws {
        let handler = try Self.body(
            Self.coordinator, from: "func mapViewDidChangeVisibleRegion(",
            to: "scheduleCameraRebuild(on: mapView)")
        #expect(!handler.contains("cancelGeometryPreparation()"))
    }

    @Test func matchingSignpostsSeparateWaitingFromWorkAndApply() throws {
        // `map.matching` is waiting time; the work and the main-thread apply have their own.
        #expect(Self.coordinator.contains("RailSignpost.map.begin(\"map.matching\")"))
        let work = try Self.body(
            Self.coordinator, from: "try await limiter.withPermit {\n                        // The matching itself",
            to: "let index: StrokeRide.Index")
        #expect(work.contains("RailSignpost.map.begin(\"map.matching.work\")"))
        #expect(work.contains("RailSignpost.map.end(\"map.matching.work\""))
        #expect(Self.coordinator.contains("RailSignpost.map.begin(\"map.matching.apply\")"))
        #expect(Self.coordinator.contains("RailSignpost.map.end(\"map.matching.apply\""))
    }

    @Test func theCameraSettleDefersMarkersToTheNextRunLoopTurn() throws {
        let settle = try Self.body(
            Self.coordinator, from: "private func scheduleCameraRebuild(", to: "var preservesCameraDuringResize")
        #expect(settle.contains("self.rebuild(on: mapView, deferMarkers: true)"))
        #expect(!settle.contains("self.rebuild(on: mapView)\n"))
        #expect(settle.contains("self.scheduleMarkerSettleTurn(on: mapView)"))
        #expect(settle.contains("markerSettleTurn.cancel()"))
        let turn = try Self.body(
            Self.coordinator, from: "private func scheduleMarkerSettleTurn(", to: "var preservesCameraDuringResize")
        #expect(turn.contains("DispatchQueue.main.async"))
        #expect(turn.contains("self.markerSettleTurn.claim(token)"))
        #expect(turn.contains("runLabelPass(on: mapView, moving: false, fullPass: true)"))
        // app-control idle waits for the owed pass.
        #expect(SourceFiles.textRecording("RailMap/Diagnostics/AppControl/AppControlHost.swift")
            .contains("!MapRenderProbe.markerPassOwed"))
    }

    @Test func mapRenderProbeIsReferencedOnlyInsideDebugBlocks() {
        // MapRenderProbe exists only under #if DEBUG; any other reference breaks Release builds.
        var depth = 0
        var offenders: [Int] = []
        for (index, line) in Self.coordinator.components(separatedBy: "\n").enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") { depth += 1 }
            if trimmed.hasPrefix("#endif") { depth -= 1 }
            if depth == 0, line.contains("MapRenderProbe.") { offenders.append(index + 1) }
        }
        #expect(offenders.isEmpty, "MapRenderProbe referenced outside #if at lines \(offenders)")
        #expect(Self.coordinator.contains("MapRenderProbe.markerPassOwed = false"))
    }

    @Test func theMarkerPassMemoizesNameKeysAndRegionCodes() {
        #expect(Self.coordinator.contains("StationNameKeyCache.key(name)"))
        #expect(!Self.coordinator.contains("Stations.normalizeStationName(name)"))
        #expect(SourceFiles.textRecording("RailMap/Map/MapRideMarkers.swift").contains("StationNameKeyCache.key("))
        #expect(SourceFiles.textRecording("RailMap/Infrastructure/Network/RegionCatalog.swift")
            .contains("stationCodeRegions.value(for: code)"))
    }

    @Test func updateAppliesLineSetsDirectlyAndReportsOnlyOnFilterChange() throws {
        let update = try Self.body(
            Self.coordinator, from: "let swapChanged = linesChanged || stationsChanged",
            to: "let selectedRide = rides.first")
        #expect(update.contains("let appliesSwapNow = swapChanged && networkFilterChanged"))
        #expect(update.contains("applyDirectLineSet(lines: lines, stations: stations)"))
        // The plan reports line changes only on the filter-change pass.
        #expect(Self.coordinator.contains("linesChanged: linesChanged && appliesSwapNow"))
    }

    @Test func overlaysDrawReportAndSwapWaitsForDraw() {
        #expect(Self.coordinator.contains("DrawReportingMultiPolylineRenderer("))
        #expect(Self.rendering.contains("hasDrawn(forKey:"))
    }

    @Test func replacedNetworkOverlaysHandOffAsOneGroup() throws {
        let install = try Self.body(
            Self.rendering, from: "let newNetworkKeys =", to: "mapView.removeOverlays(immediateRemovals)")
        #expect(install.contains("replacesNetwork"))
        #expect(install.contains("handoffs[exitKey]"))
        #expect(!Self.rendering.contains("displayFrame()"))
    }

    @Test func neighbourFramesUseTheByteCapResidencyRule() {
        #expect(Self.rendering.contains("GeometryFrameResidency("))
        #expect(!Self.rendering.contains("GeometryFrameRecency"))
        #expect(!Self.rendering.contains("recentKeys"))
        #expect(!Self.rendering.contains("frameCapacity"))
    }

    @Test func memoryWarningDropsFrames() {
        #expect(Self.coordinator.contains("didReceiveMemoryWarningNotification"))
        #expect(Self.coordinator.contains("networkGeometry.dropNonCurrentFrames()"))
    }

    @Test func aRebuildDuringAGestureDoesNotRunTheFullMarkerPass() throws {
        let rebuild = String(try Self.body(
            Self.coordinator, from: "private func rebuild(",
            to: "/// The trip-line cache key of one segment"))
        #expect(rebuild.components(separatedBy: "buildMarkers(").count == 2)
        #expect(!rebuild.contains("annotationReconciler.apply("))
        let deferred = try Self.body(rebuild, from: "case .deferred:", to: "markerPassDebt.noteDeferred()")
        #expect(!deferred.contains("buildMarkers("))
        let full = try Self.body(rebuild, from: "case .full:", to: "case .deferred:")
        #expect(full.contains("buildMarkers("))
        #expect(rebuild.contains("MarkerPassDebt.pass(deferMarkers: deferMarkers)"))
        #expect(rebuild.contains("MarkerPassDebt.resetsMovingBudget(duringGesture: duringGesture)"))
        #expect(!rebuild.contains("\n                stationLabels.resetMovingBudget()"))
    }

    @Test func theSettledPassPaysTheDeferredMarkerPass() throws {
        let settle = try Self.body(
            Self.coordinator, from: "private func restartLabelSettleTask(",
            to: "func mapView(_ mapView: MKMapView, regionDidChangeAnimated")
        #expect(settle.contains("markerPassDebt.isOwed"))
        #expect(settle.contains("fullPass: true"))
        let build = try Self.body(
            Self.coordinator, from: "private func buildMarkers(",
            to: "/// A rect that contains every record the marker cull below can keep:")
        #expect(build.contains("if !isLabelPass { markerPassDebt.noteFullPassRan() }"))
    }

    @Test func markerPassesQueryTheVisibleRectThroughGrids() throws {
        let build = try Self.body(
            Self.coordinator, from: "private func buildMarkers(",
            to: "/// A rect that contains every record the marker cull below can keep:")
        #expect(build.contains("deckRecords.grid.indices("))
        #expect(!build.contains("stations.compactMap"))
        #expect(!build.contains("for item in drawn {"))
        let setup = SourceFiles.textRecording("RailMap/Map/MapRideMarkers.swift")
        #expect(setup.contains("SpatialGrid("))
    }

    @Test func strokeInstallInvalidatesOnlyTheChangedTripsRecords() {
        #expect(!Self.coordinator.contains("stationLabels.invalidateGeometry()"))
        #expect(Self.coordinator.components(separatedBy: "stationLabels.invalidateGeometry(forRides:").count == 3)
        let labels = SourceFiles.textRecording("RailMap/Map/MapStationLabelCoordinator.swift")
        #expect(labels.contains("func invalidateGeometry(forRides"))
    }

    @Test func matchingCompletionNeverRebuildsUnconditionally() throws {
        let completion = try Self.body(
            Self.coordinator, from: "self.pendingStrokeRefs = (revision, results)",
            to: "self.runOwedStrokeMatching()\n                }\n            }")
        #expect(completion.contains("applyMatchesIncrementally(on:"))
        #expect(!completion.contains("invalidateZoomBucket()"))
        let rebuild = try #require(completion.range(of: "self.rebuild(on: map)"))
        #expect(completion[completion.startIndex..<rebuild.lowerBound]
            .contains("if !self.applyMatchesIncrementally"))
    }

    private static var interaction: String { SourceFiles.textRecording("RailMap/Map/MapInteractionCoordinator.swift") }

    @Test func tapSnapshotNeverDoesGeometryMathsOnMain() throws {
        let strokes = try Self.body(
            Self.coordinator, from: "private func drawnStrokes(", to: "private func applyDirectLineSet(")
        #expect(!strokes.contains("parallelLaneCoordinates"))
        #expect(!strokes.contains("builtStrokeCoordinates"))
        #expect(!strokes.contains("drawnCoordinates("))
        #expect(strokes.contains("networkGeometry.ridePolyline(for:"))
        let provider = try Self.body(
            Self.coordinator, from: "interaction.tapSnapshotProvider = {", to: "// The budget is applied")
        #expect(provider.contains("map.tapIndex.snapshot"))
        #expect(!provider.contains("parallelLaneCoordinates"))
        #expect(!provider.contains("builtStrokeCoordinates"))
    }

    @Test func tapIndexBuildsDetachedAndFollowsTheInstalledLevel() throws {
        #expect(Self.interaction.contains("Task.detached(priority: .utility)"))
        #expect(Self.interaction.contains("self.indexGeneration == generation"))
        #expect(!Self.interaction.contains("TapGeometrySignature"))
        #expect(!Self.interaction.contains("updateTapGeometry"))
        #expect(!Self.coordinator.contains("updateTapGeometry"))
        // Lane offsets scale with the level: a level change re-snapshots.
        let install = try Self.body(
            Self.coordinator, from: "currentGeometryFrame?.bucket != geometryFrame.bucket",
            to: "currentGeometryFrame = geometryFrame")
        #expect(install.contains("interaction.invalidateRideGeometry()"))
    }

    @Test func tripDotsStayAnnotationsWhileVoiceOverRuns() {
        #expect(Self.coordinator.contains("!hasSelection && !UIAccessibility.isVoiceOverRunning"))
        #expect(Self.coordinator.contains("UIAccessibility.voiceOverStatusDidChangeNotification"))
        #expect(!Self.coordinator.contains("drawsInOverlay: !hasSelection"))
    }

    @Test func theDebtPassRestylesBeforeTheFullLabelPass() throws {
        let settle = try Self.body(
            Self.coordinator, from: "if self.markerPassDebt.isOwed {", to: "_ = self.runLabelPass(on: mapView, moving: false)")
        let restyle = try #require(settle.range(of: "self.restyle(on: mapView)"))
        let full = try #require(settle.range(of: "fullPass: true"))
        #expect(restyle.lowerBound < full.lowerBound)
    }

    @Test func stallAttributionSignpostsExist() throws {
        for name in ["map.markers.phase", "map.restyle",
                     "map.regionTick", "map.cameraSettled"] {
            #expect(Self.coordinator.contains("\"\(name)\""), "\(name)")
        }
        let phase = try Self.body(
            Self.coordinator, from: "func finishMarkerPhase(", to: "// Reuse an installed dot's position")
        #expect(phase.contains("RailSignpost.map.mark(\"map.markers.phase\""))
    }
}
