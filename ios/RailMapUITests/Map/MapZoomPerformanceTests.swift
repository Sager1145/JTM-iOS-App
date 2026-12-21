import RailPresentation
import XCTest
import UIKit

/// Regressions for the complete-network zoom path.
///
/// The renderer publishes these measurements from inside the app. Measuring
/// `XCUIElement.pinch` with `XCTClockMetric` would mostly time XCTest's
/// synthetic gesture duration, while treating sparse MapKit camera callbacks
/// as frames would overstate what they prove. A DEBUG-only display-link probe
/// measures main-run-loop gaps while the gesture sensors are active; the other
/// useful signal is whether an expensive rebuild entered while a finger was down.
@MainActor
final class MapZoomPerformanceTests: XCTestCase {
    private static let maximumDisplayLinkGapMilliseconds = 150

    override func setUp() {
        continueAfterFailure = false
    }

    func testYodoBridgeViewportTracksMapKit() throws {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.gestureTarget] = "1"
        app.launchArguments.append("-measureYodoDecks")
        app.uiTestLaunch[.camera] = "34.72009,135.5034,0.035"
        UITestLaunchSupport.launch(app)
        let status = app.descendants(matching: .any)["railMapRenderStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30))
        let ready = NSPredicate { _, _ in
            let sample = RenderSnapshot(status.label)
            return sample.integerIfPresent("tripsSettled") == 1
                && sample.integerIfPresent("yodoDecks") == 3
                && sample.doubleIfPresent("railErrorPt") != nil
        }
        expectation(for: ready, evaluatedWith: status)
        waitForExpectations(timeout: 90)
        let sample = RenderSnapshot(status.label)
        attach(sample.raw, named: "yodo-bridge-metrics")
        XCTAssertEqual(try sample.integer("yodoDecks"), 3, sample.raw)
        #if targetEnvironment(macCatalyst)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // On a Mac with a second display to the left, app.screenshot()
        // returns the main display even when the test window is on the other one.
        let screens = XCUIScreen.screens
        if screens.count == 2 && app.windows.firstMatch.frame.maxX <= 0 {
            attach(screens[1].screenshot(), named: "yodo-bridge")
        } else if screens.count == 1 {
            attach(app.screenshot(), named: "yodo-bridge")
        }
        #else
        attach(app.screenshot(), named: "yodo-bridge")
        #endif
        XCTAssertEqual(try sample.double("centerLat"), 34.72009, accuracy: 0.01)
        XCTAssertEqual(try sample.double("centerLon"), 135.5034, accuracy: 0.01)
        XCTAssertLessThan(try sample.double("railErrorPt"), 1)
    }

