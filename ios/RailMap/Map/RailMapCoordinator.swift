import MapKit
import RailCore
import RailPresentation
import SwiftUI
#if DEBUG
import OSLog

/// DEBUG: lightweight map-coordinator counters read by app-control `state`
/// (`map.probe`). Main-actor state written only by the coordinator.
@MainActor enum MapRenderProbe {
    struct RideStationDots {
        var drawn: Int
        var stations: Int
        var overlayStations: Int
    }
    static var rideStationDots: RideStationDots?
    static var selectedTripMarks: [String: Int]?
    static var matchingRuns = 0
    static var matchingSkipped = 0
    static var matchingDeferred = 0
    static var totalOverlays = 0
    static var rideOverlays = 0
    static var droppedFrames = 0
    static var markerPassOwed = false
    struct GeometryLevels {
        var installed: Int?
        var wanted: Int?
        var preparing: Int?
        var pending: Int?
        var cameraZoom: Double = 0
        var installedAt: ContinuousClock.Instant?
    }
    static var geometryLevels = GeometryLevels()
    static var geometryWaits = 0
    static var lastGeometryWaitMilliseconds = 0
    static var maxGeometryWaitMilliseconds = 0
    static let log = Logger(subsystem: RailSignpost.subsystem, category: "map")
}
#endif

extension RailMapView.Surface {
    /// Thin MKMapView delegate + gesture + draft/trip-note coordinator.
    /// All railway network ribbons, station dots, labels, and user-trip routes
    /// render directly on GPU via `MetalRailHostView` (`TransitCore` + `RailMetal`).
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        weak var mapView: MKMapView?
        var controller: RailMapController?
        var onSelectRide: ([String]) -> Void = { _ in }
        var onSelectStation: (StationCard) -> Void = { _ in }
        private var stationLookup: Task<Void, Never>?
        var localization: AppLocalization?

        weak var tapRecognizer: UITapGestureRecognizer?
        weak var settledTapRecognizer: UITapGestureRecognizer?
        var manipulationSensors: [UIGestureRecognizer] = []

        private var rides: [RiddenRouteStore.DrawnRide] = []
        private var wasLoadingTrips = false
        private var lastInventory: Set<String>?
        private var tripTrains: [Train] = []
        private var tripPackInputs: [RiddenRouteStore.PackInput] = []
        private var preparingInputs: Task<Void, Never>?
        private var selectedTrainID: String?
        private var selectedDate = Dates.allDates
        private var showFullCrossDay = false
        private var showsNetwork = false
        private var layers = MapLayers()

        private var bankedClear = false
        private var touchClaimed = false
        private var annotationUnderTap: (any MKAnnotation)?
        private var memoryWarningObserver: NSObjectProtocol?

        private let annotationReconciler = MapAnnotationReconciler()
        private let tripNoteLayer = MapTripNoteLayer()
        private var tripNoteSnapshot = TripNoteMapSnapshot()
        private var draftAnnotations: [MKAnnotation] = []
        private var draftSnapshot = DraftMapSnapshot(revision: 0, pins: [])
        private var draftLanguage: String?

        private var tripNotePickRevisionSeen = 0
        private var tripNotePickFramed = false
        private var tripNotePickRefreshKey: [Double] = []
        private var tripNotePickLastMovingRefresh = ContinuousClock.now

#if DEBUG
        private let diagnostics = MapRenderDiagnostics()
        func attachDiagnosticsStatus(_ status: UILabel) { diagnostics.status = status }
        func stressSelectionReadiness() -> String {
            guard let host = mapView?.superview as? MetalRailHostView else { return "" }
            // Check both the coordinator request and the mesh that actually landed.
            // A change of date can leave the train ID unchanged.
            let ready = preparingInputs == nil && !wasLoadingTrips && host.tripsSettled
            let inventory = lastInventory.flatMap { host.hasInventory($0) ? $0.count : nil } ?? -1
            let selected = selectedTrainID ?? ""
            let compiled = selectedTrainID.flatMap { host.tripMapRect(for: $0) } != nil
            return ";inventoryCount:\(inventory);preparedRides:\(tripPackInputs.count);inputsReady:\(ready ? 1 : 0)"
                + ";submittedSelection:\(selected);submittedDate:\(selectedDate);selectedCompiled:\(compiled ? 1 : 0)"
                + host.stressMeshStatus
        }
#endif

