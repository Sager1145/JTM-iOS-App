import MapKit
import RailCore
import RailPresentation
import SwiftUI

struct RailMapView: View {
    // Keep the rendered network, tap scope and trip label inputs in sync.
    static var isolatesMobileTrips: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .phone || UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }

    var rides: [RiddenRouteStore.DrawnRide]
    /// Every solved ride, whatever the list's scope, visibility or cap. A
    /// trip-note place pick draws its trip from here, so a trip that is
    /// selected but scoped off the map can still be picked on.
    var pickableRides: [RiddenRouteStore.DrawnRide]
    /// The scoped trains for Metal trip display, built directly from the
    /// itinerary store's trains (workspace-derived, trip-capped) so trip
    /// display never waits on the legacy ride solve. Pick mode swaps in
    /// the picked trip's train in `body`.
    var tripTrains: [Train]
    var comparingRoutes = false
    var previewingRoutes = false
    /// Whether the itinerary (train) store is still loading — the Metal
    /// trip inputs' loading gate. Distinct from `ridesAreLoading` below,
    /// which keeps gating ride annotations exactly as before.
    var tripsAreLoading: Bool = false
    /// The definitive journey inventory (`ItineraryStore.trainIDs`), for
    /// the Metal host's tombstone-on-delete diff — never the scoped rides
    /// above. Nil means no signal this pass: the host baselines nothing
    /// and tombstones nothing. A trip-note pick also sends nil (see
    /// `body`), so no diff lands mid-pick.
    var workingSetTrainIDs: Set<String>? = nil
    var selectedTrainID: String?
    /// The date the reader has scoped the ride list to, or `Dates.allDates`.
    ///
    /// The map needs it for two things it cannot otherwise decide: which rides
    /// are off-date and should draw at `DisplaySettings.dimOpacity` rather than
    /// vanish, and — with `DrawnRide.daySpan` — which half of an overnight ride
    /// runs on the other calendar day, which `showFullCrossDay` either dashes
    /// or draws solid. Defaulted so a preview needs no date.
    var selectedDate: String = Dates.allDates
    var showsNetwork: Bool
    /// The wire to the control bar, which lives elsewhere in the layout — at
    /// the bottom of the screen on iPhone, at the foot of the sidebar on iPad.
    var controller: RailMapController
    /// Every ride under the tap, nearest first — empty when the tap landed on
    /// none. See ``Coordinator/handleMapTap(_:)``: a touch cannot hover, so
    /// the choice between crossing lines is handed up rather than guessed at.
    var onSelectRide: ([String]) -> Void
    var onSelectStation: (StationCard) -> Void = { _ in }

    /// The 顯示調節 numbers.
    ///
    /// Read from the environment rather than taken as a parameter: `AppShell`
    /// publishes one `DisplaySettings`, the panel that edits it and the map
    /// that draws with it sit in different branches of the tree, and threading
    /// it through every view between would make the ride list an intermediary
    /// in a conversation it takes no part in. Optional so a preview that never
    /// installed one draws at the defaults instead of trapping.
    ///
    /// `@Environment` has no `init(wrappedValue:)`, so this is NOT part of the
    /// memberwise initialiser and `RailWorkspaceView`'s call site is untouched.
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?

    /// The reader's language, for the three places on this map that carry a
    /// station's NAME rather than its mark: the network's station callout, the
    /// ride's own station captions, and the origin / destination cards.
    ///
    /// Read from the environment for the same reason `displaySettings` is —
    /// `AppShell` publishes one and the map is not on the path between it and
    /// the settings panel — and optional for the same reason: a preview that
    /// installed none draws the packages' own names rather than trapping.
    @Environment(AppLocalization.self) private var localization: AppLocalization?

    /// Only for whether the trips are still loading, so the tap index is not
    /// prebuilt per partial publish. Optional and outside the memberwise
    /// initialiser, like the two above.
    @Environment(RiddenRouteStore.self) private var riddenRoutes: RiddenRouteStore?

    /// The environment read happens HERE, in a `body`.
    ///
    /// A `UIViewRepresentable` has no body, and `updateUIView` is not a scope
    /// SwiftUI is documented to install observation tracking around — so a
    /// 顯示調節 value first read inside it might never schedule an update when
    /// the reader next moved the slider. Read in a body it is tracked like any
    /// other observable property, and the surface below then takes the numbers
    /// as a plain value, exactly the way it already takes the lines and the
    /// rides.
    var body: some View {
        // Pick only from this trip. The workspace manages the temporary
        // network switch independently of which rides are selectable.
        let pickID = controller.tripNotePickTrainID
        let pickRides = controller.tripNotePickRides(from: pickableRides)
        let mobile = Self.isolatesMobileTrips
        let selection = mobile ? (pickID ?? selectedTrainID) : selectedTrainID
        let isolate = mobile && selection != nil
        // The temporary selection also governs note annotations and taps.
        // The user's switches remain untouched for the return to the list.
        let requested = pickID == nil && !comparingRoutes ? controller.layers : Self.pickLayers
        let effectiveLayers = isolate || previewingRoutes ? requested.showingSelectedRoute : requested
        Surface(
            rides: pickRides ?? rides,
            // Pick mode draws the picked trip alone, trains included. The
            // picked ride's PackInput is the only Train this view holds
            // for a pickable ride, so its train is recovered from there;
            // a not-yet-drawn pick hands no trains, as it handed no rides.
            tripTrains: pickID == nil
                ? tripTrains
                : (pickRides?.compactMap { $0.packInput?.train } ?? []),
            tripsAreLoading: tripsAreLoading,
            // Paused while picking: the pick draws 0–1 rides and the host
            // must not diff (or adopt a new baseline) mid-pick.
            workingSetTrainIDs: pickID == nil ? workingSetTrainIDs : nil,
            selectedTrainID: selection,
            selectedDate: selectedDate,
            showFullCrossDay: displaySettings?.showFullCrossDay ?? DisplaySettings.Defaults.showFullCrossDay,
            showsNetwork: !isolate && showsNetwork,
            // Read HERE, in a body, for the same reason the 顯示調節 numbers
            // are: `updateUIView` is not a scope SwiftUI installs observation
            // tracking around, so a switch first read down there might never
            // schedule the update that redraws it.
            layers: effectiveLayers,
            draftMap: controller.draftMap,
            tripNoteMap: controller.tripNoteMap,
            tripNotePickRevision: controller.tripNotePickRevision,
            autoFocusRequest: controller.autoFocusRequest,
            isMapReady: controller.isMapReady,
            controller: controller,
            localization: localization,
            labelLanguage: localization?.language,
            riddenRoutes: riddenRoutes,
            onSelectRide: onSelectRide, onSelectStation: onSelectStation
        )
        .overlay {
            if let pickID {
                let ride = pickRides?.first { $0.id == pickID }
                let snapshot = controller.tripNoteMap
                let fromTrip = snapshot.selectedTrainID == pickID && !snapshot.selectedStops.isEmpty
                TripNotePickOverlay(
                    controller: controller, ride: ride,
                    stops: fromTrip ? snapshot.selectedStops : ride?.stops ?? [],
                    region: fromTrip ? snapshot.selectedRegion ?? ride?.country : ride?.country,
                    visibleRideCount: pickRides?.count ?? 0)
            }
        }
    }

    /// The selected trip's line, beads and names, whatever the reader's own
    /// layer switches say: the pick is about choosing a place on them.
    private static let pickLayers = MapLayers()

    /// The `MKMapView` itself, and everything that draws into it.
    struct Surface: UIViewRepresentable {
        var rides: [RiddenRouteStore.DrawnRide]
        /// Forwarded to the coordinator's PackInput memo; see
        /// `RailMapView.tripTrains`.
        var tripTrains: [Train]
        var tripsAreLoading: Bool
        /// Forwarded to the coordinator/host tombstone diff; nil = no
        /// signal this pass (see `RailMapView.workingSetTrainIDs`).
        var workingSetTrainIDs: Set<String>?
        var selectedTrainID: String?
        var selectedDate: String
        var showFullCrossDay: Bool
        var showsNetwork: Bool
        var layers: MapLayers
        var draftMap: DraftMapSnapshot
        var tripNoteMap: TripNoteMapSnapshot
        var tripNotePickRevision: Int
        var autoFocusRequest: MapCameraPolicy.FocusRequest?
        var isMapReady: Bool
        var controller: RailMapController
        var localization: AppLocalization?
        var labelLanguage: Localization.Language? = nil
        var riddenRoutes: RiddenRouteStore?
        var onSelectRide: ([String]) -> Void
        var onSelectStation: (StationCard) -> Void = { _ in }

        /// MapKit need not send a camera callback when only the window size
        /// changes. Report layout separately so Stage Manager and Mac resizing
        /// cannot leave network eligibility or culling at the previous size.
        final class ViewportMapView: MKMapView {
            var onSizeChange: ((MKMapView) -> Void)?
            private var reportedSize: CGSize = .zero
            var preservesCameraOnResize: (() -> Bool)?
            var cameraIntentRevision: (() -> UInt64?)?
            private var resizeCamera: (camera: MKMapCamera, revision: UInt64)?

            override var frame: CGRect {
                willSet { captureCameraBeforeResize(to: newValue.size) }
            }

            override var bounds: CGRect {
                willSet { captureCameraBeforeResize(to: newValue.size) }
            }

            private func captureCameraBeforeResize(to size: CGSize) {
                guard size != bounds.size, bounds.width > 1, bounds.height > 1,
                    size.width > 1, size.height > 1, resizeCamera == nil,
                    userTrackingMode == .none, preservesCameraOnResize?() == true
                else { return }
                guard let revision = cameraIntentRevision?(),
                    let saved = camera.copy() as? MKMapCamera else { return }
                resizeCamera = (saved, revision)
            }
            #if DEBUG
            weak var renderStatus: UILabel?
            weak var gestureTarget: UIView?
            #endif

            override func layoutSubviews() {
                super.layoutSubviews()
                // MapKit can shift the center as its viewport and safe-area
                // margins change. A passive resize keeps the existing camera.
                if let saved = resizeCamera {
                    resizeCamera = nil
                    if preservesCameraOnResize?() == true, userTrackingMode == .none,
                        cameraIntentRevision?() == saved.revision {
                        setCamera(saved.camera, animated: false)
                    }
                }
                #if DEBUG
                // The map extends beneath system chrome. A probe at (0, 0)
                // can disappear from accessibility snapshots after rotation
                // or resizing even though the railway rendered successfully.
                let windowInsets = window?.safeAreaInsets ?? .zero
                renderStatus?.frame.origin = CGPoint(
                    x: max(safeAreaInsets.left, windowInsets.left) + 8,
                    y: max(safeAreaInsets.top, windowInsets.top) + 8)
                // A square has the same usable pinch span after XCTest
                // rotates screen coordinates. A full-width landscape strip
                // becomes a narrow portrait strip and truncates the gesture.
                let left = max(safeAreaInsets.left, windowInsets.left,
                               bounds.width > bounds.height ? layoutMargins.left : 0)
                let right = max(safeAreaInsets.right, windowInsets.right,
                                bounds.width > bounds.height ? layoutMargins.right : 0)
                let targetSide = max(0, min(300, bounds.width - left - right - 48, bounds.height * 0.28))
                // Rotation can sweep beyond the element's inset pinch rect.
                // On a small portrait phone, keep that sweep above the right
                // toolbar and resident sheet as well as inside the map.
                let centeredProbe = UITestLaunchConfiguration.current[.centeredGestureTarget] == "1"
                // MapKit centers the camera inside the margins reserved
                // for the dock, including on a portrait iPad. A probe at
                // bounds.midX would tap empty track west of the station.
                let viewport = bounds.inset(by: layoutMargins)
                let targetCenterX = centeredProbe ? viewport.midX : (bounds.width + left - right) / 2
                let targetCenterY = centeredProbe ? viewport.midY : bounds.height * (
                    bounds.width < 500 && bounds.height > bounds.width ? 0.3 : 0.5)
                gestureTarget?.frame = CGRect(
                    x: targetCenterX - targetSide / 2,
                    y: targetCenterY - targetSide / 2,
                    width: targetSide, height: targetSide)
                #endif
                guard bounds.size != reportedSize else { return }
                reportedSize = bounds.size
                onSizeChange?(self)
            }
        }

        func makeUIView(context: Context) -> MetalRailHostView {
            let mapView = ViewportMapView()
            mapView.preservesCameraOnResize = { [weak coordinator = context.coordinator] in
                guard let coordinator else { return false }
                return coordinator.preservesCameraDuringResize
            }
            mapView.cameraIntentRevision = { [weak coordinator = context.coordinator] in
                coordinator?.controller?.cameraIntentRevision
            }
            mapView.onSizeChange = { [weak coordinator = context.coordinator] view in
                coordinator?.controller?.restoreCameraAfterLayout(on: view)
                coordinator?.viewportSizeChanged(on: view)
            }
#if DEBUG
            // UI tests used to prove only that the “全部線路” switch stayed
            // responsive, while a screenshot that nobody asserted on was the
            // sole evidence that the railway layer actually drew. A one-point,
            // visually empty label gives XCTest a machine-readable render state;
            // it is compiled out of release builds and cannot intercept input.
            let renderStatus = RouteStressStatusLabel(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            let stress = RouteStressHarness.enabled
            renderStatus.readStatus = { [weak coordinator = context.coordinator, weak renderStatus, weak mapView, weak controller] in
                let geometry = (mapView?.superview as? MetalRailHostView)?.geometryStatus ?? ""
                let selection = stress ? (coordinator?.stressSelectionReadiness() ?? "") : ""
                let style = (mapView?.preferredConfiguration as? MKStandardMapConfiguration)?.emphasisStyle
                let intent = ";cameraIntent:\(controller?.cameraIntentRevision ?? 0);focusRevision:\(controller?.focusRequestCount ?? 0);basemapMuted:\(style == .muted ? 1 : 0)"
                let fit = ";fitRevision:\(controller?.explicitFitRevision ?? 0);focusBottom:\(controller?.lastExplicitFitBottom ?? 0)"
                return (renderStatus?.text ?? "") + geometry + selection + intent + fit
            }
            renderStatus.text = " "
            renderStatus.textColor = .clear
            renderStatus.isUserInteractionEnabled = false
            renderStatus.isAccessibilityElement = true
            renderStatus.accessibilityIdentifier = "railMapRenderStatus"
            mapView.addSubview(renderStatus)
            mapView.renderStatus = renderStatus
            context.coordinator.attachDiagnosticsStatus(renderStatus)
            if UITestLaunchConfiguration.current[.gestureTarget] == "1" {
                let target = UIView()
                target.isUserInteractionEnabled = false
                target.isAccessibilityElement = true
                target.accessibilityIdentifier = "railMapGestureTarget"
                target.accessibilityLabel = "Map gesture area"
                mapView.addSubview(target)
                mapView.gestureTarget = target
            }
#endif
            mapView.delegate = context.coordinator
            mapView.showsCompass = true
            mapView.showsScale = true
#if targetEnvironment(macCatalyst)
            // Catalyst's MKMapView adds a ± pair by default. Pinch, scroll and
            // the ⌘+/⌘− shortcuts already zoom, and the pair crowded the rail.
            mapView.showsZoomControls = false
#endif

            // Keep one subdued basemap across layer and trip selections.
            // City names underneath the railway should not compete with stops.
            let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
            configuration.pointOfInterestFilter = .excludingAll
            mapView.preferredConfiguration = configuration
            // A light wash over Apple's roads, land and rail lines (not its
            // labels, not our railway) so the railway reads first; see
            // `BaseMapDimming`.
            BaseMapDimming.install(on: mapView)

            context.coordinator.mapView = mapView
            context.coordinator.observeMemoryWarnings()
            context.coordinator.onSelectRide = onSelectRide
            context.coordinator.onSelectStation = onSelectStation
            context.coordinator.controller = controller
            controller.mapView = mapView
#if DEBUG
            controller.answerTapForUITest = { [weak coordinator = context.coordinator, weak mapView] point, doubleTap in
                guard let coordinator, let mapView else { return nil }
                return coordinator.answerTapForUITest(at: point, on: mapView, doubleTap: doubleTap)
            }
#endif
            let tap = UITapGestureRecognizer(
                target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
            tap.delegate = context.coordinator
            // The tap only reads the touch: an annotation view under the finger
            // still gets its own touches and MapKit's selection.
            tap.cancelsTouchesInView = false
            tap.delaysTouchesBegan = false
            tap.delaysTouchesEnded = false
            context.coordinator.tapRecognizer = tap
            mapView.addGestureRecognizer(tap)
            let settledTap = UITapGestureRecognizer(
                target: context.coordinator, action: #selector(Coordinator.handleSettledTap(_:)))
            settledTap.delegate = context.coordinator
            settledTap.cancelsTouchesInView = false
            settledTap.delaysTouchesBegan = false
            settledTap.delaysTouchesEnded = false
            context.coordinator.settledTapRecognizer = settledTap
            mapView.addGestureRecognizer(settledTap)

            // A tap that hits something answers on the lift. The first tap of a
            // double tap is therefore NOT held back by the double-tap
            // recogniser: `tap` no longer requires `doubleTap` to fail. A
            // double tap that lands on one trip selects it and zooms
            // (`MapTapPolicy.doubleTapAnswer`); the second tap of any double
            // tap is never answered as a tap (`MapTapPolicy.receives`).
            //
            // The answers that still wait for the double-tap window are the
            // empty-map clear (zooming in on empty water must not clear the
            // trip the reader just chose) and, while a panel-hosted card is
            // open, a station or line card (a double tap there only zooms;
            // `MapTapPolicy.defersAnswer`). `tap` only BANKS those;
            // `settledTap` delivers them once `doubleTap` has failed, and
            // `doubleTap` cancels them.
            //
            // `doubleTap` consumes nothing (`cancelsTouchesInView` and the two
            // touch delays are all off, and the coordinator answers `true` to
            // `shouldRecognizeSimultaneouslyWith`), so MapKit's own
            // double-tap-to-zoom, a private recogniser this cannot name, still
            // sees the same pair of taps it always did.
            let doubleTap = UITapGestureRecognizer(
                target: context.coordinator, action: #selector(Coordinator.handleMapDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.delegate = context.coordinator
            doubleTap.cancelsTouchesInView = false
            doubleTap.delaysTouchesBegan = false
            doubleTap.delaysTouchesEnded = false
            mapView.addGestureRecognizer(doubleTap)
            settledTap.require(toFail: doubleTap)

            // Three SENSORS, not gestures: they never move the map and never
            // consume a touch, they only let the coordinator know that a finger
            // is on it. See `Coordinator.handleManipulation(_:)` for what that
            // answer is worth — MapKit reports where the map ENDED UP, and
            // never whether the reader is still moving it.
            //
            // `cancelsTouchesInView = false` is what makes them harmless: every
            // touch still reaches MapKit's own pinch and pan untouched, and
            // `shouldRecognizeSimultaneouslyWith` (which this coordinator
            // answers `true` to) is documented to GUARANTEE simultaneous
            // recognition from either side of a pair.
            for sensor in [
                UIPinchGestureRecognizer(
                    target: context.coordinator,
                    action: #selector(Coordinator.handleManipulation(_:))),
                UIPanGestureRecognizer(
                    target: context.coordinator,
                    action: #selector(Coordinator.handleManipulation(_:))),
                UIRotationGestureRecognizer(
                    target: context.coordinator,
                    action: #selector(Coordinator.handleManipulation(_:))),
            ] as [UIGestureRecognizer] {
                sensor.delegate = context.coordinator
                sensor.cancelsTouchesInView = false
                sensor.delaysTouchesBegan = false
                sensor.delaysTouchesEnded = false
                mapView.addGestureRecognizer(sensor)
                context.coordinator.manipulationSensors.append(sensor)
                // The map can pan and select on the same contact when the
                // delegates allow simultaneous recognition. A real camera
                // gesture must fail selection, including its final hold.
                // These are our own sensors; MapKit still receives all input.
                tap.require(toFail: sensor)
                settledTap.require(toFail: sensor)
            }

            // Dark mode is not just a darker basemap: the packages ship a separate
            // colour per line for it, so the overlays have to be rebuilt with the
            // other palette. MapKit recolours itself; these do not.
            mapView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
                (view: MKMapView, _: UITraitCollection) in
                context.coordinator.appearanceChanged(on: view)
                BaseMapDimming.appearanceChanged(on: view)
            }
            // The container owns this exact mapView (all wiring above stays on
            // it) and adds the Metal sibling above it; it also locks pitch,
            // which the Metal camera probes require. See MetalRailHost.swift.
            // Interim stacking: ride overlays/annotations draw inside this
            // MKMapView, under the Metal network, until trips move to Metal.
            let host = MetalRailHostView(mapView: mapView)
            riddenRoutes?.attachMetalHost(host)
            return host
        }

        func updateUIView(_ container: MetalRailHostView, context: Context) {
            riddenRoutes?.attachMetalHost(container)
            let mapView = container.mapView
            context.coordinator.controller = controller
            context.coordinator.onSelectRide = onSelectRide
            context.coordinator.onSelectStation = onSelectStation
            context.coordinator.localization = localization
            controller.updateTripLabelViewport()
            container.setLabelLanguage(labelLanguage)
            context.coordinator.reconcileDraftPins(draftMap, on: mapView)
            context.coordinator.update(
                rides: rides,
                tripTrains: tripTrains,
                tripsAreLoading: tripsAreLoading,
                workingSetTrainIDs: workingSetTrainIDs,
                selectedTrainID: selectedTrainID,
                selectedDate: selectedDate,
                showFullCrossDay: showFullCrossDay,
                showsNetwork: showsNetwork,
                layers: layers,
                autoFocusRequest: isMapReady ? autoFocusRequest : nil,
                on: mapView
            )
            context.coordinator.reconcileTripNotes(tripNoteMap, on: mapView)
            context.coordinator.syncTripNotePick(revision: tripNotePickRevision, on: mapView)
        }

        static func dismantleUIView(_ container: MetalRailHostView, coordinator: Coordinator) {
            coordinator.tearDown(container.mapView)
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

    }
}

private extension MapLayers {
    var showingSelectedRoute: MapLayers {
        var copy = self
        copy.routes = true
        copy.terminals = true
        return copy
    }
}