    #if targetEnvironment(macCatalyst)
    func testOsakaBayAfterMacTabChanges() throws {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.gestureTarget] = "1"
        app.uiTestLaunch[.camera] = "34.55,135.36,0.4"
        UITestLaunchSupport.launch(app)
        let status = app.descendants(matching: .any)["railMapRenderStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30))
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        for phase in ["before", "after"] {
            if phase == "after" {
                for index in [2, 0, 1, 2, 1] { tabs.buttons.element(boundBy: index).click() }
            }
            let ready = NSPredicate { _, _ in
                let sample = RenderSnapshot(status.label)
                return (sample.integerIfPresent("railVertices") ?? 0) > 0
            }
            expectation(for: ready, evaluatedWith: status)
            waitForExpectations(timeout: 30)
            let snapshot = RenderSnapshot(status.label)
            attach(snapshot.raw, named: "osaka-bay-\(phase)")
            XCTAssertLessThan(try snapshot.double("railErrorPt"), 1)
            XCTAssertEqual(try snapshot.double("centerLon"), 135.36, accuracy: 0.05)
        }
    }
    #else
    func testPhoneStationLabelPinches() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        try checkPinches(device: "phone", camera: "34.67,135.48,0.25")
    }

    func testPadStationLabelPinches() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        try checkPinches(device: "pad", camera: "35.68,139.75,0.12")
    }

    private func checkPinches(device: String, camera: String) throws {
        // Retain every sample before reporting a budget miss so a network
        // hitch never masks the trips and selection measurements.
        var gaps: [(String, Double)] = []
        for mode in ["network", "trips", "selected"] {
            let app = XCUIApplication()
            app.uiTestLaunch[.storageId] = UUID().uuidString
            app.uiTestLaunch[.tab] = "history"
            app.uiTestLaunch[.stage] = "compact"
            app.uiTestLaunch[.gestureTarget] = "1"
            app.uiTestLaunch[.camera] = camera
            if mode != "network" { app.uiTestLaunch[.sample] = "train-store" }
            if mode != "trips" { app.uiTestLaunch[.layers] = "network" }
            if mode == "selected" {
                app.uiTestLaunch[.select] = "journey_A9554752F257CDA52831A6C0EED248AF"
            }
            UITestLaunchSupport.launch(app)
            let target = app.otherElements["railMapGestureTarget"]
            let status = app.staticTexts["railMapRenderStatus"]
            XCTAssertTrue(target.waitForExistence(timeout: 25))
            XCTAssertTrue(status.waitForExistence(timeout: 12))
            if mode == "selected" {
                XCTAssertTrue(app.buttons["journeyBackToList"].firstMatch.waitForExistence(timeout: 25))
            }
            var before = try waitForStationLabels(status, mode: mode)
            for (index, scale) in [2.0, 0.5, 2.0].enumerated() {
                target.pinch(withScale: scale, velocity: scale > 1 ? 1 : -1)
                let after = try waitForStationLabels(status, mode: mode, after: before)
                attach(after.raw, named: "\(device)-labels-\(mode)-\(index)")
                let delta = try after.double("camera") - before.double("camera")
                XCTAssertGreaterThan(scale > 1 ? delta : -delta, 0.25, "Camera zoom moved in the wrong direction")
                XCTAssertGreaterThan(try after.integer("gestureFrames"), try before.integer("gestureFrames"))
                XCTAssertGreaterThan(try after.integer("pinchSamples"), 3)
                // A responsive display link alone can mask a stalled Metal layer.
                // Require multiple camera submissions during each pinch, before
                // the settled frame can repair the alignment.
                XCTAssertGreaterThan(try after.integer("railSubmissions"), 1, after.raw)
                let gap = try after.double("pinchGapMs")
                XCTAssertGreaterThan(gap, 0)
                let late = try after.integer("pinchOverBudget")
                XCTAssertEqual(late > 0, gap > 1_000.0 / 60, "Per-gesture budget counters disagree")
                XCTAssertLessThan(late, try after.integer("pinchSamples"), "No frame reached 60 Hz during the pinch")
                // Raw submission intervals include time with no camera updates.
                // Bound the delay from the first changed projection instead.
                XCTAssertGreaterThan(try after.double("railSubmissionGapMs"), 0)
                gaps.append(("\(mode) pending camera \(index)", try after.double("railCameraWaitMs")))
                gaps.append(("\(mode) pinch \(index)", gap))
                before = after
            }
            attach(XCUIScreen.main.screenshot(), named: "\(device)-labels-\(mode)")
            app.terminate()
        }
        for (step, gap) in gaps {
            XCTAssertLessThanOrEqual(gap, Double(Self.maximumDisplayLinkGapMilliseconds), step)
        }
    }

    // Read the submitted renderer layout, not a pending background pass.
    // Check both ends of the selected Haruka fixture even after a pinch
    // moves an endpoint outside the uncovered portion of the viewport.
    private func waitForStationLabels(
        _ status: XCUIElement, mode: String, after previous: RenderSnapshot? = nil
    ) throws -> RenderSnapshot {
        let deadline = Date().addingTimeInterval(20)
        let priorSequence = previous?.integerIfPresent("pinchSequence") ?? -1
        var result = RenderSnapshot(status.label)
        while Date() < deadline {
            if (result.integerIfPresent("pinchSequence") ?? -1) > priorSequence,
               result.fields["network"] == (mode == "network" ? "rendered" : "hidden"),
               (result.integerIfPresent("stationLabels") ?? 0) > 0,
               mode != "selected" || result.integerIfPresent("tripEndpoints") == 2 {
                XCTAssertLessThan(try result.double("railErrorPt"), 1, result.raw)
                XCTAssertEqual(try result.integer("labelCollisions"), 0, result.raw)
                if mode == "selected" { XCTAssertEqual(try result.integer("tripInputs"), 1, result.raw) }
                if mode == "trips" { XCTAssertGreaterThan(try result.integer("tripInputs"), 1, result.raw) }
                return result
            }
            Thread.sleep(forTimeInterval: 0.2)
            result = RenderSnapshot(status.label)
        }
        attach(XCUIScreen.main.screenshot(), named: "missing-\(mode)-labels")
        XCTFail("Expected visible \(mode) station labels for a new camera sample. Last status: \(result.raw)")
        return result
    }

    #endif

    func testAllRailwaysRepeatedZoomAcrossJapanDefersRebuildsUntilSettle() throws {
        try assertRepeatedZoom(camera: .japan, attachmentName: "japan-network-zoom")
    }

    func testAllRailwaysRepeatedZoomOverDenseTokyoKeepsCallbacksResponsive() throws {
        try assertRepeatedZoom(camera: .tokyo, attachmentName: "tokyo-network-zoom")
    }

    func testAll286JourneysRepeatedZoomAcrossJapan() throws {
        try assertRepeatedZoom(camera: .japan, attachmentName: "all286-japan-zoom", requiredRecords: 286)
    }

    func testAll286JourneysRepeatedZoomOverDenseTokyo() throws {
        try assertRepeatedZoom(camera: .tokyo, attachmentName: "all286-tokyo-zoom", requiredRecords: 286)
    }

    func testTokyoNetworkRemainsVisibleAfterDeviceRotation() throws {
        try assertRepeatedZoom(camera: .tokyo, attachmentName: "rotated-tokyo-zoom", rotateBeforeZoom: true)
    }

    func testTwoFingerMapRotationThenZoomDefersGeometryBuilds() throws {
        try assertRepeatedZoom(camera: .tokyo, attachmentName: "map-rotation-zoom", rotateMapBeforeZoom: true)
    }

    private func assertRepeatedZoom(
        camera: Camera, attachmentName: String,
        rotateBeforeZoom: Bool = false,
        rotateMapBeforeZoom: Bool = false, requiredRecords: Int? = nil
    ) throws {
#if !targetEnvironment(macCatalyst)
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(camera: camera, loadSamples: requiredRecords != nil)
        if requiredRecords != nil {
            // Warm the route cache in this session so the relaunch measures zoom, not a cold solve.
            let warmupInventory = app.staticTexts["journeyLoadInventory"]
            XCTAssertTrue(warmupInventory.waitForExistence(timeout: 10))
            let warmed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let loaded = RenderSnapshot(warmupInventory.label)
                return loaded.integerIfPresent("registered") == requiredRecords
                    && loaded.fields["phase"] == "loaded"
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [warmed], timeout: 900), .completed,
                           "The route cache must be warm before relaunch: \(warmupInventory.label)")
            app.terminate()
            app.uiTestLaunch[.sample] = nil
            UITestLaunchSupport.launch(app)
        }
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(
            status.waitForExistence(timeout: 12),
            "The DEBUG render-status probe never mounted.")

        var initial = try waitForRenderedNetwork(status, near: camera.center,
                                                minimumCamera: camera == .japan ? nil : 11, timeout: 30)
        if let requiredRecords {
            let inventory = app.staticTexts["journeyLoadInventory"]
            XCTAssertTrue(inventory.waitForExistence(timeout: 10))
            let complete = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let loaded = RenderSnapshot(inventory.label)
                return loaded.integerIfPresent("registered") == requiredRecords
                    && loaded.fields["phase"] == "loaded"
                    && RenderSnapshot(status.label).integerIfPresent("tripsSettled") == 1
                    && loaded.fields["drawable"] == RenderSnapshot(status.label).fields["tripInputs"]
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 180), .completed,
                           "Every record must finish processing: \(inventory.label); \(status.label)")
            initial = try waitForRenderedNetwork(status, near: camera.center,
                                                minimumCamera: camera == .japan ? nil : 11, timeout: 30)
            let loaded = RenderSnapshot(inventory.label)
            XCTAssertEqual(try loaded.integer("registered"), requiredRecords)
            XCTAssertEqual(try initial.integer("tripInputs"), try loaded.integer("drawable"))
            XCTAssertGreaterThan(try initial.integer("tripInputs"), 0)
        }
        if rotateBeforeZoom {
            let width = try initial.double("viewportWidth")
            XCUIDevice.shared.orientation = .landscapeLeft
            if UIDevice.current.userInterfaceIdiom == .phone {
                initial = try waitForRenderedNetwork(status, near: camera.center,
                                                    minimumCamera: 11, timeout: 20)
                XCTAssertGreaterThan(try initial.double("viewportHeight"), try initial.double("viewportWidth"))
                XCTAssertEqual(try initial.double("viewportWidth"), width, accuracy: 1,
                               "iPhone rotation requests must keep the portrait map viewport.")
            } else {
                // An iPad composition swap owns a new coordinator; require
                // the resized viewport and preserved city camera.
                initial = try waitForRenderedNetwork(status, afterViewportWidth: width,
                                                    near: camera.center, minimumCamera: 11, timeout: 20)
                XCTAssertGreaterThan(try initial.double("viewportWidth"), try initial.double("viewportHeight"))
            }
        }
        attach(initial.raw, named: "\(attachmentName)-00-initial")
        attach(XCUIScreen.main.screenshot(), named: "\(attachmentName)-00-initial-map")
        let gestureTarget = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(
            gestureTarget.waitForExistence(timeout: 8),
            "The unobscured DEBUG map gesture target was not reachable.")
        var previous = initial
        if rotateMapBeforeZoom {
            gestureTarget.rotate(.pi / 3, withVelocity: 0.6)
            previous = try waitForRenderedNetwork(status, afterSubmission: initial.integer("networkSubmissions"),
                                                 afterHeading: initial.double("heading"), timeout: 15)
        }
        let zoomStartCamera = try previous.double("camera")
        // Alternate in and out across the same LOD boundaries. Targeting the
        // central map area keeps both synthetic touches clear of the resident
        // bottom panel, including the contracting pinch's wider start points.
        for (index, scale) in [2.0, 0.5, 2.0, 0.5, 2.0].enumerated() {
            gestureTarget.pinch(withScale: scale, velocity: scale > 1 ? 1 : -1)
            let previousSubmissions = try previous.integer("networkSubmissions")
            let previousCamera = try previous.double("camera")
            let settled = try waitForRenderedNetwork(
                status, afterSubmission: previousSubmissions,
                afterCamera: previousCamera, timeout: 15)
            XCTAssertGreaterThan(
                try settled.integer("networkSubmissions"), previousSubmissions,
                "No new Metal network frame was submitted for the changed camera.")
            XCTAssertGreaterThan(
                abs(try settled.double("camera") - previousCamera), 0.3,
                "The synthetic pinch did not change the map camera enough to exercise zoom.")
            attach(settled.raw, named: "\(attachmentName)-0\(index + 1)-settled")
            if rotateMapBeforeZoom, index == 0 {
                XCTAssertGreaterThan(abs(sin(try settled.double("heading") * .pi / 180)), 0.2,
                                     "The two-finger gesture did not rotate the map.")
            }
            previous = settled
        }

        let settled = previous
        XCTAssertGreaterThan(
            abs(try settled.double("camera") - zoomStartCamera), 0.3,
            "The final assertion read an earlier camera instead of the last pinch.")

        let callbackDelta = try settled.integer("panCallbacks")
            - initial.integer("panCallbacks")
        XCTAssertGreaterThan(
            callbackDelta, 5,
            "Five pinches produced no meaningful MapKit camera callback activity.")
        let gestureFrameDelta = try settled.integer("gestureFrames")
            - initial.integer("gestureFrames")
        XCTAssertGreaterThan(
            gestureFrameDelta, 20,
            "The display-link probe observed too few gesture frames to make its gap meaningful.")
        XCTAssertLessThanOrEqual(
            try settled.integer("gestureMaxFrameGapMs"), Self.maximumDisplayLinkGapMilliseconds,
            "The main display link paused for at least 150 ms during repeated zoom.")
        XCTAssertEqual(
            try settled.integer("gestureBuilds"),
            try initial.integer("gestureBuilds"),
            "Network geometry rebuilt while a pinch was still active.")
        XCTAssertEqual(
            try settled.integer("gestureBuilds"), 0,
            "No complete-network rebuild may enter during a map gesture.")

        XCTAssertEqual(settled.fields["network"], "rendered")
        XCTAssertGreaterThan(
            try settled.integer("railBatches"), 0,
            "The complete network became empty after zoom settled.")
        XCTAssertGreaterThan(
            try settled.integer("railTiles"), 0,
            "No submitted railway tiles remained after zoom settled.")
        XCTAssertEqual(
            try settled.integer("covered"), 1,
            "The installed network geometry did not cover the settled viewport.")
        attach(XCUIScreen.main.screenshot(), named: "\(attachmentName)-final")
