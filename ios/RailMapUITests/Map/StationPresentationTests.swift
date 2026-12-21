import RailPresentation
import XCTest

/// Runs on iPhone, iPad and Mac Catalyst through their actual sheet hosts.
@MainActor
final class StationPresentationTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testStationCardOpensAndDismisses() {
        let app = launchTokyo()
        let openInMaps = app.buttons["stationOpenInMaps"]
        for attempt in 0..<2 {
            tapTokyo(in: app)
            XCTAssertTrue(openInMaps.waitForExistence(timeout: 12),
                          "The station sheet must mount with its required environment objects.")
            XCTAssertEqual(app.state, .runningForeground)
            expandStationCard(app)
            assertMenuCommandSize(app.buttons["stationCardShare"])
            assertMenuCommandSize(app.buttons["stationCardClose"])
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "station-card-\(attempt)"
            attachment.lifetime = .keepAlways
            add(attachment)
            activate(app.buttons["stationCardClose"])
            XCTAssertTrue(openInMaps.waitForNonExistence(timeout: 8))
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    func testStationCardShowsCompleteNamesAndInformation() {
        let app = launchTokyo()
        tapTokyo(in: app)
        XCTAssertTrue(app.buttons["stationOpenInMaps"].waitForExistence(timeout: 12))
        expandStationCard(app)

        // Lines precede names in the station menu. Inspect them before
        // scrolling onward; List may unmount earlier rows at xLarge.
        let line = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "stationLine.")).firstMatch
        for _ in 0..<10 where !line.exists { scrollStationDetails(app) }
        XCTAssertTrue(line.exists)

