import RailPresentation
import XCTest

/// Route entry for a saved journey happens on the one editor's map: the
/// saved route is shown as is, and picking another station replans it.
@MainActor
final class RailwayRouteEntryUITests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        UITestLaunchSupport.orientDevice(.portrait)
    }

    func testSavedJourneyOpensWithItsRouteAndSavesWithoutReplanning() {
        let app = launchSeededEditor()
        let savedRoute = app.descendants(matching: .any)["newTripSavedRoute"].firstMatch
        XCTAssertTrue(app.buttons["newTripCancel"].waitForExistence(timeout: 30))
        XCTAssertTrue(EditorUITestSupport.reveal(savedRoute, in: app, unmountedRowIsAbove: false),
                      "A saved journey must open with its saved route. \(app.debugDescription)")
        XCTAssertFalse(app.buttons["newTripCorridor-0"].exists,
                       "An untouched saved route must not be replanned.")
        let origin = app.buttons["newTripOrigin"]
        // The stations are above the saved route.
        XCTAssertTrue(EditorUITestSupport.reveal(origin, in: app, unmountedRowIsAbove: true))
        let found = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "品川"), object: origin)
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 20), .completed,
                       "The saved origin must be found in the catalog. \(origin.label)")
        let firstStop = app.descendants(matching: .any)["rideEditorStop-0"].firstMatch
        XCTAssertTrue(EditorUITestSupport.reveal(firstStop, in: app, unmountedRowIsAbove: false),
                      "The saved stops must stay editable.")
        let save = app.buttons["newTripSave"]
        XCTAssertTrue(waitForEnabled(save, timeout: 20),
                      "An unchanged saved journey must be savable as it is.")
        // Nothing changed, so leaving does not ask.
        app.buttons["newTripCancel"].tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
    }

    func testChangingTheDestinationReplansOnTheMapAndCancelKeepsTheSavedJourney() {
        let app = launchSeededEditor()
        XCTAssertTrue(app.buttons["newTripCancel"].waitForExistence(timeout: 30))
        XCTAssertTrue(EditorUITestSupport.reveal(
            app.descendants(matching: .any)["newTripSavedRoute"].firstMatch, in: app, unmountedRowIsAbove: false))
        let destination = app.buttons["newTripDestination"]
        XCTAssertTrue(EditorUITestSupport.reveal(destination, in: app, unmountedRowIsAbove: true))
        XCTAssertTrue(waitForEnabled(destination, timeout: 20))
        let previousDestination = destination.label
        EditorUITestSupport.tap(destination, in: app)
        #if targetEnvironment(macCatalyst)
        let search = app.textFields["panelSearchField"].firstMatch
        #else
        let search = app.searchFields.firstMatch
        #endif
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        search.typeText("目黒")
        let row = app.buttons["newTripStation-jp-東日本旅客鉄道-山手線-004072"]
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'newTripStation-'"))
            .firstMatch.waitForExistence(timeout: 20), "目黒 must list station rows.")
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 3 : 0.5), swipes < 40 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            swipes += 1
        }
        XCTAssertTrue(row.exists, app.debugDescription)
        #if targetEnvironment(macCatalyst)
        row.click()
        #else
        if app.keyboards.firstMatch.exists {
            search.typeText("\n")
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 2)
        }
        row.tap()
        #endif
        XCTAssertTrue(search.waitForNonExistence(timeout: 8))
        XCTAssertTrue(EditorUITestSupport.reveal(destination, in: app, unmountedRowIsAbove: true))
        XCTAssertNotEqual(destination.label, previousDestination)
        XCTAssertTrue(destination.label.contains("目黒") || destination.label.contains("Meguro"), destination.label)
        XCTAssertFalse(app.descendants(matching: .any)["newTripSavedRoute"].firstMatch.exists,
                       "A new destination replaces the saved route.")
        // A replan shows a candidate, or says why there is none.
        let corridor = app.buttons["newTripCorridor-0"]
        let routeError = app.descendants(matching: .any)["newTripRouteError"].firstMatch
        XCTAssertTrue(corridor.waitForExistence(timeout: 30) || routeError.exists
                      || EditorUITestSupport.reveal(corridor, in: app, unmountedRowIsAbove: false),
                      "A new destination must replan the route. \(app.debugDescription)")
        let cancel = app.buttons["newTripCancel"]
        cancel.tap()
        let discard = app.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "A replanned route is an unsaved change.")
        discard.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
        // The editor uses the shared Metal map. After dismissal the original
        // route must be back in the host, without the temporary draft.
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            status.label.contains(";targetRideReady:1;") && status.label.contains(";tripsSettled:1;")
        }, object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 30), .completed, status.label)
    }

    private func launchSeededEditor() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        let journeyID = "ui-tokyo-shinagawa-\(UUID().uuidString.prefix(8))"
        let journey: [String: Any] = [
            "id": journeyID,
            "date": "2026-10-12",
            "number": "Route entry",
            "origin": "品川",
            "destination": "大崎",
            "region": "jp",
            "visible": true,
            "stops": [
                // Conventional-line codes, so 大崎 on the 山手線 connects.
                EditorLaunchSupport.stop("品川", code: "004095", type: "origin", departure: "09:00"),
                EditorLaunchSupport.stop("大崎", code: "004135", type: "destination", arrival: "09:03"),
            ],
        ]
        EditorLaunchSupport.launchEditing(app, journey: journey, environment: [
            UITestLaunchConfiguration.Key.readyRide.rawValue: journeyID,
            UITestLaunchConfiguration.Key.stage.rawValue: "medium",
        ])
        return app
    }

    private func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true"), object: element)
        return XCTWaiter.wait(for: [enabled], timeout: timeout) == .completed
    }
}
