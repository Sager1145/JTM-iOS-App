import CoreLocation
import MapKit
import Observation
import RailCore
import RailPresentation
import SwiftUI

/// The commands the control bar can give the map, and the state it reads back.
///
/// The bar and the map are in different halves of the layout — on iPad the bar
/// lives at the foot of the sidebar while the map fills the detail pane — so
/// they cannot talk by being nested. This object is the wire between them.
///
/// It is also where the difference between the two "locate" buttons is kept
/// honest. The web app's 定位 button fits the *selection*: it frames the
/// railway being looked at. It has never had anything to do with where the
/// reader is standing, which is why this adds a second, separate button for
/// that. Collapsing the two would silently change what 定位 means.
@MainActor
@Observable
final class RailMapController {

    @ObservationIgnored private var cameraPolicy = MapCameraPolicy()
    var cameraIntentRevision: UInt64 { cameraPolicy.intentRevision }
    #if DEBUG
    // User pans and cancelled requests also advance cameraIntentRevision.
    // Count only enabled focus requests when checking for duplicate fits.
    @ObservationIgnored private(set) var focusRequestCount = 0
    #endif
    private(set) var autoFocusRequest: MapCameraPolicy.FocusRequest?

    func requestAutoFocus(
        _ target: MapCameraPolicy.FocusTarget, enabled: Bool
    ) {
        let olderFitRunning = cameraPolicy.focusFitRunning
        autoFocusRequest = cameraPolicy.requestFocus(target, enabled: enabled)
        // A disabled request (nil) leaves the older animation to finish:
        // stopping it would freeze the camera mid-flight for nothing.
        if olderFitRunning, autoFocusRequest != nil { stopFocusFit() }
        if autoFocusRequest != nil {
            #if DEBUG
            focusRequestCount += 1
            #endif
            pendingFollow = false
        }
    }

    func takeAutoFocusRequest(
        matching request: MapCameraPolicy.FocusRequest?
    ) -> MapCameraPolicy.FocusRequest? {
        guard request == autoFocusRequest else { return nil }
        return cameraPolicy.takeFocusRequest()
    }

    func pendingAutoFocusRequest(
        matching request: MapCameraPolicy.FocusRequest?
    ) -> MapCameraPolicy.FocusRequest? {
        guard request == autoFocusRequest else { return nil }
        return cameraPolicy.pendingFocusRequest
    }

    func cancelAutoFocus() {
        if cameraPolicy.cancelFocus() { stopFocusFit() }
    }

    /// The coordinator's map reported its settled region: a focus fit is over.
    func endFocusFit() { cameraPolicy.endFocusFit() }

    /// Stop a focus animation an older request started, where it is, so a
    /// newer pick's framing is not queued behind it.
    private func stopFocusFit() {
        guard let mapView else { return }
        mapView.setVisibleMapRect(mapView.visibleMapRect, animated: false)
    }

    func isCurrentAutoFocus(_ request: MapCameraPolicy.FocusRequest) -> Bool {
        cameraPolicy.isCurrent(request)
    }

    // MARK: - state the bar renders from

    /// Map bearing in degrees. The compass needle points at true north, so it
    /// is drawn rotated by the negation of this.
    private(set) var headingDegrees: Double = 0

    /// Whether the map is currently following the device.
    private(set) var isFollowingUser = false

    /// Whether the rail network is drawn. The web app makes the network an
    /// opt-in layer rather than a permanent fixture, and the train button is
    /// that switch.
    ///
    /// Off to start with, which is what "opt-in" means and what the web app
    /// does (`app-map-init.js`, the `map.allRailways` toggle). It shipped
    /// defaulted on, and the reason that is wrong is the reason the web app
    /// gives for its own default: every railway in the country drawn under the
    /// reader's own rides buries the thing the app is for. A first launch is
    /// not blank without it — the basemap is still there, exactly as it is in
    /// the browser.
    private var networkRequested = false

    // A temporary map starts with the network off. Keep its switch independent
    // so leaving the map restores the original choice, including an off state.
    private var temporaryNetwork: Bool?

    var showsNetwork: Bool {
        get { temporaryNetwork ?? networkRequested }
        set {
            if temporaryNetwork != nil {
                temporaryNetwork = newValue
            } else {
                networkRequested = newValue
            }
        }
    }

    func useTemporaryNetworkSetting(_ active: Bool) {
        guard active != (temporaryNetwork != nil) else { return }
        temporaryNetwork = active ? false : nil
    }

    // The first map update can precede the workspace's onChange callback.
    func networkVisible(temporary: Bool) -> Bool {
        temporary ? (temporaryNetwork ?? false) : networkRequested
    }

    /// Pins for the journey being edited. Empty when the editor is not up.
    /// The map reads this; the editor does not solve a route from it.
    var draftMap = DraftMapSnapshot(revision: 0, pins: [])

    /// Live draft preview train pushed from `JourneyEditorView` straight onto
    /// the main `MetalRailHostView` base map (solved via `PackTripSolver` in ~5 ms),
    /// replacing the legacy duplicate `TripMapView`.
    var draftPreviewTrain: Train?

    /// A tap on a draft bubble. Not a station-sheet opener.
    @ObservationIgnored var onDraftPin: ((UUID) -> Void)?

    /// False after the editor closes, so a late publish cannot put pins back.
    @ObservationIgnored var acceptsDraftMap = false

    /// Trip notes the map draws: counts for every trip, the notes of the
    /// selected one. Written by the workspace; see ``TripNoteMapSnapshot``.
    var tripNoteMap = TripNoteMapSnapshot()

    /// A tap on a selected trip's "!": (trip id, note id).
    @ObservationIgnored var onTripNote: ((String, String) -> Void)?

