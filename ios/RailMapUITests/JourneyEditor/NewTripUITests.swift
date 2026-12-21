import RailPresentation
import XCTest

@MainActor
final class NewTripUITests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        UITestLaunchSupport.orientDevice(.portrait)
    }

    func testQuickFillAndProgressControlsKeepSeparateTouchTargets() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        let controls = ["newTripStep-0", "newTripStep-1", "newTripStep-2",
                        "newTripScanTicket", "newTripFillDetails"]
        var frames: [CGRect] = []
        for id in controls {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 12), id)
            let frame = button.frame
            XCTAssertGreaterThanOrEqual(frame.width, 44, id)
            XCTAssertGreaterThanOrEqual(frame.height, 44, id)
            XCTAssertTrue(frames.allSatisfy { $0.intersection(frame).isEmpty }, id)
            frames.append(frame)
        }
        XCTAssertTrue(app.buttons["newTripStep-0"].isSelected)
        XCTAssertFalse(app.buttons["newTripStep-2"].isEnabled)
    }

    func testFujisanCorridorAndUnprovenSavedProposalStaysPending() {
        let app = NewTripTimetableTestSupport.launch()
        defer { app.terminate() }
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2024, in: app)
        pickStation(field: "newTripOrigin", query: "新宿", code: "003700",
                    lineID: "jp-小田急電鉄-小田原線", in: app)
        pickStation(field: "newTripDestination", query: "御殿場", code: "005115",
                    lineID: "jp-東海旅客鉄道-御殿場線", allNetworks: true, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        openRoutes(in: app)
        let historicalSavable = waitUntilSavable(app)
        let historicalState = XCTAttachment(string: app.debugDescription)
        historicalState.name = "fujisan-2024-native-state"
        historicalState.lifetime = .keepAlways
        add(historicalState)
        // Keep this assertion red if historical availability fails, while still
        // collecting the independent unproven-save evidence below.
        continueAfterFailure = true
        XCTAssertTrue(historicalSavable, routeState(app) + "\n" + app.debugDescription)
        continueAfterFailure = false
        let corridor = app.buttons["newTripCorridor-0"]
        if historicalSavable {
            XCTAssertTrue(reveal(corridor, in: app))
            XCTAssertTrue(corridor.label.contains("小田原線") || corridor.label.contains("Odawara Line"), corridor.label)
            XCTAssertTrue(corridor.label.contains("御殿場線") || corridor.label.contains("Gotemba Line"), corridor.label)
            XCTAssertTrue(corridor.label.contains("Through service"), corridor.label)
        }
        let current = XCTAttachment(screenshot: app.screenshot())
        current.name = "fujisan-2024-native-corridor"
        current.lifetime = .keepAlways
        add(current)

        // A date beyond the current surveyed network does not acquire a
        // resolver proof merely because the operational corridor is listed.
        returnToBasics(in: app)
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2030, in: app)
        typeNumber("FujisanPending", in: app)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(app.buttons["newTripSave"].isEnabled, routeState(app))
        app.buttons["newTripSave"].tap()
        XCTAssertTrue(app.buttons["newTripSave"].waitForNonExistence(timeout: 20))
        // Reuse the existing save/relaunch test's asynchronous write window.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        // Search is per list (pass 3): a 2030 trip is in Upcoming.
        app.uiTestLaunch[.tab] = "upcoming"
        app.uiTestLaunch[.query] = "FujisanPending"
        app.uiTestLaunch[.sheet] = ""
        UITestLaunchSupport.launch(app)
        let savedRow = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", "FujisanPending")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 30))
        savedRow.press(forDuration: 1)
        let information = app.buttons["Journey information"]
        XCTAssertTrue(information.waitForExistence(timeout: 5))
        information.tap()
        let edit = app.buttons["journeyMenuEdit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        let pending = app.staticTexts["Route pending confirmation"]
        // The saved-route row sits below Trip details, past four drags.
        XCTAssertTrue(EditorUITestSupport.reveal(pending, in: app, maxDrags: 14, unmountedRowIsAbove: false),
                      app.debugDescription)
        XCTAssertTrue(pending.waitForExistence(timeout: 10),
                      "An operational proposal without resolver proof must reload as pending.")
        let reopened = XCTAttachment(screenshot: app.screenshot())
        reopened.name = "fujisan-unproven-saved-and-reopened-pending"
        reopened.lifetime = .keepAlways
        add(reopened)
    }

    func testSensekiTohokuCorridorAndPreOpeningDisconnection() {
        let app = NewTripTimetableTestSupport.launch()
        defer { app.terminate() }
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2016, in: app)
        pickStation(field: "newTripOrigin", query: "仙台", code: "001177",
                    lineID: "jp-東日本旅客鉄道-東北線", in: app)
        pickStation(field: "newTripDestination", query: "石巻", code: "001083",
                    lineID: "jp-東日本旅客鉄道-仙石線", allNetworks: true, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        openRoutes(in: app)
        let historicalSavable = waitUntilSavable(app)
        let historicalState = XCTAttachment(string: app.debugDescription)
        historicalState.name = "senseki-tohoku-2016-native-state"
        historicalState.lifetime = .keepAlways
        add(historicalState)
        // A failed active-date assertion must not hide the pre-opening result.
        continueAfterFailure = true
        XCTAssertTrue(historicalSavable, routeState(app) + "\n" + app.debugDescription)
        continueAfterFailure = false
        let corridor = app.buttons["newTripCorridor-0"]
        if historicalSavable {
            XCTAssertTrue(reveal(corridor, in: app))
            XCTAssertTrue(corridor.label.contains("東北線") || corridor.label.contains("Tohoku Line"), corridor.label)
            XCTAssertTrue(corridor.label.contains("仙石線") || corridor.label.contains("Senseki Line"), corridor.label)
            XCTAssertTrue(corridor.label.contains("Through service"), corridor.label)
        }
        let active = XCTAttachment(screenshot: app.screenshot())
        active.name = "senseki-tohoku-2016-native-corridor"
        active.lifetime = .keepAlways
        add(active)

        returnToBasics(in: app)
        NewTripTimetableTestSupport.setDeparture(month: "May", day: 29, year: 2015, in: app)
        openRoutes(in: app)
        // The red route error is hidden under the historical notice (599139d54).
        let notice = app.descendants(matching: .any)["newTripHistoricalNotice-0"].firstMatch
        let noticeShown = reveal(notice, in: app, timeout: 40)
        if !noticeShown {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "senseki-tohoku-2015-05-29-no-notice"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(noticeShown, routeState(app) + "\n" + app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["newTripRouteError"].firstMatch.exists,
                       "The route error must stay hidden under the historical notice.")
        XCTAssertFalse(app.buttons["newTripNext"].isEnabled)
        XCTAssertFalse(app.buttons["newTripCorridor-0"].exists)
        let unopened = XCTAttachment(screenshot: app.screenshot())
        unopened.name = "senseki-tohoku-2015-05-29-disconnected"
        unopened.lifetime = .keepAlways
        add(unopened)
    }

    func testNewTripStartsEmptyAndSaveRequiresRoute() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        let next = app.buttons["newTripNext"]
        XCTAssertFalse(app.buttons["newTripSave"].exists)
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        XCTAssertFalse(next.isEnabled, "Next starts disabled before either station is chosen.")

        // 003768 is not in the package. 品川 on 山手線 is 004095 and sorts to the top of a name search.
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        XCTAssertFalse(next.isEnabled, "One station is not a route, so Next stays disabled.")
        XCTAssertFalse(app.descendants(matching: .any)["newTripCorridor-0"].exists)
    }

    func testStationSearchByStationLineAndCompany() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        let origin = app.buttons["newTripOrigin"]
        XCTAssertTrue(waitForEnabled(origin, timeout: 20))
        origin.tap()

        let search = stationSearch(in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        replaceSearch(search, with: "渋谷", in: app)
        let shibuya = stationRows(in: app).matching(NSPredicate(
            format: "identifier ENDSWITH %@", "-003922")).firstMatch
        XCTAssertTrue(shibuya.waitForExistence(timeout: 20),
                      "A station query must list that station's rows.")

        replaceSearch(search, with: "Ginza", in: app)
        XCTAssertTrue(stationRows(in: app).firstMatch.waitForExistence(timeout: 20))
        XCTAssertGreaterThan(stationRows(in: app).count, 1)
        XCTAssertTrue(stationRows(in: app).matching(NSPredicate(
            format: "label CONTAINS '銀座'")).firstMatch.waitForExistence(timeout: 8),
                      "A line query must list stations whose label (title，qualifier) names the 銀座 line.")

        replaceSearch(search, with: "東京メトロ", in: app)
        XCTAssertTrue(stationRows(in: app).firstMatch.waitForExistence(timeout: 20),
                      "A company query must list that company's stations.")
        // The row label carries the operator only for non-unique line names, so
        // the company's own stations are proven by their identifier prefix.
        // The lazy list starts with other operators' sections (Toei first), so
        // swipe the station list, not the form, until a Tokyo Metro row mounts.
        let metroRow = stationRows(in: app).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "newTripStation-jp-東京地下鉄-")).firstMatch
        XCTAssertTrue(revealPickerRow(metroRow, in: app),
                      "A company query must list stations of that company (identifier names 東京地下鉄).")

        replaceSearch(search, with: "Ginza", in: app)
        let ginzaShibuya = app.buttons["newTripStation-jp-東京地下鉄-3号線銀座線-003922"].firstMatch
        XCTAssertTrue(revealPickerRow(ginzaShibuya, in: app))
        ginzaShibuya.tap()

        // Basics shows only the station. Check the selected line on Route
        // before running a search that could automatically infer the line.
        XCTAssertTrue(origin.waitForExistence(timeout: 10))
        XCTAssertTrue(origin.label.contains("渋谷"), origin.label)
        pickStation(field: "newTripDestination", query: "表参道", code: "003883",
                    lineID: "jp-東京地下鉄-3号線銀座線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        let next = app.buttons["newTripNext"]
        XCTAssertTrue(waitForEnabled(next, timeout: 15))
        next.tap()
        XCTAssertTrue(app.buttons["newTripFindRoutes"].waitForExistence(timeout: 10))
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '渋谷' AND (label CONTAINS '銀座線' OR label CONTAINS 'Ginza Line')"),
            object: origin)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 8), .completed,
                       "Picking a row must show the station and its line on the origin. \(origin.label)")
    }

    func testDisconnectedLinesShowError() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "渋谷", code: "003922",
                    lineID: "jp-東京地下鉄-3号線銀座線", in: app)
        pickStation(field: "newTripDestination", query: "池袋", code: "003390",
                    lineID: "jp-東京地下鉄-4号線丸ノ内線", allNetworks: true, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        openRoutes(in: app)

        let error = app.descendants(matching: .any)["newTripRouteError"]
        let notice = app.descendants(matching: .any)["newTripHistoricalNotice-0"].firstMatch
        let result = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            error.exists || notice.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 90), .completed, routeState(app))
        XCTAssertFalse(notice.exists, "A transfer between active lines must not be presented as a closed line.")
        XCTAssertTrue(reveal(error, in: app, timeout: 10), app.debugDescription)
        XCTAssertTrue(error.label.contains("赤坂見附") || error.label.contains("Akasaka-mitsuke"), error.label)
        XCTAssertFalse(app.buttons["newTripNext"].isEnabled,
                       "A disconnected pair must not be savable.")
    }

    func testThroughServiceCorridorSavesWithPassStations() {
        let number = "Through \(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app, environment: [UITestLaunchConfiguration.Key.tab.rawValue: "history"])
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2024, in: app)
        pickStation(field: "newTripOrigin", query: "渋谷", code: "003922",
                    lineID: "jp-東急電鉄-東横線", in: app)
        pickStation(field: "newTripDestination", query: "元町・中華街", code: "004704",
                    lineID: "jp-横浜高速鉄道-みなとみらい21線", allNetworks: true, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        typeNumber(number, in: app)
        openRoutes(in: app)

        let corridor = app.buttons["newTripCorridor-0"]
        XCTAssertTrue(reveal(corridor, in: app, timeout: 20))
        let passes = app.buttons["newTripPassStations"]
        if !passes.exists { corridor.tap() }
        XCTAssertTrue(reveal(passes, in: app))
        passes.tap()
        // The disclosure group's aggregate label also contains 横浜. Target
        // the station itself, which is near the end of the long through route.
        let yokohama = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "横浜，Japan")).firstMatch
        XCTAssertTrue(reveal(yokohama, in: app, timeout: 30),
                      "The through-service corridor must list 横浜.")
        // Collapse the pass list before entering review.
        XCTAssertTrue(reveal(passes, in: app, timeout: 30, upward: true))
        passes.tap()

        proceedToReview(in: app)
        let save = app.buttons["newTripSave"]
        XCTAssertTrue(waitForEnabled(save, timeout: 20))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 20))

        let row = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", number)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20),
                      "Saving a through-service corridor must insert a journey row.")
    }

    /// A long through-service trip, saved and then reopened in the same
    /// editor: its saved route and stops come back, and moving its end
    /// replans on the map. Also the run used to read the app's peak memory.
    func testLongSavedTripReopensWithRouteAndReplans() {
        let number = "Long \(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "渋谷", code: "003922",
                    lineID: "jp-東急電鉄-東横線", in: app)
        pickStation(field: "newTripDestination", query: "元町・中華街", code: "004704",
                    lineID: "jp-横浜高速鉄道-みなとみらい21線", allNetworks: true, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        typeNumber(number, in: app)
        openRoutes(in: app)
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-0"], in: app, timeout: 30), routeState(app))
        proceedToReview(in: app)
        XCTAssertTrue(app.buttons["newTripSave"].isEnabled, routeState(app))
        app.buttons["newTripSave"].tap()
        XCTAssertTrue(app.buttons["newTripSave"].waitForNonExistence(timeout: 20))
        attachScreenshot("long-1-saved", app)

        app.terminate()
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.sheet] = "edit"
        UITestLaunchSupport.launch(app)
        let savedRoute = app.descendants(matching: .any)["newTripSavedRoute"].firstMatch
        XCTAssertTrue(app.buttons["newTripCancel"].waitForExistence(timeout: 30))
        XCTAssertTrue(EditorUITestSupport.reveal(savedRoute, in: app, unmountedRowIsAbove: false),
                      "The reopened long trip must show its saved route. \(app.debugDescription)")
        let firstStop = app.descendants(matching: .any)["rideEditorStop-0"].firstMatch
        XCTAssertTrue(EditorUITestSupport.reveal(firstStop, in: app, unmountedRowIsAbove: false),
                      "The saved stops must be listed.")
        attachScreenshot("long-2-reopened", app)

        pickStation(field: "newTripDestination", query: "横浜", code: "004633",
                    lineID: "jp-東急電鉄-東横線", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["newTripSavedRoute"].firstMatch.exists)
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-0"], in: app, timeout: 30),
                      "Moving the end of a saved trip must replan it. \(routeState(app))")
        attachScreenshot("long-3-replanned", app)
        app.buttons["newTripCancel"].tap()
        let discard = app.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(app.buttons["newTripCancel"].waitForNonExistence(timeout: 8))
    }

    /// Company, then one of its lines, lists that line's stations in route
    /// order, so a station is chosen without typing.
    func testStationPickerFiltersByCompanyThenLine() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        let origin = app.buttons["newTripOrigin"]
        XCTAssertTrue(reveal(origin, in: app, upward: true))
        XCTAssertTrue(waitForEnabled(origin, timeout: 20))
        let previousLabel = origin.label
        origin.tap()
        let company = app.buttons["stationPickerCompanyFilter"]
        XCTAssertTrue(company.waitForExistence(timeout: 20), app.debugDescription)
        company.tap()
        let jrEast = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@",
            "JR East", "JR東日本", "東日本旅客鉄道")).firstMatch
        // The menu lists every company of the region; scroll it to JR East.
        let firstItem = app.buttons.matching(NSPredicate(format: "label == %@", "Abukuma Express")).firstMatch
        _ = firstItem.waitForExistence(timeout: 8)
        let menuFrame = firstItem.exists ? firstItem.frame : app.frame
        var menuSwipes = 0
        // Drag inside the menu itself; a drag outside it closes the menu.
        let screen = app.coordinate(withNormalizedOffset: .zero)
        let top = menuFrame.minY - app.frame.minY
        let midX = menuFrame.midX - app.frame.minX
        while !jrEast.waitForExistence(timeout: 0.5), menuSwipes < 25 {
            screen.withOffset(CGVector(dx: midX, dy: top + 380))
                .press(forDuration: 0.05, thenDragTo: screen.withOffset(CGVector(dx: midX, dy: top + 20)))
            menuSwipes += 1
        }
        XCTAssertTrue(jrEast.exists, app.debugDescription)
        jrEast.tap()
        let line = app.buttons["stationPickerFilterLine-jp-東日本旅客鉄道-山手線"]
        XCTAssertTrue(revealPickerRow(line, prefix: "stationPickerFilterLine-", in: app),
                      app.debugDescription)
        line.tap()
        XCTAssertTrue(app.buttons["stationPickerLineFilter"].waitForExistence(timeout: 5))
        attachScreenshot("filter-line-stations", app)
        let osaki = app.buttons["newTripStation-jp-東日本旅客鉄道-山手線-004135"]
        XCTAssertTrue(revealPickerRow(osaki, in: app),
                      "The line's stations must be listed without typing. \(app.debugDescription)")
        osaki.tap()
        let chosen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label != %@", previousLabel), object: origin)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 8), .completed, origin.label)
    }

    func testMultipleCorridorsRequireChoice() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        // 大宮(東北線)→新木場(京葉線) no longer yields two corridors: 京葉線's 東京
        // is a different station code from the 東北線 東京, and the remaining
        // joins are not two verified single-train corridors. Both directions
        // of 大阪環状線 still are.
        pickStation(field: "newTripOrigin", query: "大阪", code: "007068",
                    lineID: "jp-西日本旅客鉄道-大阪環状線", in: app)
        pickStation(field: "newTripDestination", query: "天王寺", code: "007439",
                    lineID: "jp-西日本旅客鉄道-大阪環状線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        openRoutes(in: app)

        XCTAssertTrue(reveal(app.buttons["newTripCorridor-1"], in: app, timeout: 40))
        let waiting = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let save = app.buttons["newTripNext"]
            return app.buttons["newTripCorridor-1"].exists && save.exists && !save.isEnabled
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [waiting], timeout: 20), .completed,
                       "Several corridors must leave Save disabled until one is chosen.")

        XCTAssertTrue(reveal(app.buttons["newTripCorridor-1"], in: app))
        app.buttons["newTripCorridor-1"].tap()
        XCTAssertTrue(waitForEnabled(app.buttons["newTripNext"], timeout: 8),
                      "Choosing a corridor must enable review.")
        proceedToReview(in: app)
    }

    func testViaStopFromSearchNarrowsMultipleCorridors() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        let loop = "jp-西日本旅客鉄道-大阪環状線"
        pickStation(field: "newTripOrigin", query: "大阪", code: "007068", lineID: loop, in: app)
        pickStation(field: "newTripDestination", query: "天王寺", code: "007439", lineID: loop, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        openRoutes(in: app)
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-1"], in: app, timeout: 40),
                      "Both directions of the loop must be offered first.")
        // The editor previews its alternatives on the workspace's shared map.
        let map = app.descendants(matching: .any)["railwayMap"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(app.frame.intersects(map.frame), "The trip map must be on screen.")
        attachScreenshot("alternatives", app)

        pickStation(field: "newTripAddVia", query: "鶴橋", code: "007330", lineID: loop,
                    expectsLabelChange: false, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["newTripVia-0"].waitForExistence(timeout: 10),
                      "The chosen stop must be listed between From and To.")
        requestRoutesIfNeeded(in: app)
        XCTAssertTrue(waitForEnabled(app.buttons["newTripNext"], timeout: 40),
                      "A via on one side of the loop leaves one corridor, chosen automatically.")
        XCTAssertFalse(app.buttons["newTripCorridor-1"].exists)
        attachScreenshot("via-search", app)

        let remove = app.buttons["newTripRemoveVia-0"]
        XCTAssertTrue(reveal(remove, in: app, upward: true))
        remove.tap()
        requestRoutesIfNeeded(in: app)
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-1"], in: app, timeout: 40),
                      "Removing the stop must bring both directions back.")
    }

    func testMapStationTapSetsEndpointsAndVia() {
        let app = XCUIApplication()
        // The editor starts with All Routes off. Enable it, then tap the
        // actual Bentencho station record before endpoint autofocus moves us.
        EditorLaunchSupport.launchNewTrip(app, environment: [
            UITestLaunchConfiguration.Key.stage.rawValue: "compact",
            UITestLaunchConfiguration.Key.camera.rawValue: "34.670060,135.461947,0.008",
            UITestLaunchConfiguration.Key.gestureTarget.rawValue: "1",
            UITestLaunchConfiguration.Key.centeredGestureTarget.rawValue: "1"
        ])
        let network = app.buttons["mapNetworkToggle"]
        XCTAssertTrue(network.waitForExistence(timeout: 20))
        if !network.isSelected { network.tap() }
        let status = app.staticTexts["railMapRenderStatus"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard status.exists else { return false }
            let label = status.label
            func coordinate(_ key: String) -> Double {
                guard let field = label.split(separator: ";").first(where: { $0.hasPrefix(key) }) else { return .nan }
                return Double(field.dropFirst(key.count)) ?? .nan
            }
            return label.contains("network:rendered")
                && abs(coordinate("centerLat:") - 34.670060) < 0.0001
                && abs(coordinate("centerLon:") - 135.461947) < 0.0001
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 40), .completed)
        let target = app.otherElements["railMapGestureTarget"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        let dot = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #if targetEnvironment(macCatalyst)
        dot.click()
        #else
        dot.tap()
        #endif
        // UIKit can expose both the confirmation row and its inner
        // button with the same identifier. Tap that row once.
        let addVia = app.buttons["newTripMapAddVia"].firstMatch
        XCTAssertTrue(addVia.waitForExistence(timeout: 5), "Tapping a station must offer From / Via / To.")
        XCTAssertTrue(app.buttons["newTripMapFrom"].exists)
        XCTAssertTrue(app.buttons["newTripMapTo"].exists)
        attachScreenshot("station-card", app)
        addVia.tap()
        XCTAssertTrue(addVia.waitForNonExistence(timeout: 5))
        let dock = app.buttons["dockPanelToggle"].firstMatch
        if dock.exists, dock.value as? String == "compact" {
            for stage in ["compact", "medium"] where dock.value as? String == stage {
                dock.tap()
                let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", stage),
                                                      object: dock)
                XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed)
            }
            XCTAssertEqual(dock.value as? String, "expanded")
        }
        #if !targetEnvironment(macCatalyst)
        if app.frame.width < 600 { expandSheetIfNeeded(in: app) }
        #endif
        let loop = "jp-西日本旅客鉄道-大阪環状線"
        pickStation(field: "newTripOrigin", query: "大阪", code: "007068", lineID: loop, in: app)
        pickStation(field: "newTripDestination", query: "天王寺", code: "007439", lineID: loop, in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        openRoutes(in: app)
        XCTAssertTrue(reveal(app.descendants(matching: .any)["newTripVia-0"], in: app, upward: true),
                      "The tapped stop must be listed between From and To.")
        requestRoutesIfNeeded(in: app)
        XCTAssertTrue(waitForEnabled(app.buttons["newTripNext"], timeout: 40),
                      "The west-side stop must leave exactly one corridor.")
        XCTAssertFalse(app.buttons["newTripCorridor-1"].exists)
        attachScreenshot("via-map", app)

        // Tapping the destination mark offers removal instead of a role.
        #if !targetEnvironment(macCatalyst)
        if app.frame.width < 600 {
            let next = app.buttons["newTripNext"]
            let handle = app.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5, dy: (next.frame.minY - 4) / app.frame.height))
            handle.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        }
        #endif
        let mark = app.descendants(matching: .any)["draftPin-destination-3"]
        XCTAssertTrue(mark.waitForExistence(timeout: 10))
        #if targetEnvironment(macCatalyst)
        mark.click()
        #else
        mark.tap()
        #endif
        let removeButton = app.buttons["newTripMapRemove"].firstMatch
        XCTAssertTrue(removeButton.waitForExistence(timeout: 5))
        removeButton.tap()
        let disabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == false"), object: app.buttons["newTripNext"])
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 10), .completed,
                       "Removing the destination must leave nothing savable.")
    }

    private func attachScreenshot(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSwapExchangesStationsAndReplans() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        openRoutes(in: app)
        XCTAssertTrue(waitUntilSavable(app), "The first route must become savable. \(routeState(app))")
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-0"], in: app, timeout: 15))

        let origin = app.buttons["newTripOrigin"]
        let destination = app.buttons["newTripDestination"]
        XCTAssertTrue(reveal(origin, in: app, upward: true))
        let originBefore = origin.label
        let destinationBefore = destination.label
        XCTAssertTrue(originBefore.contains("品川"), originBefore)
        XCTAssertTrue(destinationBefore.contains("大崎"), destinationBefore)

        XCTAssertTrue(reveal(app.buttons["newTripSwap"], in: app, upward: true))
        app.buttons["newTripSwap"].tap()
        // Labels carry their row role ("From, …" / "To, …"); compare the station part.
        func station(_ label: String) -> Substring {
            // The role prefix ends at "," or the full-width "，" (title + "，" + qualifier).
            label.split(whereSeparator: { $0 == "," || $0 == "，" }).last ?? Substring(label)
        }
        XCTAssertEqual(station(origin.label), station(destinationBefore))
        XCTAssertEqual(station(destination.label), station(originBefore))

        requestRoutesIfNeeded(in: app)
        XCTAssertTrue(waitUntilSavable(app), "Swapping the endpoints must plan the reversed route. \(routeState(app))")
        XCTAssertTrue(reveal(app.buttons["newTripCorridor-0"], in: app, timeout: 15))
    }

    func testArrivalBeforeDepartureBlocksSave() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        let next = app.buttons["newTripNext"]
        app.buttons["newTripSaveStatus"].tap()

        // An arrival set against a departure nobody
        // set is not a conflict, because the departure is not recorded.
        moveArrivalToPreviousDay(in: app)
        let error = app.staticTexts["Arrival is before departure."]
        XCTAssertFalse(error.waitForExistence(timeout: 2), "An unset departure cannot conflict.")
        XCTAssertFalse(next.isEnabled, "An unset departure still prevents advancing.")

        // Once the departure is really set, an earlier arrival blocks Save.
        // Setting the departure carries the arrival along (never before it),
        // so the arrival is moved back again afterwards.
        NewTripTimetableTestSupport.setTime(hour: 10, minute: 0, field: "newTripDeparture", in: app)
        moveArrivalToPreviousDay(in: app)
        // Only a set clock is compared: a date-only arrival is not recorded,
        // so give the earlier arrival a clock of its own.
        NewTripTimetableTestSupport.setTime(hour: 9, minute: 0, field: "newTripArrival", in: app)
        XCTAssertTrue(reveal(error, in: app, timeout: 8))
        XCTAssertFalse(next.isEnabled, "An arrival before a set departure must block Save.")
    }

    func testSaveWithoutNumberUsesLineName() {
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app, environment: [UITestLaunchConfiguration.Key.tab.rawValue: "history"])
        // A departure "today at 21:30" may already be past in Japan, even
        // when it is still morning on the test host. Pin both day and list.
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2024, in: app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        let number = app.textFields["newTripNumber"]
        XCTAssertTrue(reveal(number, in: app))
        let typed = number.value as? String ?? ""
        XCTAssertTrue(typed.isEmpty || typed == number.placeholderValue,
                      "The train number starts empty.")

        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        let save = app.buttons["newTripSave"]
        XCTAssertTrue(save.isEnabled, "Save must enable once the route is planned. \(routeState(app))")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 20))

        let row = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND (label CONTAINS %@ OR label CONTAINS %@)",
            "journeyRow-", "山手線", "Yamanote Line")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20),
                      "An empty number must be saved as the corridor's line name.")
    }

    func testDraftSurvivesPhoneRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        defer { UITestLaunchSupport.orientDevice(.portrait) }

        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        typeNumber("Rotate 42", in: app)

        UITestLaunchSupport.orientDevice(.landscapeLeft)
        let portraitLock = XCTNSPredicateExpectation(
            predicate: NSPredicate { object, _ in
                guard let window = object as? XCUIElement else { return false }
                return window.frame.height > window.frame.width
            },
            object: app.windows.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [portraitLock], timeout: 8), .completed,
                       "The iPhone new-trip screen must stay in portrait after a rotation request.")

        let origin = app.buttons["newTripOrigin"]
        let destination = app.buttons["newTripDestination"]
        XCTAssertTrue(reveal(origin, in: app, upward: true))
        XCTAssertTrue(origin.label.contains("品川"), origin.label)
        XCTAssertTrue(destination.label.contains("大崎"), destination.label)
        let number = app.textFields["newTripNumber"]
        XCTAssertTrue(reveal(number, in: app))
        XCTAssertEqual(number.value as? String, "Rotate 42",
                       "Rotation must retain the draft number.")
    }

    func testChineseAccessibilityXXXLHeaderButtonsStayTappable() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-interface-language", "zh-Hans",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        EditorLaunchSupport.launchNewTrip(app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app)
        NewTripTimetableTestSupport.advanceToReview(in: app)

        let cancel = app.buttons["newTripCancel"]
        let save = app.buttons["newTripSave"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 20))
        XCTAssertTrue(waitForEnabled(save, timeout: 20))
        XCTAssertEqual(cancel.label, "取消")
        XCTAssertEqual(save.label, "保存旅程")
        XCTAssertLessThanOrEqual(cancel.frame.height, 100)
        XCTAssertLessThanOrEqual(save.frame.height, 100)
        XCTAssertTrue(app.frame.contains(cancel.frame))
        XCTAssertTrue(app.frame.contains(save.frame))
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(save.isHittable)
        cancel.tap()
        // The editor keeps discard confirmation inside the panel.
        let discard = app.buttons["newTripDiscard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8),
                      "The header Cancel button must stay tappable at accessibility XXXL.")
    }

    func testUntouchedFutureOfflinePlanStaysOutsidePassportUntilReaderConfirmsIt() {
        let app = NewTripTimetableTestSupport.launch()
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2027, in: app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(app.buttons["newTripSave"].isEnabled, routeState(app))
        app.buttons["newTripSave"].tap()
        XCTAssertTrue(app.buttons["newTripSave"].waitForNonExistence(timeout: 20))
        assertSavedPassportCount(0, in: app)

        app.terminate()
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.sheet] = "edit"
        UITestLaunchSupport.launch(app)
        let ridden = app.switches["newTripRidden"]
        XCTAssertTrue(reveal(ridden, in: app, timeout: 30))
        XCTAssertEqual(ridden.value as? String, "0", "The saved future plan must reload unridden.")
        // The row's middle is its label; only the switch itself toggles.
        toggleSwitch(ridden, expecting: "1", in: app)
        app.buttons["newTripSave"].tap()
        XCTAssertTrue(app.buttons["newTripSave"].waitForNonExistence(timeout: 20))
        assertSavedPassportCount(1, in: app)
    }

    private func assertSavedPassportCount(_ count: Int, in app: XCUIApplication) {
        app.terminate()
        app.uiTestLaunch[.tab] = "passport"
        app.uiTestLaunch[.sheet] = ""
        UITestLaunchSupport.launch(app)
        let debug = app.descendants(matching: .any)["statisticsDebug"].firstMatch
        XCTAssertTrue(debug.waitForExistence(timeout: 30))
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", "journeys=\(count);"), object: debug)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 30), .completed, debug.debugDescription)
    }

    func testFuturePlanRiderChoiceFollowsDateUntilReaderOverridesIt() {
        let app = NewTripTimetableTestSupport.launch()
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2027, in: app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        let ridden = app.switches["newTripRidden"]
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(reveal(ridden, in: app, timeout: 8))
        XCTAssertEqual(ridden.value as? String, "0", "An untouched future plan starts unridden.")
        // The row's middle is its label; only the switch itself toggles.
        toggleSwitch(ridden, expecting: "1", in: app)
        returnToBasics(in: app)
        NewTripTimetableTestSupport.setDeparture(month: "October", day: 1, year: 2027, in: app)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(reveal(ridden, in: app, timeout: 8))
        XCTAssertEqual(ridden.value as? String, "1", "A reader-confirmed future ride stays confirmed after a date change.")
        toggleSwitch(ridden, expecting: "0", in: app)
        returnToBasics(in: app)
        NewTripTimetableTestSupport.setDeparture(month: "September", day: 30, year: 2026, in: app)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(reveal(ridden, in: app, timeout: 8))
        XCTAssertEqual(ridden.value as? String, "0", "The reader's unridden choice also survives a past-date change.")
    }

    func testCancelDoesNotSaveJourney() {
        let number = "Cancel \(UUID().uuidString.prefix(8))"
        let app = XCUIApplication()
        EditorLaunchSupport.launchNewTrip(app)
        NewTripTimetableTestSupport.setDeparture(month: "January", day: 1, year: 2024, in: app)
        pickStation(field: "newTripOrigin", query: "品川", code: "004095",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        pickStation(field: "newTripDestination", query: "大崎", code: "004135",
                    lineID: "jp-東日本旅客鉄道-山手線", in: app)
        NewTripTimetableTestSupport.completeBasics(in: app, dateEntered: true)
        typeNumber(number, in: app)
        NewTripTimetableTestSupport.advanceToReview(in: app)
        XCTAssertTrue(app.buttons["newTripSave"].isEnabled,
                      "The draft must be saveable before Cancel is meaningful. \(routeState(app))")

        let cancel = app.buttons["newTripCancel"]
        cancel.tap()
        // A draft with stations asks before it is thrown away.
        let discard = app.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))

        app.terminate()
        app.uiTestLaunch[.sheet] = ""
        // The explicitly dated draft would have appeared under History.
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.query] = number
        UITestLaunchSupport.launch(app)
        let search = app.textFields["journeySearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        let queryApplied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            search.value as? String == number
        }, object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [queryApplied], timeout: 30), .completed,
                       "The relaunch must finish applying the cancellation-proof query.")
        let completedEmptyState = app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["No matching journeys", "No journeys yet"])).firstMatch
        XCTAssertTrue(completedEmptyState.waitForExistence(timeout: 30),
                      "The loaded library must finish searching before absence is meaningful.")
        let row = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "journeyRow-", number)).firstMatch
        XCTAssertFalse(row.waitForExistence(timeout: 8),
                       "Cancel must close the new trip without writing a journey.")
    }

    private func toggleSwitch(_ control: XCUIElement, expecting value: String, in app: XCUIApplication) {
        // The iPad picker initially consumes a tap to dismiss search, shifting
        // the switch down by the navigation bar height. Only retry when the
        // keyboard actually disappeared and the switch stayed unchanged.
        let keyboard = app.keyboards.firstMatch
        let dismissingSearch = control.identifier == "newTripShowAllLines" && keyboard.exists
        let before = control.value as? String
        func activate() {
            let position = control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -min(28, control.frame.width / 2), dy: 0))
            #if targetEnvironment(macCatalyst)
            position.click()
            #else
            position.tap()
            #endif
        }
        activate()
        if dismissingSearch, keyboard.waitForNonExistence(timeout: 2),
           control.exists, control.isHittable, control.value as? String == before {
            activate()
        }
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND value == %@", value), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed)
    }

    /// The picker is a lazy collection under filter chips. Its frame extends
    /// behind the keyboard, so screen-relative drags can type instead of scroll.
    private func revealPickerRow(
        _ row: XCUIElement, prefix: String = "newTripStation-", in app: XCUIApplication
    ) -> Bool {
        if row.waitForExistence(timeout: 3), row.isHittable { return true }
        let list = app.collectionViews.containing(
            NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        guard list.waitForExistence(timeout: 10) else { return false }
        let keyboard = app.keyboards.firstMatch
        for _ in 0..<40 {
            if row.exists && row.isHittable { return true }
            guard list.exists else { return false }
            let frame = list.frame.intersection(app.frame)
            let bottom = keyboard.exists ? min(frame.maxY, keyboard.frame.minY) : frame.maxY
            let height = bottom - frame.minY
            guard height > 80 else { return false }
            let above = row.exists && row.frame.midY < frame.minY
            let start = list.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX - list.frame.minX,
                                     dy: frame.minY - list.frame.minY + height * (above ? 0.14 : 0.86)))
            start.press(forDuration: 0.05,
                        thenDragTo: start.withOffset(CGVector(dx: 0, dy: height * (above ? 0.72 : -0.72))))
        }
        return row.exists && row.isHittable
    }

    private func stationRows(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'newTripStation-'"))
    }

    private func pickStation(
        field: String, query: String, code: String, lineID: String? = nil,
        allNetworks: Bool = false, expectsLabelChange: Bool = true, in app: XCUIApplication
    ) {
        let button = app.buttons[field]
        // To sits below From: at large text sizes it starts below the fold.
        XCTAssertTrue(reveal(button, in: app, timeout: 40, upward: true), app.debugDescription)
        XCTAssertTrue(waitForEnabled(button, timeout: 20), "\(field) stays disabled until the catalog loads.")
        let previousLabel = button.label
        button.tap()
        if field == "newTripAddVia" {
            let single = app.buttons["newTripSearchInsert"]
            XCTAssertTrue(single.waitForExistence(timeout: 10))
            XCTAssertTrue(waitForEnabled(single, timeout: 20))
            single.tap()
        }
        let search = stationSearch(in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        // Destination search defaults to the origin's reachable lines.
        // Crossing networks (including an intentionally disconnected pair)
        // needs the picker's own opt-out before it rebuilds the search index.
        if allNetworks {
            let toggle = app.switches["newTripShowAllLines"].firstMatch
            if toggle.waitForExistence(timeout: 8) {
                if toggle.value as? String != "1" {
                    toggleSwitch(toggle, expecting: "1", in: app)
                }
            }
        }
        replaceSearch(search, with: query, in: app)
        // A name query keeps that station's rows near the top. The line id
        // distinguishes shared station codes (山手線 vs 神戸市-山手線, 東北線 vs 東北新幹線).
        let row = stationRows(in: app).matching(NSPredicate(
            format: lineID == nil ? "identifier ENDSWITH %@" : "identifier == %@",
            lineID.map { "newTripStation-\($0)-\(code)" } ?? "-\(code)")).firstMatch
        XCTAssertTrue(stationRows(in: app).firstMatch.waitForExistence(timeout: 20),
                      "\(query) must list station rows.")
        // Exact station names remain station queries when submitted.
        dismissSearchKeyboard(in: app)
        XCTAssertTrue(revealPickerRow(row, in: app),
                      "No selectable station row ending in \(code) for \(query). \(app.debugDescription)")
        row.tap()
        if stationSearch(in: app).exists {
            dismissSearchKeyboard(in: app)
            if row.waitForExistence(timeout: 2) { row.tap() }
        }
        XCTAssertTrue(
            stationSearch(in: app).waitForNonExistence(timeout: 5),
            "Choosing \(query) must close station search.")
        guard expectsLabelChange else { return }
        let chosen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label != %@", previousLabel),
            object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 8), .completed, button.label)
    }

    // The underlying editor also exposes a timetable search bar. Wait
    // for the station-specific prompt to arrive after pushing Insert.
    private func stationSearch(in app: XCUIApplication) -> XCUIElement {
        let prompts = ["Search by station, line or company", "駅、路線、会社で検索",
                       "按车站、线路或公司搜索", "按車站、路線或公司搜尋"]
        return app.searchFields.matching(NSPredicate(
            format: "label IN %@ OR placeholderValue IN %@", prompts, prompts)).firstMatch
    }

    private func replaceSearch(_ search: XCUIElement, with text: String, in app: XCUIApplication) {
        search.tap()
        if let value = search.value as? String, !value.isEmpty, value != search.placeholderValue {
            search.press(forDuration: 1.1)
            let selectAll = app.menuItems["Select All"].firstMatch
            let selectAllButton = app.buttons["Select All"].firstMatch
            if selectAllButton.waitForExistence(timeout: 2) {
                selectAllButton.tap()
            } else if selectAll.waitForExistence(timeout: 2) {
                selectAll.tap()
            }
            search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
        }
        search.typeText(text)
    }

    private func typeNumber(_ value: String, in app: XCUIApplication) {
        let field = app.textFields["newTripNumber"]
        // Service fields sit above the route. After a long pass-station list
        // the number is off the top, so look down first and then back up.
        // reveal reverses on its own at the end of the form.
        let visible = reveal(field, in: app, timeout: 60)
        XCTAssertTrue(visible, "Train number must scroll into the form.")
        XCTAssertTrue(
            focusField(field, in: app),
            "The train number field must take keyboard focus. "
                + "frame=\(field.frame) hittable=\(field.isHittable) "
                + "keyboard=\(app.keyboards.firstMatch.exists)")
        field.typeText(value + "\n")
    }

    /// A leftover search keyboard covers this field, so `isHittable` stays false
    /// and a coordinate tap does not move focus. Dismiss that keyboard, then
    /// `tap()` once the field sits in the open part of the form.
    private func focusField(_ field: XCUIElement, in app: XCUIApplication) -> Bool {
        closeStationSearch(in: app)
        for step in 0..<10 {
            if field.exists, field.isHittable, clearOfKeyboard(field, in: app) {
                field.tap()
                let focused = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
                if XCTWaiter.wait(for: [focused], timeout: 2) == .completed { return true }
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
        return false
    }

    /// Resign the station-search keyboard without leaving the sheet up.
    /// Tapping its Search key keeps the result rows and lets the next row tap select.
    private func dismissSearchKeyboard(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        stationSearch(in: app).typeText("\n")
        _ = keyboard.waitForNonExistence(timeout: 2)
    }

    /// The station sheet is already closed. A leftover keyboard still covers the form.
    private func closeStationSearch(in app: XCUIApplication) {
        guard !stationSearch(in: app).exists else { return }
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        for label in ["Return", "Done", "Search", "検索"] {
            let key = keyboard.buttons[label]
            if key.exists {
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

    /// Types yesterday into the arrival's date field.
    private func moveArrivalToPreviousDay(in app: XCUIApplication) {
        let arrival = app.textFields["newTripArrivalDate"]
        XCTAssertTrue(reveal(arrival, in: app, timeout: 8))
        // The editor's day is the trip region's (Japan), not the simulator's.
        var japan = Calendar(identifier: .gregorian)
        japan.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let yesterday = japan.date(byAdding: .day, value: -1, to: Date())!
        let parts = japan.dateComponents([.year, .month, .day], from: yesterday)
        // A tap right after a scroll can land before the field takes focus.
        for _ in 0..<4 {
            arrival.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            if (arrival.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 1)
            if (arrival.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
        }
        if let current = arrival.value as? String, !current.isEmpty {
            arrival.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        arrival.typeText(String(format: "%04d-%02d-%02d\n", parts.year!, parts.month!, parts.day!))
    }

    private func returnToBasics(in app: XCUIApplication) {
        app.buttons["newTripStep-0"].tap()
        XCTAssertTrue(app.buttons["newTripOrigin"].waitForExistence(timeout: 10))
    }

    private func openRoutes(in app: XCUIApplication) {
        let next = app.buttons["newTripNext"]
        XCTAssertTrue(waitForEnabled(next, timeout: 15))
        next.tap()
        let route = app.buttons["newTripStep-1"]
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: route)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
        requestRoutesIfNeeded(in: app)
    }

    // Changing waypoints invalidates the last search, including on the route step.
    private func requestRoutesIfNeeded(in app: XCUIApplication) {
        let find = app.buttons["newTripFindRoutes"]
        if find.waitForExistence(timeout: 5) {
            XCTAssertTrue(reveal(find, in: app))
            XCTAssertTrue(waitForEnabled(find, timeout: 20))
            find.tap()
        }
    }

    private func proceedToReview(in app: XCUIApplication) {
        XCTAssertTrue(waitUntilSavable(app), routeState(app))
        app.buttons["newTripNext"].tap()
        let save = app.buttons["newTripSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForEnabled(save, timeout: 20))
    }

    /// A loop such as 山手線 keeps both directions, so Next stays disabled until
    /// one corridor is tapped. Those rows are lazy and sit under the service
    /// fields. A single corridor is selected by the form itself.
    private func waitUntilSavable(_ app: XCUIApplication, timeout: TimeInterval = 50) -> Bool {
        let next = app.buttons["newTripNext"]
        if waitForEnabled(next, timeout: 5) { return true }
        let first = app.buttons["newTripCorridor-0"]
        let deadline = Date().addingTimeInterval(min(35, timeout))
        while Date() < deadline {
            if next.isEnabled { return true }
            if app.descendants(matching: .any)["newTripRouteError"].exists { return false }
            if first.exists, first.isHittable {
                // Two corridors leave Next disabled. One that is already
                // selected enables it before this tap.
                if !next.isEnabled { first.tap() }
                if waitForEnabled(next, timeout: 6) { return true }
            }
            nudgeForm(in: app, up: false)
        }
        return next.isEnabled
    }

    private func routeState(_ app: XCUIApplication) -> String {
        let error = app.descendants(matching: .any)["newTripRouteError"]
        let next = app.buttons["newTripNext"]
        return "nextEnabled=\(next.exists && next.isEnabled) "
            + "corridor0=\(app.buttons["newTripCorridor-0"].exists) "
            + "corridor1=\(app.buttons["newTripCorridor-1"].exists) "
            + "error=\(error.exists ? error.label : "-") "
            + "searching=\(app.staticTexts["Searching routes"].exists)"
    }

    private func formList(in app: XCUIApplication) -> XCUIElement {
        // newTripSave is in the header, outside the form. A station-search sheet
        // is a taller collection view; scrolling that never reaches the route.
        let lists = app.collectionViews.allElementsBoundByIndex.filter {
            $0.frame.height > 160 && !$0.searchFields.firstMatch.exists
        }
        return lists.max(by: { $0.frame.height < $1.frame.height }) ?? app.collectionViews.firstMatch
    }

    /// A downward swipe from the sheet edge collapses New Trip to a bottom detent.
    private func expandSheetIfNeeded(in app: XCUIApplication) {
        let next = app.buttons["newTripNext"]
        let save = next.exists ? next : app.buttons["newTripSave"]
        guard save.exists, save.frame.minY > 180 else { return }
        let handle = app.coordinate(withNormalizedOffset: CGVector(
            dx: 0.5, dy: max(0.1, (save.frame.midY - 8) / app.frame.height)))
        handle.press(forDuration: 0.05,
                     thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
    }

    private func nudgeForm(in app: XCUIApplication, up: Bool, span: CGFloat = 0.40) {
        expandSheetIfNeeded(in: app)
        let form = formList(in: app)
        guard form.exists, form.frame.height > 80 else { return }
        let travel = min(0.40, max(0.12, span))
        let startY: CGFloat = up ? 0.42 : 0.78
        let endY: CGFloat = up ? 0.42 + travel : 0.78 - travel
        let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func frameInBand(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = element.frame
        guard frame.width > 1, frame.height > 1 else { return false }
        var band = app.frame.insetBy(dx: 0, dy: 120)
        // A half-height sheet starts the form low on screen: a field above
        // the form's own top sits under the sheet header, where taps miss it.
        let form = app.collectionViews["newTripForm"]
        if form.exists, form.frame.height > 40 {
            band = band.intersection(form.frame.insetBy(dx: 0, dy: 4))
        }
        return !band.isNull && band.contains(frame)
    }

    /// Cheap scroll anchor: identity and position of the form's first mounted
    /// cell. It stops changing once a nudge no longer moves the form.
    private func formScrollAnchor(in app: XCUIApplication) -> String {
        // One cheap query: every XCUI query costs ~0.3 s over the busy map,
        // and the form has stopped moving when its first mounted row has.
        let first = formList(in: app).cells.firstMatch
        return first.exists ? "\(first.identifier)|\(Int(first.frame.minY))" : "-"
    }

    /// The add-trip form is long and lazy (Quick fill, Journey, Time, Service,
    /// Route, stops, Train and car, Ticket, More details) and the sheet may sit
    /// at a half-height detent, so a row can be many swipes away. Keep scrolling
    /// one way until the form stops moving (its end), and only then reverse.
    @discardableResult
    private func reveal(
        _ element: XCUIElement, in app: XCUIApplication,
        timeout: TimeInterval = 40, upward: Bool = false
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var searchUp = upward
        var streak = 0
        var anchor = formScrollAnchor(in: app)
        if element.waitForExistence(timeout: min(2, max(0, timeout))), revealed(element, in: app) {
            return true
        }
        while Date() < deadline {
            if element.exists {
                if revealed(element, in: app) { return true }
                searchUp = element.frame.midY < app.frame.midY
                streak = 0
            } else if streak >= 20 {
                searchUp.toggle()
                streak = 0
            }
            nudgeForm(in: app, up: searchUp)
            streak += 1
            let visible = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in self.revealed(element, in: app) }, object: nil)
            if XCTWaiter.wait(for: [visible], timeout: min(0.5, max(0, deadline.timeIntervalSinceNow))) == .completed {
                return true
            }
            if !element.exists {
                let now = formScrollAnchor(in: app)
                if now == anchor, streak > 1 {
                    // The nudge moved nothing: this end of the form is reached.
                    searchUp.toggle()
                    streak = 0
                }
                anchor = now
            }
        }
        return revealed(element, in: app)
    }

    /// Form text fields report a frame but `isHittable` stays false.
    private func revealed(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        if element.elementType == .textField { return frameInBand(element, in: app) }
        guard element.isHittable else { return false }
        // A row scrolled under the map panel stays "hittable" through the few
        // points that still show at the form's top edge, and a tap there lands
        // on the row's corner and does nothing. Count a form row as revealed
        // only once its middle is inside the form.
        let form = formList(in: app)
        let frame = element.frame
        guard form.exists, form.frame.intersects(frame) else { return true }
        return form.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    @discardableResult
    private func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true"), object: element)
        return XCTWaiter.wait(for: [enabled], timeout: timeout) == .completed
    }
}
