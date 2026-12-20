#if os(iOS) && !targetEnvironment(macCatalyst)
import RailPresentation
import UIKit
import XCTest

@MainActor final class MapTripSlideTests: XCTestCase {
    func testMapChooserSlideAndClose() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = "compact"
        app.uiTestLaunch[.sample] = "train-store"

        // Shared track between Mishima and Numazu, away from station targets.
        app.uiTestLaunch[.camera] = "35.11477,138.88683,0.04"
        app.uiTestLaunch[.statsRegion] = "all"
        UITestLaunchSupport.launch(app)
        let history = app.tabBars.buttons["History"].firstMatch
        let header = app.staticTexts["panelHeader"].firstMatch
        XCTAssertTrue(history.wait(for: \.isHittable, toEqual: true, timeout: 30))
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        let initialBar = history.frame
        let initialHeader = header.frame
        capture("compact-before")
        let status = app.staticTexts["railMapRenderStatus"]
        let ready = NSPredicate(format: "label CONTAINS 'centerLon:138.88'")
        let rendered = XCTNSPredicateExpectation(predicate: ready, object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 45), .completed, status.label)
        let chooser = app.buttons["rideChooserClose"].firstMatch
        // The map camera can settle before the sample route meshes arrive.
        let track = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for _ in 0..<10 {
            track.tap()
            if chooser.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(chooser.exists)
        let prefix = "rideChooserRow-"
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
        let row = rows.firstMatch
        let id = String(row.identifier.dropFirst(prefix.count))
        XCTAssertFalse(id.isEmpty)
        capture("chooser")
        row.tap()

        let selected = app.descendants(matching: .any)["selectedJourney-" + id].firstMatch
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 15))
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(chooser.exists)
        XCTAssertFalse(history.exists && history.isHittable)
        capture("trip-open")
        print("map-slide close tap", Date().timeIntervalSince1970, close.frame)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        XCTAssertTrue(history.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        print("map-slide restored", Date().timeIntervalSince1970, history.frame, header.frame)
        capture("compact-restored")
        XCTAssertTrue(history.isSelected)
        XCTAssertFalse(chooser.exists)
        XCTAssertFalse(selected.exists)
        XCTAssertEqual(history.frame.midY, initialBar.midY, accuracy: 1)
        XCTAssertEqual(header.frame.minY, initialHeader.minY, accuracy: 1)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
