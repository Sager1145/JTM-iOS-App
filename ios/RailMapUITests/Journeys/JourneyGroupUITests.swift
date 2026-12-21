import RailPresentation
import XCTest

@MainActor
final class JourneyGroupUITests: XCTestCase {
    func testGroupTripExpandsFromItsOwnDatedRowAndReturns() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = "journey_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let journey: [String: Any] = [
            "id": id, "date": "2026-10-12", "number": "Group trip",
            "origin": "Tokyo", "destination": "Shinagawa", "region": "jp",
            "journey_group": ["id": "autumn", "name": "Autumn"],
            "stops": [
                EditorLaunchSupport.stop("Tokyo", code: "003768", type: "origin", departure: "09:00"),
                EditorLaunchSupport.stop("Shinagawa", code: "004092", type: "destination", arrival: "09:20"),
            ]
        ]
        let store: [String: Any] = ["schema_version": "1.3", "trains": [journey]]
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.storeBase64] = try JSONSerialization.data(withJSONObject: store).base64EncodedString()
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = "expanded"
        app.launchArguments = ["-probeTripSource", "-interface-language", "en"]
        UITestLaunchSupport.launch(app)
        func press(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 25), app.debugDescription)
            #if targetEnvironment(macCatalyst)
            button.click()
            #else
            button.tap()
            #endif
        }
        #if targetEnvironment(macCatalyst)
        press("journeyGroupsButton")
        #else
        let groups = app.buttons["journeyGroupsButton"].firstMatch
        XCTAssertTrue(groups.waitForExistence(timeout: 25))
        groups.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        #endif
        press("groupOpen-autumn")
        let row = app.buttons["groupTrip-" + id].firstMatch
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 12), app.debugDescription)
        let original = row.frame
        for _ in 0..<2 {
            XCTAssertTrue(row.label.contains("2026-10-12"), row.label)
            press("groupTrip-" + id)
            let close = app.buttons["journeyBackToList"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 12))
            XCTAssertEqual(close.value as? String, "source=card date=true")
            press("journeyBackToList")
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 12))
            XCTAssertEqual(row.frame.midY, original.midY, accuracy: 1)
            XCTAssertTrue(row.label.contains("2026-10-12"), row.label)
        }
    }

    func testDraftGroupNameRemainsEditableWhenReselectedAndAfterConfirmation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let compact = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        EditorLaunchSupport.launchEditing(app, journey: [
            "id": "uitest_\(compact.prefix(12))",
            "date": "2026-10-12",
            "number": "Group draft",
            "origin": "Tokyo",
            "destination": "Shinagawa",
            "region": "jp",
            "stops": [
                EditorLaunchSupport.stop("Tokyo", code: "003768", type: "origin", departure: "09:00"),
                EditorLaunchSupport.stop("Shinagawa", code: "004092", type: "destination", arrival: "09:20"),
            ],
        ])
        let more = app.buttons["newTripMoreDetails"]
        XCTAssertTrue(EditorUITestSupport.reveal(more, in: app, maxDrags: 18, unmountedRowIsAbove: false))
        more.tap()
        let create = app.buttons["createJourneyGroup"]
        XCTAssertTrue(EditorUITestSupport.reveal(create, in: app), app.debugDescription)
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let name = app.textFields["journeyGroupName"]
        XCTAssertTrue(EditorUITestSupport.reveal(name, in: app))
        // Changing the toolbar from prominent to plain can briefly publish
        // both buttons. Wait until the current Save control is disabled.
        let save = app.buttons["newTripSave"].firstMatch
        let disabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 5), .completed,
                       "Creating the empty group must select its unfinished draft.")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Rail holiday\n")
        let choice = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'journeyGroupPicker-' AND label == 'Rail holiday'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5),
                      "Reselecting the new draft group must keep its name editable.")
        XCTAssertEqual(name.value as? String, "Rail holiday")
        // Edit mode has no confirmation step. A stop round-trip is the draft
        // leaving the form and coming back.
        let station = EditorUITestSupport.openTokyoStop(in: app, above: true)
        XCTAssertEqual(station.value as? String, "Tokyo")
        EditorUITestSupport.returnFromStop(named: "Tokyo", in: app)
        XCTAssertTrue(EditorUITestSupport.reveal(name, in: app, maxDrags: 18, unmountedRowIsAbove: false),
                      app.debugDescription)
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Rail holiday")
        // Put the insertion point after the final character before replacing it.
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        name.typeText(XCUIKeyboardKey.delete.rawValue + "s\n")
        XCTAssertEqual(name.value as? String, "Rail holidas")
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 8), .completed)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
    }

    func testExistingJourneyGroupPersistsAndCanBeSelectedInStatistics() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "search"
        app.uiTestLaunch[.stage] = "expanded"
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.query] = "haruka"
        UITestLaunchSupport.launch(app)

        let row = app.descendants(matching: .any)["journeyRow-journey_A9554752F257CDA52831A6C0EED248AF"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        row.press(forDuration: 1)
        app.buttons["Journey group"].tap()
        let create = app.buttons["createJourneyGroup"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let field = app.textFields["journeyGroupName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let name = "Trip" + String(UUID().uuidString.prefix(8))
        field.typeText(name + "Extra\n")
        XCTAssertEqual(field.value as? String, name, "Names must stop at 12 characters.")
        let save = app.buttons["saveJourneyGroup"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))

        app.terminate()
        app.uiTestLaunch[.sample] = ""
        app.uiTestLaunch[.query] = ""
        app.uiTestLaunch[.tab] = "stats"
        UITestLaunchSupport.launch(app)
        let calendar = app.buttons["statisticsFilterButton"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 60))
        calendar.tap()
        // Pass 3: the period picker is the Period item of the Stats filter.
        let periodItem = app.buttons.matching(NSPredicate(format: "identifier == 'statisticsPeriodItem' OR label BEGINSWITH 'Period'")).firstMatch
        XCTAssertTrue(periodItem.waitForExistence(timeout: 5), app.debugDescription)
        periodItem.tap()
        let byGroup = app.descendants(matching: .any)["statisticsClassification"].firstMatch.buttons.element(boundBy: 1)
        XCTAssertTrue(byGroup.waitForExistence(timeout: 10))
        byGroup.tap()
        let filter = app.descendants(matching: .any)["statisticsJourneyGroupFilter"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        let choice = filter.buttons[name]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "The saved group must survive relaunch.")
        choice.tap()
        app.buttons["statisticsScopeClose"].tap()
        let scope = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "（" + name)).firstMatch
        XCTAssertTrue(scope.waitForExistence(timeout: 120), "The record ticket must name the selected group.")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "JourneyGroup-12-character-ticket"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

}
