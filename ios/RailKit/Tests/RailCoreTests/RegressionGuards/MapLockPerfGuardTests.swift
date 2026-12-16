import Foundation
import RailTestSupport
import Testing

/// Source-structure guards for the map-lock run 3 fixes: the pure rules have
/// their own tests; these pin that the app still uses them.
@Suite("RegressionGuardMapLockPerf")
struct RegressionGuardMapLockPerf {
    private static var coordinator: String { SourceFiles.textRecording("RailMap/Map/RailMapCoordinator.swift") }
    private static var geometry: String { SourceFiles.textRecording("RailMap/Map/MapLineGeometry.swift") }
    private static var stroke: String { SourceFiles.textRecording("RailKit/Sources/RailCore/Rendering/ContinuousStroke.swift") }
    private static var host: String { SourceFiles.textRecording("RailMap/Diagnostics/AppControl/AppControlHost.swift") }
    private static var appControl: String { SourceFiles.textRecording("tools/app-control.py") }

    private static func body(_ source: String, from start: String, to end: String) throws -> Substring {
        let from = try #require(source.range(of: start))
        let to = try #require(source.range(of: end, range: from.upperBound..<source.endIndex))
        return source[from.lowerBound..<to.lowerBound]
    }

    // Stroke engine: no per-element linear measure scans.
    @Test func strokeEngineHasNoLinearMeasureScans() {
        let scans = Self.stroke.components(separatedBy: "\n").filter {
            $0.contains("abs($0 - ") && $0.contains("< 1e-9") && $0.contains("contains")
        }
        // Three remain on purpose: MeasureMatcher's doc statement, the per-source-corner
        // check, and classifyCornerMeasures' non-monotonic fallback (its monotone fast
        // path is already a sorted sweep). The per-vertex scans are gone.
        #expect(scans.count <= 3, "linear measure scans came back: \(scans)")
        #expect(Self.stroke.contains("MeasureMatcher(cornerMeasures)"))
        #expect(Self.stroke.contains("MeasureMatcher(anchorMeasures)"))
        #expect(Self.stroke.contains("drawnAnchorIndices"))
    }

    // Junction index: the coordinator's index is passed in, never rebuilt per preparation.
    @Test func matchingUsesTheScheduleAndALoadsFinalPublishIsNotDebounced() throws {
        let request = try Self.body(
            Self.coordinator, from: "private func requestStrokeReferences() {",
            to: "private func startStrokeMatching(")
        #expect(request.contains("MatchingSchedule.decide("))
        #expect(request.contains("loadJustFinished: ridesLoadJustFinished"))
        #expect(Self.coordinator.contains("ridesLoadJustFinished = true"))
        #expect(!Self.coordinator.contains("matchingDebounce:"))
    }

    // A pinch installs only through the swap, so the swap falls back to a landed pending level.
    @Test func loadEndMatchingWaitsForTheUpdateWithTheNewRides() throws {
        let changed = try Self.body(
            Self.coordinator, from: "func ridesLoadingChanged(", to: "didSelect annotation:")
        #expect(!changed.contains("startStrokeMatching"))
        #expect(Self.coordinator.contains("defer { ridesLoadJustFinished = false }"))
    }

    @Test func memoryIsHandedBackOnceAfterALandingWhenIdle() throws {
        #expect(Self.coordinator.contains("scheduleMemoryRelief(firstDelay:"))
        let relief = try Self.body(
            Self.coordinator, from: "private func scheduleMemoryRelief(firstDelay: Duration = .seconds(2)) {",
            to: "/// `duringGesture` is the mid-pinch level swap")
        #expect(relief.contains("malloc_zone_pressure_relief(nil, 0)"))
        #expect(relief.contains("self.isManipulating"))
    }

    // Line inputs.
    @Test func stateReportsGeometryLevelsAndBuildCommit() {
        #expect(Self.host.contains("\"geometryLevel\": Self.geometryLevel()"))
        #expect(Self.host.contains("\"build\": [\"commit\": optional(Self.buildCommit())]"))
        for key in ["installed", "wanted", "preparing", "pending", "cameraZoom", "sinceInstallMs"] {
            #expect(Self.host.contains("\"\(key)\""), "missing \(key)")
        }
    }

    @Test func eachWorktreeBuildsIntoItsOwnFolderAndLaunchChecksTheCommit() {
        #expect(Self.appControl.contains("hashlib.sha1(str(REPO)"))
        #expect(Self.appControl.contains("JTM_BUILD_COMMIT="))
        #expect(Self.appControl.contains("commit_mismatch(stamped, head_commit())"))
    }
}
