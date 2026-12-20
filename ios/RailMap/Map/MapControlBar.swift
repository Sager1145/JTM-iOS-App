import MapKit
import SwiftUI

/// The map's own controls, arranged as a single vertical rail at the right
/// edge — close to the Apple Maps controls and grouped by what each pair
/// changes.
///
/// They sit against the map rather than in the sheet or the sidebar because
/// that is what they act on: toggling the rail network changes the map, not
/// the app. The sheet and the sidebar carry what the *app* does, and keeping
/// the two apart means neither has to grow to hold the other.
///
/// The rail does not scroll, and that is a constraint rather than a
/// description: it must show every control it has at Docked and at Half. Any
/// control added here is measured against the band the medium stop leaves —
/// see the note in `body` for the two pairs that lost that measurement.
///
/// Three details here are not free choices — each is a bug avoided:
///
///   - **Glass goes on the group, once.** Applying it per button and then
///     unioning makes the system raise a single rounded shape enclosing both,
///     and the glyphs escape their own frames.
///   - **Separators are drawn over the glass.** Inside, they are pulled into
///     the material layer and blur away to nothing.
///   - **The compass is `MKCompassButton`.** It already carries the system's
///     glass, so glassing it again double-renders the material; and it belongs
///     *above* the capsules, because it appears and disappears with the map's
///     heading and anything below it would jump as it did.
struct MapControlBar: View {
    @Environment(AppLocalization.self) private var localization
    /// Supplied once `RailMapView` has an `MKMapView` — `MKCompassButton`
    /// cannot exist without one, so the caller withholds the whole stack until
    /// then rather than showing a gap where the compass will be.
    var mapView: MKMapView
    @Bindable var controller: RailMapController
    /// 地圖圖層. A sheet held by the workspace for the same reason 圖例 is —
    /// see `onInfo`.
    var onLayers: () -> Void
    /// 圖例與資料來源. Held by the workspace rather than here because it is a
    /// sheet, and a sheet presented from inside a map overlay is a sheet that
    /// disappears with the overlay.
    var onInfo: () -> Void

    /// Apple Maps-sized map chrome. Keep this independent of sheet/menu
    /// controls: both the glass surface and the non-overlapping hit band are
    /// 48 pt (spec §7.7), with no inset shrinking the visible control.
    static let side: CGFloat = RailSize.mapControl
    /// Clear drawing space around the rail for Liquid Glass's touch-down
    /// expansion. The workspace supplies it outside the resting button frame.
    static let interactionBleed: CGFloat = 8
    /// Between separate glass surfaces. This is also the breathing room that
    /// keeps the two circular utility buttons from visually merging.
    static let groupSpacing: CGFloat = 8

    /// The hairline between two buttons in one capsule. Narrower than the
    /// capsule, so it reads as a division rather than a cut.
    private static let separatorWidth: CGFloat = 24

