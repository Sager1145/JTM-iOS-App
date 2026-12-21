import RailPresentation
import XCTest

/// Exercise the real sample-import controls before loading Japan's national map.
@MainActor
final class MapLargeDatasetTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAll286SampleJourneysWithJapanNetworkLoadingPanAndToggle() throws {
        // The 75-second residence begins after six imports and three pans.
        // Keep the entire dwell even when the imports take over 105 seconds.
        executionTimeAllowance = 480
        UITestLaunchSupport.orientDevice(.portrait)
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.statsRegion] = "all"
        app.uiTestLaunch[.stage] = "medium"
        app.uiTestLaunch[.gestureTarget] = "1"
        app.uiTestLaunch[.journeyInventory] = "1"
        app.uiTestLaunch[.camera] = "37,138,24"
        UITestLaunchSupport.launch(app)
        defer { app.terminate() }
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        let toggle = app.buttons["mapNetworkToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if toggle.isSelected { toggle.tap() }

        importAllSamples(in: app)

        func fields() -> [String: String] {
            Dictionary(status.label.split(separator: ";").compactMap { field in
                let pair = field.split(separator: ":", maxSplits: 1)
                return pair.count == 2 ? (String(pair[0]), String(pair[1])) : nil
            }, uniquingKeysWith: { _, last in last })
        }
        func record(_ name: String) {
            let attachment = XCTAttachment(string: status.label)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertEqual(app.state, .runningForeground, "App exited during \(name)")
        }
        func waitForNetwork() {
            let rendered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let state = fields()
                return state["network"] == "rendered"
                    && (Int(state["railBatches"] ?? "") ?? 0) > 0
                    && (Int(state["railTiles"] ?? "") ?? 0) > 0
                    && state["covered"] == "1"
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 90), .completed)
        }
        let inventory = app.staticTexts["journeyLoadInventory"]
        XCTAssertTrue(inventory.waitForExistence(timeout: 10))
        func inventoryFields() -> [String: String] {
            Dictionary(inventory.label.split(separator: ";").compactMap { field in
                let pair = field.split(separator: ":", maxSplits: 1)
                return pair.count == 2 ? (String(pair[0]), String(pair[1])) : nil
            }, uniquingKeysWith: { _, last in last })
        }
        // Every record must persist and finish processing. A record without
        // physical proof must not be forced into a drawable railway route.
        let allRides = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let state = inventoryFields()
            return state["registered"] == "286" && state["phase"] == "loaded"
                && fields()["tripsSettled"] == "1"
                && state["drawable"] == fields()["tripInputs"]
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [allRides], timeout: 180), .completed,
                       "All 286 records must finish processing: \(inventory.label); \(status.label)")
        XCTAssertGreaterThan(Int(fields()["tripInputs"] ?? "") ?? 0, 0)
        record("all-286-imported")
        // Imports deliberately focus their region. Relaunch the persisted
        // complete store to apply the Japan camera before testing its network.
        app.terminate()
        UITestLaunchSupport.launch(app)
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        let japanCamera = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let state = fields()
            let lat = Double(state["centerLat"] ?? "") ?? 0
            let lon = Double(state["centerLon"] ?? "") ?? 0
            return (36...38).contains(lat) && (137...139).contains(lon)
                && inventoryFields()["registered"] == "286"
                && inventoryFields()["phase"] == "loaded"
                && state["tripsSettled"] == "1"
                && state["tripInputs"] == inventoryFields()["drawable"]
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [japanCamera], timeout: 180), .completed)
        let target = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        let frame = target.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func pan(_ right: Bool) {
            let start = origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            let end = origin.withOffset(CGVector(dx: frame.midX + (right ? 24 : -24), dy: frame.midY))
            // End the contact before releasing, so MapKit's fling does not
            // carry a short drag thousands of kilometres outside Japan.
            start.press(forDuration: 0.1, thenDragTo: end,
                        withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        if !toggle.isSelected { toggle.tap() }
        pan(false)
        record("all-286-japan-loading-pan")
        waitForNetwork()
        record("all-286-network-rendered")
        XCTAssertFalse(app.buttons["rideChooserClose"].exists,
                       "A map drag must not also select overlapping journeys.")
        func setNetwork(_ enabled: Bool) {
            let beforeToggle = XCUIScreen.main.screenshot()
            let screen = XCTAttachment(screenshot: beforeToggle)
            screen.name = "all-286-before-network-toggle"
            screen.lifetime = .keepAlways
            add(screen)
            // Keep the current view available when Xcode stalls while
            // collecting a failed simulator result bundle.
            try? beforeToggle.pngRepresentation.write(to: URL(
                fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("all-286-before-network-toggle.png"))
            let layout = XCTAttachment(string:
                "network=\(toggle.frame); target=\(target.frame); status=\(status.label)")
            layout.name = "all-286-control-layout"
            layout.lifetime = .keepAlways
            add(layout)
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                toggle.exists && toggle.isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 30), .completed,
                           "Network control must have a real hit point before tapping.")
            toggle.tap()
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                toggle.isSelected == enabled
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed)
        }
        for index in 0..<3 {
            setNetwork(false)
            setNetwork(true)
            pan(index.isMultiple(of: 2))
            waitForNetwork()
            record("all-286-toggle-pan-\(index)")
            XCTAssertEqual(inventoryFields()["registered"], "286")
            XCTAssertEqual(fields()["tripInputs"], inventoryFields()["drawable"])
            XCTAssertTrue((30...45).contains(Double(fields()["centerLat"] ?? "") ?? 0))
            XCTAssertTrue((125...150).contains(Double(fields()["centerLon"] ?? "") ?? 0))
        }
        XCTAssertGreaterThan(Int(fields()["panCallbacks"] ?? "") ?? 0, 0,
                             "Dragging must actually move the MapKit camera.")
        XCTAssertGreaterThan(Int(fields()["gestureFrames"] ?? "") ?? 0, 0,
                             "The display-link probe must observe a real gesture.")
        // Keep the complete dataset resident long enough to catch continued loading exits.
        let residence = Date().addingTimeInterval(75)
        while Date() < residence {
            record("all-286-residence")
            Thread.sleep(forTimeInterval: 5)
        }
        XCTAssertEqual(inventoryFields()["registered"], "286")
        XCTAssertEqual(fields()["tripInputs"], inventoryFields()["drawable"])
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "all-286-final-japan-network"
        screen.lifetime = .keepAlways
        add(screen)
    }

    private func importAllSamples(in app: XCUIApplication) {
        func reveal(_ item: XCUIElement) {
            for _ in 0..<12 {
                if item.exists && item.isHittable { return }
                #if targetEnvironment(macCatalyst)
                app.collectionViews.firstMatch.scroll(byDeltaX: 0, deltaY: -240)
                #else
                app.swipeUp()
                #endif
            }
            XCTAssertTrue(item.exists && item.isHittable, "Unreachable sample control: \(item)")
        }

        let menu = app.descendants(matching: .any)["utilityMenuButton"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        menu.tap()
        let data = app.buttons["utilityDataButton"]
        XCTAssertTrue(data.waitForExistence(timeout: 10))
        data.tap()
        let link = app.descendants(matching: .any)["dataSampleTripsLink"].firstMatch
        reveal(link)
        link.tap()
        // Follow Region.enabledOrdered, then each region's sample order.
        for resource in ["train-store-mo", "train-store-hk", "train-store-tw",
                         "train-store", "new-year-grand-loop", "tokyo-limited-express-loop"] {
            let button = app.buttons["sampleTrips-\(resource)"].firstMatch
            reveal(button)
            XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 30))
            button.tap()
            let confirm = app.buttons["sampleAddConfirm"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 8), resource)
            confirm.tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 10), resource)
            XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 30), resource)
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let close = app.buttons["utilityCloseButton"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
    }
}