        // English map labels normally enable only romaji. The detail card
        // must also retain both Chinese spellings and both kana scripts.
        for (key, expected) in [
            ("original", "東京"), ("name.zhHant", "東京"),
            ("name.zhHans", "东京"), ("name.kana", "とうきょう"),
            ("name.katakana", "トウキョウ"), ("name.romaji", "Tōkyō"),
        ] {
            let field = app.descendants(matching: .any)
                .matching(identifier: "stationDetail.\(key)").firstMatch
            for _ in 0..<10 where !field.exists { scrollStationDetails(app) }
            XCTAssertTrue(field.exists, "Missing station detail: \(key)")
            XCTAssertTrue(field.label.contains(expected), "Wrong value for \(key): \(field.label)")
        }
        let region = app.descendants(matching: .any)
            .matching(identifier: "stationDetail.region").firstMatch
        for _ in 0..<10 where !region.exists { scrollStationDetails(app) }
        XCTAssertTrue(region.exists)
        XCTAssertTrue(region.label.contains("Japan"))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "station-complete-details"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testStationLineOpensPreviewAndReturnsToStation() {
        let app = launchTokyo()
        tapTokyo(in: app)
        XCTAssertTrue(app.buttons["stationOpenInMaps"].waitForExistence(timeout: 12))
        expandStationCard(app)
        let line = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "stationLine.")).firstMatch
        for _ in 0..<8 where !line.isHittable { scrollStationDetails(app) }
        XCTAssertTrue(line.isHittable)
        activate(line)
        let locate = app.buttons["railwayLineLocate"]
        XCTAssertTrue(app.buttons["railwayLineClose"].waitForExistence(timeout: 8),
                      "Tapping the station line must push its navigation destination.")
        XCTAssertTrue(locate.waitForExistence(timeout: 20), "Full railway geometry must load.")
        XCTAssertTrue(locate.isEnabled)
        let close = app.buttons["railwayLineClose"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertTrue(close.isHittable, "The pushed line must restore its navigation toolbar.")
#if !targetEnvironment(macCatalyst)
        // Line loading requests the compact map-preview stop; return the
        // native sheet to full size before comparing screen point bounds.
        let navigation = app.navigationBars.firstMatch
        navigation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
#endif
        assertMenuCommandSize(close)
        activate(locate)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "station-selected-railway"
        attachment.lifetime = .keepAlways
        add(attachment)
        let back = app.navigationBars.buttons.matching(
            NSPredicate(format: "identifier != %@", "railwayLineClose")).firstMatch
        XCTAssertTrue(back.isHittable, "Native back navigation remains available on the line.")
        activate(back)
        XCTAssertTrue(app.buttons["stationCardClose"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.navigationBars.count, 0, "Returning hides the station root toolbar again.")
        for _ in 0..<8 where !line.isHittable { scrollStationDetails(app) }
        XCTAssertTrue(line.isHittable)
        activate(line)
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        activate(close)
        XCTAssertTrue(app.buttons["stationCardClose"].waitForExistence(timeout: 8))
        activate(app.buttons["stationCardClose"])
        XCTAssertTrue(app.buttons["stationOpenInMaps"].waitForNonExistence(timeout: 8))
    }

    func testStationShareOpensAndReturnsToCard() {
        let app = launchTokyo()
        tapTokyo(in: app)
        let share = app.buttons["stationCardShare"]
        XCTAssertTrue(share.waitForExistence(timeout: 12))
        XCTAssertTrue(share.isHittable)
        expandStationCard(app)
        assertMenuCommandSize(share)
        activate(share)
        let closeShare = app.buttons.matching(NSPredicate(
            format: "label == %@ AND identifier != %@", "Close", "stationCardClose")).firstMatch
        XCTAssertTrue(closeShare.waitForExistence(timeout: 8), "The native share sheet must open.")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "station-native-share"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(closeShare.isHittable)
        activate(closeShare)
        XCTAssertTrue(closeShare.waitForNonExistence(timeout: 8))
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        XCTAssertTrue(share.isHittable)
        activate(app.buttons["stationCardClose"])
        XCTAssertTrue(share.waitForNonExistence(timeout: 8))
    }

    private func launchTokyo() -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.camera] = "35.68113,139.767579,0.008"
        app.uiTestLaunch[.layers] = "network"
        app.uiTestLaunch[.gestureTarget] = "1"
        app.uiTestLaunch[.centeredGestureTarget] = "1"
        UITestLaunchSupport.launch(app)
        return app
    }

    // Metal draws station dots without MKAnnotation accessibility elements.
    // Wait for both the test camera and network before hitting the real map.
    private func tapTokyo(in app: XCUIApplication) {
        let status = app.staticTexts["railMapRenderStatus"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard status.exists else { return false }
            let label = status.label
            func coordinate(_ key: String) -> Double {
                guard let field = label.split(separator: ";").first(where: { $0.hasPrefix(key) })
                else { return .nan }
                return Double(field.dropFirst(key.count)) ?? .nan
            }
            return label.contains("network:rendered")
                && abs(coordinate("centerLat:") - 35.68113) < 0.0001
                && abs(coordinate("centerLon:") - 139.767579) < 0.0001
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed, "Tokyo map did not render.")
        let map = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(map.waitForExistence(timeout: 8))
        let point = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
#if targetEnvironment(macCatalyst)
        point.click()
#else
        point.tap()
#endif
    }

    private func expandStationCard(_ app: XCUIApplication) {
#if !targetEnvironment(macCatalyst)
        let header = app.otherElements["stationCardHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        let receipt = XCTAttachment(string: "medium share frame: \(app.buttons["stationCardShare"].frame); header: \(header.frame)")
        receipt.name = "station-medium-screen-geometry"
        receipt.lifetime = .keepAlways
        add(receipt)
        // Expand via the real sheet header. The system scales the entire
        // medium presentation; verify point geometry at its full-size stop.
        header.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo:
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.12)))
#endif
    }

    private func scrollStationDetails(_ app: XCUIApplication) {
        let list = app.descendants(matching: .any)["stationDetailsList"].firstMatch
        XCTAssertTrue(list.exists)
        // App-wide swipes can start on the map above a medium sheet.
        list.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo:
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.2)))
    }

    private func assertMenuCommandSize(_ element: XCUIElement,
                                       file: StaticString = #filePath, line: UInt = #line) {
        // The compact glyph is 36 pt. Both the station and its pushed line
        // must expose the full RailSize.touch hit area, including in a toolbar.
        let side: CGFloat = 44
        XCTAssertTrue(element.isHittable, file: file, line: line)
        XCTAssertEqual(element.frame.width, side, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(element.frame.height, side, accuracy: 0.5, file: file, line: line)
    }

    private func activate(_ element: XCUIElement) {
#if targetEnvironment(macCatalyst)
        element.click()
#else
        element.tap()
#endif
    }
}
