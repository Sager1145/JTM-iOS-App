import RailPresentation
import XCTest
import UIKit

@MainActor
final class RailMapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testAllJourneyFinalCardClearsTabBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)

        for stage in ["medium", "expanded"] {
            let app = launch(tab: "all", stage: stage, sample: "train-store",
                             launchArguments: ["-interface-language", "en"])
            XCTAssertTrue(element("journeyRow-journey_A9554752F257CDA52831A6C0EED248AF", in: app)
                .waitForExistence(timeout: 20))
            // A native Menu may expose its SwiftUI label before its button.
            // Hit the actual button frame and verify the menu it opens.
            let date = app.buttons["journeyFilterButton"].firstMatch
            XCTAssertTrue(date.waitForExistence(timeout: 8))
            XCTAssertTrue(app.frame.contains(date.frame))
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: date.frame.midX, dy: date.frame.midY)).tap()
            let label = TripDateLabel.label("2026-07-03", .compact, language: .en)
            let day = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@", label)).firstMatch
            XCTAssertTrue(day.waitForExistence(timeout: 5))
            // Native menus expose offscreen entries before they can receive
            // a tap. Reveal the actual date rather than letting tap's
            // implicit scroll leave the menu open over the panel.
            for _ in 0..<6 {
                if day.isHittable { break }
                let menus = app.collectionViews
                XCTAssertGreaterThan(menus.count, 0)
                menus.element(boundBy: menus.count - 1).swipeUp()
            }
            XCTAssertTrue(day.isHittable)
            day.tap()
            let selectedDate = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value CONTAINS %@", label),
                object: date)
            XCTAssertEqual(XCTWaiter.wait(for: [selectedDate], timeout: 5), .completed)

            let viewport = element("workspaceMenuViewport", in: app)
            let tabs = app.tabBars.firstMatch
            let last = element("journeyRow-journey_A3CFCBD90A222CC4066ACAF20A6C06C2", in: app)
            for _ in 0..<6 {
                if last.exists {
                    let frame = last.frame
                    if !frame.isEmpty,
                       frame.minY >= viewport.frame.minY,
                       frame.maxY <= tabs.frame.minY - 12,
                       last.isHittable { break }
                }
                scrollMenuUp(viewport, above: tabs, in: app)
            }
            print("[tab-clearance] viewport=\(viewport.frame) value=\(String(describing: viewport.value)) tab=\(tabs.frame) last=\(last.frame)")
            XCTAssertTrue(last.exists)
            XCTAssertTrue(last.isHittable)
            XCTAssertGreaterThanOrEqual(last.frame.minY, viewport.frame.minY)
            XCTAssertLessThanOrEqual(
                last.frame.maxY, tabs.frame.minY - 12,
                "The entire final All journey card must scroll clear of the tab bar.")
            attach(app, named: "all-final-card-above-tab-bar-\(stage)")
            app.terminate()
        }
    }

    func testSearchDestinationAlwaysExposesAField() {
        let app = launch(tab: "search", stage: "medium")
        XCTAssertTrue(
            element("journeySearchField", in: app).waitForExistence(timeout: 8),
            "The semantic Search destination must never open without a text field.")
    }

    func testDuoFoldedSearchKeepsNativeDestinationsReachable() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "search", stage: "medium",
                         launchArguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        func destination(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        }
        // Duo exposes vertical native tabs as buttons in the shared bar
        // region, rather than as a horizontal XCUIElementTypeTabBar.
        // Three destinations now: Upcoming (hosts search), History, Stats.
        let searchTab = destination("Upcoming")
        XCTAssertTrue(searchTab.waitForExistence(timeout: 8))
        let upcomingTab = destination("Stats")
        try XCTSkipUnless(upcomingTab.exists && app.frame.width < 600
                          && abs(upcomingTab.frame.midX - searchTab.frame.midX) < 4
                          && searchTab.frame.maxY < upcomingTab.frame.minY,
                          "Requires the folded Duo native vertical tab bar.")
        let field = app.textFields["journeySearchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let header = element("panelHeader", in: app)
        let viewport = element("workspaceMenuViewport", in: app)
        let initialHeader = header.frame
        let initialViewport = viewport.frame
        attach(app, named: "duo-folded-menu-before-keyboard")
        field.tap()
        field.typeText("Tokyo")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5),
                      "Exercise software keyboard avoidance, not hardware-only input.")
        XCTAssertEqual(header.frame.minY, initialHeader.minY, accuracy: 2,
                       "The keyboard must not push the menu upward.")
        XCTAssertEqual(viewport.frame.height, initialViewport.height, accuracy: 2,
                       "The keyboard must not resize the menu.")
        assertMenuBounds(header: header, viewport: viewport,
                         initialHeader: initialHeader, initialViewport: initialViewport)
        attach(app, named: "duo-folded-menu-keyboard-fixed")
        func chooseFromKeyboard(_ tab: String) {
            let more = element("duoKeyboardMoreButton", in: app)
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            XCTAssertTrue(more.isHittable, "Folded navigation must stay above the software keyboard.")
            XCTAssertTrue(app.buttons["mapLocateToggle"].isHittable)
            more.tap()
            if tab == "all" {
                let mapMenu = destination("Map")
                XCTAssertTrue(mapMenu.waitForExistence(timeout: 5))
                mapMenu.tap()
                // Expanded native submenus expose action titles rather
                // than SwiftUI's toolbar accessibility identifiers.
                for title in ["All Railway Lines", "Train Routes", "Map Layers"] {
                    let action = destination(title)
                    XCTAssertTrue(action.waitForExistence(timeout: 5))
                    XCTAssertTrue(action.isHittable, "More must keep every map action reachable above the keyboard.")
                }
                attach(app, named: "duo-folded-search-keyboard-map-menu")
                destination("Map").tap()
            }
            let title = tab == "stats" ? "Stats" : (tab == "all" ? "History" : "Upcoming")
            let target = destination(title)
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            XCTAssertTrue(target.isHittable)
            attach(app, named: "duo-folded-search-keyboard-pages-\(tab)")
            target.tap()
        }
        chooseFromKeyboard("all")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(destination("History").isSelected)
        for identifier in ["mapNetworkToggle", "mapRoutesToggle", "mapLayersButton", "mapLocateToggle"] {
            let control = app.buttons[identifier]
            let restored = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in control.exists && control.isHittable }, object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed,
                           "Map controls must return after leaving Search input.")
        }
        searchTab.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Tokyo")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        chooseFromKeyboard("stats")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(destination("Stats").isSelected)
        XCTAssertTrue(app.staticTexts.matching(identifier: "panelHeader")
            .matching(NSPredicate(format: "label == %@", "Stats")).firstMatch.isHittable)
        searchTab.tap()
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        chooseFromKeyboard("upcoming")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(destination("Upcoming").isSelected)
        attach(app, named: "duo-folded-search-switched-page")
    }

    func testDuoExpandedMenuKeepsBoundsWithKeyboard() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "search", stage: "medium", sample: "train-store",
                         launchArguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        // Native tabs: Upcoming (hosts search), History and Stats.
        let search = app.buttons.matching(NSPredicate(format: "label == %@", "Upcoming")).firstMatch
        let upcoming = app.buttons.matching(NSPredicate(format: "label == %@", "Stats")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        try XCTSkipUnless(app.frame.width >= 600 && upcoming.exists
                          && abs(upcoming.frame.midX - search.frame.midX) < 4,
                          "Requires the expanded Duo native sidebar.")
        let header = element("panelHeader", in: app)
        let settings = element("utilityMenuButton", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        let titleHeight = header.frame.height
        let searchTitle = header.label
        let actionSize = settings.frame.size
        for (tab, title) in [("Upcoming", searchTitle), ("Stats", "Stats")] {
            app.buttons.matching(NSPredicate(format: "label == %@", tab)).firstMatch.tap()
            let visibleHeader = app.staticTexts.matching(identifier: "panelHeader")
                .matching(NSPredicate(format: "label == %@", title)).firstMatch
            XCTAssertTrue(visibleHeader.waitForExistence(timeout: 5))
            XCTAssertEqual(visibleHeader.frame.height, titleHeight, accuracy: 2)
            XCTAssertEqual(settings.frame.width, actionSize.width, accuracy: 2)
            XCTAssertEqual(settings.frame.height, actionSize.height, accuracy: 2)
            XCTAssertGreaterThanOrEqual(settings.frame.width, 44)
            XCTAssertGreaterThanOrEqual(settings.frame.height, 44)
            attach(app, named: "duo-expanded-menu-\(tab)")
        }
        let viewport = element("workspaceMenuViewport", in: app)
        let initialHeader = header.frame
        let initialViewport = viewport.frame
        let field = app.textFields["journeySearchField"]
        field.tap()
        field.typeText("Tokyo")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        assertMenuBounds(header: header, viewport: viewport,
                         initialHeader: initialHeader, initialViewport: initialViewport)
        attach(app, named: "duo-expanded-menu-keyboard-fixed")
    }

    private func assertMenuBounds(header: XCUIElement, viewport: XCUIElement,
                                  initialHeader: CGRect, initialViewport: CGRect) {
        for (actual, expected) in [(header.frame, initialHeader), (viewport.frame, initialViewport)] {
            XCTAssertEqual(actual.minX, expected.minX, accuracy: 2)
            XCTAssertEqual(actual.minY, expected.minY, accuracy: 2)
            XCTAssertEqual(actual.width, expected.width, accuracy: 2)
            XCTAssertEqual(actual.height, expected.height, accuracy: 2)
        }
    }

    func testMenuContentFollowsSystemTabBar() {
        let app = launch(tab: "all", stage: "medium", sample: "train-store")
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))

        for index in [1, 0] {
            tabs.buttons.element(boundBy: index).tap()
            let viewport = element("workspaceMenuViewport", in: app)
            XCTAssertTrue(viewport.waitForExistence(timeout: 8))
            assertViewportFollowsSystemTabBar(viewport, tabs: tabs, in: app)
        }
        attach(app, named: "menu-content-under-tab-bar")
    }


    // Check excess bottom space separately from final-card clearance.
    func testPhoneMediumMenuDoesNotReserveTabBarTwice() throws {
        try assertPhoneMenuBottomGap(stage: "medium")
    }
    func testPhoneExpandedMenuDoesNotReserveTabBarTwice() throws {
        try assertPhoneMenuBottomGap(stage: "expanded")
    }
    private func assertPhoneMenuBottomGap(stage: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "all", stage: stage, sample: "train-store")
        let viewport = element("workspaceMenuViewport", in: app)
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))
        XCTAssertTrue(viewport.waitForExistence(timeout: 8))
        let viewportFrame = viewport.frame
        let tabFrame = tabs.frame
        let gap = tabFrame.minY - viewportFrame.maxY
        let payload: [String: Any] = [
            "stage": stage, "viewport": [viewportFrame.minX, viewportFrame.minY, viewportFrame.width, viewportFrame.height],
            "tabBar": [tabFrame.minX, tabFrame.minY, tabFrame.width, tabFrame.height],
            "viewportToTabTopGap": gap, "tabHeight": tabFrame.height,
            "scope": "Native viewport and tab-bar frames; full-card clearance is checked separately"]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let evidence = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        evidence.name = "menu-bottom-gap-" + stage
        evidence.lifetime = .keepAlways
        add(evidence)
        attach(app, named: "menu-bottom-gap-" + stage)
        assertViewportFollowsSystemTabBar(viewport, tabs: tabs, in: app, gap: gap)
        app.terminate()
    }

    /// iOS 26+ draws a transparent bar and the menu continues beneath it.
    /// Earlier systems draw a solid bar, and the menu stops at that bar
    /// without a second reserved strip.
    private func assertViewportFollowsSystemTabBar(
        _ viewport: XCUIElement,
        tabs: XCUIElement,
        in app: XCUIApplication,
        gap: CGFloat? = nil
    ) {
        XCTAssertGreaterThan(viewport.frame.height, 0)
        XCTAssertLessThan(viewport.frame.minY, tabs.frame.minY)
        let space = gap ?? (tabs.frame.minY - viewport.frame.maxY)
        if #available(iOS 26.0, *) {
            XCTAssertGreaterThan(
                viewport.frame.maxY, tabs.frame.minY + 8,
                "On iOS 26 the menu must draw under the transparent tab bar.")
            XCTAssertLessThanOrEqual(
                viewport.frame.maxY, app.frame.maxY + 1,
                "The menu must not extend past the screen.")
        } else {
            XCTAssertGreaterThanOrEqual(
                space, -1, "The menu must stay above the solid tab bar.")
            XCTAssertLessThanOrEqual(
                space, 24, "The menu must not reserve a margin above the solid tab bar.")
        }
    }

    func testMenuBottomContentScrollsAboveTabBar() {
        let app = launch(tab: "stats", stage: "medium", sample: "train-store")
        let tabs = app.tabBars.firstMatch
        let viewport = element("workspaceMenuViewport", in: app)
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))
        XCTAssertTrue(viewport.waitForExistence(timeout: 8))
        // The header enables sharing when the computed statistics publish.
        // Do not spend the reveal budget on the temporary loading layout.
        let share = element("statisticsShareButton", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 90), .completed,
                       "Statistics must publish before scrolling the completed dashboard.")
        // The dashboard's final content (the last statistics card) is whatever static text sits lowest in
        // the viewport once the scroll has run out.
        func lowestText() -> XCUIElement? {
            let texts = viewport.descendants(matching: .staticText).allElementsBoundByIndex
                .filter { $0.exists && !$0.frame.isEmpty && $0.frame.intersects(viewport.frame) }
            return texts.max(by: { $0.frame.maxY < $1.frame.maxY })
        }
        for _ in 0..<12 {
            // Flick this long dashboard inside its readable viewport, clear
            // of the floating tabs. Other panel tests keep their own drag.
            let frame = viewport.frame
            let top = frame.minY + 20
            let bottom = min(frame.maxY, tabs.frame.minY) - 20
            XCTAssertGreaterThan(bottom, top)
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: frame.midX, dy: bottom))
            let end = origin.withOffset(CGVector(dx: frame.midX, dy: top))
            start.press(forDuration: 0.05, thenDragTo: end,
                        withVelocity: .fast, thenHoldForDuration: 0)
        }
        guard let note = lowestText() else {
            XCTFail("The statistics dashboard exposed no text to measure.")
            return
        }
        print("[tab-clearance] viewport=\(viewport.frame) value=\(String(describing: viewport.value)) tab=\(tabs.frame) note=\(note.frame)")
        XCTAssertGreaterThanOrEqual(note.frame.minY, viewport.frame.minY)
        XCTAssertLessThanOrEqual(
            note.frame.maxY, tabs.frame.minY,
            "The final menu content must scroll fully clear of the tab bar.")
        attach(app, named: "menu-bottom-content-visible")
    }

    /// The viewport draws under floating system tabs; its default swipe
    /// starts in that covered strip. Drag only inside the readable content.
    private func scrollMenuUp(
        _ viewport: XCUIElement, above tabs: XCUIElement, in app: XCUIApplication
    ) {
        let frame = viewport.frame
        let top = frame.minY + 20
        let bottom = min(frame.maxY, tabs.frame.minY) - 20
        XCTAssertGreaterThan(bottom, top)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.midX, dy: bottom))
        let end = origin.withOffset(CGVector(dx: frame.midX, dy: top))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func testCompactSelectedJourneyPresentsOriginalCard() throws {
#if !targetEnvironment(macCatalyst)
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch(tab: "all", stage: "compact",
                         selectedJourney: "journey_A9554752F257CDA52831A6C0EED248AF", sample: "train-store",
                         hiddenLayers: "terminals", mapGestures: true)
        let title = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "selectedJourney-")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        let close = element("journeyBackToList", in: app)
        XCTAssertTrue(close.isHittable)
        let map = element("railMapGestureTarget", in: app)
        XCTAssertTrue(map.waitForExistence(timeout: 8))
        map.pinch(withScale: 0.65, velocity: -1)
        XCTAssertTrue(close.exists)
        attach(app, named: "selected-endpoints-terminals-off-after-zoom-out")
        map.pinch(withScale: 1.54, velocity: 1)
        XCTAssertTrue(close.exists)
        attach(app, named: "selected-endpoints-terminals-off-after-zoom-in")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertTrue(element("panelHeader", in: app).waitForExistence(timeout: 8))
