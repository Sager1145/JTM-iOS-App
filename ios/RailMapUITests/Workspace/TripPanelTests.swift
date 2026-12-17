#if os(iOS) && !targetEnvironment(macCatalyst)
import XCTest
import RailPresentation

@MainActor final class TripPanelTests: XCTestCase {
    let id = "journey_A9554752F257CDA52831A6C0EED248AF"
    func launch(debug: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = "expanded"
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.query] = "haruka"
        if debug {
            app.launchEnvironment["RAILMAP_DEVTOOLS"] = "1"
            app.launchArguments += ["-devtools.expanded", "YES", "-devtools.page", "Perf"]
        }
        UITestLaunchSupport.launch(app)
        continueAfterFailure = false
        return app
    }
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func testEditReturn() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        shot("list")
        row.tap()
        let edit = app.buttons["journeyMenuEdit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        shot("card")
        edit.tap()
        let cancel = app.buttons["newTripCancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        shot("editor")
        cancel.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(edit.isHittable)
        shot("returned")
        app.buttons["journeyBackToList"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        XCTAssertTrue(row.isHittable)
    }

    func testEditSaveAndReturn() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.tap()
        let edit = app.buttons["journeyMenuEdit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let save = app.buttons["newTripSave"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let number = app.textFields["newTripNumber"].firstMatch
        XCTAssertTrue(EditorUITestSupport.reveal(number, in: app))
        number.tap()
        number.typeText("7")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 12))
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        XCTAssertTrue(edit.isHittable)
        shot("savedCard")
        edit.tap()
        let cancel = app.buttons["newTripCancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        app.buttons["journeyBackToList"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    func testPreviewAndRepeat() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.press(forDuration: 1.2)
        shot("preview")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.1)).tap()
        for _ in 0..<5 {
            row.tap()
            let close = app.buttons["journeyBackToList"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            close.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 4))
            XCTAssertTrue(row.isHittable)
        }
        shot("closed")
    }

    func testGroups() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.tap()
        let groups = app.buttons.matching(identifier: "rideGroups")
        XCTAssertTrue(groups.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(groups.count, 1)
        groups.firstMatch.tap()
        app.buttons["createJourneyGroup"].firstMatch.tap()
        let field = app.textFields["journeyGroupName"].firstMatch
        field.tap()
        field.typeText("Airport")
        shot("assignment")
        app.buttons["saveJourneyGroup"].firstMatch.tap()
        XCTAssertTrue(groups.firstMatch.waitForExistence(timeout: 6))
        groups.firstMatch.tap()
        let airport = app.buttons["Airport"].firstMatch
        XCTAssertTrue(airport.waitForExistence(timeout: 5))
        XCTAssertTrue(airport.isSelected)
        airport.tap()
        app.buttons["saveJourneyGroup"].firstMatch.tap()
        XCTAssertTrue(groups.firstMatch.waitForExistence(timeout: 6))
    }

    func testDebugPanel() {
        let app = launch(debug: true)
        let triggers = app.buttons["Triggers"].firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 15))
        shot("meters")
        triggers.tap()
        app.buttons["Test warning"].firstMatch.tap()
        app.buttons["Open trip"].firstMatch.tap()
        shot("triggers")
        app.buttons["Close trip"].firstMatch.tap()
        app.buttons["Modes"].firstMatch.tap()
        app.switches["Trip row bounds"].firstMatch.tap()
        shot("modes")
        app.buttons["Reset modes"].firstMatch.tap()
        app.buttons["Logs"].firstMatch.tap()
        shot("console")
        XCTAssertTrue(app.staticTexts["test warning"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["debugLevel"].firstMatch.tap()
        app.buttons["warning"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["test warning"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Close trip"].firstMatch.exists)
        shot("filtered")
        XCTAssertTrue(app.buttons["Export JSON"].firstMatch.exists)
        app.buttons["devToolsCollapse"].firstMatch.tap()
    }
}
#endif
