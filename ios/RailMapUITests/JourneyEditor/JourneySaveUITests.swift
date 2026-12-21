import RailPresentation
import XCTest

@MainActor
final class JourneySaveUITests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        await MainActor.run {
            UITestLaunchSupport.orientDevice(.portrait)
        }
    }

    func testSavedJourneyIsStillPresentAfterRelaunch() {
        let number = "Persist \(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app, environment: [UITestLaunchConfiguration.Key.tab.rawValue: "upcoming"])
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        let numberField = app.textFields["newTripNumber"]
        XCTAssertTrue(showNumber(numberField, in: app))
        typeNumber(number, into: numberField, in: app)

        let save = app.buttons["newTripSave"]
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(waitForEnabled(save, timeout: 20),
                      "Save must enable once the route is planned.")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 20))

        app.tabBars.firstMatch.buttons.element(boundBy: 0).tap() // Upcoming tab hosts search
        let savedSearch = app.textFields["journeySearchField"]
        XCTAssertTrue(savedSearch.waitForExistence(timeout: 8))
        savedSearch.tap()
        savedSearch.typeText(number)
        let inserted = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", number)).firstMatch
        XCTAssertTrue(inserted.waitForExistence(timeout: 15),
                      "Saving must return to a list containing the inserted journey.")

        // The store write is asynchronous. Waiting here tests the same
        // completion window a reader naturally spends looking at the saved
        // journey before closing the app, then the relaunch proves disk state.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        app.uiTestLaunch[.sheet] = ""
        app.uiTestLaunch[.tab] = "upcoming"
        app.uiTestLaunch[.query] = number
        UITestLaunchSupport.launch(app)

        let savedRow = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", number)).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 30),
                      "A completed save must survive process termination and reload.")
        savedRow.press(forDuration: 1)
        let information = app.buttons["Journey information"]
        XCTAssertTrue(information.waitForExistence(timeout: 5))
        information.tap()
        XCTAssertTrue(app.buttons["journeyMenuEdit"].waitForExistence(timeout: 8))
        guard let detailScroll = app.scrollViews.allElementsBoundByIndex.first(where: {
            $0.descendants(matching: .any)["rideDetailStops"].exists
        }) else {
            XCTFail("The opened journey must contain its native detail scroll view.")
            return
        }
        XCTAssertTrue(detailScroll.waitForExistence(timeout: 5))
        // The typed number already matched the relaunched row above (it sits in
        // the detail header, outside this scroll view). NewTripView stores the
        // catalog's station names, so the stops keep their Japanese names.
        for value in ["品川", "大崎"] {
            let persistedValue = detailScroll.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", value)).firstMatch
            for _ in 0..<6 where !persistedValue.exists { detailScroll.swipeUp() }
            XCTAssertTrue(persistedValue.waitForExistence(timeout: 5),
                          "The saved detail must retain \(value) after relaunch. \(detailScroll.debugDescription)")
        }
    }

    func testNewJourneyGroupNameCanBeEditedAfterReturningFromConfirmation() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchEditing(app, journey: seededJourney(number: "Group test"))
        // The group is one of the details, collapsed until asked for.
        let more = app.buttons["newTripMoreDetails"]
        XCTAssertTrue(EditorUITestSupport.reveal(more, in: app, maxDrags: 16, unmountedRowIsAbove: false), app.debugDescription)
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
        XCTAssertEqual(name.value as? String, "Rail holiday")

        // Edit mode has no confirmation step. Leaving for a stop and coming
        // back is the same draft the confirmation screen used to round-trip.
        let station = EditorUITestSupport.openTokyoStop(in: app, above: true)
        XCTAssertEqual(station.value as? String, "Tokyo")
        EditorUITestSupport.returnFromStop(named: "Tokyo", in: app)
        XCTAssertTrue(EditorUITestSupport.reveal(name, in: app, maxDrags: 18, unmountedRowIsAbove: false),
                      app.debugDescription)
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Rail holiday")
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        name.typeText(XCUIKeyboardKey.delete.rawValue + "s\n")
        XCTAssertEqual(name.value as? String, "Rail holidas")
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 8), .completed)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
    }

    func testDirtyCancelCanKeepEditingThenDiscardDraft() {
        let unsavedName = "Unsaved \(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        EditorLaunchSupport.launchEditing(app, journey: seededJourney(number: "Dirty cancel"))

        let origin = app.buttons["rideEditorStop-0"].firstMatch
        XCTAssertTrue(app.buttons["newTripCancel"].waitForExistence(timeout: 30))
        let name = EditorUITestSupport.openTokyoStop(in: app, above: false)
        replaceText(in: name, with: unsavedName, app: app)
        XCTAssertEqual(name.value as? String, unsavedName, app.debugDescription)
        EditorUITestSupport.returnFromStop(named: unsavedName, in: app)

        let cancel = app.buttons["newTripCancel"]
        cancel.tap()
        let discard = app.buttons["newTripDiscard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        let keep = app.buttons["Keep editing"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 5))
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(EditorUITestSupport.reveal(origin, in: app, unmountedRowIsAbove: false))
        XCTAssertTrue(origin.label.contains(unsavedName),
                      "Keeping the editor open must preserve the local draft.")

        cancel.tap()
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8),
                      "Discarding must close the editor without committing the draft.")
        app.terminate()
        app.uiTestLaunch[.sheet] = ""
        app.uiTestLaunch[.tab] = "upcoming"
        app.uiTestLaunch[.query] = unsavedName
        UITestLaunchSupport.launch(app)
        let search = app.textFields["journeySearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        XCTAssertEqual(search.value as? String, unsavedName,
                       "The relaunch must finish applying the discard-proof query.")
        let completedEmptyState = app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["No matching journeys", "No journeys yet"])).firstMatch
        XCTAssertTrue(completedEmptyState.waitForExistence(timeout: 30),
                      "The loaded library must finish searching before absence is meaningful.")
        let discardedRow = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", unsavedName)).firstMatch
        XCTAssertFalse(discardedRow.waitForExistence(timeout: 8),
                       "A discarded draft must not appear after process relaunch.")
    }

    private func seededJourney(number: String) -> [String: Any] {
        let compact = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        return [
            "id": "uitest_\(compact.prefix(12))",
            "date": "2026-10-12",
            "number": number,
            "origin": "Tokyo",
            "destination": "Shinagawa",
            "region": "jp",
            "stops": [
                EditorLaunchSupport.stop("Tokyo", code: "003768", type: "origin", departure: "09:00"),
                EditorLaunchSupport.stop("Shinagawa", code: "004092", type: "destination", arrival: "09:20"),
            ],
        ]
    }

    private func pickStation(
        field: String, query: String, code: String, lineID: String, in app: XCUIApplication
    ) {
        let button = app.buttons[field]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        XCTAssertTrue(waitForEnabled(button, timeout: 20))
        let previousLabel = button.label
        #if targetEnvironment(macCatalyst)
        button.click()
        let search = app.textFields["panelSearchField"].firstMatch
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 20))
        search.click()
        #else
        button.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        #endif
        search.typeText(query)
        let row = app.buttons["newTripStation-\(lineID)-\(code)"]
        // Name search lists one row per line. A shared name can still sit below
        // earlier sections, so scroll the lazy list until that line's row exists.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'newTripStation-'"))
            .firstMatch.waitForExistence(timeout: 20), "\(query) must list station rows.")
        // Same scrolling as NewTripUITests: short drags through the lazy list,
        // since a station deep in a long result list mounts only on screen.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 3 : 0.5), swipes < 40 {
            let results = app.collectionViews.containing(
                NSPredicate(format: "identifier BEGINSWITH 'newTripStation-'")).firstMatch
            XCTAssertTrue(results.exists, app.debugDescription)
            #if targetEnvironment(macCatalyst)
            results.scroll(byDeltaX: 0, deltaY: -240)
            #else
            results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05,
                       thenDragTo: results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            #endif
            swipes += 1
        }
        XCTAssertTrue(row.exists, "No newTripStation-\(lineID)-\(code) for \(query). \(app.debugDescription)")
        #if targetEnvironment(macCatalyst)
        row.click()
        #else
        dismissSearchKeyboard(in: app)
        row.tap()
        if search.exists {
            dismissSearchKeyboard(in: app)
            if row.waitForExistence(timeout: 2) { row.tap() }
        }
        #endif
        XCTAssertTrue(
            search.waitForNonExistence(timeout: 5),
            "Choosing \(query) must close station search.")
        let chosen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label != %@", previousLabel),
            object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 8), .completed, button.label)
    }

    /// Resign the station-search keyboard without leaving the sheet up.
    private func dismissSearchKeyboard(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        for label in ["Search", "検索"] {
            let key = keyboard.buttons[label]
            if key.exists, key.isHittable {
                key.tap()
                break
            }
        }
        _ = keyboard.waitForNonExistence(timeout: 2)
    }

    private func replaceText(in field: XCUIElement, with replacement: String, app: XCUIApplication) {
        #if targetEnvironment(macCatalyst)
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(replacement)
        #else
        let current = field.value as? String ?? ""
        field.tap()
        if !current.isEmpty && current != field.placeholderValue {
            field.press(forDuration: 1.1)
            let selectAll = app.buttons["Select All"].firstMatch
            let selectAllMenuItem = app.menuItems["Select All"].firstMatch
            if selectAll.waitForExistence(timeout: 3) {
                selectAll.tap()
            } else {
                XCTAssertTrue(selectAllMenuItem.waitForExistence(timeout: 2))
                selectAllMenuItem.tap()
            }
            field.typeText(XCUIKeyboardKey.delete.rawValue + replacement)
        } else if !replacement.isEmpty {
            field.typeText(replacement)
        }
        #endif
    }

    @discardableResult
    private func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true"), object: element)
        return XCTWaiter.wait(for: [enabled], timeout: timeout) == .completed
    }

    /// Used only by the relaunch test. Form text fields report a frame but
    /// `isHittable` stays false, and `tap()` never takes keyboard focus.
    private func showNumber(_ field: XCUIElement, in app: XCUIApplication) -> Bool {
        guard app.collectionViews.firstMatch.waitForExistence(timeout: 8) else { return false }
        for _ in 0..<8 {
            if field.exists, frameInBand(field, in: app) { return true }
            let up = field.exists && field.frame.midY < app.frame.midY
            nudgeForm(in: app, up: up)
        }
        return field.exists && frameInBand(field, in: app)
    }

    private func nudgeForm(in app: XCUIApplication, up: Bool, span: CGFloat = 0.40) {
        let form = app.collectionViews["newTripForm"].firstMatch
        guard form.exists, form.frame.height > 80 else { return }
        #if targetEnvironment(macCatalyst)
        form.scroll(byDeltaX: 0, deltaY: up ? 240 : -240)
        #else
        let save = app.buttons["newTripNext"]
        if app.frame.width < 600, save.exists, save.frame.minY > 180 {
            let handle = app.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5, dy: max(0.1, (save.frame.midY - 8) / app.frame.height)))
            handle.press(forDuration: 0.05,
                         thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        }
        let travel = min(0.40, max(0.12, span))
        let startY: CGFloat = up ? 0.42 : 0.78
        let endY: CGFloat = up ? 0.42 + travel : 0.78 - travel
        let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
        #endif
    }

    private func frameInBand(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = element.frame
        guard frame.width > 1, frame.height > 1 else { return false }
        return app.frame.insetBy(dx: 0, dy: 120).contains(frame)
    }

    private func typeNumber(_ value: String, into field: XCUIElement, in app: XCUIApplication) {
        closeStationSearch(in: app)
        var focused = false
        for step in 0..<10 {
            if field.exists, field.isHittable, clearOfKeyboard(field, in: app) {
                field.tap()
                let ready = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
                if XCTWaiter.wait(for: [ready], timeout: 2) == .completed {
                    focused = true
                    break
                }
            } else if field.exists {
                // At its resting y≈560 the field has a frame but is not hittable.
                // The same field accepts a tap near y≈330. Move it up into that band.
                let keyboard = app.keyboards.firstMatch
                let ceiling: CGFloat = keyboard.exists ? keyboard.frame.minY - 40 : 430
                if field.frame.midY > ceiling {
                    nudgeForm(in: app, up: false, span: 0.28)
                } else if field.frame.midY < 200 {
                    nudgeForm(in: app, up: true, span: 0.18)
                } else {
                    nudgeForm(in: app, up: false, span: 0.12)
                }
            } else {
                nudgeForm(in: app, up: step < 5)
            }
        }
        XCTAssertTrue(focused, "The train number field must take keyboard focus. "
            + "frame=\(field.frame) hittable=\(field.isHittable) "
            + "keyboard=\(app.keyboards.firstMatch.exists)")
        field.typeText(value + "\n")
    }

    /// The station sheet is already closed. A leftover keyboard still covers the form.
    private func closeStationSearch(in app: XCUIApplication) {
        guard !app.searchFields.firstMatch.exists else { return }
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        for label in ["Return", "Done", "Search", "検索"] {
            let key = keyboard.buttons[label]
            if key.exists, key.isHittable {
                key.tap()
                break
            }
        }
        _ = keyboard.waitForNonExistence(timeout: 2)
    }

    private func clearOfKeyboard(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = element.frame
        guard frame.width > 1, frame.height > 1 else { return false }
        var band = app.frame.insetBy(dx: 8, dy: 0)
        band.origin.y = 140
        let keyboard = app.keyboards.firstMatch
        let limit = keyboard.exists ? keyboard.frame.minY - 12 : app.frame.maxY - 40
        band.size.height = limit - band.origin.y
        guard band.height > 40 else { return false }
        return band.contains(frame)
    }
}