    var body: some View {
        VStack(alignment: .trailing, spacing: Self.groupSpacing) {
            MapCompassButton(mapView: mapView)
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)

            // Map content: what is drawn.
            RailGlassGroup(spacing: Self.groupSpacing) {
                VStack(spacing: 0) {
                    ControlButton(
                        // The fill IS the state, not just its colour: §10.5
                        // and §14.2 both refuse a control whose only on/off
                        // signal is a hue. `location` two groups down already
                        // worked this way; this one drew `tram.fill` in both
                        // states and changed nothing but the tint.
                        glyph: .symbol(controller.showsNetwork ? "tram.fill" : "tram"),
                        label: Text(localization.text("map.allRailways", fallback: "Rail network")),
                        identifier: "mapNetworkToggle",
                        isOn: controller.showsNetwork
                    ) {
                        controller.showsNetwork.toggle()
                    }
                    // 列車経路, directly under the network toggle, because the
                    // two are the same question asked of the two things this
                    // map draws: the railway that exists, and the journeys the
                    // reader took on it. It was reachable only from inside the
                    // layers sheet, which made hiding your own routes to read
                    // the network underneath a three-tap round trip — and it
                    // is the switch this map is toggled with most.
                    //
                    // Same fill-is-the-state rule as the button above —
                    // here the stations are the fill.
                    //
                    // The mark is the app icon's, not SF Symbols'. It was
                    // `point.topleft.down.to.point.bottomright.curvepath`,
                    // whose smooth curve is a different drawing of the same
                    // idea the icon states as a polyline — and these two are
                    // seen seconds apart, the icon on the Home Screen and
                    // this the moment the map opens. `RouteGlyph` carries the
                    // icon's own geometry.
                    ControlButton(
                        glyph: .route(filled: controller.layers.routes),
                        label: Text(localization.countryText(
                            "map.routes", fallback: "Train routes")),
                        identifier: "mapRoutesToggle",
                        isOn: controller.layers.routes
                    ) {
                        controller.layers.routes.toggle()
                    }
                    ControlButton(
                        glyph: .symbol("square.3.layers.3d"),
                        label: Text(localization.text("map.layers", fallback: "Map layers")),
                        identifier: "mapLayersButton"
                    ) {
                        onLayers()
                    }
                }
                .railGlass(in: capsule, interactive: true)
            }
            .overlay { capsuleSeparators(count: 3) }

            // Two pairs are deliberately NOT here, and the rail's whole
            // constraint is why: it has to show ALL of itself at Docked and at
            // Half, without a scroll view. Every control kept is measured
            // against the band the medium stop leaves.
            //
            // **定位所选路线 / 適配完整路網.** Both were second entries to
            // actions that already had a home: the journey card's own primary
            // action frames the selected route (`JourneyPresentationBridge`
            // draws it with the same `scope` glyph), and Settings has the
            // network-framing entry beside the note that explains it. §16's
            // mapping rule is that one action does not get two entries.
            //
            // **Zoom (+ / −).** Zoom on a touch map is a pinch, and Apple Maps
            // ships no ± buttons on iPhone for exactly that reason: the gesture
            // is always available, works with one hand, and does not cost the
            // rail two of its slots. `RailMapController.zoomIn()` / `zoomOut()`
            // stay, and stay called — §10.3 asks the keyboard to reach the main
            // map operations, so ⌘+ / ⌘− carry them now (see
            // `RailWorkspaceView.keyboardShortcuts`). Removing a button is not a
            // reason to remove the only zoom a keyboard reader has.
            //
            // The workspace measures the complete rail, including the native
            // compass, to fit it above the sheet; see
            // `RailWorkspaceView.controlStackBody`.

            // Utilities remain separate circles because they do not change
            // the same state: one explains the map, one follows the device.
            RailGlassGroup(spacing: Self.groupSpacing) {
                VStack(spacing: Self.groupSpacing) {
                    ControlButton(
                        glyph: .symbol("info.circle"),
                        label: Text(
                            localization.countryText(
                                "info.button", fallback: "Legend and sources")),
                        identifier: "mapInfoButton"
                    ) {
                        onInfo()
                    }
                    .railGlass(in: capsule, interactive: true)

                    ControlButton(
                        glyph: .symbol(
                            controller.isFollowingUser ? "location.fill" : "location"),
                        label: Text(
                            localization.text(
                                "ios.currentLocation", fallback: "Current location")),
                        identifier: "mapLocateToggle",
                        isOn: controller.isFollowingUser
                    ) {
                        controller.toggleFollowUser()
                    }
                    .railGlass(in: capsule, interactive: true)
                }
            }
        }
        .frame(width: Self.side)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .leading) { refusal }
        // No `accessibilityIdentifier` on this stack, and its absence is the
        // fix rather than an omission.
        //
        // A container's identifier PROPAGATES to every accessibility element
        // inside it and overwrites their own. This stack carried
        // `"mapControlBar"`, so all five controls reported that identifier and
        // none reported the ones they set — a UI test asking for
        // `mapRoutesToggle` found nothing while the button sat on screen, and
        // a test asking for `mapControlBar` got five matches plus a zero-sized
        // container. `PanelHeader` records the same trap: it moved its
        // identifier onto the title text for exactly this reason.
        //
        // Each control names itself instead (see `ControlButton.identifier`),
        // which is also the more useful thing to assert — a container proves
        // the rail exists, a control proves the rail still has that control.
    }

    private var capsule: some Shape {
        Capsule(style: .continuous)
    }

    /// The hairlines between the controls in one vertical capsule.
    ///
    /// A `VStack` of buttons with `n - 1` spacers between them, laid over the
    /// capsule: the spacers put each rule exactly on a button boundary without
    /// this needing to know the button height, and the whole thing is an
    /// overlay rather than glass content because a hairline drawn INSIDE the
    /// material is pulled into it and blurred away to nothing.
    ///
    /// It used to be a single centred rule, which was correct for exactly two
    /// buttons and silently wrong the moment a third arrived — one rule across
    /// the middle of the capsule, cutting the second button in half.
    private func capsuleSeparators(count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<max(count, 1), id: \.self) { index in
                if index > 0 {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(width: Self.separatorWidth, height: 0.5)
                }
                // One flexible band per button. They divide what the hairlines
                // leave equally, which puts every rule on a button boundary
                // without this having to know how tall a button is.
                Color.clear
            }
        }
        .allowsHitTesting(false)
    }

    private var refusal: some View {
        MapLocationRefusal(controller: controller)
    }
}

