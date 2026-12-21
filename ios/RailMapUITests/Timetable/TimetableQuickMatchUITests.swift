import XCTest

@MainActor
final class TimetableQuickMatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAutomaticLookupClearsResultsAfterDateAndServiceChanges() {
        let app = NewTripTimetableTestSupport.launch()
        // 北斗 1's published draft in the old test supplied these endpoints.
        // "函館" also matches the 函館市 tram operator, whose sections sort above 函館線.
        chooseStation("函館", code: "000455", field: "newTripOrigin",
                      lineID: "jp-北海道旅客鉄道-函館線", in: app)
        chooseStation("札幌", code: "000227", field: "newTripDestination",
                      lineID: "jp-北海道旅客鉄道-函館線", in: app)
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2026, in: app)
        // The rider supplies both clocks to enable lookup. The bundled
        // stops-only catalog matches by service, endpoints and operating day.
        NewTripTimetableTestSupport.setArrival(month: "September", day: 30, year: 2026, in: app)
        NewTripTimetableTestSupport.setTime(hour: 6, minute: 2, field: "newTripDeparture", in: app)
        NewTripTimetableTestSupport.setTime(hour: 9, minute: 47, field: "newTripArrival", in: app)
        // The service name and the quick match live in the Find train sheet.
        // Each opening of the sheet looks the train up again automatically.
        openFillDetails(in: app)
        replaceServiceName(with: "北斗", in: app)

        let matches = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "rideEditorTimetableMatch-"))
        assertHokutoOne(in: app)
        closeFillDetails(in: app)
        // Looking up the stops-only draft must leave the rider's clocks intact.
        for (identifier, clock) in [("newTripDepartureTime", "06:02"), ("newTripArrivalTime", "09:47")] {
            let field = app.textFields[identifier]
            NewTripTimetableTestSupport.reveal(field, in: app)
            XCTAssertEqual(field.value as? String, clock)
        }
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 1900, in: app)
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2026, in: app)
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 1900, in: app)
        // Keep a same-day trip while changing the service date; leaving arrival
        // in 2026 produces an unparseable 126-year clock, disabling lookup.
        NewTripTimetableTestSupport.setArrival(month: "January", day: 1, year: 1900, in: app)
        openFillDetails(in: app)
        showLookup(in: app)
        XCTAssertTrue(matches.firstMatch.waitForNonExistence(timeout: 15))
        let noMatch = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@", "No train matches both endpoint stations")).firstMatch
        XCTAssertTrue(noMatch.waitForExistence(timeout: 15), app.debugDescription)
        closeFillDetails(in: app)
        // Move departure first: a departure change carries the arrival along
        // by the same interval, so moving arrival to 2026 first would push it
        // 126 years past the trip and leave an unparseable clock.
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2026, in: app)
        NewTripTimetableTestSupport.setArrival(month: "September", day: 30, year: 2026, in: app)
        openFillDetails(in: app)
        assertHokutoOne(in: app)

        replaceServiceName(with: "No matching service", in: app)
        showLookup(in: app)
        XCTAssertTrue(noMatch.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(matches.firstMatch.exists)
        replaceServiceName(with: "北斗", in: app)
        assertHokutoOne(in: app)
    }

    private func chooseStation(
        _ name: String, code: String, field: String, lineID: String, in app: XCUIApplication
    ) {
        let button = app.buttons[field]
        NewTripTimetableTestSupport.reveal(button, in: app)
        XCTAssertTrue(button.isEnabled)
        button.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText(name)
        let station = app.buttons["newTripStation-\(lineID)-\(code)"]
        var swipes = 0
        while !station.waitForExistence(timeout: swipes == 0 ? 3 : 0.4), swipes < 20 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(station.exists, "No newTripStation-\(lineID)-\(code) for \(name). \(app.debugDescription)")
        station.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 8))
    }

    private func replaceServiceName(with value: String, in app: XCUIApplication) {
        let name = app.textFields["newTripLimitedExpressName"]
        NewTripTimetableTestSupport.reveal(name, in: app, list: fillForm(in: app), upward: true)
        #if targetEnvironment(macCatalyst)
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText(value + "\n")
        #else
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        let old = name.value as? String ?? ""
        let count = old == name.placeholderValue ? 0 : old.count
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + value + "\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
        #endif
        XCTAssertEqual(name.value as? String, value)
    }

    private func assertHokutoOne(in app: XCUIApplication) {
        showLookup(in: app)
        // Published train numbers sort as strings. 11D through 19D precede
        // 1D, whose row is initially unmounted in the lazy Find train form.
        let form = fillForm(in: app)
        let candidates = form.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "rideEditorTimetableMatch-jr-hokkaido.hokuto."))
        XCTAssertTrue(candidates.firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        let exact = form.buttons["rideEditorTimetableMatch-jr-hokkaido.hokuto.1.exact-2026-09-30"]
        NewTripTimetableTestSupport.reveal(exact, in: app, list: form)
        XCTAssertTrue(exact.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        XCTAssertTrue(exact.label.contains("北斗 1"), exact.label)
    }

    private func showLookup(in app: XCUIApplication) {
        NewTripTimetableTestSupport.reveal(app.buttons["rideEditorTimetableMatch"], in: app, list: fillForm(in: app))
    }

    private func fillForm(in app: XCUIApplication) -> XCUIElement {
        app.collectionViews["newTripFillDetailsForm"]
    }

    /// The Find train button is the first row of the editor form.
    private func openFillDetails(in app: XCUIApplication) {
        let fill = app.buttons["newTripFillDetails"]
        NewTripTimetableTestSupport.reveal(fill, in: app, upward: true)
        fill.tap()
        XCTAssertTrue(app.buttons["newTripFillDetailsDone"].waitForExistence(timeout: 8), app.debugDescription)
    }

    private func closeFillDetails(in app: XCUIApplication) {
        let done = app.buttons["newTripFillDetailsDone"]
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 8))
    }
}