        private var isManipulating: Bool {
            manipulationSensors.contains { $0.state == .began || $0.state == .changed }
        }

        var preservesCameraDuringResize: Bool { !isManipulating }

        private var dateScope: MapDateScope.Scope {
            MapDateScope.Scope(date: selectedDate, dimOpacity: 0.25, showFullCrossDay: showFullCrossDay)
        }

        // MARK: - Lifecycle

        func observeMemoryWarnings() {
            guard memoryWarningObserver == nil else { return }
            memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.annotationReconciler.removeRetiring(on: self?.mapView)
                }
            }
        }

        func tearDown(_ dismantledMapView: MKMapView) {
            stationLookup?.cancel()
            preparingInputs?.cancel()
            preparingInputs = nil
            if let memoryWarningObserver {
                NotificationCenter.default.removeObserver(memoryWarningObserver)
            }
            memoryWarningObserver = nil
            annotationReconciler.removeRetiring(on: dismantledMapView)
#if DEBUG
            MapRenderProbe.markerPassOwed = false
            diagnostics.tearDown()
#endif
            if let viewportMapView = dismantledMapView as? ViewportMapView {
                viewportMapView.onSizeChange = nil
            }
            manipulationSensors.removeAll()
            if dismantledMapView.delegate === self { dismantledMapView.delegate = nil }
            if mapView === dismantledMapView { mapView = nil }
            if controller?.mapView === dismantledMapView {
                controller?.selectedStationFailure = nil
                controller?.mapView = nil
            }
            controller = nil
            localization = nil
        }

        func viewportSizeChanged(on mapView: MKMapView) {
            controller?.updateTripLabelViewport()
            #if DEBUG && targetEnvironment(macCatalyst)
            DevToolsController.shared.viewportResized(in: mapView)
            #endif
            arrangeDraftPins(on: mapView)
            (mapView.superview as? MetalRailHostView)?.resume()
        }

        func appearanceChanged(on mapView: MKMapView) {
            (mapView.superview as? MetalRailHostView)?.resume()
        }

        // MARK: - Draft Pins & Trip Notes

        func reconcileDraftPins(_ snapshot: DraftMapSnapshot, on mapView: MKMapView) {
            let language = MainActor.assumeIsolated { localization?.language.rawValue }
            guard snapshot != draftSnapshot || language != draftLanguage else { return }
            draftSnapshot = snapshot
            draftLanguage = language
            let unfilled = MainActor.assumeIsolated {
                localization?.text("ios.editor.timeUnfilled") ?? "Time not entered"
            }
            var visitsAtCoordinate: [String: Int] = [:]
            let desired: [MKAnnotation] = snapshot.pins.enumerated().compactMap { offset, pin in
                guard let latitude = pin.latitude, let longitude = pin.longitude else { return nil }
                let coordinateKey = "\(latitude)|\(longitude)"
                let stackPosition = visitsAtCoordinate[coordinateKey, default: 0]
                visitsAtCoordinate[coordinateKey] = stackPosition + 1
                let stopTypeLabel = MainActor.assumeIsolated {
                    localization?.countryText(
                        "stoptype.\(pin.stopType)", fallback: pin.stopType) ?? pin.stopType
                }
                return DraftStopAnnotation(
                    occurrenceID: pin.occurrenceID,
                    coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                    index: offset + 1,
                    name: pin.name,
                    stopType: pin.stopType,
                    timeText: pin.timeText,
                    stopTypeLabel: stopTypeLabel,
                    timeLabel: pin.timeText.isEmpty ? unfilled : pin.timeText,
                    stackPosition: stackPosition)
            }
            draftAnnotations = annotationReconciler.reconcile(
                desired, replacing: draftAnnotations, on: mapView)
            arrangeDraftPins(on: mapView)
        }

        // Distinct coordinates can be only a few points apart at regional zoom.
        // Reserve space for both endpoints before placing any intermediate stops.
        private func arrangeDraftPins(on mapView: MKMapView) {
            guard !draftAnnotations.isEmpty else { return }
            let area = mapView.bounds.inset(by: mapView.safeAreaInsets).insetBy(dx: 4, dy: 4)
            guard area.width > 0, area.height > 0 else { return }
            var ordered = draftAnnotations
            if ordered.count > 2 {
                let destination = ordered.removeLast()
                ordered.insert(destination, at: 1)
            }
            var views = [DraftStopAnnotationView]()
            var items = [(anchor: CGPoint, size: CGSize, endpoint: Bool)]()
            for (index, annotation) in ordered.enumerated() {
                guard let view = mapView.view(for: annotation) as? DraftStopAnnotationView else { continue }
                let anchor = mapView.convert(annotation.coordinate, toPointTo: mapView)
                guard area.insetBy(dx: -4, dy: -4).contains(anchor) else {
                    view.isHidden = true
                    continue
                }
                views.append(view)
                items.append((anchor, view.bounds.size, index < 2))
            }
            let frames = DraftStopAnnotationView.placements(items, in: area)
            for (index, view) in views.enumerated() {
                guard let frame = frames[index] else {
                    view.isHidden = true
                    continue
                }
                let anchor = items[index].anchor
                let offset = CGPoint(x: frame.midX - anchor.x, y: frame.midY - anchor.y)
                if view.centerOffset != offset { view.centerOffset = offset }
                view.isHidden = false
            }
        }

        func reconcileTripNotes(_ snapshot: TripNoteMapSnapshot, on mapView: MKMapView) {
            tripNoteSnapshot = snapshot
            renderTripNotes(on: mapView)
        }

        private func renderTripNotes(on mapView: MKMapView) {
            tripNoteLayer.render(
                tripNoteSnapshot, rides: rides, selectedTrainID: selectedTrainID,
                routesDrawn: layers.routes,
                dateScope: dateScope, language: localization?.language.rawValue,
                text: tripNoteText, reconciler: annotationReconciler, on: mapView)
        }

        private func tripNoteText() -> MapTripNoteLayer.Text {
            MapTripNoteLayer.Text(
                marker: { [self] note in
                    let words = note.category.isEmpty ? note.text : note.category
                    return localization?.text("ios.tripNotes.marker.accessibility",
                                              params: ["text": .string(words)],
                                              fallback: "Note: {text}") ?? words
                },
                place: { [self] note, ride in tripNotePlaceSummary(note.anchor, on: ride) },
                count: { [self] count in
                    localization?.text("ios.tripNotes.count", params: ["n": .number(Double(count))],
                                       fallback: "Notes: {n}") ?? "\(count)"
                })
        }

        private func tripNotePlaceSummary(_ anchor: TripNoteAnchor,
                                          on ride: RiddenRouteStore.DrawnRide) -> String {
            guard let localization else { return "" }
            let snapshot = tripNoteSnapshot
            let fromTrip = snapshot.selectedTrainID == ride.id && !snapshot.selectedStops.isEmpty
            return TripNotePlaceNaming.place(
                anchor, stops: fromTrip ? snapshot.selectedStops : ride.stops,
                region: Region(rawValue: fromTrip ? snapshot.selectedRegion ?? ride.country : ride.country),
                localization: localization)
        }

        func syncTripNotePick(revision: Int, on mapView: MKMapView) {
            guard let controller else { return }
            guard let trainID = controller.tripNotePickTrainID else {
                tripNotePickRevisionSeen = revision
                tripNotePickFramed = false
                tripNotePickRefreshKey = []
                return
            }
            if revision != tripNotePickRevisionSeen {
                tripNotePickRevisionSeen = revision
                tripNotePickFramed = false
                tripNotePickRefreshKey = []
            }
            if !tripNotePickFramed, let ride = rides.first(where: { $0.id == trainID }) {
                tripNotePickFramed = true
                startTripNotePick(on: ride)
            }
            refreshTripNotePick(on: mapView)
        }

        private func startTripNotePick(on ride: RiddenRouteStore.DrawnRide) {
            guard let controller else { return }
            let beads = Array(MapRideMarkers.stopPositions(of: ride).values)
            if let region = MapProjection.region(covering: ride.strokes + [beads]) {
                controller.frameTripNotePick(region)
            }
            if let initial = controller.tripNotePickInitial,
               let point = TripNoteGeometry.displayCoordinate(of: initial, on: ride) {
                controller.centerTripNotePick(on: point.clLocation, animated: false)
            }
        }

        private func refreshTripNotePick(on mapView: MKMapView) {
            guard let controller, let trainID = controller.tripNotePickTrainID,
                  let ride = rides.first(where: { $0.id == trainID }),
                  let pin = controller.tripNotePickPoint() else { return }
            let visible = mapView.visibleMapRect
            let center = mapView.convert(pin, toCoordinateFrom: mapView)
            let barBottom = controller.tripNotePickBarBottom
            let topInset = mapView.safeAreaInsets.top
            let key = [center.latitude, center.longitude, visible.size.width, Double(pin.x), Double(pin.y),
                       Double(barBottom), Double(topInset), Double(ride.geometryDigest)]
            guard key != tripNotePickRefreshKey else { return }
            tripNotePickRefreshKey = key
            let metersPerPoint = MKMetersPerMapPointAtLatitude(center.latitude)
                * visible.size.width / max(Double(mapView.bounds.width), 1)
            let pick = TripNoteGeometry.pick(
                at: Self.coordinate(center), on: ride,
                maxMeters: 40 * metersPerPoint, stationSnapMeters: max(60, 18 * metersPerPoint))
            let feedback = TripNotePickFeedback(
                anchor: pick?.anchor,
                summary: pick.map { tripNotePlaceSummary($0.anchor, on: ride) },
                pinPoint: pin, barBottom: barBottom, topInset: topInset)
            if controller.tripNotePickFeedback != feedback { controller.tripNotePickFeedback = feedback }
        }

        private func refreshTripNotePickWhileMoving(on mapView: MKMapView) {
            guard controller?.tripNotePickTrainID != nil,
                  ContinuousClock.now - tripNotePickLastMovingRefresh > .milliseconds(100) else { return }
            tripNotePickLastMovingRefresh = .now
            refreshTripNotePick(on: mapView)
        }

        // MARK: - State Sync to MetalRailHostView

        func update(
            rides: [RiddenRouteStore.DrawnRide],
            tripTrains: [Train],
            tripsAreLoading: Bool,
            workingSetTrainIDs: Set<String>?,
            selectedTrainID: String?,
            selectedDate: String,
            showFullCrossDay: Bool,
            showsNetwork: Bool,
            layers: MapLayers,
            autoFocusRequest: MapCameraPolicy.FocusRequest?,
            on mapView: MKMapView
        ) {
            let tripTrainsChanged = !ArrayGeneration.same(tripTrains, self.tripTrains)
                && tripTrains != self.tripTrains
            let selectionChanged = selectedTrainID != self.selectedTrainID
            let focusRequest = controller?.pendingAutoFocusRequest(matching: autoFocusRequest)
            let visibilityChanged = showsNetwork != self.showsNetwork || layers != self.layers
            let dateChanged = selectedDate != self.selectedDate || showFullCrossDay != self.showFullCrossDay

            #if os(iOS) && !targetEnvironment(macCatalyst)
            let noteGeometryChanged = !ArrayGeneration.same(rides, self.rides)
            #else
            let noteGeometryChanged = rides.count != self.rides.count
            #endif
            guard tripsAreLoading != wasLoadingTrips || workingSetTrainIDs != lastInventory
                    || tripTrainsChanged || selectionChanged || visibilityChanged || dateChanged
                    || focusRequest != nil || noteGeometryChanged else { return }

            wasLoadingTrips = tripsAreLoading
            lastInventory = workingSetTrainIDs
            self.rides = rides
            self.layers = layers
            self.selectedDate = selectedDate
            self.showFullCrossDay = showFullCrossDay
            self.showsNetwork = showsNetwork
            self.selectedTrainID = selectedTrainID

            if tripTrainsChanged {
                self.tripTrains = tripTrains
                preparingInputs?.cancel()
                preparingInputs = nil
                let host = mapView.superview as? MetalRailHostView
                host?.preparingTripInputs = !tripTrains.isEmpty
                tripPackInputs = []
                if !tripTrains.isEmpty {
                    preparingInputs = Task { [weak self, weak mapView, weak host] in
                        let inputs = await RiddenRouteStore.PackInput.prepare(tripTrains, inDisplayOrder: true)
                        guard !Task.isCancelled, let self, let mapView, self.mapView === mapView else { return }
                        self.preparingInputs = nil
                        self.tripPackInputs = inputs
                        host?.preparingTripInputs = false
                        self.applyTripInputs(to: host)
                        self.handleTripsUpdated(on: mapView)
                    }
                }
            }

            renderTripNotes(on: mapView)

            let metalHost = mapView.superview as? MetalRailHostView
            if let metalHost, metalHost.onTripsUpdated == nil {
                metalHost.onTripsUpdated = { [weak self, weak mapView] in
                    guard let self, let mapView, self.mapView === mapView else { return }
                    self.handleTripsUpdated(on: mapView)
                }
            }
            applyTripInputs(to: metalHost)

            let selectionRect = selectedTrainID.flatMap { currentTripRect(for: $0, host: metalHost) }
                ?? draftPinsMapRect(for: selectedTrainID)
            let controller = self.controller
            let focusRect: MKMapRect?
            let waitsForJourneyGeometry: Bool
            switch focusRequest?.target {
            case .journey(let id):
                focusRect = id == selectedTrainID ? selectionRect : metalHost?.tripMapRect(for: id)
                waitsForJourneyGeometry = true
            case .date(let date) where date == selectedDate && selectedTrainID == nil:
                let waiting = metalHost?.tripsSettled == false
                focusRect = waiting ? nil : metalHost?.dateMapRect(for: date)
                waitsForJourneyGeometry = waiting
            default:
                focusRect = nil
                waitsForJourneyGeometry = false
            }
            if focusRequest != nil, focusRect == nil, !waitsForJourneyGeometry {
                _ = controller?.takeAutoFocusRequest(matching: focusRequest)
            }

            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView, self.mapView === mapView,
                      controller?.mapView === mapView else { return }
                guard self.selectedTrainID == selectedTrainID else { return }
                controller?.selectionMapRect = selectedTrainID.flatMap {
                    self.currentTripRect(for: $0, host: mapView.superview as? MetalRailHostView)
                } ?? self.draftPinsMapRect(for: selectedTrainID)
                if let focusRequest, case .journey = focusRequest.target {
                    self.focusPendingJourney(on: mapView)
                    return
                }
                guard let focusRequest, let focusRect,
                      controller?.isCurrentAutoFocus(focusRequest) == true,
                      controller?.isMapReady == true,
                      mapView.bounds.width > 1, mapView.bounds.height > 1
                else { return }
                guard controller?.takeAutoFocusRequest(matching: focusRequest) == focusRequest
                else { return }
                controller?.fitIfNeeded(focusRect)
            }