#else
        throw XCTSkip("Pinch/rotate gestures are unavailable on Mac Catalyst")
#endif
    }

    func testCompactHeaderDragRevealsTheDestinationContent() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        try XCTSkipUnless(
            UIDevice.current.userInterfaceIdiom == .phone,
            "The compact sheet gesture is a phone-window assertion.")

        let app = launch(tab: "search", stage: "compact")
        let header = element("panelHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        XCTAssertFalse(element("journeySearchField", in: app).isHittable,
                       "Compact menus must keep Search clear of the tab bar.")
        attach(app, named: "iphone-menu-retracted")

        let start = header.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: -320))
        start.press(forDuration: 0.1, thenDragTo: end)

        XCTAssertTrue(
            element("journeySearchField", in: app).waitForExistence(timeout: 8),
            "Dragging the non-interactive header must move the resident system sheet.")
        assertSearchAcceptsInput(in: app)
        attach(app, named: "iphone-menu-reopened")
    }

    func testAccessibilityTypePathRemainsReachable() {
        let app = launch(
            tab: "search", stage: "expanded",
            launchArguments: [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
            ])
        XCTAssertTrue(element("panelHeader", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(element("journeySearchField", in: app).waitForExistence(timeout: 8))
    }

    func testPhoneMenuHeaderDragsInBothDirectionsRepeatedly() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        try assertRepeatedHeaderDrags(isDocked: false)
    }

    func testDuoHeaderSlowDragExpandsAndReturnsRepeatedly() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "upcoming", stage: "medium",
                         launchArguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        let header = element("panelHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        // Native tabs: Upcoming, History, Stats (Upcoming above Stats).
        let upcoming = app.buttons.matching(NSPredicate(format: "label == %@", "Upcoming")).firstMatch
        let search = app.buttons.matching(NSPredicate(format: "label == %@", "Stats")).firstMatch
        try XCTSkipUnless(app.frame.width < 600 && upcoming.exists && search.exists
                          && abs(upcoming.frame.midX - search.frame.midX) < 4
                          && upcoming.frame.maxY < search.frame.minY,
                          "Requires folded Duo's native sidebar.")
        let mediumTop = header.frame.minY
        let title = header.label
        for cycle in 1...2 {
            let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)),
                        withVelocity: .slow, thenHoldForDuration: 0.8)
            XCTAssertLessThan(header.frame.minY, mediumTop - 150,
                              "A sustained upward header drag must reach the expanded stop.")
            XCTAssertEqual(header.label, title)
            attach(app, named: "duo-slow-drag-expanded-\(cycle)")
            let expandedTop = header.frame.minY
            let down = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            down.press(forDuration: 0.1, thenDragTo: down.withOffset(CGVector(dx: 0, dy: 330)),
                       withVelocity: .slow, thenHoldForDuration: 0.8)
            XCTAssertGreaterThan(header.frame.minY, expandedTop + 150)
            XCTAssertEqual(header.label, title)
            attach(app, named: "duo-slow-drag-returned-\(cycle)")
        }
    }

    func testIPadMenuToggleKeepsOrdinaryTitleStable() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }
        try assertRepeatedHeaderDrags(isDocked: true)
    }

    #if targetEnvironment(macCatalyst)
    func testMacTripActionsAndReturnToHistory() throws {
        let app = launch(tab: "history", stage: "expanded", sample: "train-store",
                         launchArguments: ["-AppleLanguages", "(en)", "-interface-language", "en"])
        let id = "journey_A9554752F257CDA52831A6C0EED248AF"
        let row = element("journeyRow-" + id, in: app)
        let close = element("journeyBackToList", in: app)
        let groups = element("rideGroups", in: app)
        let edit = element("journeyMenuEdit", in: app)
        let cancel = app.buttons["Cancel"].firstMatch
        for cycle in 0..<2 {
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 30))
            row.click()
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            XCTAssertTrue(groups.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertTrue(edit.isHittable)
            XCTAssertEqual(groups.frame.midY, edit.frame.midY, accuracy: 3)
            XCTAssertGreaterThan(groups.frame.midX, edit.frame.midX)
            if cycle == 0 {
                groups.click()
                XCTAssertTrue(element("createJourneyGroup", in: app).waitForExistence(timeout: 10))
                XCTAssertTrue(cancel.waitForExistence(timeout: 10))
                cancel.click()
                XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 10))
                edit.click()
                for key in ["newTripOrigin", "newTripDestination"] {
                    let endpoint = element(key, in: app)
                    XCTAssertTrue(endpoint.waitForExistence(timeout: 15))
                    XCTAssertFalse(endpoint.label.contains("Choose station"), endpoint.label)
                    XCTAssertFalse(endpoint.label.isEmpty)
                }
                XCTAssertTrue(cancel.waitForExistence(timeout: 10))
                cancel.click()
                XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
            }
            let header = element("selectedJourney-" + id, in: app)
            XCTAssertTrue(header.waitForExistence(timeout: 10))
            dragHeader(header, by: 280)
            XCTAssertTrue(close.isHittable)
            XCTAssertFalse(element("newTripForm", in: app).exists)
            close.click()
            XCTAssertTrue(close.waitForNonExistence(timeout: 10))
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertTrue(row.label.contains("2026-07-03"), row.label)
            XCTAssertFalse(element("newTripForm", in: app).exists)
        }
    }

    func testMacStatsScrollsUnderNativeTabBar() throws {
        let app = launch(tab: "stats", stage: "medium", sample: "train-store")
        let bar = app.tabBars.firstMatch
        let scroll = app.scrollViews["workspaceMenuViewport"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 12))
        XCTAssertTrue(scroll.waitForExistence(timeout: 15))
        XCTAssertTrue(element("statisticsTicket", in: app).waitForExistence(timeout: 45))
        let original = bar.frame
        print("STATS_GEOMETRY scroll=\(scroll.frame) bar=\(original)")
        XCTAssertGreaterThanOrEqual(scroll.frame.maxY, original.maxY - 1)
        XCTAssertEqual(bar.buttons.count, 4)
        attach(app, named: "stats-native-start")
        scroll.scroll(byDeltaX: 0, deltaY: -330)
        attach(app, named: "stats-native-middle")
        for _ in 0..<4 { scroll.scroll(byDeltaX: 0, deltaY: -1200) }
        let snapshot = try scroll.snapshot()
        func lastLabel(_ node: XCUIElementSnapshot) -> CGFloat? {
            if node.elementType == .staticText, !node.frame.isEmpty, node.frame.intersects(snapshot.frame) {
                return node.frame.maxY
            }
            return node.children.compactMap { lastLabel($0) }.max()
        }
        let final = lastLabel(snapshot)
        XCTAssertNotNil(final)
        if let final { XCTAssertLessThanOrEqual(final, original.minY) }
        XCTAssertEqual(bar.frame.minY, original.minY, accuracy: 1)
        attach(app, named: "stats-native-end")
        bar.buttons.element(boundBy: 1).click()
        XCTAssertTrue(element("journeySearchField", in: app).waitForExistence(timeout: 8))
    }

    func testMacMenuToggleKeepsOrdinaryTitleStable() throws {
        try assertRepeatedHeaderDrags(isDocked: true)
    }
    #endif

    func testIPadMenuHeaderDoesNotOwnAResizeGesture() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }
        let app = launch(tab: "search", stage: "compact")
        let header = element("panelHeader", in: app)
        let toggle = element("dockPanelToggle", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        dragHeader(header, by: -360)
        XCTAssertEqual(toggle.value as? String, "compact")
        XCTAssertFalse(element("journeySearchField", in: app).isHittable,
                       "Compact menus must keep Search clear of the tab bar.")
        toggle.tap()
        XCTAssertTrue(element("journeySearchField", in: app).waitForExistence(timeout: 8))
    }

    /// System sheets resize natively. A docked iPad or Mac menu cycles
    /// compact → half → full through its toggle. Neither path changes the
    /// title's text or font geometry.
    private func assertRepeatedHeaderDrags(isDocked: Bool) throws {
        let app = launch(tab: "search", stage: "compact")
        let header = element("panelHeader", in: app)
        let search = element("journeySearchField", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        XCTAssertFalse(search.isHittable, "The compact menu must keep Search clear of the tab bar.")
        let editor = app.textFields["journeySearchField"].firstMatch
        if isDocked {
            XCTAssertFalse(editor.exists, "A collapsed editor must leave the accessibility tree.")
        }
        let compactTop = header.frame.minY
        let originalLabel = header.label
        let originalHeight = header.frame.height
        let stage = element("dockPanelToggle", in: app)
        #if targetEnvironment(macCatalyst)
        let device = "mac"
        #else
        let device = isDocked ? "ipad" : "iphone"
        #endif

        func advanceDock() {
            #if targetEnvironment(macCatalyst)
            stage.click()
            #else
            stage.tap()
            #endif
        }

        for cycle in 1...2 {
            if isDocked {
                // compact → medium → expanded → compact. The toggle's
                // accessibility value is the `SheetStage` case name.
                advanceDock()
                expectation(for: NSPredicate { _, _ in
                    header.frame.minY < compactTop - 80
                        && (stage.value as? String) == "medium"
                }, evaluatedWith: header)
                waitForExpectations(timeout: 8)
                XCTAssertTrue(search.waitForExistence(timeout: 8), "Expanding the panel must reveal Search.")
                XCTAssertEqual(header.label, originalLabel)
                XCTAssertEqual(header.frame.height, originalHeight, accuracy: 1)
                let mediumTop = header.frame.minY
                XCTAssertLessThan(mediumTop, compactTop - 80, "The menu must reach the half stop.")
                XCTAssertEqual(stage.value as? String, "medium")
                XCTAssertTrue(editor.wait(for: \.isHittable, toEqual: true, timeout: 8))
                attach(app, named: "\(device)-drag-medium-\(cycle)")

                advanceDock()
                expectation(for: NSPredicate { _, _ in
                    header.frame.minY < mediumTop - 80
                        && (stage.value as? String) == "expanded"
                }, evaluatedWith: header)
                waitForExpectations(timeout: 8)
                XCTAssertEqual(header.label, originalLabel)
                XCTAssertEqual(header.frame.height, originalHeight, accuracy: 1)
                let fullTop = header.frame.minY
                XCTAssertLessThan(fullTop, mediumTop - 80, "The menu must reach the full stop.")
                XCTAssertEqual(stage.value as? String, "expanded")
                XCTAssertTrue(editor.isHittable)
                attach(app, named: "\(device)-drag-open-\(cycle)")

                advanceDock()
                expectation(for: NSPredicate { _, _ in
                    abs(header.frame.minY - compactTop) <= 28
                }, evaluatedWith: header)
                waitForExpectations(timeout: 8)
                XCTAssertFalse(search.isHittable, "Collapsed Search must not overlap the tab bar.")
                XCTAssertFalse(editor.exists, "Collapsed Search must not take accessibility focus.")
                XCTAssertGreaterThan(header.frame.minY, fullTop + 80)
                XCTAssertEqual(header.frame.minY, compactTop, accuracy: 28)
                XCTAssertEqual(header.frame.height, originalHeight, accuracy: 1)
                XCTAssertEqual(header.label, originalLabel)
                XCTAssertEqual(stage.value as? String, "compact")
                attach(app, named: "\(device)-drag-closed-\(cycle)")
            } else {
                dragHeader(header, by: -360)
                XCTAssertTrue(search.waitForExistence(timeout: 8), "Expanding the panel must reveal Search.")
                XCTAssertEqual(header.label, originalLabel)
                XCTAssertEqual(header.frame.height, originalHeight, accuracy: 1)
                let openTop = header.frame.minY
                XCTAssertLessThan(openTop, compactTop - 80, "The menu must physically expand after an upward drag.")
                attach(app, named: "\(device)-drag-open-\(cycle)")

                let headerFrame = header.frame
                let screen = app.frame
                let downwardDistance = min(
                    compactTop - headerFrame.minY + 70,
                    screen.maxY - headerFrame.midY - 24)
                XCTAssertGreaterThan(downwardDistance, 100)
                dragHeader(header, by: downwardDistance)
                expectation(for: NSPredicate { _, _ in
                    abs(header.frame.minY - compactTop) <= 28
                }, evaluatedWith: header)
                waitForExpectations(timeout: 8)
                XCTAssertFalse(search.isHittable, "Collapsed Search must not overlap the tab bar.")
                XCTAssertFalse(editor.exists, "Collapsed Search must not take accessibility focus.")
                XCTAssertGreaterThan(header.frame.minY, openTop + 80)
                XCTAssertEqual(header.frame.minY, compactTop, accuracy: 28)
                XCTAssertEqual(header.frame.height, originalHeight, accuracy: 1)
                attach(app, named: "\(device)-drag-closed-\(cycle)")
            }
        }

        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 8))
        XCTAssertEqual(tabs.buttons.count, 4) // Upcoming, History, Stats, Add trip
        func selectTab(_ index: Int) {
            let button = tabs.buttons.element(boundBy: index)
            #if targetEnvironment(macCatalyst)
            button.click()
            #else
            button.tap()
            #endif
        }
        selectTab(2) // Stats
        XCTAssertTrue(search.waitForNonExistence(timeout: 8), "Stats must remove journey search.")
        selectTab(0) // Upcoming (hosts search)
        if !search.exists {
            if isDocked && stage.value as? String == "compact" {
                advanceDock()
            } else if !isDocked {
                dragHeader(header, by: -360)
            }
        }
        XCTAssertTrue(search.waitForExistence(timeout: 8), "Tabs must still work after repeated drags.")
    }

    private func dragHeader(_ header: XCUIElement, by verticalDistance: CGFloat) {
        let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #if targetEnvironment(macCatalyst)
        start.click(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: verticalDistance)))
        #else
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: verticalDistance)))
        #endif
    }

    /// This test is intentionally skipped unless the simulator's real system
    /// setting is enabled. Set it with `xcrun simctl spawn booted defaults write
    /// com.apple.Accessibility ReduceMotionEnabled -bool true` and restore it
    /// afterwards (the retired helper is `git show 75031837:ios/tools/verify-reduce-motion-ui.sh`);
    /// an app-only launch variable
    /// cannot change SwiftUI's read-only accessibility environment.
    func testSystemReduceMotionPathRemainsReachable() throws {
        let app = launch(
            tab: "search", stage: "expanded", reportsReduceMotion: true)
        let header = element("panelHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))

        let systemState = header.value as? String
        try XCTSkipUnless(
            systemState == "enabled",
            "System Reduce Motion is disabled; enable it on the simulator first.")

        XCTAssertTrue(element("journeySearchField", in: app).waitForExistence(timeout: 8))
    }

    func testLandscapeUsesReachableSidebarChrome() throws {
        try XCTSkipUnless(
            UIDevice.current.userInterfaceIdiom == .pad,
            "Landscape sidebar coverage belongs to iPad; iPhone remains portrait-only.")
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }

        let app = launch(tab: "all", stage: "expanded")
        XCTAssertTrue(element("panelHeader", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(
            element("mapNetworkToggle", in: app).waitForExistence(timeout: 8),
            """
                The map rail must still be reachable. Asserted on a real control \
                rather than on the rail's container: a container identifier \
                propagates onto every button inside it and hides their own, so \
                `MapControlBar` no longer sets one.
                """)
    }

    func testPhoneMapRailStaysAboveMenu() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)

        for stage in ["compact", "medium"] {
            let app = launch(tab: "all", stage: stage)
            let header = element("panelHeader", in: app)
            XCTAssertTrue(header.waitForExistence(timeout: 8))
            assertMapRailAboveMenu(in: app, header: header)
            attach(app, named: "map-rail-\(stage)")

            let originalTop = header.frame.minY
            dragHeader(header, by: stage == "compact" ? -220 : 320)
            let moved = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    abs(header.frame.minY - originalTop) > 80
                }, object: header)
            XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 8), .completed)
            assertMapRailAboveMenu(in: app, header: header)
            attach(app, named: "map-rail-\(stage)-after-drag")
            app.terminate()
        }
    }

    private func assertMapRailAboveMenu(in app: XCUIApplication, header: XCUIElement) {
        for identifier in [
            "mapNetworkToggle", "mapRoutesToggle", "mapLayersButton",
            "mapInfoButton", "mapLocateToggle",
        ] {
            let control = element(identifier, in: app)
            let clearOfMenu = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    control.exists && control.isHittable
                        && !control.frame.isEmpty
                        && app.frame.insetBy(dx: -1, dy: -1).contains(control.frame)
                        // The menu surface starts above its inset title text.
                        && control.frame.maxY <= header.frame.minY - 24
                }, object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [clearOfMenu], timeout: 8), .completed,
                           "\(identifier) \(control.frame) must stay above menu header \(header.frame).")
        }
    }

    /// A row opens its matching separate menu and returns to the same list.
    func testAllJourneyRowsOpenTheirMatchingJourney() {
        let app = launch(
            tab: "all", stage: "expanded", sample: "train-store")

        for id in [
            "journey_A9554752F257CDA52831A6C0EED248AF",
            "journey_923A26BB27C37BDF1717F1E4F21D5AF2",
        ] {
            let row = element("journeyRow-\(id)", in: app)
            XCTAssertTrue(
                row.waitForExistence(timeout: 20),
                "The bundled journey \(id) never appeared in All Journeys.")
            XCTAssertFalse(row.label.contains("stops"), "The list card should contain ticket information only.")
            if id == "journey_A9554752F257CDA52831A6C0EED248AF" {
                XCTAssertTrue(row.label.contains("16:14"))
                XCTAssertTrue(row.label.contains("17:06"))
                XCTAssertFalse(row.label.contains("阪和線"))
                XCTAssertFalse(row.label.contains("Hanwa"))
                attach(app, named: "journey-ticket-summary")
            }
            row.tap()

            XCTAssertTrue(
                element("selectedJourney-\(id)", in: app).waitForExistence(timeout: 8),
                "Selecting \(id) must show that journey rather than another record.")

            let back = element("journeyBackToList", in: app)
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            let title = element("selectedJourney-\(id)", in: app)
            XCTAssertLessThan(title.frame.minY, back.frame.maxY,
                              "The vehicle title must stay on the logo's header row.")
            attach(app, named: "journey-logo-side-title-\(id)")
            back.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 8))
        }
    }

    /// List-origin trips share the current panel height until the first drag.
    /// Measure the actual four-action stop rather than a fixed device height.
    private func lowerTrip(_ app: XCUIApplication, title: XCUIElement) {
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 8))
        let screen = app.frame
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.width / 2, dy: close.frame.midY - screen.minY))
        start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96)),
                    withVelocity: .fast, thenHoldForDuration: 0)
        let lowered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            title.exists && title.frame.minY > screen.midY && close.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [lowered], timeout: 8), .completed)
        let primary = app.buttons["journeyPrimaryAction"].firstMatch
        for id in ["journeyPrimaryAction", "journeyMenuEdit", "rideGroups", "journeyMoreActions"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5), id)
            XCTAssertTrue(screen.contains(button.frame), id)
            XCTAssertEqual(button.frame.midY, primary.frame.midY, accuracy: 2)
            XCTAssertLessThan(screen.maxY - button.frame.maxY, 80)
        }
    }

    /// Travel past the midpoint of the actual sheet. A fixed 330 pt pull
    /// falls short on Max phones and leaves settling up to release velocity.
    private func raiseTrip(_ app: XCUIApplication, title: XCUIElement) {
        let close = app.buttons["journeyBackToList"].firstMatch
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 8))
        let screen = app.frame
        let grip = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.width / 2, dy: close.frame.midY - screen.minY))
        grip.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        let raised = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            title.exists && title.frame.minY < screen.minY + screen.height * 0.25 && close.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [raised], timeout: 8), .completed)
    }

    func testJourneyFocusLowersMenuAndFitsAboveItsLowestEdge() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "all", stage: "expanded", sample: "train-store",
                         launchArguments: ["-interface-language", "en"])
        // Exercise the short same-line Mishima–Numazu journey. The primary
        // action assertion below prevents a partial route from standing in
        // for the actual Locate action.
        let id = "journey_A3CFCBD90A222CC4066ACAF20A6C06C2"
        let row = element("journeyRow-\(id)", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let title = element("selectedJourney-\(id)", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertLessThan(title.frame.minY, app.frame.height * 0.25)
        lowerTrip(app, title: title)
        let lowestTop = title.frame.minY

        // Editing can temporarily remove the presented menu from view.
        element("journeyMenuEdit", in: app).tap()
        XCTAssertTrue(element("newTripForm", in: app).waitForExistence(timeout: 8))
        element("newTripCancel", in: app).tap()
        XCTAssertTrue(title.waitForExistence(timeout: 8))

        raiseTrip(app, title: title)
        let status = element("railMapRenderStatus", in: app)
        func metric(_ name: String) -> Double {
            let prefix = name + ":"
            guard let field = status.label.split(separator: ";").first(where: { $0.hasPrefix(prefix) }),
                  let value = Double(field.dropFirst(prefix.count)) else { return -1 }
            return value
        }
        let focus = element("journeyPrimaryAction", in: app)
        XCTAssertEqual(focus.label, "Locate route", "This regression must exercise the actual locate action.")
        let priorFit = metric("fitRevision")
        XCTAssertGreaterThanOrEqual(priorFit, 0)
        focus.tap()
        let lowered = expectation(
            for: NSPredicate { _, _ in title.exists && title.frame.minY >= lowestTop - 3 },
            evaluatedWith: app)
        wait(for: [lowered], timeout: 8)
        XCTAssertTrue(element("journeyBackToList", in: app).exists)
        attach(app, named: "journey-focus-lowest-menu")

        let focused = expectation(for: NSPredicate { _, _ in
            metric("fitRevision") > priorFit && metric("focusRevision") >= 1
        }, evaluatedWith: app)
        wait(for: [focused], timeout: 15)
        // Framing includes the whole covering panel plus the map margin.
        let covered = app.frame.maxY - title.frame.minY
        XCTAssertGreaterThanOrEqual(metric("focusBottom"), Double(covered))
        XCTAssertLessThan(metric("focusBottom"), Double(covered + 85))

        element("journeyBackToList", in: app).tap()
        let header = element("panelHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["journeyGroupsButton"].firstMatch.wait(for: \.isHittable,
                                                                         toEqual: true, timeout: 8))
        XCTAssertGreaterThan(header.frame.minY, app.frame.height * 0.35,
                             "The resident list must remain lowered after Locate.")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable)
    }

    func testExpandedMenuSlidesAwayWhenJourneyCardOpens() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "all", stage: "expanded", sample: "train-store", mapGestures: true)
        let header = element("panelHeader", in: app)
        let row = element("journeyRow-journey_A9554752F257CDA52831A6C0EED248AF", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        let groups = app.buttons["journeyGroupsButton"].firstMatch
        XCTAssertTrue(groups.wait(for: \.isHittable, toEqual: true, timeout: 8))
        let originalTop = header.frame.minY
        XCTAssertLessThan(originalTop, app.frame.height * 0.25)

        for _ in 0..<2 {
            row.tap()
            let close = element("journeyBackToList", in: app)
            let title = element("selectedJourney-journey_A9554752F257CDA52831A6C0EED248AF", in: app)
            XCTAssertTrue(close.waitForExistence(timeout: 8))
            XCTAssertTrue(close.isHittable)
            XCTAssertLessThan(abs(close.frame.midY - originalTop), close.frame.height,
                              "The Trip must expand at the source panel's full height.")
            XCTAssertFalse(header.exists && header.isHittable)
            XCTAssertFalse(groups.exists && groups.isHittable)
            XCTAssertFalse(app.tabBars.firstMatch.exists && app.tabBars.firstMatch.isHittable)
            lowerTrip(app, title: title)
            let map = element("railMapGestureTarget", in: app)
            XCTAssertTrue(map.waitForExistence(timeout: 8))
            let mapPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            mapPoint.press(forDuration: 0.1, thenDragTo: mapPoint.withOffset(CGVector(dx: 30, dy: 20)))
            XCTAssertTrue(close.isHittable)
            attach(app, named: "expanded-menu-hidden-behind-journey")

            raiseTrip(app, title: title)
            XCTAssertLessThan(abs(close.frame.midY - originalTop), close.frame.height)
            close.tap()
            let restored = expectation(for: NSPredicate { _, _ in
                // The heading is static text. Verify its actual frame and
                // hit-test the live header control beside it.
                header.exists && abs(header.frame.minY - originalTop) < 3
                    && groups.isHittable && app.tabBars.firstMatch.isHittable
            }, evaluatedWith: app)
            wait(for: [restored], timeout: 8)
            XCTAssertTrue(row.isHittable)
        }
    }

    func testJourneyMenuHasNoTabBarAndRestoresOriginalList() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch(tab: "all", stage: "medium", sample: "train-store")
        let header = element("panelHeader", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        let title = header.label
        let height = header.frame.height
        for id in ["journey_A9554752F257CDA52831A6C0EED248AF", "journey_923A26BB27C37BDF1717F1E4F21D5AF2"] {
            let row = element("journeyRow-\(id)", in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 20))
            row.tap()
            XCTAssertTrue(element("selectedJourney-\(id)", in: app).waitForExistence(timeout: 8))
            XCTAssertFalse(app.tabBars.firstMatch.isHittable)
            XCTAssertTrue(element("journeyMenuEdit", in: app).isHittable)
            attach(app, named: "independent-menu-\(id)")
            element("journeyMenuEdit", in: app).tap()
            XCTAssertTrue(element("newTripForm", in: app).waitForExistence(timeout: 8))
            element("newTripCancel", in: app).tap()
            XCTAssertTrue(element("journeyBackToList", in: app).waitForExistence(timeout: 8))
            element("journeyBackToList", in: app).tap()
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            XCTAssertEqual(header.label, title)
            XCTAssertEqual(header.frame.height, height, accuracy: 1)
            XCTAssertTrue(app.tabBars.firstMatch.isHittable)
        }
    }

    func testJourneyCardResizesAndOnlyClosesWithX() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launch(tab: "all", stage: "medium", sample: "train-store")
        let id = "journey_A9554752F257CDA52831A6C0EED248AF"
        let row = element("journeyRow-\(id)", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let title = element("selectedJourney-\(id)", in: app)
        let close = element("journeyBackToList", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertTrue(close.isHittable)
        let compactTop = title.frame.minY
        attach(app, named: "journey-original-card-compact")

        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -330)))
        let expanded = expectation(
            for: NSPredicate { _, _ in title.exists && title.frame.minY < compactTop - 80 },
            evaluatedWith: app)
        wait(for: [expanded], timeout: 8)
        attach(app, named: "journey-original-card-expanded")

        for _ in 0..<2 {
            let top = title.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            top.press(forDuration: 0.1, thenDragTo: app.coordinate(
                withNormalizedOffset: CGVector(dx: 0.3, dy: 0.94)))
            XCTAssertTrue(close.waitForExistence(timeout: 5),
                          "Dragging down must resize the card without dismissing it.")
        }
        let outside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        outside.tap()
        XCTAssertTrue(close.exists, "Tapping the map must keep the journey card open.")
        attach(app, named: "journey-original-card-after-downward-drags")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8))
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.isHittable)
    }

    func testWideIPadDocksThePhoneMenu() throws {
        try XCTSkipUnless(
            UIDevice.current.userInterfaceIdiom == .pad,
            "The docked-card composition is an iPad wide-window assertion.")

        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }

        let app = launch(
            tab: "all", stage: "expanded", sample: "train-store",
            camera: "35.68,139.75,0.12")
        // Wait for the docked composition to actually be on screen before
        // asserting the sidebar's absence — checked first, `exists` on a
        // still-launching app is false whether or not the sidebar is gone,
        // which would pass even if the removal regressed.
        XCTAssertTrue(element("panelHeader", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(
            element("workspaceSidebar", in: app).exists,
            "The native three-column sidebar is removed; a wide iPad window docks the card.")
        XCTAssertTrue(element("mapNetworkToggle", in: app).exists)

        // The docked card forces `.horizontalSizeClass` to `.compact` so its
        // `TabView` renders the phone's bottom tab bar rather than iPadOS's
        // top capsule — two icon tabs, not a `List` sidebar and not a
        // capsule with no bar at all.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8))
        XCTAssertEqual(tabBar.buttons.count, 4) // Upcoming, History, Stats, Add trip

        tabBar.buttons.element(boundBy: 0).tap() // Upcoming hosts the search field
        XCTAssertTrue(
            element("journeySearchField", in: app).waitForExistence(timeout: 8),
            "Tapping the docked card's own tab bar must update the shared map's content.")

        // The same resident menu can retract to its header and reopen without
        // losing the selected destination. The map remains usable throughout.
        let toggle = element("dockPanelToggle", in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        assertSearchAcceptsInput(in: app)
        attach(app, named: "ipad-menu-expanded")
        toggle.tap()
        let compact = NSPredicate(format: "value == %@", "compact")
        expectation(for: compact, evaluatedWith: toggle)
        waitForExpectations(timeout: 8)
        let search = element("journeySearchField", in: app)
        // The stage value changes before UIKit finishes updating its hosted
        // text field and accessibility snapshot. Wait for the UI invariant,
        // retaining the same non-hittable requirement and a bounded timeout.
        let hiddenSearch = NSPredicate { _, _ in !search.isHittable }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: hiddenSearch, object: search)], timeout: 8), .completed,
            "Compact menus must keep Search clear of the tab bar.")
        XCTAssertFalse(search.isHittable)
        if search.exists { XCTAssertFalse(search.isEnabled) }
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8),
                      "Compact Search must resign keyboard focus.")
        assertNetworkToggleResponds(in: app)
        attach(app, named: "ipad-menu-retracted")

        toggle.tap()
        XCTAssertTrue(
            element("journeySearchField", in: app).waitForExistence(timeout: 8),
            "Reopening the resident menu must restore its Search destination.")
        assertNetworkToggleResponds(in: app)
        assertSearchAcceptsInput(in: app, text: " Station", expected: "Tokyo Station")
        attach(app, named: "ipad-menu-reopened")
    }

    func testWideIPadCompactMenuReopens() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        // Run this invariant at both standard text and the simulator's real
        // accessibility content_size; both must reveal a usable destination.
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }

        let app = launch(tab: "search", stage: "compact")
        let toggle = element("dockPanelToggle", in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "compact")
        toggle.tap()
        expectation(for: NSPredicate(format: "value != %@", "compact"), evaluatedWith: toggle)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(element("journeySearchField", in: app).waitForExistence(timeout: 8))
        assertSearchAcceptsInput(in: app)
        attach(app, named: "ipad-compact-menu-reopened")
    }

    private func assertSearchAcceptsInput(
        in app: XCUIApplication, text: String = "Tokyo", expected: String = "Tokyo"
    ) {
        let field = element("journeySearchField", in: app)
        let ready = NSPredicate(format: "isEnabled == true AND isHittable == true")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: ready, object: field)], timeout: 8), .completed,
            "Expanded Search must become enabled and hittable.")
        XCTAssertTrue(field.isEnabled)
        XCTAssertTrue(field.isHittable)
        XCTAssertGreaterThan(field.frame.height, 0)
        XCTAssertLessThanOrEqual(field.frame.height, 64,
                                 "Search must not inherit the full viewport accessibility frame.")
        field.tap()
        field.typeText(text)
        XCTAssertEqual(field.value as? String, expected,
                       "The reopened native text field must accept input.")
    }

    #if targetEnvironment(macCatalyst)
    func testMacUtilityMenusReturnToSameWorkspace() {
        let app = launch(tab: "history", stage: "expanded", sample: "train-store",
                         launchArguments: ["-AppleLanguages", "(en)", "-interface-language", "en"])
        let menu = element("utilityMenuButton", in: app)
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 30))
        let start = menu.frame
        for (id, name) in [("utilitySettingsButton", "Settings"), ("utilityDataButton", "Data Library")] {
            menu.click()
            let command = app.menuItems.matching(NSPredicate(
                format: "identifier == %@ OR label == %@", id, name)).firstMatch
            XCTAssertTrue(command.waitForExistence(timeout: 8))
            command.click()
            let close = element("utilityCloseButton", in: app)
            XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
            attach(app, named: id)
            close.click()
            XCTAssertTrue(close.waitForNonExistence(timeout: 10))
            XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertEqual(menu.frame.midY, start.midY, accuracy: 1)
        }
    }

    #endif

    private func attach(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func assertNetworkToggleResponds(in app: XCUIApplication) {
        let toggle = app.buttons["mapNetworkToggle"]
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        let original = toggle.isSelected
        for selected in [!original, original] {
            EditorUITestSupport.tap(toggle, in: app)
            let changed = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in
                    (object as? XCUIElement)?.isSelected == selected
                }, object: toggle)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 8), .completed)
            let field = selected ? "network:rendered" : "network:hidden"
            let rendered = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in
                    guard let value = (object as? XCUIElement)?.label else { return false }
                    return value.split(separator: ";").contains(Substring(field))
                }, object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 8), .completed,
                           "The map must render the layer selected from its visible control.")
        }
    }

    private func launch(
        tab: String,
        stage: String,
        selectedJourney: String? = nil,
        sample: String? = nil,
        camera: String? = nil,
        hiddenLayers: String? = nil,
        mapGestures: Bool = false,
        reportsReduceMotion: Bool = false,
        launchArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        if ProcessInfo.processInfo.environment[UITestLaunchConfiguration.Key.tabBarProbe.rawValue] == "1" {
            app.uiTestLaunch[.tabBarProbe] = "1"
        }
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.tab] = tab
        app.uiTestLaunch[.statsRegion] = "all"
        app.uiTestLaunch[.stage] = stage
        if let selectedJourney {
            app.uiTestLaunch[.select] = selectedJourney
        }
        if let sample {
            app.uiTestLaunch[.sample] = sample
        }
        if let camera {
            app.uiTestLaunch[.camera] = camera
        }
        if let hiddenLayers { app.uiTestLaunch[.layers] = hiddenLayers }
        if mapGestures { app.uiTestLaunch[.gestureTarget] = "1" }
        if reportsReduceMotion {
            app.uiTestLaunch[.reportReduceMotion] = "1"
        }
        app.launchArguments += launchArguments
        UITestLaunchSupport.launch(app)
        return app
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}