extension EditorUITestSupport {
    /// Both seeded editing cases open the same first stop. EditorField
    /// combines its caption and input into a single accessible text field.
    static func openTokyoStop(in app: XCUIApplication, above: Bool) -> XCUIElement {
        let origin = app.buttons["rideEditorStop-0"].firstMatch
        XCTAssertTrue(reveal(origin, in: app, maxDrags: 18, unmountedRowIsAbove: above))
        XCTAssertTrue(origin.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        XCTAssertTrue(origin.label.contains("Tokyo"), origin.label)
        // Tap the station name when exposed, including on wider iPad rows.
        let title = origin.staticTexts["Tokyo"].firstMatch
        let target = title.exists && title.isHittable ? title : origin
        #if targetEnvironment(macCatalyst)
        target.click()
        #else
        target.tap()
        #endif
        XCTAssertTrue(app.navigationBars["Tokyo"].waitForExistence(timeout: 8), app.debugDescription)
        let name = app.textFields["rideEditorStopName"].firstMatch
        if name.waitForExistence(timeout: 2) { return name }
        // Some hosts retain the caption group as a separate container.
        let nested = app.otherElements["rideEditorStopName"].textFields.firstMatch
        XCTAssertTrue(nested.waitForExistence(timeout: 5), app.debugDescription)
        return nested
    }

    static func returnFromStop(named title: String, in app: XCUIApplication) {
        let navigation = app.navigationBars[title]
        XCTAssertTrue(navigation.waitForExistence(timeout: 8), app.debugDescription)
        let back = navigation.buttons.firstMatch
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
        #if targetEnvironment(macCatalyst)
        back.click()
        #else
        back.tap()
        #endif
        XCTAssertTrue(navigation.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.collectionViews["newTripForm"].waitForExistence(timeout: 8))
    }
}
