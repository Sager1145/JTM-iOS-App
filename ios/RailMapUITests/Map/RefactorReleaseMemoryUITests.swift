import RailPresentation
import XCTest

/// Seed each scenario from the test bundle so no user database is opened.
@MainActor
final class RefactorReleaseMemoryUITests: XCTestCase {
    private func launchFixture(_ regions: String) throws -> XCUIApplication {
        let bundle = Bundle(for: RefactorReleaseMemoryUITests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "release-route-memory-\(regions)-regions",
                                           withExtension: "json"))
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.uiTestLaunch[.storeBase64] = try Data(contentsOf: url).base64EncodedString()
        UITestLaunchSupport.launch(app)
        return app
    }

    func testTwoRealRegionsCompleteRoutesAndStatistics() throws {
        continueAfterFailure = false
        let app = try launchFixture("two")
        let map = app.descendants(matching: .any)["railwayMap"]
        XCTAssertTrue(map.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertEqual(map.label, "Map")
        let routesLoaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            map.exists && map.value as? String == "Routes loaded"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [routesLoaded], timeout: 240), .completed,
                       app.debugDescription)
        // The containing status must preserve the real MKMapView and its children.
        let nativeMap = app.maps.firstMatch
        XCTAssertTrue(nativeMap.exists, app.debugDescription)
        // MapKit can expose an empty map node. Its annotation container is
        // a sibling inside the map wrapper, not a child of that map node.
        XCTAssertTrue(map.descendants(matching: .map).firstMatch.exists,
                      "The status container must preserve the native map.")
        XCTAssertTrue(map.descendants(matching: .any)["AnnotationContainer"].exists,
                      "The status container must preserve native annotations: \(app.debugDescription)")
        let journeys = app.tabBars.buttons["History"]
        XCTAssertTrue(journeys.waitForExistence(timeout: 30), app.debugDescription)
        journeys.tap()
        for id in ["journey_6F379655E47131DD2F854B65A847B9F0", // sonic44
                   "journey_5C3C741549CF09E20FE4CC4F7389B758"] { // taoyuan_airport_mrt_express_t2_taipei
            assertPhysicalRouteGenerated(id, in: app)
        }
        let stats = app.tabBars.buttons["Stats"]
        XCTAssertTrue(stats.waitForExistence(timeout: 60), app.debugDescription)
        stats.tap()
        let share = app.descendants(matching: .any)["statisticsShareButton"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            share.exists && share.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 180), .completed, app.debugDescription)
        let region = app.descendants(matching: .any)["statisticsFilterButton"]
        XCTAssertTrue((region.value as? String ?? "").hasPrefix("All regions"), region.value as? String ?? "nil")
        // Keep the same fully loaded screen for the external footprint sampler.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 8), .timedOut)
        XCTAssertTrue(share.isEnabled)
        XCTAssertTrue((region.value as? String ?? "").hasPrefix("All regions"), region.value as? String ?? "nil")
    }

    func testFourRealRegionsCompleteRoutesAndStatistics() throws {
        continueAfterFailure = false
        let app = try launchFixture("four")
        let map = app.descendants(matching: .any)["railwayMap"]
        XCTAssertTrue(map.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertEqual(map.label, "Map")
        let routesLoaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            map.exists && map.value as? String == "Routes loaded"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [routesLoaded], timeout: 240), .completed,
                       app.debugDescription)
        // The containing status must preserve the real MKMapView and its children.
        let nativeMap = app.maps.firstMatch
        XCTAssertTrue(nativeMap.exists, app.debugDescription)
        // MapKit can expose an empty map node. Its annotation container is
        // a sibling inside the map wrapper, not a child of that map node.
        XCTAssertTrue(map.descendants(matching: .map).firstMatch.exists,
                      "The status container must preserve the native map.")
        XCTAssertTrue(map.descendants(matching: .any)["AnnotationContainer"].exists,
                      "The status container must preserve native annotations: \(app.debugDescription)")
        let journeys = app.tabBars.buttons["History"]
        XCTAssertTrue(journeys.waitForExistence(timeout: 30), app.debugDescription)
        journeys.tap()
        for id in ["journey_6F379655E47131DD2F854B65A847B9F0", // sonic44
                   "journey_5C3C741549CF09E20FE4CC4F7389B758", // taoyuan_airport_mrt_express_t2_taipei
                   "journey_E432976CF3960943D65E32F615830502", "journey_E155548B9C8291DA928D5426A9D0134B"] { // HK-SAMPLE-EAL-LOW, MO-SAMPLE-MLM-TAIPA
            assertPhysicalRouteGenerated(id, in: app)
        }
        let stats = app.tabBars.buttons["Stats"]
        XCTAssertTrue(stats.waitForExistence(timeout: 60), app.debugDescription)
        stats.tap()
        let share = app.descendants(matching: .any)["statisticsShareButton"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            share.exists && share.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 180), .completed, app.debugDescription)
        let region = app.descendants(matching: .any)["statisticsFilterButton"]
        XCTAssertTrue((region.value as? String ?? "").hasPrefix("All regions"), region.value as? String ?? "nil")
        // Keep the same fully loaded screen for the external footprint sampler.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 8), .timedOut)
        XCTAssertTrue(share.isEnabled)
        XCTAssertTrue((region.value as? String ?? "").hasPrefix("All regions"), region.value as? String ?? "nil")
    }

    private func assertPhysicalRouteGenerated(_ id: String, in app: XCUIApplication) {
        let row = revealRideRow(id, in: app)
        XCTAssertTrue(row.exists && row.isHittable,
                      "Missing real fixture ride \(id): \(app.debugDescription)")
        row.tap()
        let selected = app.descendants(matching: .any)["selectedJourney-\(id)"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 15), app.debugDescription)
        // The compact card can consume drags to change height. Inspect the
        // selected trip's full, independently scrollable details on mobile.
        #if !targetEnvironment(macCatalyst)
        JourneyMenuTestSupport.openDetails(in: app)
        let scroll = app.scrollViews["rideDetailScrollView"].firstMatch
        #else
        let scroll = app.scrollViews.firstMatch
        #endif
        let resolved = scroll.staticTexts.matching(
            NSPredicate(format: "label == %@", "Route generated")).firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 15), app.debugDescription)
        // The underlying card can expose another label with the same text.
        // Scroll the active detail, reversing if inertia carried it past the title.
        for _ in 0..<20 {
            if resolved.exists && resolved.isHittable { break }
            let reverse = resolved.exists && resolved.frame.midY < scroll.frame.midY
            if reverse {
                scroll.swipeDown(velocity: .slow)
            } else {
                scroll.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(resolved.exists && resolved.isHittable,
                      "Real ride \(id) must report physical resolution in its public detail: \(app.debugDescription)")
        #if !targetEnvironment(macCatalyst)
        let close = app.buttons["rideDetailClose"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        #endif
        let back = app.descendants(matching: .any)["journeyBackToList"].firstMatch
        XCTAssertTrue(back.exists && back.isHittable, app.debugDescription)
        back.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 15), app.debugDescription)
    }

    private func revealRideRow(_ id: String, in app: XCUIApplication) -> XCUIElement {
        let journeys = app.tabBars.buttons["History"]
        XCTAssertTrue(journeys.waitForExistence(timeout: 15), app.debugDescription)
        journeys.tap()
        let header = app.descendants(matching: .any)["panelHeader"].firstMatch
        let viewport = app.descendants(matching: .any)["workspaceMenuViewport"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(viewport.waitForExistence(timeout: 15), app.debugDescription)
        // Closing a journey preserves the All panel's size and scroll position.
        // Expand that public sheet before seeking a lazily instantiated row.
        for _ in 0..<3 {
            let bar = app.tabBars.firstMatch.frame
            let visibleHeight = min(viewport.frame.maxY, bar.minY - 12) - viewport.frame.minY
            if visibleHeight >= 220 { break }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(
                dx: header.frame.midX - app.frame.minX,
                dy: header.frame.midY - app.frame.minY))
            let end = origin.withOffset(CGVector(
                dx: header.frame.midX - app.frame.minX, dy: app.frame.height * 0.20))
            start.press(forDuration: 0.15, thenDragTo: end)
        }
        let row = app.descendants(matching: .any)["journeyRow-\(id)"].firstMatch
        let list = viewport.descendants(matching: .collectionView).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), app.debugDescription)
        let tabBarFrame = app.tabBars.firstMatch.frame
        for _ in 0..<12 {
            if row.exists && row.isHittable && row.frame.maxY < tabBarFrame.minY - 8 { break }
            guard dragDetailUp(list, above: tabBarFrame, in: app) else { break }
        }
        return row
    }

    private func dragDetailUp(_ scroll: XCUIElement, above tabBarFrame: CGRect,
                              in app: XCUIApplication) -> Bool {
        var bounds = scroll.frame.intersection(app.frame)
        if tabBarFrame.intersects(bounds) {
            bounds.size.height = max(0, min(bounds.maxY, tabBarFrame.minY - 12) - bounds.minY)
        }
        for bar in app.tabBars.allElementsBoundByIndex where bar.exists && bar.frame.intersects(bounds) {
            bounds.size.height = max(0, min(bounds.maxY, bar.frame.minY - 12) - bounds.minY)
        }
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists && keyboard.frame.intersects(bounds) {
            bounds.size.height = max(0, keyboard.frame.minY - bounds.minY)
        }
        bounds = bounds.insetBy(dx: 8, dy: 8)
        guard !bounds.isNull, bounds.width > 20, bounds.height > 40 else { return false }
        // Short drags keep the state header within the visible viewport and
        // start above the tab bar even when the scroll extends underneath it.
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let x = bounds.minX + bounds.width * 0.15 - app.frame.minX
        let start = origin.withOffset(CGVector(
            dx: x, dy: bounds.minY + bounds.height * 0.70 - app.frame.minY))
        let end = origin.withOffset(CGVector(
            dx: x, dy: bounds.minY + bounds.height * 0.30 - app.frame.minY))
        start.press(forDuration: 0.15, thenDragTo: end)
        return true
    }

    func testFourRegionStatisticsReachesReady() throws {
        continueAfterFailure = false
        let app = try launchFixture("four")
        let stats = app.tabBars.buttons["Stats"]
        XCTAssertTrue(stats.waitForExistence(timeout: 60), app.debugDescription)
        stats.tap()
        let share = app.descendants(matching: .any)["statisticsShareButton"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            share.exists && share.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 180), .completed, app.debugDescription)
        let region = app.descendants(matching: .any)["statisticsFilterButton"]
        XCTAssertTrue((region.value as? String ?? "").hasPrefix("All regions"), region.value as? String ?? "nil")
        // Hold the same ready screen for external footprint sampling.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 8), .timedOut)
    }
}