    /// The trip a note place is being picked on, while the note editor waits
    /// for it. Nil when no pick is in progress. While it is set the map draws
    /// only that trip, holds its selection, and shows the centre pin.
    #if os(iOS) && !targetEnvironment(macCatalyst)
    // Trips without drawable geometry still offer the station picker.
    var notePickerBottom: CGFloat = 0
    #endif
    private(set) var tripNotePickTrainID: String?
    /// Bumped by each ``beginTripNotePick(trainID:initial:onFinish:)``, so the
    /// map frames a new pick exactly once.
    private(set) var tripNotePickRevision = 0
    /// The place the pick starts on, when an existing note is being moved.
    @ObservationIgnored private(set) var tripNotePickInitial: TripNoteAnchor?
    @ObservationIgnored private var tripNotePickHandler: ((TripNoteAnchor?) -> Void)?
    /// What the centre pin is over right now. Written by the map coordinator
    /// as the camera moves; read by ``TripNotePickOverlay``.
    var tripNotePickFeedback: TripNotePickFeedback?

    /// Start picking a place on `trainID`'s line. `onFinish` hears the anchor,
    /// or nil when the pick is cancelled. A pick already waiting is cancelled
    /// first, so its caller hears nil rather than nothing.
    ///
    /// A second call for the train already being picked is refused: the first
    /// pick and its `onFinish` stay in charge, and the new caller hears nil.
    func beginTripNotePick(trainID: String, initial: TripNoteAnchor?,
                           onFinish: @escaping (TripNoteAnchor?) -> Void) {
        guard tripNotePickTrainID != trainID else {
            onFinish(nil)
            return
        }
        cancelTripNotePick()
        tripNotePickInitial = initial
        tripNotePickHandler = onFinish
        tripNotePickRevision &+= 1
        #if os(iOS) && !targetEnvironment(macCatalyst)
        notePickerBottom = tripNotePickBarBottom
        #endif
        tripNotePickTrainID = trainID
    }

    /// Ends the pick with `anchor`.
    func finishTripNotePick(_ anchor: TripNoteAnchor) { endTripNotePick(anchor) }

    /// Safe when idle: nothing is written and nobody is called.
    func cancelTripNotePick() {
        guard tripNotePickTrainID != nil || tripNotePickHandler != nil else { return }
        endTripNotePick(nil)
    }

    /// Cancel only a pick on `trainID`, for a screen that is going away and
    /// must not end a pick another screen started.
    func cancelTripNotePickIfOwned(trainID: String) {
        guard tripNotePickTrainID == trainID else { return }
        cancelTripNotePick()
    }

    /// The pick and the camera as they are now. A location fix that comes
    /// back after either moved on is stale and must not move the map.
    struct TripNotePickToken: Equatable {
        fileprivate let revision: Int
        fileprivate let readerMoves: Int
    }

    func tripNotePickToken() -> TripNotePickToken? {
        guard tripNotePickTrainID != nil else { return nil }
        return TripNotePickToken(revision: tripNotePickRevision, readerMoves: readerCameraMoves)
    }

    func tripNotePickTokenIsCurrent(_ token: TripNotePickToken?) -> Bool {
        token != nil && tripNotePickToken() == token
    }

    /// Counts the reader's own camera moves (a finger on the map).
    /// Observed so the pick overlay can clear its location message on a pan.
    private(set) var readerCameraMoves = 0

    /// The rides the map draws during a pick: the picked trip's solved ride
    /// from `source` (every solved ride, whatever the list's scope), or none
    /// while it has not been drawn yet. Kept by source buffer and pick id so
    /// repeated SwiftUI passes hand the map the same array.
    func tripNotePickRides(from source: [RiddenRouteStore.DrawnRide]) -> [RiddenRouteStore.DrawnRide]? {
        guard let id = tripNotePickTrainID else {
            tripNotePickRideCache = nil
            return nil
        }
        if let cache = tripNotePickRideCache, cache.id == id, ArrayGeneration.same(cache.source, source) {
            return cache.value
        }
        let value = source.first { $0.id == id }.map { [$0] } ?? []
        tripNotePickRideCache = (source, id, value)
        return value
    }

    @ObservationIgnored private var tripNotePickRideCache:
        (source: [RiddenRouteStore.DrawnRide], id: String, value: [RiddenRouteStore.DrawnRide])?

    private func endTripNotePick(_ anchor: TripNoteAnchor?) {
        let handler = tripNotePickHandler
        tripNotePickHandler = nil
        tripNotePickInitial = nil
        if tripNotePickTrainID != nil { tripNotePickTrainID = nil }
        if tripNotePickFeedback != nil { tripNotePickFeedback = nil }
        handler?(anchor)
    }

    /// Distance from the map's bottom edge to the pick's bottom bar: above
    /// the sheet or menu covering the map, and above the home indicator.
    var tripNotePickBarBottom: CGFloat {
        max(journeyMenuBottomObstruction ?? bottomObstruction, mapView?.safeAreaInsets.bottom ?? 0) + 12
    }

    /// The part of the map the pick leaves open: below the banner, above the
    /// bottom bar, clear of the docked cards at the sides.
    var tripNotePickInsets: UIEdgeInsets {
        let framing = framingInsets
        return UIEdgeInsets(
            top: (mapView?.safeAreaInsets.top ?? 0) + 110, left: framing.left,
            bottom: tripNotePickBarBottom + 76, right: framing.right)
    }