#else
        throw XCTSkip("Pinch/rotate gestures are unavailable on Mac Catalyst")
#endif
    }

    private func launch(camera: Camera, loadSamples: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-AppleInterfaceStyle", "Light", "-appearance", "light"]
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.statsRegion] = "all"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.layers] = "network"
        app.uiTestLaunch[.gestureTarget] = "1"
        app.uiTestLaunch[.journeyInventory] = "1"
        if loadSamples {
            // Import controls have their own test. The zoom scenario starts
            // with the six bundled stores, independent of menu translations.
            app.uiTestLaunch[.sample] = [
                "train-store", "new-year-grand-loop", "tokyo-limited-express-loop",
                "train-store-tw", "train-store-hk", "train-store-mo"
            ].joined(separator: ",")
        }
        switch camera {
        case .japan:
            // Explicit framing starts Japanese resource loading on a fresh
            // simulator instead of waiting for those resources first.
            app.uiTestLaunch[.camera] = "37,138,24"
        case .tokyo:
            app.uiTestLaunch[.camera] = "35.68,139.75,0.12"
        }
        UITestLaunchSupport.launch(app)
        return app
    }

    /// Wait for a renderer publication rather than sleeping for a guessed
    /// rebuild time. Polling happens only before or after the gestures, so the
    /// accessibility snapshots cannot inflate the measured callback gap.
    private func waitForRenderedNetwork(
        _ element: XCUIElement,
        afterSubmission: Int? = nil,
        afterCamera: Double? = nil,
        afterViewportWidth: Double? = nil,
        afterHeading: Double? = nil,
        near center: (latitude: Double, longitude: Double)? = nil,
        minimumCamera: Double? = nil,
        timeout: TimeInterval
    ) throws -> RenderSnapshot {
        let deadline = Date().addingTimeInterval(timeout)
        var last = RenderSnapshot(element.label)
        while Date() < deadline {
            let candidate = RenderSnapshot(element.label)
            last = candidate
            // A zoom changes the camera and tile selection without necessarily
            // invalidating the style revision. Wait for the new submitted frame.
            let submitted = afterSubmission.map {
                (candidate.integerIfPresent("networkSubmissions") ?? Int.min) > $0
            } ?? true
            let cameraMoved = afterCamera.map {
                abs((candidate.doubleIfPresent("camera") ?? $0) - $0) > 0.3
            } ?? true
            let resized = afterViewportWidth.map {
                abs((candidate.doubleIfPresent("viewportWidth") ?? $0) - $0) > 1
            } ?? true
            let cameraReady = minimumCamera.map {
                (candidate.doubleIfPresent("camera") ?? 0) >= $0
            } ?? true
            let centerReady = center.map {
                abs((candidate.doubleIfPresent("centerLat") ?? 0) - $0.latitude) < 0.1
                    && abs((candidate.doubleIfPresent("centerLon") ?? 0) - $0.longitude) < 0.1
            } ?? true
            let rotated = afterHeading.map {
                let delta = abs((candidate.doubleIfPresent("heading") ?? $0) - $0)
                    .truncatingRemainder(dividingBy: 360)
                return min(delta, 360 - delta) > 15
            } ?? true
            if submitted, cameraMoved, resized, cameraReady, centerReady, rotated,
               candidate.fields["network"] == "rendered",
               (candidate.integerIfPresent("railBatches") ?? 0) > 0,
               (candidate.integerIfPresent("railTiles") ?? 0) > 0,
               candidate.integerIfPresent("covered") == 1 {
                return candidate
            }
            Thread.sleep(forTimeInterval: 0.75)
        }

        XCTFail("The network did not publish a covered rendered state: \(last.raw)")
        return last
    }

    private func attach(_ text: String, named name: String) {
        print("[\(name)] \(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attach(_ screenshot: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension MapZoomPerformanceTests {
    enum Camera {
        case japan
        case tokyo

        var center: (latitude: Double, longitude: Double) {
            switch self {
            case .japan: (37, 138)
            case .tokyo: (35.68, 139.75)
            }
        }
    }

    struct RenderSnapshot {
        let raw: String
        let fields: [String: String]

        init(_ raw: String) {
            self.raw = raw
            fields = Dictionary(
                raw.split(separator: ";").compactMap { part in
                    guard let separator = part.firstIndex(of: ":") else { return nil }
                    return (
                        String(part[..<separator]),
                        String(part[part.index(after: separator)...])
                    )
                },
                uniquingKeysWith: { _, latest in latest })
        }

        func integerIfPresent(_ name: String) -> Int? {
            fields[name].flatMap(Int.init)
        }

        func doubleIfPresent(_ name: String) -> Double? {
            fields[name].flatMap(Double.init)
        }

        func integer(_ name: String) throws -> Int {
            try XCTUnwrap(
                integerIfPresent(name),
                "Missing integer field \(name) in renderer status: \(raw)")
        }

        func double(_ name: String) throws -> Double {
            try XCTUnwrap(
                doubleIfPresent(name),
                "Missing numeric field \(name) in renderer status: \(raw)")
        }
    }
}
