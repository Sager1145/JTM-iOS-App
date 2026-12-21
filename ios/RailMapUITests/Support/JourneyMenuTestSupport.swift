import XCTest

@MainActor
enum JourneyMenuTestSupport {
    /// Both the embedded Advanced disclosure and this native menu command
    /// are titled "Journey information". A tap on the disclosure (behind
    /// the menu) can dismiss the menu without navigating into details.
    static func openDetails(in app: XCUIApplication) {
        let more = app.buttons["journeyMoreActions"].firstMatch
        XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 15))
        #if targetEnvironment(macCatalyst)
        more.click()
        #else
        more.tap()
        #endif

        let selector = NSPredicate(
            format: "identifier == %@ OR (label == %@ AND identifier != %@)",
            "journeySecondary-inspectDetails", "Journey information", "rideDetailAdvancedToggle")
        #if targetEnvironment(macCatalyst)
        let command = app.menuItems.matching(selector).firstMatch
        if command.waitForExistence(timeout: 3) {
            XCTAssertTrue(command.isHittable)
            command.click()
        } else {
            let button = app.buttons.matching(selector).firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 8))
            button.click()
        }
        #else
        let command = app.buttons.matching(selector).firstMatch
        XCTAssertTrue(command.wait(for: \.isHittable, toEqual: true, timeout: 8))
        command.tap()
        #endif
        XCTAssertTrue(app.buttons["rideDetailClose"].firstMatch.waitForExistence(timeout: 10))
    }
}