/// What one control draws.
///
/// Two cases rather than a `Image(systemName:)` everywhere, because the
/// routes toggle is drawn from the app icon rather than from SF Symbols —
/// and a control's mark carrying its own on/off state is the rail's rule, so
/// each case has to say how it does that: `symbol` by swapping in a `.fill`
/// variant, `route` by filling the stations in.
private enum ControlGlyph: Equatable {
    case symbol(String)
    case route(filled: Bool)
}

/// One control.
///
/// The glyph carries no background of its own — the glass is on the capsule —
/// so the hit area has to be stated, or only the drawn strokes are the target.
private struct ControlButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// §10.5: with this on, an on state that is only a hue is not a state.
    @Environment(\.accessibilityDifferentiateWithoutColor)
    private var differentiateWithoutColor

    var glyph: ControlGlyph
    var label: Text
    /// A stable name for this control, independent of the reader's language.
    ///
    /// The spoken label is the localised one and must stay that way, which is
    /// exactly why a test cannot use it: the app's catalog is the web app's,
    /// read at runtime, so `app.buttons["Map layers"]` finds nothing whenever
    /// the interface is not in English — and finds it again the moment someone
    /// runs the suite on an English simulator. Identifiers are the same
    /// mechanism `panelHeader` and `journeySearchField` already use.
    var identifier: String
    var isOn: Bool = false
    var action: () -> Void

    private func activate() {
        #if DEBUG
        RailTrace.record("Button", identifier)
        #endif
        action()
    }

    var body: some View {
        Button(action: activate) {
            mark
                // §9.1's 状态替换: `location` becoming `location.fill`, or a
                // station ring filling in, is one mark replacing another IN
                // PLACE — which is exactly the form §9.4 keeps under Reduce
                // Motion, so it takes the `replace` token directly rather
                // than being degraded to it.
                .railAnimation(RailMotion.replace, value: glyph, reduceMotion: reduceMotion)
                .foregroundStyle(isOn ? AnyShapeStyle(RailPalette.accent) : AnyShapeStyle(Color.primary))
                .frame(width: MapControlBar.side, height: MapControlBar.side)
                // The selected disc, which is a SHAPE and therefore survives
                // greyscale: a tinted fill ordinarily, and a drawn ring when
                // the reader has asked not to be told things in colour. The
                // symbol carries the state too (see the `tram` call site); this
                // is the half of the signal that works for every control on the
                // rail, including the ones with no fill variant to swap to.
                .background {
                    Circle()
                        .fill(
                            RailPalette.accent
                                .opacity(differentiateWithoutColor ? 0 : 0.18))
                        .overlay {
                            if differentiateWithoutColor {
                                Circle().stroke(Color.primary, lineWidth: 2)
                            }
                        }
                        .padding(RailSpacing.s4)
                        .opacity(isOn ? 1 : 0)
                        .scaleEffect(isOn || reduceMotion ? 1 : 0.9)
                        .allowsHitTesting(false)
                }
                .railAnimation(RailMotion.selection, value: isOn, reduceMotion: reduceMotion)
                .contentShape(.rect)
                // SF Symbols carry their own spoken names, which VoiceOver
                // would read in addition to the button's label. Hide the child
                // so the button speaks once.
                .accessibilityHidden(true)
        }
        // §14.3: the press has to read at touch-down. `.plain` leaves that to
        // the label, and glass alone does not say "this one".
        .buttonStyle(RailPressStyle(dims: false))
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        #if targetEnvironment(macCatalyst)
        // Dispatch AXPress directly, without relying on a synthesized
        // coordinate click over the map's native gesture recognizers.
        .accessibilityAction(.default) { activate() }
        #endif
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    @ViewBuilder
    private var mark: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name)
                // The control's meaning and 48-point hit target stay stable at
                // every Dynamic Type size. SF Symbols inside map chrome do not
                // represent reading text, so allowing them to grow past their
                // capsule makes the control less usable rather than more.
                .railGlyph(.mapControl)
                .railSymbolChange()
        case .route(let filled):
            // No `contentTransition` — that is the symbol machinery, and this
            // is a shape. It animates because the hole it fills in is one
            // number: see `RouteMark.Stations.animatableData`.
            RouteGlyph(isFilled: filled)
        }
    }
}

