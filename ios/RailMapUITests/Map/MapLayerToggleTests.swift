import RailPresentation
import XCTest

/// The two switches the map is toggled with most, and the master/subordinate
/// relationship between them.
///
/// These assert on the CONTROLS rather than on pixels — a UI test cannot see
/// whether a station dot is drawn — so each one also attaches a screenshot.
/// The assertion catches a control that stopped working; the attachment is
/// what a person looks at to see that the map actually changed.
@MainActor
final class MapLayerToggleTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        await MainActor.run {
            UITestLaunchSupport.orientDevice(.portrait)
        }
    }

    /// 列車経路 is reachable from the rail, and reports its own state.
    func testTrainRoutesToggleLivesOnTheRail() {
        let app = launch()
        let routes = app.buttons["mapRoutesToggle"]
        XCTAssertTrue(
            routes.waitForExistence(timeout: 12),
            "列車経路 must be a control on the map rail, not only inside the layers sheet.")
        XCTAssertTrue(routes.isSelected, "It starts on, with every ride drawn.")
        attach(app, named: "01-routes-on")

        routes.tap()
        // The selected trait is the accessibility half of §10.5's rule that a
        // state may not be carried by colour alone; if it does not clear, the
        // switch moved the map without telling anyone who cannot see the tint.
        XCTAssertTrue(
            waitFor(timeout: 6) { !routes.isSelected },
            "Turning 列車経路 off must clear the control's selected trait.")
        attach(app, named: "02-routes-off")

        routes.tap()
        XCTAssertTrue(waitFor(timeout: 6) { routes.isSelected })
    }

    /// With 列車経路 off, the three ride-marker switches are disabled rather
    /// than silently ignored — `MapLayers.routes` is their master.
    func testRideMarkerSwitchesFollowTheirMaster() {
        let app = launch()
        let routes = app.buttons["mapRoutesToggle"]
        XCTAssertTrue(routes.waitForExistence(timeout: 12))
        routes.tap()

        app.buttons["mapLayersButton"].tap()
        let stops = revealSwitch("layerStops", in: app)
        XCTAssertTrue(stops.exists, "the ridden-layer switches were not reachable in the layers sheet")
        XCTAssertFalse(
            stops.isEnabled,
            "With 列車経路 off there are no routes for a stop marker to sit on, so its "
                + "switch must not look operable.")
        attach(app, named: "03-markers-disabled")

        // And back: the master returns, the subordinates come back with the
        // values the reader left them at rather than being reset.
        dismissLayers(app)
        routes.tap()
        app.buttons["mapLayersButton"].tap()
        let restoredStops = revealSwitch("layerStops", in: app)
        XCTAssertTrue(waitFor(timeout: 8) { restoredStops.isEnabled })
        attach(app, named: "04-markers-enabled")
    }

    /// The map owns route visibility; the sheet contains subordinate settings.
    func testRouteVisibilityHasOneControlAndPreservesLayerSettings() {
        let app = launch()
        let routes = app.buttons["mapRoutesToggle"]
        XCTAssertTrue(routes.waitForExistence(timeout: 12))
        routes.tap()
        XCTAssertTrue(waitFor(timeout: 6) { !routes.isSelected })
        app.buttons["mapLayersButton"].tap()
        let stops = revealSwitch("layerStops", in: app)
        XCTAssertTrue(stops.exists)
        XCTAssertFalse(stops.isEnabled)
        XCTAssertFalse(app.switches["layerRoutes"].exists)
        let savedStops = stops.value as? String
        dismissLayers(app)
        routes.tap()
        XCTAssertTrue(waitFor(timeout: 6) { routes.isSelected })
        app.buttons["mapLayersButton"].tap()
        let restoredStops = revealSwitch("layerStops", in: app)
        XCTAssertTrue(restoredStops.isEnabled)
        XCTAssertEqual(restoredStops.value as? String, savedStops)
        dismissLayers(app)
    }

    /// A ride that is not drawn is not a target either.
    ///
    /// `RailMap.setVisible` moves the pick layers with the drawn ones, so a
    /// click over a hidden route hits nothing in the browser. The native tap
    /// index was built from the rides themselves, which do not know whether
    /// they were drawn: with 列車経路 off, a tap on empty basemap opened a
    /// journey card — or the ambiguity chooser, listing journeys none of which
    /// was on screen.
    ///
    /// The first half is the control: without it, "nothing was selected" would
    /// also be the answer when the tap simply stopped landing on a line.
    func testAHiddenRideIsNotSelectable() {
        let drawn = launchOverTokyo(selectingMetro: true)
        XCTAssertTrue(
            tapSelectsARide(drawn, requiringTarget: true),
            "the tap no longer lands on a ridden line — the camera or the sample moved, "
                + "and the other half of this test proves nothing until it does again")
        attach(drawn, named: "08-tap-selects-a-drawn-ride")
        drawn.terminate()

        let hidden = launchOverTokyo(hiding: "routes", selectingMetro: true)
        XCTAssertFalse(
            tapSelectsARide(hidden),
            "With 列車経路 off there is nothing of the reader's on the map, so a tap on "
                + "one of its lines must read as a tap on empty ground.")
        attach(hidden, named: "09-tap-on-hidden-ride-selects-nothing")
    }

    /// And a ride 已乘路線顯示 has filtered out is not a target either.
    ///
    /// The Metal renderer classifies each trip by its longest category.
    /// This fixture is a metro ride, so disabling metro excludes its mesh.
    ///
    /// No control half here — ``testAHiddenRideIsNotSelectable`` is it, and it
    /// fails first if this aim ever stops finding a line.
    func testACategoryHiddenRideIsNotSelectable() {
        let app = launchOverTokyo(hiding: "metro", selectingMetro: true)
        attach(app, named: "10-metro-filtered-off")
        XCTAssertFalse(
            tapSelectsARide(app),
            "A ridden stretch whose category is switched off is not on the map, so it "
                + "must not answer a tap on where it used to be.")
    }

    func testGroupEntryAllowsTemporaryNetworkChangesAndRestoresOriginalSetting() {
        let app = launch()
        let network = app.buttons["mapNetworkToggle"]
        let routes = app.buttons["mapRoutesToggle"]
        let groups = app.buttons["journeyGroupsButton"]
        XCTAssertTrue(network.waitForExistence(timeout: 12))
        XCTAssertTrue(groups.waitForExistence(timeout: 12))
        groups.tap()
        let create = app.buttons["groupCreate"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        for enabled in [true, false] {
            if network.isSelected != enabled { network.tap() }
            XCTAssertTrue(waitFor(timeout: 6) { network.isSelected == enabled })
            let railY = network.frame.minY
            create.tap()
            let cancel = app.buttons["groupCreateCancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 6))
            // Naming takes focus on entry. Return on an empty name dismisses
            // the keyboard without creating a group or leaving the preview.
            let name = app.textFields["groupNewName"]
            XCTAssertTrue(name.waitForExistence(timeout: 6))
            if app.keyboards.firstMatch.exists { name.typeText("\n") }
            XCTAssertTrue(waitFor(timeout: 6) {
                cancel.exists && network.isHittable && network.isEnabled && !network.isSelected
                    && abs(network.frame.minY - railY) <= 1
            }, "Group naming left the network control at \(network.frame) instead of y=\(railY)")
            XCTAssertTrue(routes.isSelected)
            network.tap()
            XCTAssertTrue(waitFor(timeout: 6) { network.isSelected })
            // Leave the temporary switch opposite its original state.
            if enabled {
                network.tap()
                XCTAssertTrue(waitFor(timeout: 6) { !network.isSelected })
            }
            cancel.tap()
            XCTAssertTrue(waitFor(timeout: 6) { network.isEnabled && network.isSelected == enabled })
        }
    }

    /// The network group exists and both of its switches operate.
    func testNetworkStationSwitchesExist() {
        let app = launch()
        XCTAssertTrue(app.buttons["mapLayersButton"].waitForExistence(timeout: 12))
        // The network switches are disabled until the network is on (the same
        // rule as the ridden-line switches), so turn it on before opening.
        let network = app.buttons["mapNetworkToggle"]
        XCTAssertTrue(network.waitForExistence(timeout: 8))
        if !network.isSelected { network.tap() }
        app.buttons["mapLayersButton"].tap()

        // The layers sheet is non-modal on iPhone: the map's own network
        // button stays hittable above it. Sheets stay modal on iPad.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertTrue(
                network.isHittable,
                "the map behind the half-height layers sheet must stay interactive")
        }

        for label in ["layerNetworkStations", "layerNetworkStationNames"] {
            let toggle = app.switches[label]
            XCTAssertTrue(
                toggle.waitForExistence(timeout: 8),
                "the 全部線路 group must offer the “\(label)” switch")
            XCTAssertTrue(toggle.isEnabled)
            toggle.tap()
        }
        attach(app, named: "05-network-stations-off")

        dismissLayers(app)
        // Give the map a moment to rebuild without the network's dots.
        Thread.sleep(forTimeInterval: 3)
        attach(app, named: "06-map-without-network-stations")
    }

    /// Enabling the complete network must leave the app responsive while its
    /// prebuilt viewport tiles are prepared and atomically installed.
    func testAllRailwaysToggleDoesNotStallTheMap() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        // A fixed railway-dense camera makes an empty render unambiguous. The
        // network still starts off and the store still starts without display
        // geometry, so this exercises the cold request that regressed.
        let app = launchOverTokyo()
        let renderStatus = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(
            renderStatus.waitForExistence(timeout: 12),
            "the map's debug render status never mounted")
        let network = app.buttons["mapNetworkToggle"]
        XCTAssertTrue(network.waitForExistence(timeout: 12))
        XCTAssertFalse(network.isSelected)

        network.tap()
        XCTAssertTrue(network.isSelected, "全部線路 did not finish enabling")
        let status = try renderedNetwork(renderStatus)
        // The time to query thousands of MapKit accessibility descendants is
        // XCTest overhead, not time to draw. Keep the 3-second gate on the
        // app's interval from enabling the network through its first render.
        let timing = try XCTUnwrap(status.split(separator: ";").first {
            $0.hasPrefix("firstNetworkMs:")
        })
        let milliseconds = try XCTUnwrap(Double(timing.dropFirst("firstNetworkMs:".count)))
        XCTAssertGreaterThanOrEqual(milliseconds, 0)
        XCTAssertLessThan(milliseconds, 3_000, "First network render took \(milliseconds) ms")
        let measurement = XCTAttachment(string: status)
        measurement.name = "first-network-render-timing"
        measurement.lifetime = .keepAlways
        add(measurement)
        let layers = app.buttons["mapLayersButton"]
        layers.tap()
        XCTAssertTrue(
            app.switches["layerNetworkStations"].waitForExistence(timeout: 6),
            "the layers sheet did not respond after enabling all railways")
        attach(app, named: "11-all-railways-responsive")
    }

    /// Turning 全部線路 off and on again must draw the network every time,
    /// including when the reader flips it faster than a rebuild finishes.
    func testAllRailwaysRepeatedToggleRendersEveryTime() throws {
        try assertRepeatedToggleRenders(camera: nil)
    }

    /// The same at a regional span, where preparing the network's geometry
    /// takes long enough for a flip to land inside it.
    func testAllRailwaysRepeatedToggleRendersAtRegionalZoom() throws {
        try assertRepeatedToggleRenders(camera: "35.9,139.75,4.0")
    }

    /// All of Japan, where most of the network is drawn from overview chunks.
    func testAllRailwaysRepeatedToggleRendersAtNationalZoom() throws {
        try assertRepeatedToggleRenders(camera: "36.5,139.75,18.0")
    }

    private func assertRepeatedToggleRenders(camera: String?) throws {
        UITestLaunchSupport.orientDevice(.portrait)
        // The ready ride is a Tokyo metro line, too small to count as drawn
        // at a national span.
        let app = launchOverTokyo(camera: camera, waitsForReadyRide: camera == nil)
        let renderStatus = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(renderStatus.waitForExistence(timeout: 12))
        let network = app.buttons["mapNetworkToggle"]
        XCTAssertTrue(network.waitForExistence(timeout: 12))
        XCTAssertFalse(network.isSelected)
        func rendered() -> Bool { NetworkFrame(renderStatus.label).rendered }
        func off() -> Bool { NetworkFrame(renderStatus.label).hidden }
        var log: [String] = []
        // Settled cycles, then flips that land inside a rebuild.
        for cycle in 0..<3 {
            network.tap()
            XCTAssertTrue(
                waitFor(timeout: cycle == 0 ? 60 : 20, rendered),
                "cycle \(cycle): network did not render on: " + renderStatus.label)
            log.append("on \(cycle): " + renderStatus.label)
            network.tap()
            XCTAssertTrue(
                waitFor(timeout: 20, off), "cycle \(cycle): network did not turn off: " + renderStatus.label)
            log.append("off \(cycle): " + renderStatus.label)
        }
        for pause in [0.0, 0.3, 0.8, 1.5] {
            network.tap()
            Thread.sleep(forTimeInterval: pause)
            network.tap()
            Thread.sleep(forTimeInterval: pause)
        }
        network.tap()
        XCTAssertTrue(network.isSelected)
        XCTAssertTrue(
            waitFor(timeout: 20, rendered), "network did not render after rapid toggles: " + renderStatus.label)
        log.append("rapid: " + renderStatus.label)
        // Moved while hidden, and moving while it comes back.
        let east = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25))
        let west = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.25))
        for cycle in 0..<2 {
            network.tap()
            XCTAssertTrue(waitFor(timeout: 20, off))
            east.press(forDuration: 0.05, thenDragTo: west)
            Thread.sleep(forTimeInterval: 1.5)
            network.tap()
            west.press(forDuration: 0.05, thenDragTo: east, withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(
                waitFor(timeout: 20, rendered), "pan \(cycle): network did not render: " + renderStatus.label)
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(rendered(), "pan \(cycle): " + renderStatus.label)
            log.append("pan \(cycle): " + renderStatus.label)
        }
        let attachment = XCTAttachment(string: log.joined(separator: "\n"))
        attachment.name = "repeated-network-toggle"
        attachment.lifetime = .keepAlways
        add(attachment)
        attach(app, named: "network-after-repeated-toggles")
    }

    /// Checks the actual renderer independently of XCTest's tap timing.
    func testNetworkVisibilityUsesWindowDensity() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        try assertNetworkWindowDensity()
    }

    private func assertNetworkWindowDensity() throws {
        let app = launchOverTokyo(hiding: "network")
        let renderStatus = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(renderStatus.waitForExistence(timeout: 12))
        let status = try renderedNetwork(renderStatus)
        let fields = NetworkFrame(status).fields
        func number(_ key: String) throws -> Double {
            try XCTUnwrap(fields[key].flatMap(Double.init), "Missing \(key) in \(status)")
        }
        // Metal selects 256-point tiles but styles at 512 points. Check both
        // against MapKit and the scale of the actual submitted camera.
        let width = try number("viewportWidth")
        let height = try number("viewportHeight")
        let scale = try number("submittedScale")
        XCTAssertGreaterThan(width, 0)
        XCTAssertGreaterThan(height, 0)
        XCTAssertGreaterThan(scale, 0)
        XCTAssertGreaterThan(try number("submittedContentScale"), 0)
        let selection = try number("submittedSelectionZoom")
        XCTAssertEqual(selection, try number("camera"), accuracy: 0.02)
        XCTAssertEqual(selection, log2(268435456 / (256 * scale)), accuracy: 0.02)
        let center = min(25, max(1, log2(268435456 / (width * scale))))
        let style = min(23, max(1, center + log2(width / 512)))
        XCTAssertEqual(try number("submittedStyleZoom"), style, accuracy: 0.02)
        let density = XCTAttachment(string: status)
        density.name = "rendered-network-density"
        density.lifetime = .keepAlways
        add(density)
        attach(app, named: "network-window-density")
    }

    func testLandscapeNetworkUsesWindowDensity() throws {
        UITestLaunchSupport.orientDevice(.landscapeLeft)
        defer { UITestLaunchSupport.orientDevice(.portrait) }
        try assertNetworkWindowDensity()
    }

    /// Cross the padded viewport in both directions with the network mounted.
    /// First-render timing cannot detect repeated rebuilds inside a gesture.
    func testAllRailwaysContinuousPanReusesGeometryAndAnnotations() throws {
        UITestLaunchSupport.orientDevice(.portrait)
        let app = launchOverTokyo(hiding: "network")
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        func value(_ field: String, in text: String) throws -> Int {
            let part = try XCTUnwrap(text.split(separator: ";").first { $0.hasPrefix(field + ":") })
            return try XCTUnwrap(Int(part.dropFirst(field.count + 1)))
        }
        let before = try renderedNetwork(status)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.12))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.12))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        // Let inertia and the settle task finish before requesting a large
        // MapKit accessibility snapshot, which can itself stall a simulator.
        Thread.sleep(forTimeInterval: 2)
        let outward = try renderedNetwork(status)
        end.press(forDuration: 0.05, thenDragTo: start, withVelocity: .slow, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 2)
        let returned = try renderedNetwork(status)
        let measurements = XCTAttachment(string: [before, outward, returned].joined(separator: "\n"))
        measurements.name = "continuous-network-pan"
        measurements.lifetime = .keepAlways
        add(measurements)
        XCTAssertGreaterThan(try value("panCallbacks", in: returned), 10)
        XCTAssertEqual(try value("gestureBuilds", in: returned), 0)
        for (previous, snapshot) in [(before, outward), (outward, returned)] {
            let frames = try value("networkSubmissions", in: snapshot) - value("networkSubmissions", in: previous)
            let builds = try value("rebuilds", in: snapshot) - value("rebuilds", in: previous)
            XCTAssertGreaterThan(frames, 0)
            XCTAssertGreaterThanOrEqual(builds, 0)
            XCTAssertLessThan(builds, frames, "The renderer rebuilt geometry for every frame.")
            XCTAssertEqual(try value("annotationViews", in: snapshot), try value("annotationViews", in: before))
            let fields = NetworkFrame(snapshot).fields
            XCTAssertLessThan(try XCTUnwrap(fields["railErrorPt"].flatMap(Double.init)), 1)
            let prior = NetworkFrame(previous).fields
            let lon = try XCTUnwrap(fields["centerLon"].flatMap(Double.init))
            XCTAssertGreaterThan(abs(lon - (try XCTUnwrap(prior["centerLon"].flatMap(Double.init)))), 0.001)
        }
        attach(app, named: "network-after-return-pan")
    }

    // MARK: - helpers

    private struct NetworkFrame {
        let fields: [String: String]

        init(_ label: String) {
            fields = Dictionary(label.split(separator: ";").compactMap { part -> (String, String)? in
                let pair = part.split(separator: ":", maxSplits: 1)
                guard pair.count == 2 else { return nil }
                return (String(pair[0]), String(pair[1]))
            }, uniquingKeysWith: { _, last in last })
        }

        var rendered: Bool {
            fields["network"] == "rendered" && fields["covered"] == "1"
                && (fields["railBatches"].flatMap(Int.init) ?? 0) > 0
                && (fields["railTiles"].flatMap(Int.init) ?? 0) > 0
                && (fields["networkSubmissions"].flatMap(Int.init) ?? 0) > 0
        }

        var hidden: Bool {
            fields["network"] == "hidden" && fields["railBatches"] == "0" && fields["railTiles"] == "0"
        }
    }

    private func renderedNetwork(_ status: XCUIElement) throws -> String {
        var label = ""
        let ready = waitFor(timeout: 20) {
            label = status.label
            return NetworkFrame(label).rendered
        }
        return try XCTUnwrap(ready ? label : nil, "No covered Metal network frame: \(label)")
    }


    /// Press a row's switch, rather than its row.
    ///
    /// A SwiftUI `Toggle` in a `List` publishes the WHOLE ROW as one switch
    /// element, so `XCUIElement.tap()` aims at the middle of the row — the
    /// label — where nothing happens. A test written that way reports on where
    /// XCTest aimed instead of on whether the control works, which is the one
    /// thing this suite is for.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    /// SwiftUI's List only publishes rows in its current lazy viewport. The
    /// ridden controls follow the basemap and complete-network sections, so
    /// reach them the same way a reader does rather than interpreting an
    /// offscreen row as a sheet that failed to open.
    private func revealSwitch(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let toggle = app.switches[identifier]
        for _ in 0..<4 where !toggle.exists {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.4)
        }
        return toggle
    }

    /// Let the map finish redrawing before the tree is asked anything.
    ///
    /// A switch in this sheet remounts every ride on the map, and an
    /// accessibility snapshot taken across that rebuild is how this suite loses
    /// its runner: XCTest waits on an app that is busy walking a few hundred
    /// annotations and eventually kills it ("Test crashed with signal kill"),
    /// which reads as a product crash and is not one. Polling made it worse
    /// rather than better — every retry is another snapshot request.
    private func settleAfterLayerChange() {
        Thread.sleep(forTimeInterval: 3)
    }

    /// The layers sheet's dismissal.
    ///
    /// By position, not by the word: 完了 / Done / 完成 all live on the same
    /// toolbar and the label depends on the reader's language, which is what
    /// made the first version of this suite fail on a Japanese simulator.
    private func dismissLayers(_ app: XCUIApplication) {
        let done = app.buttons["mapLayersClose"]
        if done.waitForExistence(timeout: 6) { done.tap() }
    }

    private func waitFor(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return condition()
    }

    private func attach(_ app: XCUIApplication, named: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = named
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        app.uiTestLaunch[.tab] = "all"
        app.uiTestLaunch[.statsRegion] = "all"
        app.uiTestLaunch[.stage] = "medium"
        UITestLaunchSupport.launch(app)
        return app
    }

    // MARK: - the tap tests' shared aim

    /// Tokyo, at the zoom the sample's metro lines are legible from.
    ///
    /// A camera the test SETS rather than one it pans to: `setRegion` fits
    /// this span to the window, so the fraction below lands on the same
    /// geography whatever the launch camera would have chosen.
    private static let tokyoCamera = "35.68,139.75,0.12"

    // A point on the fixture's isolated 地下鐵 stretch between 茗荷谷 and
    // 新大塚 (part-008.json), where one journey is selected without a chooser.
    // Centering it keeps the tap outside the iPad's leading dock. The closer
    // span keeps nearby stations' 44-point annotation targets off the track aim.
    private static let metroSelectionCamera = "35.72124,139.73418,0.04"
    private static let riddenMetroLine = CGVector(dx: 0.5, dy: 0.5)

    /// Launch over ``tokyoCamera``, with `layers` switched off.
    private func launchOverTokyo(
        hiding layers: String? = nil, selectingMetro: Bool = false, camera: String? = nil,
        waitsForReadyRide: Bool = true
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.uiTestLaunch[.storageId] = UUID().uuidString
        // The renderer fixture must not depend on a previous simulator session.
        app.uiTestLaunch[.sample] = "train-store"
        app.uiTestLaunch[.tab] = "all"
        // The shared region scope persists across suites and also filters
        // All Journeys' map. Keep the Japanese fixture in that scope.
        app.uiTestLaunch[.statsRegion] = "all"
        // Start open, then collapse through the actual header gesture before
        // tapping the map and reopen it to inspect the selected card.
        app.uiTestLaunch[.stage] = "medium"
        app.uiTestLaunch[.camera] = camera ?? (selectingMetro
            ? Self.metroSelectionCamera : Self.tokyoCamera)
        app.uiTestLaunch[.gestureTarget] = "1"
        app.uiTestLaunch[.readyRide] = "journey_09AC64CFCEE12C93E83510873DD6FEC1"
        if layers == "routes" { app.uiTestLaunch[.journeyInventory] = "1" }
        if let layers { app.uiTestLaunch[.layers] = layers }
        UITestLaunchSupport.launch(app)
        let status = app.staticTexts["railMapRenderStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        // Disabling all routes removes the renderer inputs themselves.
        // Establish that the fixture loaded before checking that empty mesh.
        if layers == "routes" {
            let inventory = app.staticTexts["journeyLoadInventory"]
            XCTAssertTrue(inventory.waitForExistence(timeout: 12))
            XCTAssertTrue(waitFor(timeout: 45) {
                let fields = NetworkFrame(inventory.label).fields
                return fields["phase"] == "loaded" && fields["registered"] == "201"
                    && (fields["drawable"].flatMap(Int.init) ?? 0) > 0
            }, inventory.label)
            XCTAssertFalse(app.buttons["mapRoutesToggle"].isSelected)
        }
        XCTAssertTrue(waitFor(timeout: 45) {
            let fields = NetworkFrame(status.label).fields
            guard let longitude = fields["centerLon"].flatMap(Double.init),
                  abs(longitude - (selectingMetro ? 139.73418 : 139.75)) < 0.01 else { return false }
            guard waitsForReadyRide else { return true }
            if layers == "routes" {
                return fields["tripsSettled"] == "1" && fields["targetRouteParts"] == "0"
                    && fields["targetRideReady"] == "0" && fields["installedTargetRouteParts"] == "0"
            }
            guard fields["targetRideReady"] == "1" else { return false }
            guard selectingMetro else { return true }
            // Unlike the master switch, the category filter keeps the compiled
            // ride but excludes it from the published mesh. Verify both stages.
            return fields["tripsSettled"] == "1" && (fields["rebuilds"].flatMap(Int.init) ?? 0) > 0
                && (fields["targetRouteParts"].flatMap(Int.init) ?? 0) > 0
                && fields["installedTargetRouteParts"] == (layers == "metro" ? "0" : fields["targetRouteParts"])
        }, status.label)
        return app
    }

    /// Whether a tap on ``riddenMetroLine`` selected a journey.
    ///
    /// The selected card is identified by the fixture record rather than by
    /// whichever primary action its current presentation policy happens to
    /// offer. That keeps this assertion about map picking.
    private func tapSelectsARide(_ app: XCUIApplication, requiringTarget: Bool = false) -> Bool {
        let header = app.descendants(matching: .any)["panelHeader"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 8))
        var tapCoordinate = app.coordinate(withNormalizedOffset: Self.riddenMetroLine)
        let dockToggle = app.buttons["dockPanelToggle"]
        if dockToggle.exists {
            let appBounds = app.frame
            let headerBounds = header.frame
            let toggleBounds = dockToggle.frame
            let originalAim = CGPoint(x: appBounds.minX + appBounds.width * Self.riddenMetroLine.dx,
                                      y: appBounds.minY + appBounds.height * Self.riddenMetroLine.dy)
            // Source layout: dock inset 16 minus adjacent HStack spacing 8.
            // The actual toggle origin supplies the card width and safe-area offset.
            let leadingObstruction = toggleBounds.minX - appBounds.minX + 8
            let aim = CGPoint(x: (appBounds.minX + appBounds.maxX + leadingObstruction) / 2,
                              y: originalAim.y)
            func finiteNonempty(_ frame: CGRect) -> Bool {
                !frame.isEmpty && !frame.isNull && !frame.isInfinite
                    && frame.minX.isFinite && frame.minY.isFinite
                    && frame.width.isFinite && frame.height.isFinite
            }
            let measurement = XCTAttachment(string:
                "App=\(appBounds); header=\(headerBounds); toggle=\(toggleBounds); oldAim=\(originalAim); leadingObstruction=\(leadingObstruction); newAim=\(aim); "
                + "headerLabel=\(header.label); toggleLabel=\(dockToggle.label); "
                + "headerNativeIsHittable=\(header.isHittable); toggleNativeIsHittable=\(dockToggle.isHittable)\n"
                + app.debugDescription)
            measurement.name = "metro-aim-leading-dock-native-geometry"
            measurement.lifetime = .keepAlways
            add(measurement)
            // The toggle follows the entire DockedCard in the leading HStack.
            // Its right edge conservatively bounds that covered strip at every height.
            // panelHeader is only title text; it is not a full-card measurement.
            guard header.exists, finiteNonempty(appBounds), finiteNonempty(headerBounds),
                  finiteNonempty(toggleBounds), leadingObstruction.isFinite,
                  leadingObstruction >= 0, leadingObstruction < appBounds.width,
                  appBounds.contains(headerBounds),
                  appBounds.contains(toggleBounds), appBounds.contains(aim),
                  aim.x > max(headerBounds.maxX, toggleBounds.maxX) + 60 else {
                XCTFail("The measured leading dock and its adjacent toggle must leave the centered metro aim beyond the covered strip plus 60 points.")
                return false
            }
            tapCoordinate = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: aim.x - appBounds.minX, dy: aim.y - appBounds.minY))
        } else {
            let collapseStart = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let collapseDistance = min(320, app.frame.maxY - header.frame.midY - 30)
            collapseStart.press(forDuration: 0.1, thenDragTo: collapseStart.withOffset(
                CGVector(dx: 0, dy: collapseDistance)))
            let tapY = app.frame.minY + app.frame.height * Self.riddenMetroLine.dy
            XCTAssertTrue(waitFor(timeout: 8) { header.frame.minY > tapY + 60 },
                          "The resident panel must leave the metro tap on uncovered map.")
        }
        tapCoordinate.tap()
        // Long enough for the card to arrive, and asserted on afterwards
        // rather than waited for: a `waitForExistence` here would answer the
        // negative case only by timing out, which is the case both callers
        // care about most.
        Thread.sleep(forTimeInterval: 4)
        // A visible route presents a separate menu immediately. A hidden
        // route must not become selectable through the base map.
        if requiringTarget {
            return app.descendants(matching: .any)["selectedJourney-journey_09AC64CFCEE12C93E83510873DD6FEC1"].firstMatch
                .waitForExistence(timeout: 8)
        }
        return app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "selectedJourney-")).firstMatch.exists
            || app.buttons["rideChooserClose"].exists

    }
}