#if DEBUG
            if selectionChanged || visibilityChanged {
                diagnostics.updateBasemapStatus(on: mapView)
            }
#endif
        }

        private func applyTripInputs(to host: MetalRailHostView?) {
            guard let host else { return }
            // Keep the prepared scope and deletion inventory intact. Filter
            // only the renderer's inputs so clearing the selection restores
            // all routes without another asynchronous preparation pass.
            let isolate = RailMapView.isolatesMobileTrips && selectedTrainID != nil
            let inputs: [RiddenRouteStore.PackInput]
            if isolate {
                inputs = tripPackInputs.first { $0.trainID == selectedTrainID }.map { [$0] } ?? []
            } else {
                inputs = tripPackInputs
            }
            host.tripLabelLayers = layers
            host.setTripInputs(
                packInputs: inputs, selectedTrainID: selectedTrainID,
                dashDates: dateScope.isActive && dateScope.crossDayDash ? [selectedDate] : [],
                routesVisible: layers.routes, networkVisible: showsNetwork,
                networkStations: layers.networkStations, networkStationNames: layers.networkStationNames,
                loading: wasLoadingTrips || preparingInputs != nil, workingSetTrainIDs: lastInventory)
        }

        private func handleTripsUpdated(on mapView: MKMapView) {
            guard let controller, controller.mapView === mapView else { return }
            let host = mapView.superview as? MetalRailHostView
            controller.selectionMapRect = selectedTrainID.flatMap { currentTripRect(for: $0, host: host) }
                ?? draftPinsMapRect(for: selectedTrainID)
            focusPendingJourney(on: mapView)
            if let host, host.tripsSettled, selectedTrainID == nil, controller.isMapReady,
               let request = controller.pendingAutoFocusRequest(matching: controller.autoFocusRequest),
               case .date(let date) = request.target, date == selectedDate,
               controller.takeAutoFocusRequest(matching: request) == request,
               let rect = host.dateMapRect(for: date) {
                controller.fitIfNeeded(rect)
            }
        }

        private func currentTripRect(for id: String, host: MetalRailHostView?) -> MKMapRect? {
            if id == "__draft_preview__" {
                guard preparingInputs == nil, let preview = controller?.draftPreviewTrain,
                      tripPackInputs.contains(where: { $0.train == preview }) else { return nil }
            }
            return host?.tripMapRect(for: id)
        }

        private func draftPinsMapRect(for trainID: String?) -> MKMapRect? {
            guard trainID == "__draft_preview__",
                  let pins = controller?.draftMap.pins, !pins.isEmpty else { return nil }
            let coords: [Coordinate] = pins.compactMap { pin in
                guard let lat = pin.latitude, let lon = pin.longitude else { return nil }
                return Coordinate(lon: lon, lat: lat)
            }
            guard !coords.isEmpty else { return nil }
            var minX = Double.infinity, minY = Double.infinity
            var maxX = -Double.infinity, maxY = -Double.infinity
            for c in coords {
                let p = MKMapPoint(CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon))
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            guard minX.isFinite else { return nil }
            let minSpan = 10_000.0
            let w = max(maxX - minX, minSpan)
            let h = max(maxY - minY, minSpan)
            let midX = (minX + maxX) * 0.5
            let midY = (minY + maxY) * 0.5
            let totalW = w * 1.24
            let totalH = h * 1.24
            return MKMapRect(x: max(0, midX - totalW * 0.5), y: max(0, midY - totalH * 0.5),
                             width: totalW, height: totalH)
        }

        private func focusPendingJourney(on mapView: MKMapView) {
            guard let controller, controller.mapView === mapView,
                  let request = controller.pendingAutoFocusRequest(matching: controller.autoFocusRequest),
                  case .journey(let id) = request.target,
                  controller.isMapReady,
                  mapView.bounds.width > 1, mapView.bounds.height > 1
            else { return }
            let host = mapView.superview as? MetalRailHostView
            let route = currentTripRect(for: id, host: host)
            // A station pick can frame its pins immediately. Once a route
            // is selected, wait for its own geometry before consuming focus.
            if id == "__draft_preview__", controller.draftPreviewTrain != nil,
               route == nil, preparingInputs != nil || host?.tripsSettled == false { return }
            guard let rect = route ?? draftPinsMapRect(for: id) else { return }
            guard controller.takeAutoFocusRequest(matching: request) == request else { return }
            if id == selectedTrainID {
                controller.selectionMapRect = rect
            }
            controller.fit(rect, startedByFocus: true)
        }

        // MARK: - MapKit Camera Delegate

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            (mapView.superview as? MetalRailHostView)?.resume()
#if DEBUG
            diagnostics.cameraChanged(manipulating: isManipulating)
            MapRenderProbe.geometryLevels.cameraZoom = MapProjection.zoomLevel(of: mapView)