/// MapKit's own compass, rather than a needle of our own.
///
/// It tracks the map's heading without being told, animates itself, fades out
/// when the map is north-up and returns when it is not — all of which a
/// hand-rolled compass has to reimplement and get subtly wrong.
private struct MapCompassButton: UIViewRepresentable {
    let mapView: MKMapView

    func makeUIView(context: Context) -> MKCompassButton {
        let compass = MKCompassButton(mapView: mapView)
        #if DEBUG
        let observer = UITapGestureRecognizer(target: context.coordinator, action: #selector(Observer.tapped))
        observer.cancelsTouchesInView = false
        observer.delaysTouchesEnded = false
        observer.delegate = context.coordinator
        compass.addGestureRecognizer(observer)
        #endif
        compass.compassVisibility = .adaptive
        return compass
    }

    #if DEBUG
    // MapKit exposes a view, not a UIControl. Observe taps without consuming its gesture.
    final class Observer: NSObject, UIGestureRecognizerDelegate {
        @objc func tapped() { RailTrace.mark("map.compassTap") }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator() -> Observer { Observer() }
    #endif

    func updateUIView(_ compass: MKCompassButton, context: Context) {
        compass.mapView = mapView
    }
}


/// Location feedback shared by the map rail and the native Duo workspace.
struct MapLocationRefusal: View {
    @Bindable var controller: RailMapController
    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let refusal = controller.locationRefusal {
                // Resolved HERE rather than in the controller: the catalog is read
                // at runtime by `AppLocalization`, which is a view-tier
                // environment value. The controller names the state; this names it
                // in the reader's language.
                Text(localization.text(refusal.key, fallback: refusal.fallback))
                    .font(.caption)
                    .multilineTextAlignment(.trailing)
                    .padding(RailSpacing.s8)
                    .frame(maxWidth: 220)
                    .railGlass(in: RoundedRectangle(
                        cornerRadius: RailStyle.controlCornerRadius,
                        style: .continuous))
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(x: -12)
                    .transition(
                        RailMotion.anchoredTransition(
                            reduceMotion: reduceMotion, anchor: .trailing))
                    .allowsHitTesting(false)
            }
        }
        .railAnimation(
            RailMotion.enter, value: controller.locationRefusal,
            reduceMotion: reduceMotion)
    }
}

/// Map actions hosted by the native navigation toolbar on hinged displays.
@available(iOS 27.1, *)
struct DuoMapToolbar: ToolbarContent {
    @Bindable var controller: RailMapController
    var onLayers: () -> Void
    /// Legend and sources: the same map-chrome home the rail's info button
    /// is on every other layout (pass 3 moved it out of the gear).
    var onInfo: () -> Void
    var isMenuHidden = false
    var onToggleMenu: (() -> Void)? = nil
    /// Folded Search replaces the full tabs with a compact native menu.
    var onSelectPage: ((WorkspaceTab) -> Void)? = nil
    @Environment(AppLocalization.self) private var localization

