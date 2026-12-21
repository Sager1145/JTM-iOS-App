import RailPresentation
import XCTest

@MainActor
final class MapCameraIntentTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSelectedJourneyKeepsWholeRouteWhilePanningAndZoomingAway() throws {
#if !targetEnvironment(macCatalyst)
        let app = launch(tab: "all", stage: "compact", selected: "journey_A9554752F257CDA52831A6C0EED248AF",
                         autoFocus: false)
        let status = app.staticTexts["railMapRenderStatus"]
        // The selected Japanese route must remain installed even while the
        // camera starts in New York, far outside every route segment.
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1
                && self.number("targetRouteParts", $0) > 0
                && self.number("installedTargetRouteParts", $0) == self.number("targetRouteParts", $0)
        }
        let expected = number("targetRouteParts", status.label)
        let target = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        let before = status.label
        target.swipeLeft()
        try waitFor(status) {
            abs(self.number("centerLon", $0) - self.number("centerLon", before)) > 0.001
                && self.number("covered", $0) == 1
        }
        XCTAssertEqual(number("installedTargetRouteParts", status.label), expected)
        let distance = number("distance", status.label)
        target.pinch(withScale: 0.5, velocity: -1)
        try waitFor(status) {
            self.number("distance", $0) > distance * 1.2 && self.number("covered", $0) == 1
        }
        XCTAssertEqual(number("installedTargetRouteParts", status.label), expected)
#else
        throw XCTSkip("Pinch/rotate gestures are unavailable on Mac Catalyst")
