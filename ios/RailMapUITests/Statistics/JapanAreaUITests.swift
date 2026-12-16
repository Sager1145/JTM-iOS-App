import RailPresentation
import XCTest

/// Check the app's published count, not just the title of the menu.
@MainActor
final class JapanAreaUITests: XCTestCase {
    func testColdStartAndRegionalMenuChanges() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "stats"
        app.uiTestLaunch[.stage] = "expanded"
        app.uiTestLaunch[.sample] = "new-year-grand-loop"
        app.uiTestLaunch[.statsArea] = "kanto"
        UITestLaunchSupport.launch(app)
        let status = app.descendants(matching: .any)["statisticsDebug"].firstMatch
        let filter = app.descendants(matching: .any)["statisticsFilterButton"].firstMatch
        func check(_ scope: String, count: String) {
            let pattern = "journeys=\(count);km=[0-9]+[.][0-9]+;scope=\(scope)"
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value MATCHES %@", pattern), object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 30), .completed, "\(String(describing: status.value))")
            XCTAssertEqual(app.state, .runningForeground)
        }
        func choose(_ titles: [String]) {
            filter.tap()
            for title in titles {
                let option = app.buttons[title].firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 6), title)
                option.tap()
            }
        }
        check("Kanto", count: "[1-9][0-9]*")
        choose(["Japan", "Japan (all)"])
        check("Japan", count: "39")
        let year = app.buttons["statisticsYear-2025"]
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        year.tap()
        check("Japan", count: "22")
        choose(["Japan", "Honshu", "Kanto"])
        check("Kanto", count: "[1-9][0-9]*")
        app.buttons["statisticsYear-allTime"].tap()
        choose(["All regions"])
        check("All regions", count: "39")
    }
}