    var body: some ToolbarContent {
        if let onSelectPage {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(WorkspaceTab.allCases) { tab in
                        Button {
                            RailTrace.mark("Button")
                            onSelectPage(tab)
                        } label: {
                            Label(localization.text(tab.tabLocalizationKey, fallback: tab.tabFallbackName),
                                  systemImage: tab.systemImage)
                        }
                    }
                    Divider()
                    Menu {
                        mapActions
                    } label: {
                        Label(localization.text("ios.keyboard.map", fallback: "Map"), systemImage: "map")
                    }.railTraceTap("Menu")
                    .accessibilityIdentifier("duoKeyboardMapMenu")
                } label: {
                    Label(localization.text("ios.duo.more", fallback: "More"), systemImage: "ellipsis")
                }.railTraceTap("Menu")
                .accessibilityIdentifier("duoKeyboardMoreButton")
            }
#if !targetEnvironment(macCatalyst)
            .axisBehavior(.verticalPreferred)
#endif
            .sharedBackgroundVisibility(.visible)
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                mapActions.labelStyle(.iconOnly)
            }
#if !targetEnvironment(macCatalyst)
            .axisBehavior(.verticalPreferred)
#endif
            .sharedBackgroundVisibility(.visible)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                RailTrace.mark("Button")
                controller.toggleFollowUser()
            } label: {
                Label(localization.text("ios.currentLocation", fallback: "Current location"),
                    systemImage: controller.isFollowingUser ? "location.fill" : "location")
            }
            .labelStyle(.iconOnly)
            .accessibilityIdentifier("mapLocateToggle")
            .accessibilityAddTraits(controller.isFollowingUser ? [.isSelected] : [])
        }
#if !targetEnvironment(macCatalyst)
        .axisBehavior(.verticalPreferred)
#endif
        .sharedBackgroundVisibility(.visible)
        if let onToggleMenu {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: { [perform = onToggleMenu] in RailTrace.mark("Button"); perform() }) {
                    Label(localization.text(isMenuHidden ? "ios.menu.show" : "ios.menu.hide",
                        fallback: isMenuHidden ? "Show menu card" : "Hide menu card"),
                        systemImage: "sidebar.right")
                }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("dockPanelToggle")
                .accessibilityValue(Text(isMenuHidden ? "hidden" : "visible"))
            }
#if !targetEnvironment(macCatalyst)
            .axisBehavior(.verticalPreferred)
#endif
            .sharedBackgroundVisibility(.visible)
        }
    }

    @ViewBuilder
    private var mapActions: some View {
        Button {
            RailTrace.mark("Button")
            controller.showsNetwork.toggle()
        } label: {
            Label(localization.text("map.allRailways", fallback: "Rail network"),
                systemImage: controller.showsNetwork ? "tram.fill" : "tram")
        }
        .accessibilityIdentifier("mapNetworkToggle")
        .accessibilityAddTraits(controller.showsNetwork ? [.isSelected] : [])

        Button {
            RailTrace.mark("Button")
            controller.layers.routes.toggle()
        } label: {
            Label(localization.countryText("map.routes", fallback: "Train routes"),
                systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
        .accessibilityLabel(Text(localization.countryText("map.routes", fallback: "Train routes")))
        .accessibilityIdentifier("mapRoutesToggle")
        .accessibilityAddTraits(controller.layers.routes ? [.isSelected] : [])

        Button(action: { [perform = onLayers] in RailTrace.mark("Button"); perform() }) {
            Label(localization.text("map.layers", fallback: "Map layers"),
                systemImage: "square.3.layers.3d")
        }
        .accessibilityIdentifier("mapLayersButton")

        Button(action: { [perform = onInfo] in RailTrace.mark("Button"); perform() }) {
            Label(localization.countryText("info.button", fallback: "Legend and sources"),
                systemImage: "info.circle")
        }
        .accessibilityIdentifier("mapInfoButton")
    }

}