    /// Where the centre pin's tip is, in the map view's coordinates.
    func tripNotePickPoint() -> CGPoint? {
        guard let mapView, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return nil }
        let open = mapView.bounds.inset(by: tripNotePickInsets)
        guard open.width > 0, open.height > 0 else {
            return CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY)
        }
        return CGPoint(x: open.midX, y: open.midY)
    }

    /// Frame the picked trip in the part of the map the pick leaves open.
    func frameTripNotePick(_ region: MKCoordinateRegion) {
        guard let mapView else { return }
        let rect = MapProjection.mapRect(of: region)
        guard !rect.isNull else { return }
        claimCamera()
        stopFollowingUser()
        mapView.setVisibleMapRect(rect, edgePadding: fitPadding(for: tripNotePickInsets), animated: false)
    }

    /// Move the camera so the centre pin sits on `coordinate`, keeping zoom
    /// and heading.
    func centerTripNotePick(on coordinate: CLLocationCoordinate2D, animated: Bool) {
        guard let mapView, let pin = tripNotePickPoint() else { return }
        claimCamera()
        stopFollowingUser()
        // The map vector between the view's middle and the pin, read off the
        // map itself so heading needs no arithmetic of its own.
        let middle = MKMapPoint(mapView.convert(
            CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY), toCoordinateFrom: mapView))
        let atPin = MKMapPoint(mapView.convert(pin, toCoordinateFrom: mapView))
        let target = MKMapPoint(coordinate)
        let center = MKMapPoint(x: target.x + middle.x - atPin.x, y: target.y + middle.y - atPin.y)
        mapView.setCenter(center.coordinate,
                          animated: animated && RailMotion.cameraAnimated(reduceMotion: reduceMotion))
    }

    /// The rest of the layers menu: which of the reader's own route lines,
    /// station dots and ridden-line categories are drawn. See ``MapLayers``.
    var layers = MapLayers()
    /// Selected-station metadata failed; no empty snapshot stands in for it.
    var selectedStationFailure: String?

    /// Whether the reader has asked for less motion.
    ///
    /// Pushed in from the view rather than read here: `@Environment` belongs to
    /// a `View`, and this object is deliberately not one. §9.4 asks a camera
    /// move to become shorter or to happen outright rather than travelling, and
    /// MapKit's only control over that is `animated:` — so this is what every
    /// call below passes.
    ///
    /// The writer is `RailWorkspaceView.map`'s `onChange(of: reduceMotion,
    /// initial: true)`, and it is named here because for a while there was no
    /// writer at all: this property held its `false` default for the app's
    /// whole life, so the six `RailMotion.cameraAnimated(reduceMotion:)` calls
    /// below were a constant `true` and every camera move flew with Reduce
    /// Motion on. A pushed-in value fails silently when nobody pushes it, and
    /// nothing about the reading side shows that.
    var reduceMotion = false

    private(set) var locationAuthorization: CLAuthorizationStatus = .notDetermined

    /// Set when the reader asks to be located but the system has refused.
    /// Surfaced rather than swallowed: a button that appears to do nothing is
    /// worse than one that explains itself.
    ///
    /// A CASE rather than a sentence. This used to hold a `String(localized:)`
    /// result, and `RideSheet.swift` records why that is always wrong here:
    /// the app ships no `.lproj` bundles — its catalog is the web app's, read
    /// at runtime by `RailCore.Localization` — so `String(localized:)` returns
    /// English in all four languages while LOOKING translated. Naming the
    /// state instead lets the control bar resolve it through
    /// `AppLocalization`, which is the only thing in the app that knows what
    /// language the reader chose.
    private(set) var locationRefusal: LocationRefusal?

    /// Why the map cannot follow the device.
    ///
    /// Two cases, not one message: "you have never been asked" is a different
    /// sentence from "you said no", and the first one names the Settings path
    /// that fixes it.
    enum LocationRefusal: String, Equatable {
        /// Location Services is off for this app in Settings.
        case unavailable
        /// The reader answered the system prompt with Don't Allow.
        case declined

        var key: String {
            switch self {
            case .unavailable: "ios.location.unavailable"
            case .declined: "ios.location.declined"
            }
        }

        var fallback: String {
            switch self {
            case .unavailable:
                "Location access is off for this app. Settings › Privacy › Location Services."
            case .declined:
                "Location access was declined."
            }
        }
    }

    // MARK: - the map registers itself here

    /// Camera handed from an outgoing map to its replacement. SwiftUI may make
    /// the replacement before dismantling the old representable, or dismantle
    /// first; capturing in `willSet` covers both orders.
    @ObservationIgnored private var replacementCamera: MKMapCamera?
    @ObservationIgnored private var replacementTrackingMode: MKUserTrackingMode = .none

    /// Set by ``RailMapView.Coordinator`` once its `MKMapView` exists.
    ///
    /// Deliberately paired with an observable flag: the control stack contains
    /// an `MKCompassButton`, which cannot be constructed without a map view, so
    /// the interface has to *know* when one arrives rather than reading a
    /// non-observable reference and never being told.
    @ObservationIgnored weak var mapView: MKMapView? {
        willSet {
            guard let current = mapView, current !== newValue else { return }
            replacementCamera = current.camera.copy() as? MKMapCamera
            replacementTrackingMode = current.userTrackingMode
        }
        didSet {
            if oldValue !== mapView {
                defaultTrailingMargin = mapView?.directionalLayoutMargins.trailing
            }
            applyLayoutMargins()
            // makeUIView has no viewport yet. Setting its camera here lets
            // MapKit clamp it against zero bounds, losing center and scale.
            isMapReady = false
            if let mapView { restoreCameraAfterLayout(on: mapView) }
        }
    }

    private(set) var isMapReady = false

    func restoreCameraAfterLayout(on view: MKMapView) {
        guard mapView === view, view.bounds.width > 1, view.bounds.height > 1 else { return }
        if let camera = replacementCamera {
            let trackingMode = replacementTrackingMode
            discardReplacementCamera()
            applyLayoutMargins()
            view.setCamera(camera, animated: false)
            if trackingMode != .none { view.setUserTrackingMode(trackingMode, animated: false) }
        }
        if !isMapReady { isMapReady = true }
        if pendingFollow,
            locationAuthorization == .authorizedAlways || locationAuthorization == .authorizedWhenInUse {
            if beginFollowing() { pendingFollow = false }
        }
    }

    private func discardReplacementCamera() {
        replacementCamera = nil
        replacementTrackingMode = .none
    }

    private func claimCamera() {
        discardReplacementCamera()
        pendingFollow = false
        if cameraPolicy.claimCamera() { stopFocusFit() }
    }

    // MARK: - commands

    /// One zoom step. MapKit has no notion of a zoom level, so a step is a
    /// halving or doubling of the visible span — which is exactly what a web
    /// map's ± buttons do, and keeps the two apps' buttons comparable.
    func zoomIn() { scaleSpan(by: 0.5) }
    func zoomOut() { scaleSpan(by: 2) }

    /// Move by a fraction of the viewport, preserving zoom, heading and pitch.
    func pan(horizontal: CGFloat, vertical: CGFloat) {
        guard let mapView else { return }
        claimCamera()
        let camera = mapView.camera.copy() as! MKMapCamera
        let centre = mapView.convert(camera.centerCoordinate, toPointTo: mapView)
        let destination = CGPoint(
            x: centre.x + mapView.bounds.width * horizontal,
            y: centre.y + mapView.bounds.height * vertical)
        camera.centerCoordinate = mapView.convert(destination, toCoordinateFrom: mapView)
        mapView.setCamera(camera, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
    }

    /// One zoom step, on the CAMERA rather than on a coordinate region.
    ///
    /// This used to read `mapView.region`, scale its span and hand it back
    /// through `setRegion`, and that loses the two things a region cannot
    /// carry:
    ///
    ///   - **Heading.** `MKCoordinateRegion` has no rotation, so setting one
    ///     always produces a north-up camera. On a map the reader had turned,
    ///     every tap on + or − snapped it back to north — and the compass
    ///     button, whose whole job is to say the map is not north-up, faded out
    ///     a moment later.
    ///   - **A stable step.** On a rotated map `region.span` is the BOUNDING
    ///     BOX of the tilted viewport, which is wider than what is actually on
    ///     screen. Scaling that and converting back is not the inverse of
    ///     itself, so repeated taps drifted the centre and the step size.
    ///
    /// `centerCoordinateDistance` is the same quantity in the form the camera
    /// keeps it — metres from the centre coordinate — so halving it is one
    /// level in, heading and pitch are untouched, and the operation round-trips
    /// exactly. `resetNorth` below already worked this way; this is the other
    /// half of that.
    private func scaleSpan(by factor: Double) {
        guard let mapView else { return }
        claimCamera()
        let camera = mapView.camera.copy() as! MKMapCamera
        // Clamped for the same reason the span was: past MapKit's own limits it
        // stops accepting the value and jumps somewhere unrelated. About 150 m
        // across at the near end, and the whole globe at the far one.
        camera.centerCoordinateDistance = min(
            max(camera.centerCoordinateDistance * factor, 200), 60_000_000)
        mapView.setCamera(
            camera, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
    }

    // New-trip previews can jump between countries. Discard returns to the
    // map the reader left, unless they have since moved it themselves.
    struct DraftCamera {
        fileprivate let camera: MKMapCamera
        fileprivate let moves: Int
    }

    func captureDraftCamera() -> DraftCamera? {
        guard let mapView, mapView.userTrackingMode == .none, isMapReady,
              let camera = mapView.camera.copy() as? MKMapCamera else { return nil }
        return DraftCamera(camera: camera, moves: readerCameraMoves)
    }

    func restoreDraftCamera(_ saved: DraftCamera) {
        guard let mapView, mapView.userTrackingMode == .none,
              readerCameraMoves == saved.moves else { return }
        claimCamera()
        mapView.setCamera(saved.camera, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
    }

    /// Turn the map back to north, keeping the centre and zoom.
    func resetNorth() {
        guard let mapView else { return }
        claimCamera()
        let camera = mapView.camera.copy() as! MKMapCamera
        camera.heading = 0
        mapView.setCamera(camera, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
    }

    /// Frame the drawn railway — the native reading of the web app's 定位.
    func fitToNetwork() {
        if let rect = fitMapRect, !rect.isNull {
            fit(rect)
        }
    }

    /// Frame the selected ridden route, falling back to the complete network
    /// when no route geometry is available for the current selection.
    func fitToSelection() {
        if let rect = selectionMapRect, !rect.isNull {
            fit(rect)
        } else if let rect = fitMapRect, !rect.isNull {
            fit(rect)
        }
    }

    /// Frame a region, clear of the resident sheet.
    ///
    /// The map hands regions rather than rects — `region(covering:)` is what
    /// it computes from a ride's own strokes — so the conversion belongs here,
    /// with the padding rule it feeds, rather than at every caller.
    func fit(_ region: MKCoordinateRegion, animated: Bool? = nil, startedByFocus: Bool = false) {
        fit(MapProjection.mapRect(of: region), animated: animated, startedByFocus: startedByFocus)
    }

    /// Frame an extent, clear of the resident sheet.
    ///
    /// The bottom inset is the sheet's own height (§9.5.6). Without it, every
    /// "frame this" centres its subject behind the panel covering the lower
    /// half of the screen — a frame nobody can read, and the reason both fit
    /// actions go through here rather than calling `setRegion`, which has no
    /// padding to give.
#if DEBUG
    private(set) var explicitFitRevision = 0
    private(set) var lastExplicitFitBottom: CGFloat = 0
    @ObservationIgnored private(set) var lastExplicitFitRect: MKMapRect?
#endif

    func fit(_ rect: MKMapRect, animated: Bool? = nil, startedByFocus: Bool = false) {
        guard let mapView, !rect.isNull else { return }
#if DEBUG
        explicitFitRevision += 1
        lastExplicitFitBottom = framingInsets.bottom
        lastExplicitFitRect = rect
#endif
        claimCamera()
        stopFollowingUser()
        let isAnimated = animated ?? RailMotion.cameraAnimated(reduceMotion: reduceMotion)
        // The mark goes up before the call and only for a fit that animates
        // to somewhere else: a non-animated fit reports its region inside the
        // call, and a fit onto the current rect reports nothing, so either
        // would leave the mark set with no callback to clear it.
        if startedByFocus, isAnimated {
            let target = mapView.mapRectThatFits(rect, edgePadding: fitPadding)
            let tolerance = max(visibleTolerance(of: mapView), 1)
            let current = mapView.visibleMapRect
            let moves = abs(target.origin.x - current.origin.x) > tolerance
                || abs(target.origin.y - current.origin.y) > tolerance
                || abs(target.size.width - current.size.width) > tolerance
                || abs(target.size.height - current.size.height) > tolerance
            if moves { cameraPolicy.beginFocusFit() }
        }
        #if targetEnvironment(macCatalyst)
        // Catalyst can silently ignore inter-region animations. Drive those
        // fits from the visible camera immediately, with no delayed snap.
        let initial = mapView.visibleMapRect
        let padding = fitPadding
        let target = mapView.mapRectThatFits(rect, edgePadding: padding)
        if isAnimated, mapView.window != nil, abs(mapView.camera.heading) < 0.01,
           mapView.camera.pitch == 0, rect.size.width > 0, rect.size.height > 0,
           initial.size.width > 0, target.size.width > 0,
           !initial.intersects(rect) || initial.size.width > 2 * target.size.width
                || target.size.width > 2 * initial.size.width {
            let revision = cameraIntentRevision
            let size = mapView.bounds.size
            let ratio = initial.size.width / target.size.width
            // Match the requested aspect and padding at both ends. MapKit
            // includes the dock in the fit, so interpolating the unadjusted
            // visible rect would count that inset twice on the first frame.
            let dx = target.midX - rect.midX
            let dy = target.midY - rect.midY
            let flight = RegionFitDriver { [weak self, weak mapView] t in
                guard let self, let mapView, self.mapView === mapView,
                      self.cameraIntentRevision == revision, mapView.window != nil else { return false }
                if mapView.bounds.size != size || self.fitPadding != padding {
                    // A resized dock changes the free map area. Restart from
                    // the presented camera, only while this intent still owns it.
                    self.fit(rect, animated: !self.reduceMotion, startedByFocus: startedByFocus)
                    return false
                }
                let p = self.reduceMotion ? 1 : t
                let scale = pow(ratio, 1 - p)
                let w = rect.size.width * scale
                let h = rect.size.height * scale
                let x = initial.midX + (target.midX - initial.midX) * p - dx * scale
                let y = initial.midY + (target.midY - initial.midY) * p - dy * scale
                let frame = MKMapRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                mapView.setVisibleMapRect(p == 1 ? rect : frame, edgePadding: padding, animated: false)
                return p < 1
            }
            flight.start()
            return
        }
        #endif
        mapView.setVisibleMapRect(rect, edgePadding: fitPadding, animated: isAnimated)
    }

    #if targetEnvironment(macCatalyst)
    /// The display link retains its target only until completion or cancellation.
    @MainActor private final class RegionFitDriver: NSObject {
        private let apply: (Double) -> Bool
        private var startTime: CFTimeInterval?
        init(apply: @escaping (Double) -> Bool) { self.apply = apply }

        func start() {
            let link = CADisplayLink(target: self, selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common)
        }

        @objc private func step(_ link: CADisplayLink) {
            let start = startTime ?? link.timestamp
            startTime = start
            let t = min(1, max(0, (link.targetTimestamp - start) / 0.55))
            // Critically damped step response normalized to the final frame.
            let progress = t == 1 ? 1 : (1 - (1 + 9 * t) * exp(-9 * t)) / (1 - 10 * exp(-9.0))
            if !apply(progress) { link.invalidate() }
        }
    }
    #endif

    /// One part in a million of the visible width: rect equality that
    /// survives MapKit's rounding.
    private func visibleTolerance(of mapView: MKMapView) -> Double {
        mapView.visibleMapRect.size.width * 1e-6
    }

    /// Automatic focus leaves an already visible subject and the user's zoom
    /// alone. Explicit locate commands continue to frame its complete extent.
    func fitIfNeeded(_ region: MKCoordinateRegion) {
        fitIfNeeded(MapProjection.mapRect(of: region))
    }

    func fitIfNeeded(_ rect: MKMapRect) {
        guard let mapView, !rect.isNull else { return }
        let available = mapView.bounds.inset(by: framingInsets)
        let corners = [
            MKMapPoint(x: rect.minX, y: rect.minY),
            MKMapPoint(x: rect.maxX, y: rect.minY),
            MKMapPoint(x: rect.minX, y: rect.maxY),
            MKMapPoint(x: rect.maxX, y: rect.maxY),
        ]
        if available.width > 0, available.height > 0,
            corners.allSatisfy({ available.contains(mapView.convert($0.coordinate, toPointTo: mapView)) }) {
            return
        }
        fit(rect, startedByFocus: true)
    }

    /// The room a framed subject is given: the resident sheet's own height at
    /// the bottom (§9.5.6), the docked card and sidebar widths at the sides
    /// in the wide composition, and a margin everywhere else.
    ///
    /// Non-private because the launch-framing harness in `RailWorkspaceView` needs
    /// the same padding the reader's own "frame this" calls use — a debug
    /// camera set with a bare `UIEdgeInsets(40,40,40,40)` would land a shot
    /// half hidden under the card on any window wide enough to show one.
    ///
    /// This is the rule before the free-area rule: `framingInsets` (in
    /// `RailMapController+FocusFrame.swift`) is what every fit reads, and it
    /// uses these numbers whole when no menu is docked beside the map, and
    /// for top and bottom always.
    var baseFramingInsets: UIEdgeInsets {
        UIEdgeInsets(
            top: 40,
            left: max(40, leadingObstruction + 20),
            bottom: max(40, (journeyMenuBottomObstruction ?? bottomObstruction) + 20),
            right: max(40, trailingObstruction + 20))
    }

    // MARK: - opening camera

    /// Open once, before a gesture, explicit camera command or focus request
    /// has claimed the map. Rail package completion never requests this move.
    @discardableResult
    func frameAtLaunch(_ region: MKCoordinateRegion) -> Bool {
        guard let mapView else { return false }
        let rect = MapProjection.mapRect(of: region)
        guard !rect.isNull, cameraPolicy.openAtLaunch() else { return false }
        mapView.setVisibleMapRect(rect, edgePadding: fitPadding, animated: false)
        return true
    }

#if DEBUG
    /// Deterministic camera ownership for screenshot/UI-test harnesses.
    /// Marking the opening move consumed prevents the normal launch framing
    /// task from overwriting the requested audit location a moment later.
    func frameForUITest(_ region: MKCoordinateRegion) {
        guard let mapView else { return }
        claimCamera()
        mapView.setRegion(region, animated: false)
    }

    /// App-control camera: centre on `center` at the map's own zoom scale
    /// (`MapProjection.zoomLevel`), so a `camera set` and the reported `camera:`
    /// status field agree. No edge padding; the view's middle is the centre.
    func setCameraForUITest(center: CLLocationCoordinate2D, zoom: Double, animated: Bool) {
        guard let mapView, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
        claimCamera()
        stopFollowingUser()
        let pointsPerScreenPoint = MKMapSize.world.width / (256 * exp2(zoom))
        let width = Double(mapView.bounds.width) * pointsPerScreenPoint
        let height = Double(mapView.bounds.height) * pointsPerScreenPoint
        let point = MKMapPoint(center)
        mapView.setVisibleMapRect(
            MKMapRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height),
            animated: animated)
    }

    /// Package-bounds audit framing, after the normal opening move. Unlike the
    /// explicit region override, it does not change launch ownership flags.
    func frameForUITest(_ rect: MKMapRect) {
        mapView?.setVisibleMapRect(rect, edgePadding: fitPadding, animated: false)
    }

    /// Runs the map's own tap answer at a view point, and delivers an empty-map
    /// clear at once instead of after the double-tap window. Set by the map
    /// view; it exercises `answerTap`, not the gesture recognisers.
    /// `doubleTap` runs the second tap inside the window too.
    @ObservationIgnored var answerTapForUITest: ((CGPoint, Bool) -> MapTapTestReport?)?
#endif

    /// Where the open workspace card is hosted, nil with none. Set by the
    /// workspace; the map reads it to decide whether a station or line tap
    /// waits for the double-tap window (`MapTapPolicy.defersAnswer`).
    @ObservationIgnored var mapCardHost: WorkspaceSurfaceHost?

    /// Told by the map when a finger starts moving it.
    func readerBeganManipulating() {
        readerCameraMoves &+= 1
        claimCamera()
    }

    /// How much of the map's bottom edge the resident sheet is covering right
    /// now. Written by the workspace as the sheet moves.
    @ObservationIgnored var bottomObstruction: CGFloat = 0 {
        didSet { if oldValue != bottomObstruction { updateTripLabelViewport() } }
    }
    /// The presented journey menu owns the visible bottom edge while open.
    /// Its live measurement is independent of the resident sheet underneath.
    @ObservationIgnored var journeyMenuBottomObstruction: CGFloat? {
        didSet { if oldValue != journeyMenuBottomObstruction { updateTripLabelViewport() } }
    }

    /// A sheet can move without a camera change or a SwiftUI map update.
    /// Keep projection in map points and only constrain label placement.
    func updateTripLabelViewport() {
        guard let mapView, RailMapView.isolatesMobileTrips,
              let host = mapView.superview as? MetalRailHostView,
              mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
        var insets = mapView.safeAreaInsets
        let cover = journeyMenuBottomObstruction ?? bottomObstruction
        insets.bottom = max(insets.bottom, cover + 12)
        // Leave the glass controls clear even when an offscreen terminal
        // is pinned to the trailing edge of the map.
        let rail = MapControlBar.side + 2 * MapControlBar.interactionBleed
        if mapView.effectiveUserInterfaceLayoutDirection == .rightToLeft {
            insets.left += rail
        } else {
            insets.right += rail
        }
        if mapView.effectiveUserInterfaceLayoutDirection == .rightToLeft {
            insets.right = max(insets.right, leadingObstruction)
            insets.left = max(insets.left, trailingObstruction)
        } else {
            insets.left = max(insets.left, leadingObstruction)
            insets.right = max(insets.right, trailingObstruction)
        }
        if tripNotePickTrainID != nil { insets = tripNotePickInsets }
        let bounds = mapView.bounds
        let viewport = bounds.width > insets.left + insets.right && bounds.height > insets.top + insets.bottom
            ? bounds.inset(by: insets) : .zero
        if host.tripLabelViewport != viewport { host.tripLabelViewport = viewport }
    }

    /// How much of the map's leading edge the docked menu card is covering
    /// right now, in the wide composition. Written by the workspace once,
    /// from the panel width the same layout pass already computed — the
    /// card does not move the way the resident sheet's height does, so this
    /// has no per-frame drag to track.
    ///
    /// The `didSet` pushes the same number into the map's own
    /// `directionalLayoutMargins`, because `framingInsets` only moves a
    /// camera THIS object frames — it does nothing for MapKit's own Legal
    /// label or any built-in control MapKit draws for itself, both of which
    /// would otherwise sit under the card exactly where a reader would go
    /// looking for them.
    @ObservationIgnored var leadingObstruction: CGFloat = 0 {
        didSet {
            applyLayoutMargins()
            if oldValue != leadingObstruction { updateTripLabelViewport() }
        }
    }

    /// How much of the map's trailing edge the workspace sidebar and menu
    /// card cover. Like the leading obstruction, this also clears MapKit's
    /// built-in controls; zero restores the current map's original margin.
    @ObservationIgnored var trailingObstruction: CGFloat = 0 {
        didSet {
            applyLayoutMargins()
            if oldValue != trailingObstruction { updateTripLabelViewport() }
        }
    }

    /// The docked menu card's far edge, as a distance from the map's leading
    /// edge; nil while no menu is docked beside the map. Read only when a fit
    /// is requested (`focusFramePolicy`); writing it moves nothing.
    @ObservationIgnored var dockedMenuEdge: CGFloat?
    /// The map control button column's frame in window coordinates, as
    /// SwiftUI last laid it out; nil until it has been. Counted only while a
    /// menu is docked, and read only when a fit is requested.
    @ObservationIgnored var controlColumnFrame: CGRect?
    /// Which area MapKit fits into, for the bounds and margins it was
    /// measured at (`fittingSpan`).
    @ObservationIgnored var fittingSpanCache: (bounds: CGRect, margins: UIEdgeInsets, minX: CGFloat, maxX: CGFloat)?

    /// The map's bottom layout margin in the docked-card composition, so
    /// MapKit's Apple Maps logo and Legal label sit on the same line as the
    /// bottom of the card's tab bar. `nil` leaves MapKit's own margin alone,
    /// which is what the phone's resident sheet wants.
    @ObservationIgnored var dockedBottomMargin: CGFloat? {
        didSet { applyLayoutMargins() }
    }
    @ObservationIgnored private var defaultBottomMargin: CGFloat?
    @ObservationIgnored private var defaultTrailingMargin: CGFloat?

    /// Pushes the workspace obstructions into whatever `MKMapView` is current.
    ///
    /// Split out of `leadingObstruction`'s `didSet` (and no longer guarded on
    /// `oldValue`) so `mapView`'s own `didSet` can call it too — a fresh map
    /// view from a composition swap needs the number applied even though
    /// the obstructions themselves did not change. The write is cheap enough
    /// that re-applying an unchanged value costs nothing worth guarding.
    private func applyLayoutMargins() {
        guard let mapView else { return }
        var margins = mapView.directionalLayoutMargins
        if defaultBottomMargin == nil { defaultBottomMargin = margins.bottom }
        let bottom = dockedBottomMargin ?? defaultBottomMargin ?? margins.bottom
        let trailing = max(defaultTrailingMargin ?? margins.trailing, trailingObstruction)
        guard margins.leading != leadingObstruction || margins.trailing != trailing
            || margins.bottom != bottom else { return }
        margins.leading = leadingObstruction
        margins.trailing = trailing
        margins.bottom = bottom
        mapView.directionalLayoutMargins = margins
    }

    /// The box that holds every one of these strokes, with the margin a framed
    /// subject is given around itself.
    ///
    /// Here rather than inside the map's coordinator because two halves of the
    /// app now measure the same thing: the coordinator frames the selected
    /// ride and the day's rides, and the workspace frames the journeys the
    /// opening view is for. One box, one margin, so a "fit this" cannot come
    /// to mean two slightly different framings.
    ///
    /// `nil` for strokes that hold no points at all — a ride whose route has
    /// not solved has nothing to frame, and a null rect would silently move
    /// the camera nowhere.
    nonisolated static func region(covering strokes: [[Coordinate]]) -> MKCoordinateRegion? {
        var minLat = Double.infinity, maxLat = -Double.infinity
        var minLon = Double.infinity, maxLon = -Double.infinity
        for stroke in strokes {
            for point in stroke {
                minLat = min(minLat, point.lat)
                maxLat = max(maxLat, point.lat)
                minLon = min(minLon, point.lon)
                maxLon = max(maxLon, point.lon)
            }
        }
        guard minLat <= maxLat, minLon <= maxLon else { return nil }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.35, 0.01),
                longitudeDelta: max((maxLon - minLon) * 1.35, 0.01)
            )
        )
    }

    /// Supplied by the map each time it rebuilds, so the button frames what is
    /// actually drawn rather than a remembered extent.
    // A pack can change without any SwiftUI input changing. Read the active
    // region when the command is invoked, not the first region at launch.
    var fitMapRect: MKMapRect? {
        (mapView?.superview as? MetalRailHostView)?.packFitMapRect()
    }
    @ObservationIgnored var selectionMapRect: MKMapRect?

    // MARK: - the device's own position

    func toggleFollowUser() {
        if isFollowingUser {
            stopFollowingUser()
        } else {
            startFollowingUser()
        }
    }

    func startFollowingUser() {
        claimCamera()
        locationRefusal = nil
        switch locationAuthorization {
        case .notDetermined:
            // The prompt is the answer to the tap; following begins in the
            // authorization callback rather than here, because asking and
            // acting in the same breath shows the reader an empty map.
            pendingFollow = true
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            locationRefusal = .unavailable
        default:
            pendingFollow = !beginFollowing()
        }
    }

    func stopFollowingUser() {
        pendingFollow = false
        guard let mapView else { return }
        mapView.setUserTrackingMode(
            .none, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
        isFollowingUser = false
    }

    private func beginFollowing() -> Bool {
        guard isMapReady, let mapView else { return false }
        mapView.showsUserLocation = true
        mapView.setUserTrackingMode(
            .follow, animated: RailMotion.cameraAnimated(reduceMotion: reduceMotion))
        isFollowingUser = true
        return true
    }

    // MARK: - feedback from the map

    /// Both guarded, and it is not a micro-optimisation.
    ///
    /// `@Observable`'s generated setter does not compare — it calls
    /// `withMutation` whatever it is handed — and the map reports a region
    /// change on every frame while it moves. Writing the same heading and
    /// the same tracking mode sixty times a second therefore invalidated every
    /// view that read either of them sixty times a second, `MapControlBar`
    /// among them, for two values that change when the reader rotates the map
    /// or presses 定位 and at no other time.
    func mapDidChange(heading: Double, trackingMode: MKUserTrackingMode) {
        if headingDegrees != heading { headingDegrees = heading }
        let following = trackingMode != .none
        if isFollowingUser != following { isFollowingUser = following }
    }

    // MARK: - CoreLocation

    @ObservationIgnored private var pendingFollow = false
    // @ObservationIgnored because @Observable rewrites stored properties into
    // computed ones and `lazy` cannot survive that. Neither of these is state
    // the interface reads, so there is nothing to observe here anyway.
    @ObservationIgnored private lazy var locationManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = locationDelegate
        return manager
    }()
    @ObservationIgnored private lazy var locationDelegate = LocationDelegate(controller: self)

    fileprivate func authorizationChanged(_ status: CLAuthorizationStatus) {
        locationAuthorization = status
        resumeOneShotAfterAuthorization(status)
        guard pendingFollow else { return }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            pendingFollow = !beginFollowing()
        case .denied, .restricted:
            pendingFollow = false
            locationRefusal = .declined
        default:
            break
        }
    }

    // MARK: - one-shot location (trip notes)

    /// Why a one-shot location could not be had.
    enum OneShotLocationFailure: Error, Equatable {
        case refused(LocationRefusal)
        /// No fix arrived, or CoreLocation reported an error, within the wait.
        case unavailable
    }

    /// Whether location is already allowed, read without ever prompting.
    var locationIsAuthorized: Bool {
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: true
        default: false
        }
    }

    @ObservationIgnored private var oneShotWaiters: [CheckedContinuation<Result<CLLocation, OneShotLocationFailure>, Never>] = []
    @ObservationIgnored private var oneShotAwaitingAuthorization = false
    @ObservationIgnored private var oneShotTimeout: Task<Void, Never>?

    /// The device's location once, for placing a trip note. Asks for
    /// permission only when it has never been asked; never starts following.
    func currentLocationOnce() async -> Result<CLLocation, OneShotLocationFailure> {
        #if DEBUG
        // UI tests: `RAILMAP_UI_TEST_LOCATION=lat,lon` stands in for a granted fix.
        if let raw = UITestLaunchConfiguration.current.environment["RAILMAP_UI_TEST_LOCATION"] {
            let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { return .success(CLLocation(latitude: parts[0], longitude: parts[1])) }
        }
        #endif
        return await withCheckedContinuation { continuation in
            oneShotWaiters.append(continuation)
            guard oneShotWaiters.count == 1 else { return }
            switch locationManager.authorizationStatus {
            case .notDetermined:
                // No timeout while the system prompt is up: the reader may
                // take as long as they like to answer it.
                oneShotAwaitingAuthorization = true
                locationManager.requestWhenInUseAuthorization()
            case .restricted, .denied:
                finishOneShot(.failure(.refused(.unavailable)))
            default:
                requestOneShotLocation()
            }
        }
    }

    private func resumeOneShotAfterAuthorization(_ status: CLAuthorizationStatus) {
        guard oneShotAwaitingAuthorization else { return }
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            oneShotAwaitingAuthorization = false
            requestOneShotLocation()
        case .denied, .restricted:
            finishOneShot(.failure(.refused(.declined)))
        default:
            break
        }
    }

    /// The fix request and its 15 s limit start together.
    private func requestOneShotLocation() {
        oneShotTimeout?.cancel()
        oneShotTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.finishOneShot(.failure(.unavailable))
        }
        locationManager.requestLocation()
    }

    fileprivate func oneShotLocationArrived(_ location: CLLocation?) {
        guard !oneShotWaiters.isEmpty, !oneShotAwaitingAuthorization else { return }
        finishOneShot(location.map { .success($0) } ?? .failure(.unavailable))
    }

    private func finishOneShot(_ result: Result<CLLocation, OneShotLocationFailure>) {
        oneShotTimeout?.cancel()
        oneShotTimeout = nil
        oneShotAwaitingAuthorization = false
        let waiters = oneShotWaiters
        oneShotWaiters = []
        for waiter in waiters { waiter.resume(returning: result) }
    }

    /// A separate object because `CLLocationManagerDelegate` conformance would
    /// otherwise drag `@Observable`'s stored properties into an
    /// `NSObject` subclass, and the two do not mix well.
    private final class LocationDelegate: NSObject, CLLocationManagerDelegate {
        weak var controller: RailMapController?

        init(controller: RailMapController) {
            self.controller = controller
        }

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            let status = manager.authorizationStatus
            Task { @MainActor [weak controller] in
                controller?.authorizationChanged(status)
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            let location = locations.last
            Task { @MainActor [weak controller] in
                controller?.oneShotLocationArrived(location)
            }
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
            Task { @MainActor [weak controller] in
                controller?.oneShotLocationArrived(nil)
            }
        }
    }
}