#endif
            arrangeDraftPins(on: mapView)
            refreshTripNotePickWhileMoving(on: mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            (mapView.superview as? MetalRailHostView)?.resume()
            arrangeDraftPins(on: mapView)
            #if targetEnvironment(macCatalyst)
            // A wheel zoom can finish without a UIKit layout pass.
            mapView.setNeedsLayout()
            for case let scale as MKScaleView in mapView.subviews {
                scale.invalidateIntrinsicContentSize()
                scale.setNeedsLayout()
                scale.setNeedsDisplay()
            }
            #endif
            controller?.endFocusFit()
            if controller?.tripNotePickTrainID != nil { refreshTripNotePick(on: mapView) }
            let heading = mapView.camera.heading
#if DEBUG
            if !isManipulating {
                diagnostics.updateLiveStatus(on: mapView, camera: mapView.camera, builtRect: mapView.visibleMapRect)
            }
#endif
            let mode = mapView.userTrackingMode
            DispatchQueue.main.async { [controller] in
                controller?.mapDidChange(heading: heading, trackingMode: mode)
            }
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            let heading = mapView.camera.heading
            DispatchQueue.main.async { [controller] in
                controller?.mapDidChange(heading: heading, trackingMode: mode)
            }
        }

        // MARK: - Tap & Gesture Handling

        @objc func handleMapTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let mapView else { return }
            answerTap(at: recognizer.location(in: mapView), on: mapView)
        }

        @discardableResult
        func answerTap(
            at point: CGPoint, on mapView: MKMapView, tapCount: Int = 1
        ) -> (answer: MapTapAnswer, hits: MapTapHits) {
            stationLookup?.cancel()
            bankedClear = false
            annotationUnderTap = nil
            guard controller?.tripNotePickTrainID == nil
            else { return (.ignore, MapTapHits(tapCount: tapCount)) }
            let measured = measureTap(at: point, on: mapView, tapCount: tapCount)
            let answer = MapTapPolicy.answer(measured.hits)
            #if DEBUG
            let target: String = switch answer {
            case .annotation: "annotation"
            case .pickTrip: "trip"
            case .tripChooser: "tripChooser"
            case .clearWhenSettled: "clear"
            case .ignore: "ignore"
            case .stationCard, .station: "station"
            case .lineCard, .lineChooser: "line"
            }
            RailTrace.record("map.tap", target)
            #endif
            switch answer {
            case .annotation:
                annotationUnderTap = measured.annotation
            case .pickTrip(let id):
                touchClaimed = true
                onSelectRide([id])
            case .tripChooser(let ids):
                touchClaimed = true
                onSelectRide(ids)
            case .clearWhenSettled:
                bankedClear = true
            case .station, .stationCard:
                guard let station = measured.station else { break }
                touchClaimed = true
                stationLookup = Task { [weak self, weak mapView] in
                    guard let card = await station.card(), !Task.isCancelled,
                          let self, let mapView, self.mapView === mapView,
                          let host = mapView.superview as? MetalRailHostView,
                          host.hitTestStation(at: point)?.id == station.id else { return }
                    var localized = card
                    if let localization {
                        localized.displayName = localization.stationName(
                            card.rawName, code: card.id, region: card.region)
                        localized.readings = localization.nameReadingsTyped(
                            card.rawName, code: card.id, region: card.region).map(\.text)
                    }
                    onSelectStation(localized)
                }
            case .ignore, .lineCard, .lineChooser:
                break
            }
            return (answer, measured.hits)
        }

        @objc func handleSettledTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, bankedClear else { return }
            bankedClear = false
            onSelectRide([])
        }

        @objc func handleMapDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let mapView else { return }
            answerDoubleTap(at: recognizer.location(in: mapView), on: mapView)
        }

        func answerDoubleTap(at point: CGPoint, on mapView: MKMapView) {
            stationLookup?.cancel()
            RailTrace.mark("map.doubleTap")
            bankedClear = false
            if layers.routes, controller?.tripNotePickTrainID == nil {
                let measured = measureTap(at: point, on: mapView, tapCount: 2)
                if case .selectTripAndZoom(let id) = MapTapPolicy.doubleTapAnswer(measured.hits),
                   id != selectedTrainID {
                    touchClaimed = true
                    onSelectRide([id])
                }
            }
            controller?.readerBeganManipulating()
        }

        private func measureTap(
            at point: CGPoint, on mapView: MKMapView, tapCount: Int
        ) -> (hits: MapTapHits, annotation: (any MKAnnotation)?, station: MetalRailHostView.StationHit?) {
            var hits = MapTapHits(tapCount: tapCount)
            var hitAnnotation: (any MKAnnotation)?
            var view = mapView.hitTest(point, with: nil)
            while let current = view {
                if let found = current as? MKAnnotationView {
                    hits.annotationViewUnderFinger = true
                    hitAnnotation = found.annotation
                    break
                }
                view = current.superview
            }
            if !hits.annotationViewUnderFinger, layers.routes,
               let host = mapView.superview as? MetalRailHostView {
                hits.tripIDsInReach = host.hitTestTrips(at: point).map(\.id)
            }
            var station: MetalRailHostView.StationHit?
            if tapCount == 1, !hits.annotationViewUnderFinger,
               hits.tripIDsInReach.isEmpty || controller?.onDraftPin != nil,
               let host = mapView.superview as? MetalRailHostView {
                station = host.hitTestStation(at: point)
                // Draft rail strokes are previews, not saved trip targets.
                if station != nil, controller?.onDraftPin != nil { hits.tripIDsInReach = [] }
                hits.stationAnnotationInReach = station != nil
            }
            return (hits, hitAnnotation, station)
        }

