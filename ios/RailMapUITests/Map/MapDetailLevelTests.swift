import RailPresentation
import XCTest

/// Native scale and backbone regressions, including the cold region loader.
@MainActor
final class MapDetailLevelTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testWidestViewKeepsHighSpeedNetworkAndRestoresLayer() throws {
#if !targetEnvironment(macCatalyst)
        let app = launch(camera: "37,138,160", measureBackbones: true)
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        try waitFor(status) { self.number("camera", $0) < 4 && self.number("backbones", $0) >= 9 }
        let target = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        func pinchOut() throws -> String {
            let sequence = number("pinchSequence", status.label)
            target.pinch(withScale: 0.25, velocity: -1)
            Thread.sleep(forTimeInterval: 2)
            try waitFor(status) {
                self.number("pinchSequence", $0) > sequence && self.number("backbones", $0) >= 9
            }
            return status.label
        }
        // Center latitude drifts even at the globe limit. Compare the submitted
        // map points per point and normalize camera distance for Mercator scale.
        func normalizedDistance(_ frame: String) -> Double {
            number("distance", frame) / cos(number("centerLat", frame) * .pi / 180)
        }
        let initial = status.label
        var widest = initial
        var converged = false
        for attempt in 1...6 {
            let previous = widest
            widest = try pinchOut()
            if attempt >= 3,
               abs(number("submittedScale", widest) - number("submittedScale", previous)) <= 0.01,
               abs(normalizedDistance(widest) - normalizedDistance(previous)) <= 1_000 {
                converged = true
                break
            }
        }
        XCTAssertTrue(converged, "MapKit did not settle at the far limit: \(widest)")
        XCTAssertGreaterThanOrEqual(number("submittedScale", widest), number("submittedScale", initial))
        XCTAssertLessThan(number("camera", widest), 4)
        assertViewportAdjustedDetail(widest)
        XCTAssertGreaterThanOrEqual(number("lines", widest), number("backbones", widest))
        XCTAssertEqual(number("labelCollisions", widest), 0)
        XCTAssertGreaterThanOrEqual(number("railErrorPt", widest), 0)
        XCTAssertLessThan(number("railErrorPt", widest), 1)
        let repeated = try pinchOut()
        assertViewportAdjustedDetail(repeated)
        XCTAssertEqual(number("submittedScale", repeated), number("submittedScale", widest), accuracy: 0.01)
        XCTAssertEqual(normalizedDistance(repeated), normalizedDistance(widest), accuracy: 1_000)
        attach(app, status: repeated, name: "maximum-map-backbone")

        let toggle = app.buttons["mapNetworkToggle"]
        toggle.tap()
        XCTAssertFalse(toggle.isSelected)
        waitForNetworkOff(status)
        toggle.tap()
        XCTAssertTrue(toggle.isSelected)
        try waitFor(status) { self.number("backbones", $0) >= 9 }
        XCTAssertEqual(number("lines", status.label), number("lines", widest))
        attach(app, status: status.label, name: "maximum-map-layer-restored")
#else
        throw XCTSkip("Pinch/rotate gestures are unavailable on Mac Catalyst")
#endif
    }

    func testRotationPreservesScaleAndRailwayDetail() throws {
#if !targetEnvironment(macCatalyst)
        let app = launch(camera: "35.68,139.75,0.12")
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        try waitFor(status) { self.number("camera", $0) > 10 }
        let before = status.label
        assertViewportAdjustedDetail(before)
        let target = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        target.rotate(.pi / 3, withVelocity: 0.6)
        // Trigger a layer refresh at the rotated camera even when the padded
        // rect contains it; a pure rotation need not rebuild geometry itself.
        Thread.sleep(forTimeInterval: 2)
        app.buttons["mapNetworkToggle"].tap()
        waitForNetworkOff(status)
        app.buttons["mapNetworkToggle"].tap()
        try waitFor(status) { abs(sin(self.number("heading", $0) * .pi / 180)) > 0.2 }
        XCTAssertEqual(number("camera", status.label), number("camera", before), accuracy: 0.08)
        assertViewportAdjustedDetail(status.label)
        // A map rotation changes heading, never the orientation of the phone.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertGreaterThan(number("viewportHeight", status.label), number("viewportWidth", status.label))
            XCTAssertEqual(number("viewportWidth", status.label), number("viewportWidth", before), accuracy: 1)
        }
        attach(app, status: status.label, name: "rotation-detail-scale")
#else
        throw XCTSkip("Pinch/rotate gestures are unavailable on Mac Catalyst")
#endif
    }

    private func assertViewportAdjustedDetail(
        _ status: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let width = number("viewportWidth", status)
        let height = number("viewportHeight", status)
        let scale = number("submittedScale", status)
        XCTAssertGreaterThan(min(width, height), 0, file: file, line: line)
        XCTAssertGreaterThan(scale, 0, file: file, line: line)
        guard width > 0, height > 0, scale > 0 else { return }
        // A 256-point tile zoom and a 512-point style zoom share the same
        // physical scale. The globe view clamps center zoom before offsetting.
        let selection = number("submittedSelectionZoom", status)
        XCTAssertEqual(selection, number("camera", status), accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(selection, log2(268435456 / (256 * scale)), accuracy: 0.01, file: file, line: line)
        let center = min(25, max(1, log2(268435456 / (width * scale))))
        let style = min(23, max(1, center + log2(width / 512)))
        XCTAssertEqual(number("submittedStyleZoom", status), style, accuracy: 0.01, file: file, line: line)
    }

    private func launch(camera: String, measureBackbones: Bool = false) -> XCUIApplication {
        UITestLaunchSupport.orientDevice(.portrait)
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", "Light", "-appearance", "light"]
        if measureBackbones { app.launchArguments.append("-measureBackbones") }
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.layers] = "network,routes"
        app.uiTestLaunch[.gestureTarget] = "1"
        // A far-limit pinch must target the viewport center. An off-center
        // globe pinch also changes latitude and therefore camera distance.
        app.uiTestLaunch[.centeredGestureTarget] = "1"
        app.uiTestLaunch[.camera] = camera
        UITestLaunchSupport.launch(app)
        return app
    }

    private func waitFor(_ status: XCUIElement, condition: (String) -> Bool) throws {
        let deadline = Date().addingTimeInterval(30)
        repeat {
            let value = status.label
            if value.split(separator: ";").contains("network:rendered"),
               number("covered", value) == 1, number("networkSubmissions", value) > 0,
               number("railBatches", value) > 0, number("railTiles", value) > 0,
               number("distance", value) > 0, number("camera", value).isFinite,
               condition(value) { return }
            Thread.sleep(forTimeInterval: 0.75)
        } while Date() < deadline
        XCTFail("Railway state did not settle: \(status.label)")
    }

    private func waitForNetworkOff(_ status: XCUIElement) {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let value = status.label
            if value.split(separator: ";").contains("network:hidden"),
               number("railBatches", value) == 0, number("railTiles", value) == 0 { return }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        XCTFail("Network geometry was not removed: \(status.label)")
    }

    private func number(_ name: String, _ status: String) -> Double {
        let field = status.split(separator: ";").first { $0.hasPrefix("\(name):") }
        return field.flatMap { Double($0.dropFirst(name.count + 1)) } ?? -.infinity
    }

    private func attach(_ app: XCUIApplication, status: String, name: String) {
        print("[\(name)] \(status)")
        for attachment in [XCTAttachment(string: status), XCTAttachment(screenshot: app.screenshot())] {
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
