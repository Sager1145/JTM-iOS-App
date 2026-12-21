import RailCore
import RailPresentation
import SwiftUI

/// 地圖圖層 — what of the reader's own journeys is drawn.
///
/// The web app's is a `<details>` popover in the map's top-right corner
/// (`buildLayersControl` in app-map-init.js): the four journey-geometry
/// switches, then a 已乘路線顯示 subhead with four category switches.
///
/// A sheet rather than a `Menu`, and the reason is in the web app's own
/// comment: "Multiple layer selections intentionally keep the menu open." A
/// SwiftUI `Menu` closes on the first tap, which turns setting three of these
/// into three trips to the control bar.
///
/// The complete network is controlled by the train button on the map itself,
/// next to this panel's layers button. Keeping that one direct control avoids
/// presenting the same state twice in adjacent surfaces.
struct MapLayersView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Environment(DisplaySettings.self) private var display
    /// What the lists' date choice does to the map. The workspace reads the
    /// same two keys to apply them; this sheet is the only view that edits
    /// them (audit B3).
    @AppStorage("map-follows-selected-date") private var mapFollowsSelectedDate = false
    @AppStorage("auto-focus-zoom") private var autoFocusZoom = false

    @Bindable var controller: RailMapController
    /// Whether a region's network is being read right now so the categories
    /// can be told apart. Until it has been, every ride stays drawn.
    var classifying: Bool
    var classificationFailure: String? = nil

    var body: some View {
        NavigationStack {
            RailMenuList {
                // 全部線路: the shipped network. Its lines are the rail's own
                // train button and are deliberately not repeated here (see the
                // type note); what had no switch at all until now is what it
                // draws AT each station.
                Section {
                    Toggle(
                        localization.text(
                            "ios.layers.networkStations", fallback: "Stations"),
                        isOn: ($controller.layers.networkStations).railTraced("Toggle"))
                    .accessibilityIdentifier("layerNetworkStations")
                    .disabled(!controller.showsNetwork)
                    Toggle(
                        localization.text(
                            "ios.layers.networkStationNames", fallback: "Station names"),
                        isOn: ($controller.layers.networkStationNames).railTraced("Toggle"))
                    .accessibilityIdentifier("layerNetworkStationNames")
                    .disabled(!controller.showsNetwork)
                    // Moved here from Settings: this sheet sits at half height
                    // over the map, so the reader sees the camera move. Behind
                    // the full-height Settings sheet the move was invisible.
                    Button {
                        RailTrace.mark("Button")
                        controller.fitToNetwork()
                    } label: {
                        Label(
                            localization.text(
                                "ios.layers.frameNetwork", fallback: "Show the whole network"),
                            systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .accessibilityIdentifier("layerFrameNetwork")
                } header: {
                    Text(localization.text(
                        "ios.layers.networkGroup", fallback: "All railways"))
                } footer: {
                    Text(localization.text(
                        "ios.note.networkLayers",
                        fallback: """
                            Both follow the rail network switch on the map. Station names \
                            also wait for the zoom level that gives them room.
                            """))
                }

                // The map's route button owns visibility; these settings keep
                // their values while the route layer is hidden.
                Section {
                    Toggle(
                        localization.countryText("map.stops", fallback: "Intermediate stops"),
                        isOn: ($controller.layers.stops).railTraced("Toggle"))
                    .accessibilityIdentifier("layerStops")
                    .disabled(!controller.layers.routes)
                    Toggle(
                        localization.countryText(
                            "map.terminals", fallback: "Terminals (origin / destination)"),
                        isOn: ($controller.layers.terminals).railTraced("Toggle"))
                    .accessibilityIdentifier("layerTerminals")
                    .disabled(!controller.layers.routes)
                    Toggle(
                        localization.countryText(
                            "map.passThrough", fallback: "Pass-through stations"),
                        isOn: ($controller.layers.passThrough).railTraced("Toggle"))
                    .accessibilityIdentifier("layerPassThrough")
                    .disabled(!controller.layers.routes)
                } header: {
                    Text(localization.countryText(
                        "map.riddenGroup", fallback: "Ridden lines"))
                } footer: {
                    Text(localization.text(
                        "ios.note.routesLayers",
                        fallback: "These follow the Train routes switch on the map."))
                }

                Section {
                    // `text` rather than `countryText`, and these four are the
                    // only strings on this panel where the distinction exists.
                    //
                    // All four carry country variants — 高鐵 / 新幹線,
                    // 捷運 / 地下鐵 / 地鐵, 사철 — and resolving them would
                    // follow the variant region, which is Passport's scope
                    // switch and nothing to do with this map. That is right on
                    // the statistics screen, where the numbers ARE one
                    // network's. It is wrong here: this map draws all five
                    // networks at once and each filter acts on all of them, so
                    // a Japanese reader with Passport set to Taiwan would be
                    // offered a 台灣高速鐵道 switch that also hides every
                    // 新幹線 on screen — a label narrower than the thing it
                    // controls.
                    //
                    // The base spelling is Japan's, which is not neutral
                    // either; it is at least STABLE, and it does not change
                    // under a switch on another screen.
                    Toggle(
                        localization.text("stat.hsr", fallback: "Shinkansen"),
                        isOn: ($controller.layers.categories.hsr).railTraced("Toggle"))
                    Toggle(
                        localization.text("map.riddenJr", fallback: "JR conventional"),
                        isOn: ($controller.layers.categories.jr).railTraced("Toggle"))
                    Toggle(
                        localization.text("stat.metro", fallback: "Subway"),
                        isOn: ($controller.layers.categories.metro).railTraced("Toggle"))
                    Toggle(
                        localization.text("map.riddenPriv", fallback: "Private / other"),
                        isOn: ($controller.layers.categories.priv).railTraced("Toggle"))
                } header: {
                    // Not `map.riddenGroup` any more: the section above now
                    // carries that heading, and two sections under one title
                    // read as one section that lost its grouping. These four
                    // filter which KINDS of ridden line are drawn, which is a
                    // narrower question than the group above.
                    Text(localization.text(
                        "ios.layers.riddenCategories", fallback: "Ridden line types"))
                } footer: {
                    VStack(alignment: .leading, spacing: RailSpacing.s4) {
                        Text(
                            localization.text(
                                "ios.note.riddenCategories",
                                fallback: """
                                    Each ridden section is classified by the network it covers \
                                    most of. Sections the network cannot identify stay visible.
                                    """))
                        if classifying {
                            HStack(spacing: RailSpacing.s4) {
                                ProgressView().controlSize(.mini)
                                // The statistics screen's own stage name,
                                // because it is the same stage: both are
                                // waiting on `EdgeIndexCache` to read one
                                // region's network. A second translation of
                                // one sentence is a second thing to keep true.
                                Text(localization.text("ios.stats.stage.readingNetwork"))
                            }
                            .transition(.opacity)
                        }
                        if let classificationFailure {
                            RailStatusLabel(kind: .warning, text: classificationFailure)
                                .accessibilityIdentifier("riddenCategoryFailure")
                        }
                    }
                    // This is a status replacement, not spatial motion. A short
                    // opacity-only transition remains useful under Reduce
                    // Motion and avoids collapsing the footer in one frame.
                    .animation(RailMotion.crossfade, value: classifying)
                }

                // What is drawn depends on WHEN as well as where: which era's
                // network, and whether other days' trips are shown. They were
                // in Settings and in the lists' date menu; the map's own
                // sheet is where the reader sees the change happen.
                Section {
                    Picker(
                        localization.text("ios.networkEra", fallback: "Network era"),
                        selection: (Binding(
                            get: { display.networkEra },
                            set: { display.networkEra = $0; display.persist() }
                        )).railTraced("Picker")
                    ) {
                        Text(localization.text("ios.networkEra.current", fallback: "Current"))
                            .tag(DisplayNetworkEra.current)
                        Text(localization.text(
                            "ios.networkEra.rideDate", fallback: "Selected trip's date"))
                            .tag(DisplayNetworkEra.rideDate)
                        Text(localization.text(
                            "ios.networkEra.overlay", fallback: "Historical overlay"))
                            .tag(DisplayNetworkEra.historicalOverlay)
                    }
                    .pickerStyle(.navigationLink)
                    .accessibilityIdentifier("layerNetworkEra")
                    Toggle(
                        localization.text(
                            "ios.layers.onlySelectedDate", fallback: "Only the selected date"),
                        isOn: ($mapFollowsSelectedDate).railTraced("Toggle"))
                    .accessibilityIdentifier("layerOnlySelectedDate")
                    Toggle(
                        localization.text("ios.layers.autoFocus", fallback: "Auto-focus"),
                        isOn: ($autoFocusZoom).railTraced("Toggle"))
                    .accessibilityIdentifier("layerAutoFocus")
                } header: {
                    Text(localization.text(
                        "ios.layers.datesGroup", fallback: "Dates and history"))
                } footer: {
                    Text(localization.text("ios.note.datesLayers"))
                }
            }
            .navigationTitle(localization.countryText("map.layers", fallback: "Map layers"))
            .railInlineNavigation()
            .railSheetClose(
                Text(localization.text("ios.close", fallback: "Close")),
                identifier: "mapLayersClose"
            ) { dismiss() }
        }
        // §4.2: this sheet is ABOUT the map, so it must not cover all of it —
        // half by default, full when the reader pulls it up. Declared here
        // rather than at the presenter.
        .railMapPanelSizing()
        .railSheet(.halfNonModal)
    }
}
