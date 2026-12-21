import RailPresentation
import Foundation
import XCTest

@MainActor
final class JourneySharingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testLongJourneyCardPreviewsOneImageForAllStationModesAndReturnsToSameJourney() {
        // A clearly synthetic pending record exercises a 217-row tall image.
        // It is neither production sample data nor railway/timetable evidence.
        let id = "20260729_05_sunrise_izumo"
        let app = launch(journeyID: id, syntheticLongRecord: true)
        let row = element("journeyRow-\(id)", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 60), app.debugDescription)
        row.tap()
        let selected = element("selectedJourney-\(id)", in: app)
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        let originalTitle = selected.label

        let share = element("journeyShareButton", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertTrue(share.isHittable, "An opened journey card must expose its share button.")
        share.tap()
        exerciseAllStationModes(in: app, validatesSunrise: true)
        closeShare(in: app)

        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertEqual(selected.label, originalTitle)
        XCTAssertTrue(share.isHittable)
        element("journeyBackToList", in: app).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["journeySearchField"].value as? String, id)
    }

    func testJourneyMenuPreviewsAllStationModesAndReturnsToSameJourney() {
        let id = "journey_A9554752F257CDA52831A6C0EED248AF"
        let app = launch(journeyID: id)
        let row = element("journeyRow-\(id)", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 60), app.debugDescription)
        #if targetEnvironment(macCatalyst)
        row.rightClick()
        let information = app.menuItems["journey_information"]
        #else
        row.press(forDuration: 1)
        let information = app.buttons["Journey information"]
        #endif
        XCTAssertTrue(information.waitForExistence(timeout: 5))
        information.tap()
        let selected = element("selectedJourney-\(id)", in: app)
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        let originalTitle = selected.label
        let share = element("journeyShareButton", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertTrue(share.isHittable)
        share.tap()
        exerciseAllStationModes(in: app)
        closeShare(in: app)

        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertTrue(share.isHittable)
        XCTAssertEqual(selected.label, originalTitle)
    }

    private func exerciseAllStationModes(
        in app: XCUIApplication, validatesSunrise: Bool = false
    ) {
        XCTAssertTrue(element("shareComposerRoot", in: app).waitForExistence(timeout: 10))
        let picker = element("shareStopsPicker", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 10), app.debugDescription)
        var counts = [Int]()
        for mode in ["Ends only", "Stops", "All stations"] {
            let choice = picker.buttons[mode]
            XCTAssertTrue(choice.exists)
            if !choice.isSelected { choice.tap() }
            XCTAssertTrue(choice.isSelected)
            let preview = element("sharePreview", in: app)
            XCTAssertTrue(preview.waitForExistence(timeout: 30), app.debugDescription)
            let text = preview.value as? String ?? ""
            XCTAssertFalse(text.isEmpty, "The preview must expose the card's text.")
            XCTAssertFalse(text.contains("Japan Train Map"))
            XCTAssertFalse(text.contains("—"))
            XCTAssertFalse(text.localizedCaseInsensitiveContains("unknown"))
            counts.append(text.split(separator: "\n").count)
            if validatesSunrise {
                XCTAssertTrue(text.contains("10:00 (+1)"))
                XCTAssertFalse(text.contains("34:00"))
                XCTAssertEqual(text.contains("UI合成通過202"), mode == "All stations")
                if mode == "Ends only" { XCTAssertFalse(text.contains("岡山")) }
            }
        }
        XCTAssertLessThan(counts[0], counts[1])
        XCTAssertLessThan(counts[1], counts[2])
        let names = app.switches["shareLineNamesToggle"].firstMatch
        XCTAssertTrue(names.exists)
        if !validatesSunrise {
            let network = app.switches["shareNetworkToggle"].firstMatch
            XCTAssertTrue(network.waitForExistence(timeout: 10))
            flipSwitch(network)
            flipSwitch(names)
            flipSwitch(names)
        }
        XCTAssertTrue(exportAndExpectShareSheet(in: app), app.debugDescription)
        dismissShareSheet(in: app)
    }

    private func flipSwitch(_ control: XCUIElement) {
        let before = control.value as? String
        XCTAssertNotNil(before)
        #if targetEnvironment(macCatalyst)
        control.tap()
        #else
        // A wide iPad row exposes the label and switch as one AX element.
        // Hit the centre of the trailing switch even when the row spans 400pt.
        let x = max(0.5, 1 - 26 / max(1, control.frame.width))
        control.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        #endif
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard control.exists, let value = control.value as? String else { return false }
            return value != before
        }, object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    #if targetEnvironment(macCatalyst)
    func testSharePreviewOpensAndClosesWithPointer() {
        exerciseSharePreview()
    }
    #else
    func testSharePreviewOpensFullScreenZoomsAndCloses() {
        exerciseSharePreview()
    }
    #endif

    private func activate(_ control: XCUIElement) {
        #if targetEnvironment(macCatalyst)
        control.click()
        #else
        control.tap()
        #endif
    }

    private func exerciseSharePreview() {
        let id = "journey_A9554752F257CDA52831A6C0EED248AF"
        let app = launch(journeyID: id)
        let row = element("journeyRow-\(id)", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 60), app.debugDescription)
        #if targetEnvironment(macCatalyst)
        row.rightClick()
        let information = app.menuItems["journey_information"]
        #else
        row.press(forDuration: 1)
        let information = app.buttons["Journey information"]
        #endif
        XCTAssertTrue(information.waitForExistence(timeout: 5))
        activate(information)
        let share = element("journeyShareButton", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        activate(share)

        let preview = element("sharePreview", in: app)
        XCTAssertTrue(preview.waitForExistence(timeout: 30), app.debugDescription)
        let spoken = preview.value as? String
        activate(preview)

        let zoom = element("sharePreviewZoom", in: app)
        XCTAssertTrue(zoom.waitForExistence(timeout: 30), app.debugDescription)
        func sample() -> [String] {
            let values = (zoom.value as? String ?? "").components(separatedBy: "|")
            print("ZOOM_SAMPLE", values.prefix(5).joined(separator: "|"))
            XCTAssertGreaterThanOrEqual(values.count, 6)
            return values + Array(repeating: "", count: 6)
        }
        let initial = sample()
        XCTAssertEqual(initial[5], spoken)
        let opening = Double(initial[0]) ?? 0
        let minimum = Double(initial[1]) ?? 0
        let maximum = Double(initial[2]) ?? 0
        XCTAssertGreaterThan(minimum, 0)
        XCTAssertGreaterThanOrEqual(opening, minimum)
        XCTAssertGreaterThanOrEqual(maximum, opening * 3.99)
        #if !targetEnvironment(macCatalyst)
        zoom.pinch(withScale: 3, velocity: 2)
        XCTAssertGreaterThan(Double(sample()[0]) ?? 0, opening * 1.1)
        // The simulator clamps touch paths to the available display.
        // Reach each edge first, then deliberately pull beyond that edge.
        func reach(_ limit: Double, scale: CGFloat, velocity: CGFloat) {
            // A 13-inch iPad advances only ~1.3x per requested 3x pinch.
            var previous = Double.infinity
            for _ in 0..<10 {
                guard let value = Double(sample()[0]) else { return XCTFail("Missing zoom scale") }
                let distance = abs(value - limit)
                if distance <= 0.02 { return }
                XCTAssertLessThan(distance, previous, "Pinch stalled or moved away from the limit")
                previous = distance
                zoom.pinch(withScale: scale, velocity: velocity)
            }
            XCTAssertEqual(Double(sample()[0]) ?? 0, limit, accuracy: 0.02)
        }
        reach(maximum, scale: 3, velocity: 2)
        zoom.pinch(withScale: 1.6, velocity: 1)
        let high = sample()
        XCTAssertEqual(high[3], "true")
        XCTAssertEqual(Double(high[0]) ?? 0, maximum, accuracy: 0.02)
        reach(minimum, scale: 0.2, velocity: -2)
        zoom.pinch(withScale: 0.5, velocity: -1)
        let low = sample()
        XCTAssertEqual(low[4], "true")
        XCTAssertEqual(Double(low[0]) ?? 0, minimum, accuracy: 0.02)
        #endif
        XCTAssertTrue(zoom.exists)

        let close = element("sharePreviewCloseButton", in: app)
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        activate(close)
        XCTAssertTrue(zoom.waitForNonExistence(timeout: 10))
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        closeShare(in: app)
    }

    private func closeShare(in app: XCUIApplication) {
        #if targetEnvironment(macCatalyst)
        // Catalyst exposes the cancellation action in the native window toolbar.
        let close = app.toolbars.buttons["Cancel"].firstMatch
        #else
        let close = element("shareCloseButton", in: app)
        #endif
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        activate(close)
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
    }


    /// Taps the composer's export button and waits for the system share sheet
    /// (UIActivityViewController), tolerating the several shapes it takes
    /// across iOS versions. Returns true once it is on screen.
    private func exportAndExpectShareSheet(in app: XCUIApplication) -> Bool {
        let export = element("shareImageButton", in: app)
        XCTAssertTrue(export.waitForExistence(timeout: 30))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in export.isEnabled }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 60), .completed)
        export.tap()
        let sheet = NSPredicate { _, _ in
            app.otherElements["ActivityListView"].exists
                || app.buttons["Copy"].exists
                || app.buttons["Save Image"].exists
                || app.sheets.firstMatch.exists
                || app.collectionViews.matching(identifier: "ActivityListView").firstMatch.exists
        }
        let shown = XCTNSPredicateExpectation(predicate: sheet, object: nil)
        return XCTWaiter.wait(for: [shown], timeout: 90) == .completed
    }

    private func dismissShareSheet(in app: XCUIApplication) {
        // On iPhone the underlying composer stays in the accessibility tree
        // while the system activity sheet expands. Wait for actual hit testing.
        let close = app.buttons["header.closeButton"].firstMatch
        if close.waitForExistence(timeout: 5), close.isHittable { close.tap() }
        let cancel = app.buttons["shareCloseButton"].firstMatch
        if !cancel.wait(for: \.isHittable, toEqual: true, timeout: 4) {
            app.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 10),
                      "Dismissing the system activity sheet must expose the composer.")
    }

    private func launch(journeyID: String, syntheticLongRecord: Bool = false) -> XCUIApplication {
        #if !targetEnvironment(macCatalyst)
        XCUIDevice.shared.orientation = .portrait
        #endif
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-interface-language", "en", "-probeShareZoom"]
        app.uiTestLaunch[.sample] = "train-store"
        if syntheticLongRecord {
            app.uiTestLaunch[.storeBase64] = syntheticLongJourney()
        }
        app.uiTestLaunch[.tab] = "search"
        app.uiTestLaunch[.query] = journeyID
        app.uiTestLaunch[.stage] = "expanded"
        UITestLaunchSupport.launch(app)
        return app
    }

    private func syntheticLongJourney() -> String {
        let calls = ["沼津", "富士", "静岡", "浜松", "姫路", "岡山", "倉敷",
                     "備中高梁", "新見", "米子", "安来", "松江", "宍道", "出雲市"]
        var stops: [[String: Any]] = []
        for (index, name) in calls.enumerated() {
            var stop: [String: Any] = [
                "name": name, "ride_segment": true,
                "stop_type": index == 0 ? "origin" : index == calls.count - 1 ? "destination" : "passenger_stop",
            ]
            if index == 0 { stop["departure"] = "23:16" }
            if index == calls.count - 1 { stop["arrival"] = "34:00" }
            stops.append(stop)
            if index == 0 {
                for row in 0..<203 {
                    stops.append([
                        "name": row == 0 ? "片浜" : String(format: "UI合成通過%03d", row),
                        "stop_type": "pass_through", "ride_segment": true,
                    ])
                }
            }
        }
        XCTAssertEqual(stops.count, 217, "The rendering stress input must remain tall.")
        let train: [String: Any] = [
            "id": "20260729_05_sunrise_izumo", "date": "2026-07-29",
            "number": "サンライズ出雲（UI合成記録）（5031M/4031M）", "train_type": "寝台特急",
            "company": "JR東海/JR西日本", "origin": "沼津", "destination": "出雲市",
            "direction": "unknown", "visible": true, "stops": stops,
            "route_confirmation": "pending",
            "notes": "UI-only synthetic rendering fixture; no timetable or physical railway evidence. 岡山まで5031M",
        ]
        let store: [String: Any] = ["schema_version": "1.3", "trains": [train]]
        return try! JSONSerialization.data(withJSONObject: store, options: [.sortedKeys]).base64EncodedString()
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