/// The screenshot importer, as far as a test can drive it.
///
/// It stops at the picker. Everything past that point — recognising the text,
/// parsing it, resolving the stations — is covered by `TransferGuideTests` in
/// RailCore, which can be handed a layout directly instead of a photograph.
/// What only a launched app can answer is whether the door is there and
/// whether the room behind it renders, and that is what this asks.
@MainActor
final class TransferGuideImportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTheScreenshotImporterOpensFromTheAddTripMenu() {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.stage] = "expanded"
        UITestLaunchSupport.launch(app)

        // The importer now lives in the Add trip menu (the tab bar's
        // search-role button), not in the Data Library.
        var addTrip = app.tabBars.buttons["Add trip"]
        if !addTrip.waitForExistence(timeout: 10) { addTrip = app.buttons["Add trip"] }
        XCTAssertTrue(addTrip.waitForExistence(timeout: 10), "the Add trip button is not reachable")
        addTrip.tap()

        let entry = app.descendants(matching: .any)
            .matching(identifier: "addTripGuide").firstMatch
        XCTAssertTrue(
            entry.waitForExistence(timeout: 8),
            "the screenshot importer is not offered in the Add trip menu")
        entry.tap()

        // Both doors, because they are the only two ways in and a reader who
        // keeps screenshots in Files rather than Photos needs the second one.
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(identifier: "guidePhotoPicker").firstMatch
                .waitForExistence(timeout: 8),
            "the importer opened without a way to choose a screenshot")
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(identifier: "guideFilePicker").firstMatch.exists,
            "the importer offers no way to choose an image file")
    }
}