#endif
    }

    func testSelectedJourneyDoesNotReframeAfterLayoutReplacementOrStatistics() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        defer { UITestLaunchSupport.orientDevice(.portrait) }
        let app = launch(tab: "all", stage: "compact", selected: "journey_A9554752F257CDA52831A6C0EED248AF", camera: nil)
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1
                && self.number("focusRevision", $0) == 1
                && self.number("submittedScale", $0) > 0
                && (134...137).contains(self.number("centerLon", $0))
                && (33...36).contains(self.number("centerLat", $0))
        }
        // The launch selection uses the real journey-pick path. Preserve
        // that explicit focus through passive layout and destination changes.
        let before = status.label
        assertCameraStays(status, equalTo: before, for: 2)
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        let keepsPortrait = UIDevice.current.userInterfaceIdiom == .phone
        try waitFor(status) {
            let oriented = keepsPortrait
                ? self.number("viewportHeight", $0) > self.number("viewportWidth", $0)
                : self.number("viewportWidth", $0) > self.number("viewportHeight", $0)
            return oriented && self.number("submittedScale", $0) > 0
        }
        let rotated = status.label
        assertSameCamera(rotated, before)
        let scale = number("submittedScale", before)
        XCTAssertEqual(number("submittedScale", rotated), scale, accuracy: scale * 0.02)

        XCTAssertEqual(number("focusRevision", status.label), number("focusRevision", before))
        // Explicit picking now opens a separate journey menu. Close it before
        // using the source destination tabs; dismissal must preserve the map.
        let back = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        assertCameraStays(status, equalTo: before, for: 2)

        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))
        tabs.buttons.element(boundBy: 2).tap() // Stats
        // Wait through the old animated statistics fit as well as the new
        // statistics redraw, so a transient preserved frame cannot pass.
        assertCameraStays(status, equalTo: before, for: 2)
        tabs.buttons.element(boundBy: 1).tap() // History (was the All tab)
        assertCameraStays(status, equalTo: before, for: 2)
        XCTAssertEqual(number("focusRevision", status.label), number("focusRevision", before))
    }

    func testUserSelectionFocusesWithAutoFocusDisabled() throws {
        let app = launch(tab: "search", stage: "expanded", autoFocus: false)
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1 && abs(self.number("centerLon", $0) + 74.027) < 0.01
        }
        let row = app.descendants(matching: .any)["journeyRow-journey_A9554752F257CDA52831A6C0EED248AF"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        try waitFor(status) { self.number("centerLon", $0) > 125 }
        try waitFor(status) { self.number("basemapMuted", $0) == 1 }
    }

    func testUserSelectionZoomsFromNearbyOverviewAndKeepsStationNames() throws {
        let app = launch(tab: "search", stage: "half", autoFocus: false,
                         camera: "32.5,135.4,10")
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1 && abs(self.number("centerLat", $0) - 32.5) < 0.01
        }
        let before = number("distance", status.label)
        let row = app.descendants(matching: .any)["journeyRow-journey_A9554752F257CDA52831A6C0EED248AF"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        try waitFor(status) { self.number("distance", $0) < before * 0.5 }
        #if targetEnvironment(macCatalyst)
        // Catalyst draws the trip mesh without the mobile label layer.
        try waitFor(status) {
            self.number("targetRouteParts", $0) > 0
                && self.number("installedTargetRouteParts", $0) == self.number("targetRouteParts", $0)
                && self.number("railVertices", $0) > 0 && self.number("railErrorPt", $0) < 1
        }
        #else
        try assertHarukaEndpoints(status)
        #endif
        try waitFor(status) { self.number("basemapMuted", $0) == 1 }
        // Close the independent menu to restore the source map selection.
        let back = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        try waitFor(status) { self.number("basemapMuted", $0) == 1 }
    }

    #if !targetEnvironment(macCatalyst)
    private func assertHarukaEndpoints(_ status: XCUIElement) throws {
        // Labels are Metal sprites. The host counts only fully visible frames
        // from the last submission for the current camera.
        var snapshot = ""
        try waitFor(status) {
            snapshot = $0
            return self.number("targetRideReady", $0) == 1 && self.number("tripInputs", $0) == 1
                && self.number("targetRouteParts", $0) > 0
                && self.number("installedTargetRouteParts", $0) == self.number("targetRouteParts", $0)
                && self.number("tripEndpoints", $0) == 2
        }
        XCTAssertTrue(snapshot.split(separator: ";").contains("network:hidden"), snapshot)
        XCTAssertEqual(number("tripEndpoints", snapshot), 2, snapshot)
        XCTAssertEqual(number("labelCollisions", snapshot), 0, snapshot)
        XCTAssertLessThan(number("railErrorPt", snapshot), 1, snapshot)
        let field = try XCTUnwrap(snapshot.split(separator: ";").first { $0.hasPrefix("endpointNames:") }, snapshot)
        let names = field.dropFirst("endpointNames:".count).split(separator: "|").map(String.init)
        XCTAssertEqual(Set(names), ["Kansai Airport", "Shin-Osaka"], snapshot)
    }
    #endif

    func testSelectedJourneyEndpointLabelsStaySeparate() throws {
        #if targetEnvironment(macCatalyst)
        throw XCTSkip("Selected-trip station labels are exclusive to iPhone and iPad.")
        #else
        let app = launch(tab: "all", stage: "compact", selected: "journey_A9554752F257CDA52831A6C0EED248AF",
                         autoFocus: false, camera: "34.55,135.4,0.55")
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) { self.number("targetRideReady", $0) == 1 }
        try waitFor(status) { self.number("centerLon", $0) > 125 }
        try assertHarukaEndpoints(status)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "selected-haruka-role-labels"
        shot.lifetime = .keepAlways
        add(shot)
        #endif
    }

    func testRegionSelectionFramesWholeCountryWithAutoFocusDisabled() throws {
        let app = launch(tab: "all", stage: "compact", autoFocus: false, region: "all")
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1 && abs(self.number("centerLon", $0) + 74.027) < 0.01
        }
        selectJapan(in: app)
        try waitFor(status) {
            self.number("centerLon", $0) > 125 && self.number("distance", $0) > 2_000_000
        }
        // journeyFilterButton's value is "<region>, <date label>".
        let filter = app.buttons["journeyFilterButton"].firstMatch
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", "Japan,"), object: filter)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 8), .completed, filter.debugDescription)
    }

    func testReselectingRegionZoomsFromOverviewEvenWhenCountryIsVisible() throws {
        let app = launch(tab: "all", stage: "compact", autoFocus: false,
                         camera: "35,136,60", region: "jp")
        let status = app.staticTexts["railMapRenderStatus"]
        try waitFor(status) {
            self.number("targetRideReady", $0) == 1 && abs(self.number("centerLat", $0) - 35) < 0.01
        }
        let before = number("distance", status.label)
        selectJapan(in: app)
        try waitFor(status) { self.number("distance", $0) < before * 0.8 }
        XCTAssertGreaterThan(number("distance", status.label), 2_000_000)
    }

    private func selectJapan(in app: XCUIApplication) {
        let region = app.buttons["journeyFilterButton"].firstMatch
        XCTAssertTrue(region.waitForExistence(timeout: 10))
        region.tap()
        let japan = app.buttons["Japan"].firstMatch
        XCTAssertTrue(japan.waitForExistence(timeout: 5), app.debugDescription)
        japan.tap()
    }

    private func launch(tab: String, stage: String, selected: String? = nil,
                        autoFocus: Bool = true,
                        camera: String? = "40.735,-74.027,0.016", region: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-interface-language", "en", "-auto-focus-zoom", autoFocus ? "YES" : "NO"]
        if let region {
            // An argument-domain preference would override subsequent menu selections.
            app.uiTestLaunch[.statsRegion] = region
        }
        app.uiTestLaunch[.tab] = tab
        app.uiTestLaunch[.stage] = stage
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.query] = "haruka"
        // Leave layer overrides unset. "routes" hides the readiness target,
        // and "focus" overrides the auto-focus preference.
        app.uiTestLaunch[.readyRide] = "journey_A9554752F257CDA52831A6C0EED248AF"
        if let camera {
            app.uiTestLaunch[.camera] = camera
        }
        app.uiTestLaunch[.select] = selected
        app.uiTestLaunch[.gestureTarget] = "1"
        UITestLaunchSupport.launch(app)
        return app
    }

    private func waitFor(_ status: XCUIElement, predicate: @escaping (String) -> Bool) throws {
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in predicate(status.label) }, object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed, status.label)
    }

    private func assertCameraStays(_ status: XCUIElement, equalTo before: String, for seconds: TimeInterval) {
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(self.number("centerLon", status.label) - self.number("centerLon", before)) > 0.01
                || abs(self.number("centerLat", status.label) - self.number("centerLat", before)) > 0.01
        }, object: status)
        moved.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: seconds), .completed, status.label)
        assertSameCamera(status.label, before)
    }

    private func assertSameCamera(_ actual: String, _ expected: String) {
        // Six-decimal diagnostics are compared in integer microdegrees, so a
        // decimal boundary such as -74.026000 vs -74.027000 remains exactly
        // the original 0.001-degree allowance rather than failing on binary
        // subtraction roundoff.
        for key in ["centerLon", "centerLat"] {
            let observed = (number(key, actual) * 1_000_000).rounded()
            let baseline = (number(key, expected) * 1_000_000).rounded()
            XCTAssertLessThanOrEqual(abs(observed - baseline), 1_000,
                                     "Before: \(expected)\nAfter: \(actual)")
        }
        // MapKit scales camera distance with viewport height on iPad rotation
        // even when the geographic center and map points per point stay fixed.
        let heightRatio = number("viewportHeight", actual) / number("viewportHeight", expected)
        let expectedDistance = number("distance", expected) * heightRatio
        XCTAssertEqual(number("distance", actual), expectedDistance,
                       accuracy: max(1, expectedDistance * 0.02))
    }

    private func number(_ key: String, _ status: String) -> Double {
        let prefix = key + ":"
        guard let field = status.split(separator: ";").first(where: { $0.hasPrefix(prefix) }),
            let value = Double(field.dropFirst(prefix.count)) else { return .nan }
        return value
    }
}
