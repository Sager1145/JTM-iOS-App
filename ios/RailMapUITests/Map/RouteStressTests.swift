import RailPresentation
import XCTest

/// Real sample routes and the production import, add, export and MapKit paths.
/// Scale from the test runner's environment with RAILMAP_STRESS_COUNT (default
/// 1000), RAILMAP_STRESS_ADDITIONS (100), and RAILMAP_STRESS_SWITCHES (60).
/// Assertion deadlines are bounded readiness polls, never fixed settle sleeps.
@MainActor
final class RouteStressTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLargeMultiCountryImportExportRoundtrip() throws {
        let app = launch()
        defer { app.terminate() }
        let status = app.staticTexts["routeStressStatus"]
        let imported = try wait(status, timeout: 300) { $0["phase"] == "ready" }
        try assertCompleteImport(imported)
        attach(imported.raw, name: "large-import-metrics")

        // The host receives the full inventory. The renderer prepares at most
        // 500 rides even when the source contains thousands of records.
        let map = app.staticTexts["railMapRenderStatus"]
        let rendered = try wait(map, timeout: 300) {
            $0.int("inventoryCount") == imported.int("expected")
                && $0.int("preparedRides") == min(500, imported.int("expected")) && $0.int("inputsReady") == 1
                && $0.int("rebuilds") > 0 && $0.int("meshVertices") > 0
        }
        attach(rendered.raw, name: "large-map-render-metrics")
        app.buttons["routeStressRoundtrip"].tap()
        let roundtrip = try wait(status, timeout: 300) { $0["phase"] == "roundtripped" }
        XCTAssertEqual(roundtrip.int("roundtrip"), 1, "Canonical JSON changed after export and real reimport.")
        XCTAssertEqual(roundtrip.int("stored"), imported.int("expected"))
        XCTAssertEqual(roundtrip.int("loaded"), imported.int("expected"))
        XCTAssertGreaterThan(roundtrip.int("bytes"), 100_000, "The export was unexpectedly small.")
        XCTAssertEqual(roundtrip["regionCodes"], "hk,jp,mo,tw")
        XCTAssertEqual(roundtrip.int("dates"), imported.int("dates"))
        attach(roundtrip.raw, name: "large-roundtrip-metrics")
    }

    func testRapidAddsAndHighlightDateSwitchesSettleOnLatestRoute() throws {
        let app = launch()
        defer { app.terminate() }
        let status = app.staticTexts["routeStressStatus"]
        let map = app.staticTexts["railMapRenderStatus"]
        let imported = try wait(status, timeout: 300) { $0["phase"] == "ready" }
        try assertCompleteImport(imported)
        _ = try wait(map, timeout: 300) {
            $0.int("inventoryCount") == imported.int("expected")
                && $0.int("preparedRides") == min(500, imported.int("expected")) && $0.int("inputsReady") == 1
                && $0.int("meshVertices") > 0
        }

        app.buttons["routeStressAdd"].tap()
        let added = try wait(status, timeout: 90) {
            $0["phase"] == "added" && $0.int("stored") == $0.int("expected")
                && $0.int("loaded") == $0.int("expected") && $0["selected"] == $0["requested"]
        }
        XCTAssertGreaterThan(added.int("expected"), imported.int("expected"))
        let selectedAfterAdds = try waitForSelection(map, requested: added, timeout: 90)
        attach(added.raw, name: "rapid-add-metrics")
        attach(selectedAfterAdds.raw, name: "rapid-add-installed-selection")
        app.buttons["routeStressFinish"].tap()

        let started = Date()
        app.buttons["routeStressSwitch"].tap()
        let switched = try wait(status, timeout: 90) { $0["phase"] == "switched" }
        XCTAssertGreaterThanOrEqual(switched.int("switches"), 10)
        let selected = try waitForSelection(map, requested: switched, timeout: 30)
        let settleSeconds = Date().timeIntervalSince(started)
        let scheduledSeconds = Double(switched.int("switches")) * 0.025
        XCTAssertLessThan(settleSeconds, scheduledSeconds + 30,
                          "The final route remained stale after the rapid selection stream ended.")
        app.buttons["routeStressFinish"].tap()
        let finished = try wait(status, timeout: 10) { $0["phase"] == "finished" }
        XCTAssertGreaterThan(finished.int("frames"), 20, "No meaningful main display-link sample was recorded.")
        let maximumGap = Int(ProcessInfo.processInfo.environment["RAILMAP_STRESS_MAX_FRAME_GAP_MS"] ?? "") ?? 500
        let measuredGap = try XCTUnwrap(Int(finished["maxFrameGapMs"] ?? ""),
                                       "Missing or invalid maxFrameGapMs: \(finished.raw)")
        XCTAssertGreaterThanOrEqual(measuredGap, 0, "A negative gap is missing measurement evidence.")
        attach(finished.raw + ";settleSeconds:\(settleSeconds)", name: "rapid-switch-responsiveness")
        XCTAssertLessThanOrEqual(measuredGap, maximumGap,
                                 "The main display link stalled during rapid highlight/date changes.")
        attach(selected.raw, name: "rapid-switch-installed-selection")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "stress-final-selected-route"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-appearance", "light", "-map-follows-selected-date", "NO",
                               "-auto-focus-zoom", "NO"]
        app.uiTestLaunch[.stress] = "1"
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.statsRegion] = "all"
        app.uiTestLaunch[.stage] = "compact"
        // Frame Japan at launch so the first large ride render is on-screen.
        app.uiTestLaunch[.camera] = "37,138,24"
        for key in ["RAILMAP_STRESS_COUNT", "RAILMAP_STRESS_ADDITIONS", "RAILMAP_STRESS_SWITCHES"] {
            if let value = ProcessInfo.processInfo.environment[key] { app.launchEnvironment[key] = value }
        }
        UITestLaunchSupport.launch(app)
        return app
    }

    private func assertCompleteImport(_ status: Status) throws {
        XCTAssertGreaterThanOrEqual(status.int("expected"), 50)
        XCTAssertEqual(status.int("stored"), status.int("expected"))
        XCTAssertEqual(status.int("loaded"), status.int("expected"))
        XCTAssertEqual(status["regionCodes"], "hk,jp,mo,tw", "A country was lost during real import.")
        XCTAssertGreaterThanOrEqual(status.int("dates"), 5, "The dataset did not exercise distinct real sample dates.")
        XCTAssertEqual(status["error"], "none")
    }

    private func waitForSelection(_ element: XCUIElement, requested: Status, timeout: TimeInterval) throws -> Status {
        let settled = try wait(element, timeout: timeout) {
            $0["submittedSelection"] == requested["requested"]
                && $0["submittedDate"] == requested["date"]
                && $0.int("inventoryCount") == requested.int("expected")
                && $0["meshSelection"] == requested["requested"]
                && $0.int("selectedCompiled") == 1 && $0.int("inputsReady") == 1
                && $0.int("meshCoreIndices") > 0 && $0.int("meshVertices") > 0
                && $0.int("meshCasingIndices") == $0.int("meshCoreIndices")
        }
        XCTAssertEqual(settled["submittedSelection"], requested["requested"])
        return settled
    }

    private func wait(_ element: XCUIElement, timeout: TimeInterval,
                      condition: @escaping (Status) -> Bool) throws -> Status {
        XCTAssertTrue(element.waitForExistence(timeout: min(timeout, 30)), "Missing DEBUG stress/readiness probe.")
        // A false XCUIElement predicate automatically captures a debug
        // hierarchy. With 1,100 journeys that blocks the same main thread
        // whose display link we measure. Read just the probe until settled.
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        var latest = Status(raw: element.label)
        while latest["phase"] != "failed", !condition(latest), ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.5)
            latest = Status(raw: element.label)
        }
        guard latest["phase"] != "failed", condition(latest) else {
            attach(latest.raw, name: "stress-readiness-failure")
            XCTFail("Stress readiness did not settle: \(latest.raw)")
            throw ReadinessFailure()
        }
        return latest
    }

    private struct Status {
        let raw: String
        var fields: [String: String] {
            Dictionary(raw.split(separator: ";").compactMap { field in
                let pair = field.split(separator: ":", maxSplits: 1).map(String.init)
                return pair.count == 2 ? (pair[0], pair[1]) : nil
            }, uniquingKeysWith: { _, last in last })
        }
        subscript(_ key: String) -> String? { fields[key] }
        func int(_ key: String) -> Int { Int(fields[key] ?? "") ?? -1 }
    }
    private struct ReadinessFailure: Error {}
    private func attach(_ value: String, name: String) {
        let attachment = XCTAttachment(string: value)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
