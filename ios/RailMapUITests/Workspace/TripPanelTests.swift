#if os(iOS) && !targetEnvironment(macCatalyst)
import XCTest
import UIKit
import RailPresentation

@MainActor final class TripPanelTests: XCTestCase {
    let id = "journey_A9554752F257CDA52831A6C0EED248AF"
    func launch(probeBar: Bool = false, debug: Bool = false, reverse: Bool = false, filtered: Bool = true, stage: String = "expanded") -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-interface-language", "en"]
        app.uiTestLaunch[.tab] = "history"
        app.uiTestLaunch[.stage] = stage
        app.uiTestLaunch[.sample] = "train-store"
        if probeBar { app.launchArguments.append("-probeTripBar") }
        if filtered { app.uiTestLaunch[.query] = "haruka" }
        if reverse { app.launchEnvironment["RAILMAP_REVERSE_NEXT"] = "1" }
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
    func recordLayers(_ name: String, in app: XCUIApplication) {
        shot(name)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "hierarchy-" + name
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func tapVisibleCenter(_ element: XCUIElement, in app: XCUIApplication) {
        let target = element.frame
        let frame = app.frame
        XCTAssertFalse(target.isEmpty)
        XCTAssertTrue(frame.contains(target))
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: target.midX - frame.minX, dy: target.midY - frame.minY)).tap()
    }

    func testAdjacentCardsAndMenuEdges() throws {
        let app = launch(reverse: true, filtered: false)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journeyRow-'"))
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 22))
        let tabs = app.tabBars.firstMatch
        let bottom = tabs.frame.minY
        let visible = rows.allElementsBoundByIndex.filter {
            $0.frame.maxY < bottom && $0.frame.minY > 0 && $0.isHittable
        }
        XCTAssertGreaterThanOrEqual(visible.count, 2)
        let first = try XCTUnwrap(visible.first)
        let last = try XCTUnwrap(visible.last)
        recordLayers("neighbors", in: app)
        first.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isHittable)
        last.press(forDuration: 1)
        recordLayers("edgeMenu", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.08)).tap()
        last.tap()
        let groups = app.buttons["rideGroups"].firstMatch
        XCTAssertTrue(groups.waitForExistence(timeout: 6))
        // Hit the visible button without letting XCTest scroll it into view.
        tapVisibleCenter(groups, in: app)
        XCTAssertTrue(app.buttons["createJourneyGroup"].firstMatch.waitForExistence(timeout: 6))
        recordLayers("edgeGroups", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(groups.waitForExistence(timeout: 5))
        app.buttons["journeyBackToList"].firstMatch.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.buttons["journeyMenuEdit"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["journeyBackToList"].firstMatch.tap()
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(last.isHittable)
    }

    /// Every iteration owns a fresh process and isolated storage. Launch is
    /// measured by XCTest. The app's events log captures selection and spring.
    func testColdLaunchAndFirstTrip() {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            let app = launch()
            let row = app.buttons["journeyRow-" + id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 25))
            row.tap()
            let stops = app.descendants(matching: .any)["rideDetailStops"].firstMatch
            XCTAssertTrue(stops.waitForExistence(timeout: 10))
            let edit = app.buttons["journeyMenuEdit"].firstMatch
            XCTAssertTrue(edit.exists)
            app.terminate()
        }
    }

    /// The same journey must open in a phone panel, iPad dock or Duo sheet.
    /// Only the selected trip exposes a stop table. The list also has timing
    /// labels, so a timing label alone could match the covered source row.
    func testTripContentAcrossPresentations() {
        let app = launch()
        let suggestion = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journeySearchSuggestion-'")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 30))
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        let history = app.tabBars.buttons["History"].firstMatch
        let originalBar = history.exists ? history.frame : nil
        let originalRow = row.frame
        row.tap()
        let title = app.staticTexts["selectedJourney-" + id].firstMatch
        let close = app.buttons["journeyBackToList"].firstMatch
        let stops = app.descendants(matching: .any)["rideDetailStops"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertTrue(stops.waitForExistence(timeout: 10))
        XCTAssertTrue(close.isHittable)
        XCTAssertFalse(history.exists && history.isHittable)
        XCTAssertTrue(app.frame.intersects(title.frame))
        XCTAssertGreaterThan(stops.frame.minY, title.frame.maxY)
        recordLayers("tripBody", in: app)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(row.frame.midY, originalRow.midY, accuracy: 1)
        if let originalBar {
            XCTAssertTrue(history.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertEqual(history.frame.midY, originalBar.midY, accuracy: 1)
            XCTAssertEqual(history.frame.midX, originalBar.midX, accuracy: 1)
        }
    }

    func testHalfHeightTripReturn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch(stage: "medium")
        let suggestion = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journeySearchSuggestion-'")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 30))
        let row = app.buttons["journeyRow-" + id].firstMatch
        let history = app.tabBars.buttons["History"].firstMatch
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 30))
        let source = row.frame
        let bar = history.frame
        let top = app.staticTexts["panelHeader"].firstMatch.frame.minY
        row.tap()
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertLessThan(abs(close.frame.midY - top), close.frame.height)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertEqual(row.frame.midY, source.midY, accuracy: 1)
        XCTAssertEqual(history.frame.midY, bar.midY, accuracy: 1)
    }

    func testTripMenuAndLastControl() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.tap()
        let more = app.buttons["journeyMoreActions"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        XCTAssertTrue(app.buttons["Add note"].firstMatch.waitForExistence(timeout: 5))
        recordLayers("tripMore", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.82)).tap()
        let last = app.descendants(matching: .any)["rideDetailAdvancedToggle"].firstMatch
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            scroll.swipeUp()
            if last.exists && scroll.frame.contains(last.frame) { break }
        }
        recordLayers("tripBottom", in: app)
        XCTAssertTrue(scroll.frame.contains(last.frame))
        tapVisibleCenter(last, in: app)
        let identifier = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Train ID")).firstMatch
        XCTAssertTrue(identifier.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["journeyBackToList"].firstMatch.isHittable)
    }

    func testEditReturn() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        recordLayers("list", in: app)
        row.tap()
        let edit = app.buttons["journeyMenuEdit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        recordLayers("card", in: app)
        XCTAssertFalse(row.exists && row.isHittable)
        XCTAssertFalse(app.tabBars.buttons["Stats"].firstMatch.exists && app.tabBars.buttons["Stats"].firstMatch.isHittable)
        edit.tap()
        let cancel = app.buttons["newTripCancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        recordLayers("editor", in: app)
        XCTAssertFalse(edit.exists && edit.isHittable)
        XCTAssertFalse(app.tabBars.buttons["Upcoming"].firstMatch.exists && app.tabBars.buttons["Upcoming"].firstMatch.isHittable)
        cancel.tap()
        // A retained row can exist under the editor. Exercise its actual
        // location after dismissal and require a second editor presentation.
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        shot("returned")
        let target = edit.frame
        XCTAssertTrue(app.frame.contains(target))
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: target.midX - app.frame.minX, dy: target.midY - app.frame.minY)).tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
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
        let monitor = UIDevice.current.userInterfaceIdiom == .phone
        let app = launch(probeBar: monitor)
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.press(forDuration: 1.2)
        shot("preview")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.1)).tap()
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 6))
        let initial = row.frame
        XCTAssertTrue(row.label.contains("2026-07-03"), row.label)
        for _ in 0..<5 {
            row.tap()
            let close = app.buttons["journeyBackToList"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 6))
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 6))
            XCTAssertTrue(row.label.contains("2026-07-03"), row.label)
            XCTAssertEqual(row.frame.minY, initial.minY, accuracy: 0.5)
            XCTAssertEqual(row.frame.height, initial.height, accuracy: 0.5)
            if #available(iOS 26, *), monitor {
                let summary = app.tabBars.firstMatch.value as? String ?? ""
                print("TRIP_BAR", summary)
                XCTAssertTrue(summary.contains("driftPixels=0 hidden=false"), summary)
                let count = summary.split(separator: " ").first?.split(separator: "=").last
                XCTAssertGreaterThan(count.flatMap { Int($0) } ?? 0, 2, summary)
            }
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
        recordLayers("assignment", in: app)
        app.buttons["saveJourneyGroup"].firstMatch.tap()
        // iPad exposes the underlying panel to accessibility during dismissal.
        XCTAssertTrue(app.buttons["saveJourneyGroup"].firstMatch.waitForNonExistence(timeout: 8))
        XCTAssertTrue(groups.firstMatch.waitForExistence(timeout: 6))
        if UIDevice.current.userInterfaceIdiom == .pad {
            // Saving used to leave the advanced disclosure above the notes.
            let notes = app.staticTexts["Journey notes"].firstMatch
            let advanced = app.descendants(matching: .any)["rideDetailAdvancedToggle"].firstMatch
            XCTAssertTrue(notes.waitForExistence(timeout: 5))
            XCTAssertTrue(advanced.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(advanced.frame.minY, notes.frame.maxY)
            shot("group-return")
        }
        groups.firstMatch.tap()
        let airport = app.buttons["Airport"].firstMatch
        XCTAssertTrue(airport.waitForExistence(timeout: 5))
        XCTAssertTrue(airport.isSelected)
        let filter = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'soloGroup-'")).firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        XCTAssertTrue(filter.isSelected)
        shot("solo")
        filter.tap()
        XCTAssertFalse(filter.isSelected)
        airport.tap()
        app.buttons["saveJourneyGroup"].firstMatch.tap()
        // iPad exposes the underlying panel to accessibility during dismissal.
        XCTAssertTrue(app.buttons["saveJourneyGroup"].firstMatch.waitForNonExistence(timeout: 8))
        XCTAssertTrue(groups.firstMatch.waitForExistence(timeout: 6))
    }

    func testTripVerticalStopsAndScroll() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        let menuTop = app.staticTexts["panelHeader"].firstMatch.frame.minY
        row.tap()
        let close = app.buttons["journeyBackToList"].firstMatch
        let actions = ["journeyPrimaryAction", "journeyMenuEdit", "rideGroups", "journeyMoreActions"]
            .map { app.buttons[$0].firstMatch }
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(actions[0].waitForExistence(timeout: 10))
        let fullY = close.frame.midY
        let screen = app.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ y: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: screen.width / 2, dy: y - screen.minY))
        }
        func dragHeader(to y: CGFloat) {
            point(close.frame.midY).press(forDuration: 0.08, thenDragTo: point(y),
                                          withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(close.isHittable)
        }
        // The route status block can disappear after solving. The header
        // then moves down while the bottom of the actions stays put.
        var restingBottom: CGFloat?
        var unreachable = Set<String>()
        func checkMinimum() {
            for action in actions {
                XCTAssertTrue(action.isEnabled)
                if !action.isHittable && !action.wait(for: \.isHittable, toEqual: true, timeout: 2) {
                    if unreachable.isEmpty { recordLayers("blockedTripControls", in: app) }
                    unreachable.insert(action.identifier)
                }
                XCTAssertTrue(app.scrollViews.containing(.button, identifier: "journeyPrimaryAction")
                    .firstMatch.frame.contains(action.frame), action.identifier)
                XCTAssertTrue(screen.contains(action.frame), action.identifier)
                XCTAssertEqual(action.frame.midY, actions[0].frame.midY, accuracy: 2)
            }
            let bottom = actions[0].frame.maxY
            XCTAssertLessThan(screen.maxY - bottom, 80)
            if let restingBottom { XCTAssertEqual(bottom, restingBottom, accuracy: 1) }
            else { restingBottom = bottom }
        }

        // The launch fixture starts with the Main Menu fully expanded.
        XCTAssertLessThan(abs(fullY - menuTop), close.frame.height)
        dragHeader(to: screen.maxY - 40)
        XCTAssertGreaterThan(close.frame.midY, fullY + 80)
        checkMinimum()
        shot("tripMinimum")
        dragHeader(to: screen.maxY - 40)
        XCTAssertGreaterThan(close.frame.midY, fullY + 80)
        checkMinimum()
        point((close.frame.midY + fullY) / 2).tap()
        XCTAssertTrue(close.isHittable)
        XCTAssertGreaterThan(close.frame.midY, fullY + 80)

        dragHeader(to: fullY)
        XCTAssertEqual(close.frame.midY, fullY, accuracy: 1)
        shot("tripExpanded")
        let stops = app.descendants(matching: .any)["rideDetailStops"].firstMatch
        XCTAssertTrue(stops.waitForExistence(timeout: 10))
        let initialY = stops.frame.minY
        point(screen.maxY - 110).press(forDuration: 0.1, thenDragTo: point(screen.midY),
                                        withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertLessThan(stops.frame.minY, initialY - 10)
        XCTAssertEqual(close.frame.midY, fullY, accuracy: 1)
        shot("tripScrolled")
        dragHeader(to: screen.maxY - 40)
        XCTAssertGreaterThan(close.frame.midY, fullY + 80)
        checkMinimum()
        // Tap the visible centers directly. Element.tap() can automatically
        // scroll a clipped button into view and hide a regression.
        tapVisibleCenter(actions[0], in: app)
        checkMinimum()
        tapVisibleCenter(actions[2], in: app)
        XCTAssertTrue(app.buttons["createJourneyGroup"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        tapVisibleCenter(actions[3], in: app)
        XCTAssertTrue(app.buttons["Add note"].firstMatch.waitForExistence(timeout: 6))
        point(screen.midY).tap()
        tapVisibleCenter(actions[1], in: app)
        let cancel = app.buttons["newTripCancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        checkMinimum()
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(unreachable.isEmpty, "Accessibility hit testing missed \(unreachable.sorted())")
    }

    func testReverseAndSwipe() {
        let app = launch(reverse: true)
        let suggestion = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journeySearchSuggestion-'")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 30))
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.tap()
        // The source stays mounted under the reversing mask. Existence
        // alone cannot establish that the visible list owns input again.
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(close.waitForNonExistence(timeout: 2))
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 2))
        row.tap()
        XCTAssertTrue(app.buttons["journeyMenuEdit"].firstMatch.waitForExistence(timeout: 5))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.035, dy: 0.42))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.42)))
        XCTAssertTrue(close.isHittable)
        shot("swiped")
        close.tap()
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    func testTabSwitches() {
        let app = launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 22))
        for (step, index) in [0, 2, 1, 0, 1].enumerated() {
            tabs.buttons.element(boundBy: index).tap()
            if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .phone {
                // Home-button phones can have less clearance below the bar.
                let screen = app.windows.firstMatch.frame
                let bar = tabs.frame
                let bottom = screen.maxY - bar.maxY
                let side = bar.minX - screen.minX
                XCTAssertGreaterThanOrEqual(bottom, 0)
                XCTAssertLessThanOrEqual(bottom, side + 1)
                XCTAssertEqual(side, screen.maxX - bar.maxX, accuracy: 1)
            }
            if step < 3 { recordLayers("tab-\(index)", in: app) }
        }
        XCTAssertTrue(app.buttons["journeyRow-" + id].firstMatch.waitForExistence(timeout: 8))
        shot("tabs")
    }

    func testHeaderAndAddAfterDismissal() {
        let app = launch(debug: true)
        let collapse = app.buttons["devToolsCollapse"].firstMatch
        XCTAssertTrue(collapse.waitForExistence(timeout: 16))
        collapse.tap()
        let ball = app.buttons["devToolsBall"].firstMatch
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        for name in ["journeysShareButton", "journeyFilterButton", "utilityMenuButton"] {
            let control = app.buttons[name].firstMatch
            // Native menus expose both a SwiftUI label and a UIKit button
            // at the same position. Exercise the physical target.
            XCTAssertTrue(control.exists)
            let point = control.frame
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: point.midX, dy: point.midY)).tap()
            recordLayers(name, in: app)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.82)).tap()
            XCTAssertTrue(row.isHittable)
        }
        let groups = app.buttons["journeyGroupsButton"].firstMatch
        groups.tap()
        recordLayers("groupLibrary", in: app)
        groups.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.isHittable)
        app.tabBars.buttons["Add trip"].firstMatch.tap()
        let cancel = app.buttons["addTripCancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        recordLayers("addTrip", in: app)
        cancel.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.isHittable)
        reopenHUD(ball, in: app)
    }

    // XCUITest can report a miss for a non-key window. Verify delivery
    // from the app's screen coordinates and the resulting window change.
    private func reopenHUD(_ ball: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(ball.exists)
        let frame = ball.frame
        let bounds = app.frame
        XCTAssertTrue(bounds.contains(frame))
        app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: frame.midX - bounds.minX, dy: frame.midY - bounds.minY)).tap()
        XCTAssertTrue(app.buttons["devToolsCollapse"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(ball.waitForNonExistence(timeout: 6))
    }

    func testHUDTouchRouting() throws {
        let app = launch(debug: true, filtered: false)
        let collapse = app.buttons["devToolsCollapse"].firstMatch
        XCTAssertTrue(collapse.waitForExistence(timeout: 16))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journeyRow-'"))
        let row = rows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        let source = try XCTUnwrap(row.identifier.isEmpty ? nil : row.identifier)
        recordLayers("hudExpanded", in: app)
        // Tap the leading logo in the unobstructed strip beside the panel.
        let frame = row.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.minX + frame.width * 0.05, dy: frame.midY)).tap()
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        recordLayers("hudDetail", in: app)
        close.tap()
        let restored = app.buttons[source].firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 6))
        collapse.tap()
        let ball = app.buttons["devToolsBall"].firstMatch
        XCTAssertTrue(ball.waitForExistence(timeout: 5))
        for title in ["Upcoming", "Stats", "History"] {
            let destination = app.tabBars.firstMatch.buttons[title].firstMatch
            XCTAssertFalse(destination.frame.intersects(ball.frame))
            destination.tap()
            XCTAssertTrue(destination.isSelected)
            XCTAssertTrue(ball.exists)
        }
        XCTAssertTrue(restored.waitForExistence(timeout: 6))
        XCTAssertTrue(restored.isHittable)
        reopenHUD(ball, in: app)
    }

    func testStatisticsBottom() {
        let app = launch(filtered: false)
        let bar = app.tabBars.firstMatch
        let stats = bar.buttons["Stats"].firstMatch
        XCTAssertTrue(stats.waitForExistence(timeout: 22))
        stats.tap()
        let ticket = app.descendants(matching: .any)["statisticsTicket"].firstMatch
        XCTAssertTrue(ticket.waitForExistence(timeout: 60))
        recordLayers("statsLoaded", in: app)
        // The iPad application centre is on the map. Keep every swipe in
        // the stats column even after the ticket has scrolled out of view.
        let column = ticket.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: column.midX, dy: bar.frame.minY - 60))
        let end = origin.withOffset(CGVector(dx: column.midX, dy: max(column.minY, 150)))
        for _ in 0..<3 { start.press(forDuration: 0.05, thenDragTo: end) }
        recordLayers("statsEnd", in: app)
        let years = app.staticTexts["Years"].firstMatch
        XCTAssertTrue(years.exists)
        XCTAssertLessThan(years.frame.maxY, bar.frame.minY)
        XCTAssertTrue(stats.isSelected)
        XCTAssertTrue(bar.buttons["History"].firstMatch.isHittable)
    }

    func testSettingsBottom() {
        let app = launch()
        let menu = app.buttons["utilityMenuButton"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 22))
        menu.tap()
        let settings = app.buttons["utilitySettingsButton"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].firstMatch.waitForExistence(timeout: 8))
        recordLayers("settings", in: app)
        let reset = app.buttons["settingsResetButton"].firstMatch
        for _ in 0..<4 where !reset.exists || !reset.isHittable { app.swipeUp() }
        recordLayers("settingsEnd", in: app)
        XCTAssertTrue(reset.isHittable)
    }

    func testShareBottom() {
        let app = launch()
        let row = app.buttons["journeyRow-" + id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 22))
        row.tap()
        let share = app.buttons["journeyShareButton"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        share.tap()
        let button = app.buttons["shareImageButton"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 12))
        recordLayers("shareBottom", in: app)
        XCTAssertTrue(app.frame.contains(button.frame))
        XCTAssertTrue(button.isHittable)
    }

    func testDebugPanel() {
        let app = launch(debug: true)
        let triggers = app.buttons["Triggers"].firstMatch
        XCTAssertTrue(triggers.waitForExistence(timeout: 15))
        shot("meters")
        triggers.tap()
        app.buttons["Open trip"].firstMatch.tap()
        XCTAssertTrue(app.buttons["journeyBackToList"].firstMatch.waitForExistence(timeout: 5))
        shot("triggers")
        app.buttons["Close trip"].firstMatch.tap()
        app.buttons["Modes"].firstMatch.tap()
        app.switches["Trip row bounds"].firstMatch.tap()
        app.switches["Control hit boxes"].firstMatch.tap()
        recordLayers("modes", in: app)
        app.buttons["Reset modes"].firstMatch.tap()
        // The live console virtualizes older rows. Emit the probe just
        // before opening it so the unfiltered assertion checks a visible row.
        triggers.tap()
        app.buttons["Test warning"].firstMatch.tap()
        app.buttons["Logs"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["test warning"].firstMatch.waitForExistence(timeout: 5))
        shot("console")
        app.buttons["debugLevel"].firstMatch.tap()
        app.buttons["warning"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["test warning"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["segment selected"].firstMatch.exists)
        shot("filtered")
        XCTAssertTrue(app.buttons["Export JSON"].firstMatch.exists)
        app.buttons["devToolsCollapse"].firstMatch.tap()
    }
}
#endif
