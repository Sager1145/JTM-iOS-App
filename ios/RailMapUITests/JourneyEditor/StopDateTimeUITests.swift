import XCTest

@MainActor
final class StopDateTimeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAddStationFromSavedEndpoints() {
        let app = XCUIApplication()
        let compact = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        EditorLaunchSupport.launchEditing(app, journey: [
            "id": "uitest_\(compact.prefix(12))",
            "date": "2026-01-01",
            "number": "Date share",
            "origin": "Tokyo",
            "destination": "Shinagawa",
            "region": "jp",
            "stops": [
                EditorLaunchSupport.stop("Tokyo", code: "003768", type: "origin"),
                EditorLaunchSupport.stop("Shinagawa", code: "004092", type: "destination"),
            ],
        ])

        let add = app.descendants(matching: .any)["rideEditorAddStation"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        #if targetEnvironment(macCatalyst)
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 10))
        add.click()
        #else
        XCTAssertTrue(EditorUITestSupport.reveal(add, in: app))
        EditorUITestSupport.tap(add, in: app)
        #endif
        #if targetEnvironment(macCatalyst)
        let field = app.textFields["panelSearchField"].firstMatch
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 10))
        field.click()
        #else
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        #endif
        field.typeText("Shimbashi")
        let station = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'newTripStation-' AND enabled == true AND (label CONTAINS[c] 'Shimbashi' OR label CONTAINS[c] 'Shinbashi' OR label CONTAINS '新橋')")).firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 20), app.debugDescription)
        #if targetEnvironment(macCatalyst)
        station.click()
        #else
        field.typeText("\n")
        station.tap()
        #endif
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        #if targetEnvironment(macCatalyst)
        add.click()
        #else
        add.tap()
        #endif
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH '2. ' AND label CONTAINS '→'")).firstMatch.waitForExistence(timeout: 8))
    }

    func testJourneyDateIsSharedAndNextDayStopTimeShowsItsCivilDate() {
        let app = XCUIApplication()
        let compact = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        EditorLaunchSupport.launchEditing(app, journey: [
            "id": "uitest_\(compact.prefix(12))",
            "date": "2026-01-01",
            "number": "Date share",
            "origin": "Tokyo",
            "destination": "Shinagawa",
            "region": "jp",
            "stops": [
                EditorLaunchSupport.stop("Tokyo", code: "003768", type: "origin"),
                EditorLaunchSupport.stop("Shinagawa", code: "004092", type: "destination"),
            ],
        ])

        XCTAssertTrue(app.buttons["newTripCancel"].waitForExistence(timeout: 30))
        _ = EditorUITestSupport.openTokyoStop(in: app, above: false)

        // Edit mode always shows the shared journey date. The new-journey
        // include-date switch is not on this screen.
        let date = app.textFields["rideEditorStopJourneyDate"]
        revealStopField(date, in: app)
        XCTAssertTrue(date.waitForExistence(timeout: 8), app.debugDescription)
        let previousDate = date.value as? String ?? ""
        XCTAssertEqual(previousDate, "2026-01-01")
        #if targetEnvironment(macCatalyst)
        date.click()
        date.typeKey("a", modifierFlags: .command)
        date.typeText("2026-10-12")
        #else
        date.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        date.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue,
                             count: previousDate.count) + "2026-10-12")
        #endif
        XCTAssertEqual(date.value as? String, "2026-10-12")

        date.typeText("\n")
        let departure = app.textFields["rideEditorStopDeparture"]
        revealStopField(departure, in: app)
        XCTAssertTrue(departure.waitForExistence(timeout: 8))
        #if targetEnvironment(macCatalyst)
        departure.click()
        #else
        departure.tap()
        #endif
        departure.typeText("25:10\n")
        XCTAssertTrue(app.descendants(matching: .any)["rideEditorStopDepartureDate"].exists,
                      "A stop time should offer an actual calendar date.")
        let civilTime = app.staticTexts["rideEditorStopDepartureCivil"]
        XCTAssertTrue(civilTime.waitForExistence(timeout: 8))
        XCTAssertTrue(civilTime.label.contains("2026-10-13 01:10"), civilTime.label)

        EditorUITestSupport.returnFromStop(named: "Tokyo", in: app)
        let firstSummary = app.buttons["rideEditorStop-0"]
        XCTAssertTrue(EditorUITestSupport.reveal(firstSummary, in: app), app.debugDescription)
        XCTAssertTrue(firstSummary.waitForExistence(timeout: 8))
        XCTAssertTrue(firstSummary.label.contains("2026-10-13 01:10"), firstSummary.label)
        let second = app.buttons["rideEditorStop-1"]
        // Returning from the origin can put the destination at the sheet edge.
        // Scroll the form gutter, away from the row's platform and edit buttons.
        XCTAssertTrue(EditorUITestSupport.reveal(second, in: app, unmountedRowIsAbove: false))
        #if targetEnvironment(macCatalyst)
        second.click()
        #else
        let form = app.collectionViews["newTripForm"].firstMatch
        if second.frame.maxY > app.frame.maxY - 120 {
            form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.70))
                .press(forDuration: 0.05, thenDragTo: form.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.03, dy: 0.42)))
        }
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let destinationName = second.staticTexts["Shinagawa"].firstMatch
        let target = destinationName.exists && destinationName.isHittable ? destinationName : second
        target.tap()
        #endif
        XCTAssertTrue(app.navigationBars["Shinagawa"].waitForExistence(timeout: 8), app.debugDescription)
        let sharedDate = app.textFields["rideEditorStopJourneyDate"]
        revealStopField(sharedDate, in: app)
        XCTAssertTrue(sharedDate.waitForExistence(timeout: 8))
        XCTAssertEqual(sharedDate.value as? String, "2026-10-12")
        let secondDeparture = app.textFields["rideEditorStopDeparture"]
        revealStopField(secondDeparture, in: app)
        XCTAssertTrue(secondDeparture.waitForExistence(timeout: 8))
        XCTAssertTrue(["", "H:MM"].contains(secondDeparture.value as? String ?? ""))
    }

    private func revealStopField(_ field: XCUIElement, in app: XCUIApplication) {
        // Keep gestures on the stop form, away from the underlying map on
        // iPad and the graphical date picker in the middle of the form.
        let form = app.collectionViews.matching(NSPredicate(format: "identifier != 'newTripForm'")).firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<12 {
            if field.exists && field.isHittable { return }
            let above = field.exists && field.frame.midY < form.frame.midY
            #if targetEnvironment(macCatalyst)
            form.scroll(byDeltaX: 0, deltaY: above ? 240 : -240)
            #else
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: above ? 0.30 : 0.72))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: above ? 0.72 : 0.30))
            start.press(forDuration: 0.05, thenDragTo: end)
            #endif
        }
        XCTAssertTrue(field.exists && field.isHittable, app.debugDescription)
    }
}