#if DEBUG
        func answerTapForUITest(
            at point: CGPoint, on mapView: MKMapView, doubleTap: Bool = false
        ) -> MapTapTestReport {
            touchClaimed = false
            let outcome = answerTap(at: point, on: mapView)
            if !doubleTap, outcome.answer == .annotation, let annotation = annotationUnderTap {
                self.mapView(mapView, didSelect: annotation)
            }
            var report = MapTapTestReport(answer: outcome.answer, hits: outcome.hits)
            if doubleTap {
                report.cancelledByDoubleTap = bankedClear
                answerDoubleTap(at: point, on: mapView)
            } else if bankedClear {
                bankedClear = false
                onSelectRide([])
            }
            return report
        }
#endif

        @objc func handleManipulation(_ recognizer: UIGestureRecognizer) {
            switch recognizer.state {
            case .began:
                stationLookup?.cancel()
                bankedClear = false
#if DEBUG
                diagnostics.gestureBegan()
#endif
                controller?.readerBeganManipulating()
            case .ended, .cancelled, .failed:
#if DEBUG
                if !isManipulating {
                    diagnostics.gestureEnded()
                    if let mapView {
                        diagnostics.updateLiveStatus(on: mapView, camera: mapView.camera, builtRect: mapView.visibleMapRect)
                    }
                }
#endif
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool { true }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
        ) -> Bool {
            if gestureRecognizer === tapRecognizer || gestureRecognizer === settledTapRecognizer {
                guard MapTapPolicy.receives(tapCount: touch.tapCount) else { return false }
            }
            if gestureRecognizer === tapRecognizer {
                touchClaimed = false
                bankedClear = false
            }
            return true
        }

        // MARK: - Annotation Selection & Rendering

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            annotationReconciler.didAdd(views)
            if views.contains(where: { $0 is DraftStopAnnotationView }) { arrangeDraftPins(on: mapView) }
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            if let draft = annotation as? DraftStopAnnotation {
                mapView.deselectAnnotation(annotation, animated: false)
                controller?.onDraftPin?(draft.occurrenceID)
                return
            }
            if controller?.tripNotePickTrainID != nil {
                mapView.deselectAnnotation(annotation, animated: false)
                return
            }
            if let note = annotation as? TripNoteAnnotation {
                mapView.deselectAnnotation(annotation, animated: false)
                guard !touchClaimed else { return }
                controller?.onTripNote?(note.trainID, note.noteID)
                return
            }
            if let badge = annotation as? TripNoteBadgeAnnotation {
                mapView.deselectAnnotation(annotation, animated: false)
                guard !touchClaimed else { return }
                onSelectRide([badge.rideID])
                return
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let wash = BaseMapDimming.renderer(for: overlay, on: mapView) {
                return wash
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let draft = annotation as? DraftStopAnnotation {
                let identifier = "draft-stop"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                    as? DraftStopAnnotationView
                    ?? DraftStopAnnotationView(annotation: draft, reuseIdentifier: identifier)
                view.annotation = draft
                view.configure(draft)
                view.onSizeChange = { [weak self, weak mapView] in
                    if let mapView { self?.arrangeDraftPins(on: mapView) }
                }
                annotationReconciler.prepare(view)
                return view
            }
            if let note = annotation as? TripNoteAnnotation {
                let identifier = "trip-note"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                    as? TripNoteMarkerView
                    ?? TripNoteMarkerView(annotation: note, reuseIdentifier: identifier)
                view.annotation = note
                view.configure(note)
                annotationReconciler.prepare(view)
                return view
            }
            if let badge = annotation as? TripNoteBadgeAnnotation {
                let identifier = "trip-note-badge"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                    as? TripNoteBadgeView
                    ?? TripNoteBadgeView(annotation: badge, reuseIdentifier: identifier)
                view.annotation = badge
                view.configure(badge)
                annotationReconciler.prepare(view)
                return view
            }
            return nil
        }

        static func coordinate(_ location: CLLocationCoordinate2D) -> Coordinate {
            Coordinate(lon: location.longitude, lat: location.latitude)
        }
    }
}
