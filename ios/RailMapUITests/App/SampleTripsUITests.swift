import RailPresentation
import XCTest

/// The Sample trips page in the Data Library (audit B5): a tap asks before it
/// adds anything, "Replace all trips" is a visible row, and "Remove sample
/// trips" is offered. Runs on an isolated store.
@MainActor
final class SampleTripsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func dismissConfirmation(_ id: String, in app: XCUIApplication) {
        let cancel = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", id, "Cancel")).firstMatch
        if cancel.waitForExistence(timeout: 3), cancel.isHittable {
            cancel.tap()
        } else {
            // A popover can omit the cancel row. Tap outside its action list.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.08)).tap()
        }
    }

    func testTappingASampleAsksBeforeAdding() {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        UITestLaunchSupport.launch(app)

        let menu = app.descendants(matching: .any)["utilityMenuButton"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        let data = app.buttons["utilityDataButton"]
        XCTAssertTrue(data.waitForExistence(timeout: 8))
        data.tap()

        let link = app.descendants(matching: .any)["dataSampleTripsLink"].firstMatch
        for _ in 0..<8 where !(link.exists && link.isHittable) { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()

        let sample = app.buttons["sampleTrips-train-store"]
        XCTAssertTrue(sample.waitForExistence(timeout: 8))
        let sampleName = sample.label
        sample.tap()
        let add = app.buttons["sampleAddConfirm"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "A sample asks before it adds trips.")

        dismissConfirmation("sampleAddCancel", in: app)
        XCTAssertTrue(add.waitForNonExistence(timeout: 5), "Cancel adds nothing.")

        let replaceMenu = app.descendants(matching: .any)["sampleReplaceAllMenu"].firstMatch
        XCTAssertTrue(replaceMenu.exists, "Replace all trips is a visible row.")
        if !replaceMenu.isHittable { sample.swipeUp() }
        XCTAssertTrue(replaceMenu.isHittable)
        replaceMenu.tap()
        // UIKit may discard the action identifier when bridging a SwiftUI
        // menu. Exclude the original sample row with the same localized title.
        let pick = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR (label == %@ AND identifier != %@)",
            "sampleReplacePick-train-store", sampleName, "sampleTrips-train-store")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 8))
        pick.tap()
        XCTAssertTrue(app.buttons["sampleReplaceConfirm"].firstMatch.waitForExistence(timeout: 8),
                      "Choosing a sample from the menu asks before replacing everything.")
        dismissConfirmation("sampleReplaceCancel", in: app)
        XCTAssertTrue(app.buttons["sampleReplaceConfirm"].firstMatch.waitForNonExistence(timeout: 5))
        for _ in 0..<4 where !app.buttons["sampleRemoveButton"].exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["sampleRemoveButton"].exists, "Remove sample trips is offered.")
        XCTAssertFalse(app.buttons["sampleRemoveButton"].isEnabled, "Neither cancellation should import trips.")
    }
}
