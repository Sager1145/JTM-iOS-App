import CryptoKit
import MapKit
import Metal
import MetalKit
import os
import QuartzCore
import RailCore
import RailMetal
import RailPresentation
import TransitCore
import UIKit

// MetalRailHost.swift (plan step 3: Metal host + network parity).
//
// `MetalRailHostView` wraps the map the app already had: the MKMapView
// `RailMapView.Surface.makeUIView` has always built (ViewportMapView, dimming,
// delegate/gesture wiring on the Coordinator) filling the container's bounds,
// with an MTKView sibling above it drawing the demo's network — ribbons and
// station dots from `RenderCoordinator.frame(camera:now:)` through
// `MetalRailRenderer` — into its own drawable. The demo
// (transit-style-test-app MapContainerView) instead draws into MapKit's own
// drawable via a frame hook; the sibling MTKView is this port's deliberate
// simplification (no private MapKit hooks), at the cost of one extra
// composite and the interim stacking caveat below.
//
// User trips follow fixed pack centrelines. During a rebuild
// there is no independent MapKit route underneath the Metal layer.
//
// System (bundled sample) trips take this same path: Data Library sample
// loads fold samples into the user store as ordinary Trains
// (`SampleTripsView.load` → `ItineraryStore.merge/replaceAll`), and the
// host is handed PackInputs built directly from those Trains — no legacy
// solved ride gates trip display — but the Metal trip mesh is built and
// published in BATCH once at the end of a compile session (one
// `buildTripMeshBatch` + one main-thread publish), not per trip: the old
// per-trip partial publishes reconverted and re-tessellated every trip
// compiled so far after each trip (O(N²) conversions and tessellations,
// one whole-array GPU upload per trip).
//
// Display link: per tick, read the camera by the demo's two-probe method
// (MapContainerView.swift:326-341 — A = bounds centre, B = A + (100, 0) pt),
// ask the coordinator for a frame, prepare/upload it, encode it with the
// CURRENT camera (so lines track a pan before new tiles land), tick the
// animator, and pause when nothing changed, nothing is animating, the
// overlay is clean and the coordinator is idle — the demo's pause rule. The
// demo is its own MKMapViewDelegate and resumes on region callbacks; here the
// delegate slot belongs to the JTM Coordinator (unchanged), so resume comes
// from container gesture sensors (which also block pause mid-gesture),
// KVO on the map's `region`, layout/trait changes, `onWorkFinished`, and
// label/trip landings. The demo's post-pause 1 s wake is kept only for
// LD-5 idle prefetch (off by default; see `pause()`).
//
// Packs: japan/taiwan/hk/mo .railpack at the bundle root (06-packs.sh), each
// mapped via `TilePack(url:)` (.mappedIfSafe) on a background queue. The
// active RenderCoordinator is the pack whose bounds contain the camera
// centre, falling back to japan. Styles come from `StylePack.shared`, whose
// candidate list (StylePack.swift:36-55) tries the app bundle (root file, or
// Style/ subdirectory) BEFORE its repo fallback, so the bundle-root
// style.pack 06-packs.sh copies is what resolves on device/simulator.
//
// Labels (plan step 3 label wiring): `RenderCoordinator.labels` staged on
// its label queue (≤ every 0.12 s while moving, once when settled — the
// demo's H-12 cadence, piggybacked on this tick), converted by the host's
// `LabelSpriteComposer` into sprite quads passed to `encode(labels:)` with
// the current camera. Station dots come from `StyleFrame.markers` via the
// renderer's icon pass. Memory warning purges the decoded-tile cache — the
// one purge the public API exposes (`RenderCoordinator.store.decoded.removeAll()`).
// The GPU buffer cache has no public purge; absent tiles are released by the
// next `prepare(_:)`/`encode` buffer update, which the host forces by
// marking the overlay dirty.

final class MetalRailHostView: UIView, UIGestureRecognizerDelegate {
    private nonisolated static let logger = Logger(subsystem: "RailMap", category: "MetalRailHost")

    /// The map exactly as `makeUIView` configured it, pitch locked (the
    /// two-probe camera math assumes a flat, unpitched map). Reachable here
    /// so `updateUIView` can forward to the same Coordinator as before.
    let mapView: MKMapView
    let metalView: MTKView

    private let device: MTLDevice?
    private let renderer: MetalRailRenderer?
    /// F1 tiering, selected once at init (compact devices get the scaled-down
    /// caps; large/desktop keep standard) and shared by the renderer and
    /// every pack coordinator, so all three tile caches follow one tier.
    private let tileCacheBudgets: TileCacheBudgets
    /// Demo `OverlayHostView.spriteComposer`: lays out the held
    /// `LabelLayoutResult` into sprite quads for `encode(labels:)` (a sibling
    /// of `renderer`, created with the same device in `init`).
    let spriteComposer: LabelSpriteComposer
    /// Demo `OverlayHostView.measurer`: zoom-invariant 18 pt CoreText
    /// measurement for the coordinator's label passes (run on its label queue).
    let measurer = CoreTextMeasurer()
    // nonisolated(unsafe): written on main, invalidated from deinit (which is
    // nonisolated); CADisplayLink invalidation and NotificationCenter removal
    // are both thread-safe, and no other thread touches these.
    private nonisolated(unsafe) var link: CADisplayLink?

    /// One mapped pack and its RenderCoordinator, built on first use.
    private final class PackSlot {
        let name: String
        let store: PackTileStore
        /// Shared region `.trippack` + `PackTripSolver` owned by `RailPackStore.shared`.
        let tripEntry: RailPackStore.Entry?
        let categoryByLine: [Int32: String]
        /// Cached `.railpack` z15 bridge closing physical N02 section breaks along All-Lines tracks.
        let trackBridge: TripTrackBridge
        var tripPack: TripPack? { tripEntry?.pack }
        var renderCoordinator: RenderCoordinator?
        init(name: String, store: PackTileStore, tripEntry: RailPackStore.Entry?) {
            self.name = name
            self.store = store
            self.tripEntry = tripEntry
            self.categoryByLine = tripEntry.map { MileageStatisticsStore.mapCategories(for: $0) } ?? [:]
            self.trackBridge = TripTrackBridge(store: store)
        }
    }

    private var packSlots: [PackSlot] = []
    private var packsLoaded = false
    private var activeSlot: PackSlot?
    private var styleFrame: StyleFrame?
    private var lastCamera: CameraState?
    private var lastTick: CFTimeInterval?
    private var overlayDirty = true
    private var presentedEmptyOverlay = false
    // Leave one drawable available for presentation. Never wait for an
    // older GPU submission on the main thread during a pinch.
    private let submissionSlots = DispatchSemaphore(value: 2)
    // GPU completion can precede the compositor returning a drawable. Even
    // with a free submission slot, nextDrawable() may block for a full second.
    // Fetch one empty surface ahead. Never queue a camera or a rendered frame.
    private let drawableQueue = DispatchQueue(label: "RailMap.drawable", qos: .userInteractive)
    private nonisolated struct DrawableSlot: @unchecked Sendable {
        var fetching = false
        var generation = 0
        var ready: CAMetalDrawable?
        #if DEBUG
        var waitMs = 0
        #endif
    }
    private let drawableSlot = OSAllocatedUnfairLock(initialState: DrawableSlot())

    // Only nextDrawable runs off-main. The display link takes exclusive
    // ownership from the slot without waiting for a main-queue callback.
    private nonisolated struct DrawableSource: @unchecked Sendable {
        let layer: CAMetalLayer
    }

    private func discardDrawable() {
        drawableSlot.withLock {
            $0.generation &+= 1
            $0.ready = nil
        }
    }

    private func takeDrawable() -> CAMetalDrawable? {
        let result = drawableSlot.withLock { slot in
            defer { slot.ready = nil }
            return slot
        }
        #if DEBUG
        if activeGestureCount > 0, result.ready != nil {
            maximumDrawableWaitMs = max(maximumDrawableWaitMs, result.waitMs)
        }
        #endif
        return result.ready
    }

    private func prefetchDrawable() {
        guard !isBackgrounded, window != nil,
              let layer = metalView.layer as? CAMetalLayer else { return }
        let slot = drawableSlot
        guard let generation = slot.withLock({ state -> Int? in
            guard !state.fetching, state.ready == nil else { return nil }
            state.fetching = true
            return state.generation
        }) else { return }
        let source = DrawableSource(layer: layer)
        drawableQueue.async {
            let acquisition = RailSignpost.map.begin("map.drawable")
            #if DEBUG
            let start = CACurrentMediaTime()
            #endif
            // Never own the slot lock across a potentially blocking GPU call.
            autoreleasepool {
                let acquired = DrawableSlot(ready: source.layer.nextDrawable())
                slot.withLock {
                    $0.fetching = false
                    guard $0.generation == generation else { return }
                    $0.ready = acquired.ready
                    #if DEBUG
                    $0.waitMs = Int((CACurrentMediaTime() - start) * 1000)
                    #endif
                }
            }
            RailSignpost.map.end("map.drawable", acquisition)
        }
    }

    /// Pan/pinch recognizers currently between `.began` and a terminal
    /// state. While > 0 the display link must not pause: this host draws
    /// into a sibling MTKView, so a paused link freezes the overlay over
    /// the still-panning basemap (the demo draws in MapKit's own frames
    /// and has no equivalent hazard).
    private var activeGestureCount = 0
    private var idleWake: UUID?
    /// Last tick time (`CACurrentMediaTime`) at which the probed camera changed.
    private var lastCameraChangeTime: CFTimeInterval = 0

    static func mayStageOverlay(throttled: Bool, stationaryFor: CFTimeInterval) -> Bool {
        !throttled || stationaryFor >= 0.15
    }
    private var lastZoomChange: CFTimeInterval = -.infinity
    private var stagedCamera: CameraState?
    private var lastStylePass: CFTimeInterval = -.infinity
    /// Settled camera a heartbeat wake was last scheduled for (demo
    /// `prefetchWake`): at most one wake per settled camera.
    private var prefetchWake: CameraState?
    private var isBackgrounded = false
    private var regionObservation: NSKeyValueObservation?
    private nonisolated(unsafe) var memoryWarningObserver: NSObjectProtocol?
    private nonisolated(unsafe) var backgroundObserver: NSObjectProtocol?
    private nonisolated(unsafe) var foregroundObserver: NSObjectProtocol?

    // MARK: - Labels (demo `OverlayHostView` label flow)

    private var labelResult = LabelLayoutResult()
    private var labelsDirty = true
    private var labelPassInFlight = false
    private var labelsLanded = false
    private var wasAnimatingMarkers = false
    private var lastLabelTime: CFTimeInterval = 0
    /// Bumped on pack switch (the demo's generation guard): a label pass
    /// staged for the previous pack must not land over the new layer.
    private var labelEpoch: UInt64 = 0

    // MARK: - Metal trips (plan step 4)

    /// Trip mesh cache key. Widths, AA, dashes, and station markers are
    /// evaluated every 60 Hz frame on the GPU (`TripLine.metal`). User trips
    /// use fixed, zoom-invariant track & station coordinates (no parallel lane
    /// displacement, no All-Lines marker snapping, no station merging), so
    /// the mesh never needs to rebuild on All-Lines tile loads or mid-zoom
    /// steps — only when the vertex LOD bucket, scale, theme, or trip set
    /// changes, or when panning exits the padded build rect.
    private struct TripMeshKey: Equatable {
        var packName: String
        var lodBucket: Int
        var contentScale: Double
        var dark: Bool
        var tripRevision: Int
    }

    /// Called on the main actor whenever packs finish loading or trip
    /// compilation lands new outcomes, so `RailMapCoordinator` can refresh
    /// `selectionMapRect` / `fitMapRect` and satisfy any pending Locate/Focus
    /// request immediately.
    var onTripsUpdated: (() -> Void)?

    /// Per-train cached display-datum `MKMapRect` keyed by `(trainID, signature)`
    /// so repeated Locate/selection queries never re-decode sub-polylines on MainActor.
    private var tripMapRectCache: [String: (signature: String, rect: MKMapRect)] = [:]

#if DEBUG
    /// Read only on a diagnostics request. Count the held network tiles and
    /// trip mesh, without publishing per-frame state to SwiftUI.
    var debugRenderStats: (zoom: Double, visibleLines: Int, overlays: Int, vertices: Int, buildMilliseconds: Double)? {
        guard let camera = lastCamera else { return nil }
        let frame = showsNetwork ? styleFrame : nil
        let trip = renderer?.tripMesh
        var vertices = trip?.vertices.count ?? 0
        var lines = Set<LineIndex>()
        if let frame {
            for tile in frame.tiles.values {
                vertices += tile.mesh.vertices.count
                for row in tile.mesh.rowOf { lines.insert(row.key.line) }
            }
        }
        return (camera.selectionZoom, lines.count, (frame?.tiles.count ?? 0) + (trip == nil ? 0 : 1),
                vertices, frame?.buildMilliseconds ?? 0)
    }

    /// Snapshot the active label pass on demand, outside the display loop.
    var debugStationLabels: (network: Bool, trips: Int, pending: Bool, frames: [(String, CGRect)]) {
        let pending = showsNetwork ? labelPassInFlight || labelsDirty : tripLabelBusy || compiling
        guard let camera = lastCamera else { return (showsNetwork, tripInputs.count, true, []) }
        let names = showsNetwork ? projectedNetworkLabels(camera) : TripStationLabels.reproject(tripLabelResult, camera: camera, visibleRect: tripLabelViewport)
        let frames: [(String, CGRect)] = names.stations.compactMap { station in
            if showsNetwork && (!showsNetworkStationNames || (activeSlot?.renderCoordinator?.alpha(station.key) ?? 0) == 0) { return nil }
            let center = camera.view(station.anchorMapPoint) + station.screenOffset
            let rect = CGRect(x: center.x - station.size.x / 2, y: center.y - station.size.y / 2,
                              width: station.size.x, height: station.size.y)
            return bounds.intersects(rect) ? (station.text, rect) : nil
        }
        return (showsNetwork, tripInputs.count, pending, frames)
    }

    /// Direct DEBUG introspection accessor replacing `Mirror(reflecting:)` in `AppControlIntrospection`.
    var debugHeldFrame: (frame: StyleFrame, coordinator: RenderCoordinator)? {
        guard let frame = styleFrame, let coordinator = activeSlot?.renderCoordinator else { return nil }
        return (frame, coordinator)
    }
#endif

    /// Exact display-datum `MKMapRect` for one compiled trip, computed once per
    /// compiled signature from its rendered sub-polylines (`loCm..hiCm`), gaps,
    /// and stop fallbacks, center-anchored and lightly padded in Web Mercator space.
    func tripMapRect(for trainID: String) -> MKMapRect? {
        // The editor reuses a single preview ID across regions. A cached
        // solution is meaningful only with the train and pack that produced it.
        guard let input = tripInputs.first(where: { $0.trainID == trainID }),
              let packEntry = entry(for: input),
              let entry = compiledCache[trainID],
              entry.signature == packEntry.packFingerprint(trainFingerprint: input.fingerprint),
              case .trip(let trip)? = entry.outcome else { return nil }
        if let cached = tripMapRectCache[trainID], cached.signature == entry.signature {
            return cached.rect
        }
        let tight = tightBounds(for: trip, pack: packEntry.pack)
        guard let rect = Self.paddedMapRect(fromBounds: [tight]) else { return nil }
        tripMapRectCache[trainID] = (entry.signature, rect)
        return rect
    }

    /// Exact `MKMapRect` for all compiled trips matching a normalized date bucket.
    func dateMapRect(for date: String) -> MKMapRect? {
        var boxes: [CompiledBounds] = []
        for input in tripInputs where Dates.trainDate(input.train) == date {
            if let (trip, pack) = currentGeometry(for: input) {
                boxes.append(tightBounds(for: trip, pack: pack))
            }
        }
        return Self.paddedMapRect(fromBounds: boxes)
    }

    /// Exact `MKMapRect` for the active pack (or Japan fallback) so "fit to network"
    /// works directly from `.railpack` bounds without Mercator round-trip.
    func packFitMapRect() -> MKMapRect? {
        guard let slot = activeSlot
            ?? packSlots.first(where: { $0.name == "japan" })
            ?? packSlots.first else { return nil }
        let b = slot.store.pack.bounds
        return MKMapRect(x: b.minX, y: b.minY, width: max(b.width, 1), height: max(b.height, 1))
    }

    // Use the dominant distance of a compiled ride, as in riddenFeatureCategory.
    // Keep a selected ride and unclassified records available for inspection.
    private func visible(_ trip: CompiledTrip, id: String, in slot: PackSlot) -> Bool {
        let categories = tripLabelLayers.categories
        guard categories.anyHidden, id != tripSelectedTrainID else { return true }
        var lengths = [String: Int64]()
        for ref in trip.refs {
            guard let category = slot.categoryByLine[ref.n02Line] else { continue }
            lengths[category, default: 0] += abs(Int64(ref.endCm) - Int64(ref.startCm))
        }
        var best: String?
        var longest: Int64 = 0
        for key in ["hsr", "metro", "jr", "priv"] {
            if let length = lengths[key], length > longest {
                best = key
                longest = length
            }
        }
        return best.map { categories[$0] } ?? true
    }

    /// An editor preview or replacement import can reuse an ID across regions.
    /// Never interpret the old route's track ordinals against the new pack.
    private func currentGeometry(for input: RiddenRouteStore.PackInput) -> (CompiledTrip, TripPack)? {
        guard let slot = packSlots.first(where: { $0.name == RailPackStore.stem(for: input.country) }),
              let packEntry = slot.tripEntry,
              let cached = compiledCache[input.trainID],
              cached.signature == packEntry.packFingerprint(trainFingerprint: input.fingerprint),
              case .trip(let trip)? = cached.outcome,
              visible(trip, id: input.trainID, in: slot) else { return nil }
        return (trip, packEntry.pack)
    }

    private func tightBounds(for trip: CompiledTrip, pack: TripPack?) -> CompiledBounds {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        func include(_ x: Double, _ y: Double) {
            if x < minX { minX = x }
            if y < minY { minY = y }
            if x > maxX { maxX = x }
            if y > maxY { maxY = y }
        }
        if let pack {
            for rf in trip.refs {
                for p in pack.riddenPolyline(rf, lod: 1) { include(p.x, p.y) }
            }
            for gap in trip.gaps {
                if gap.ax != Int32.min {
                    let a = pack.displayMapPoint(qx: gap.ax, qy: gap.ay)
                    include(a.x, a.y)
                }
                if gap.bx != Int32.min {
                    let b = pack.displayMapPoint(qx: gap.bx, qy: gap.by)
                    include(b.x, b.y)
                }
            }
            for stop in trip.stops where stop.fallbackQx != Int32.min {
                let p = pack.displayMapPoint(qx: stop.fallbackQx, qy: stop.fallbackQy)
                include(p.x, p.y)
            }
        }
        if minX.isFinite, maxX >= minX, maxY >= minY {
            return CompiledBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
        }
        return trip.bounds
    }

    private static func paddedMapRect(fromBounds boxes: [CompiledBounds]) -> MKMapRect? {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        for b in boxes where b.maxX >= b.minX && b.maxY >= b.minY {
            minX = min(minX, Double(b.minX))
            minY = min(minY, Double(b.minY))
            maxX = max(maxX, Double(b.maxX))
            maxY = max(maxY, Double(b.maxY))
        }
        guard minX.isFinite, maxX >= minX, maxY >= minY else { return nil }
        let rawW = maxX - minX
        let rawH = maxY - minY
        let minSpan = 10_000.0
        let w = max(rawW, minSpan)
        let h = max(rawH, minSpan)
        let midX = (minX + maxX) * 0.5
        let midY = (minY + maxY) * 0.5
        let padX = w * 0.10
        let padY = h * 0.10
        let totalW = w + padX * 2
        let totalH = h + padY * 2
        let world = MKMapSize.world
        let x = min(max(0, midX - totalW * 0.5), max(0, world.width - totalW))
        let y = min(max(0, midY - totalH * 0.5), max(0, world.height - totalH))
        return MKMapRect(x: x, y: y, width: totalW, height: totalH)
    }

    struct StationHit: Sendable {
        let region: Region
        let recordID: String
        let zoom: Int
        let tiles: TilePack
        let trips: TripPack
        var id: String { region.code + ":" + recordID }

        func card() async -> StationCard? {
            guard let package = try? await DisplayNetworkCache.shared.package(country: region.code),
                  !Task.isCancelled else { return nil }
            return await Task.detached(priority: .userInitiated) { () -> StationCard? in
                // Compact packages key station groups by local code. The regional
                // trip pack is the link between that code and the drawn record.
                var matched: (id: String, code: String, coordinate: Coordinate, name: String)?
                for line in package.lines {
                    for station in line.stations {
                        guard let slot = trips.stationSlot(forN02Code: station.id),
                              let entry = trips.stationRecords(Int(slot)).first(where: {
                                  tiles.stationRecordID(zoom: zoom, ordinal: Int($0.stationOrd)) == recordID
                              }) else { continue }
                        if let matched {
                            guard matched.code == station.id else { return nil }
                        } else {
                            // The complex may have separate platforms. Use this
                            // specific record's raw position for Maps and Share.
                            let point = TripPack.mp(qx: entry.qx, qy: entry.qy)
                            let location = MKMapPoint(x: point.x, y: point.y).coordinate
                            matched = (line.id + ":" + station.id, station.id,
                                       Coordinate(lon: location.longitude, lat: location.latitude), station.name)
                        }
                    }
                }
                guard let matched else { return nil }
                let network = StationDisplay.Network(
                    package: package, loopLineIDs: Set(package.lines.filter(\.isLoop).map(\.id)),
                    packageLogoLineIDs: Set(package.lines.filter(\.hasLogo).map(\.id)))
                let popup = StationDisplay.buildPopupModel(network: network, stationID: matched.id)
                return StationCard(id: matched.id, coordinate: matched.coordinate,
                                   displayName: matched.name, rawName: matched.name, region: region,
                                   readings: nil, nameRoma: popup.nameRoma, lines: popup.lines,
                                   stationCode: matched.code)
            }.value
        }
    }

    func hitTestStation(at point: CGPoint) -> StationHit? {
        guard showsNetwork, showsNetworkStations, let slot = activeSlot, let trips = slot.tripPack,
              let region = Region(rawValue: RailPackStore.canonicalCountry(slot.name)),
              let camera = lastCamera, let frame = styleFrame, !frame.holdingDots, let zoom = frame.tileZoom,
              let coordinator = slot.renderCoordinator, let graph = coordinator.level(for: frame)?.graph
        else { return nil }
        var best: TransitCore.StationRecord?
        var reach = MapTapPolicy.stationReach
        for marker in frame.markers where graph.stations.indices.contains(marker.station) {
            guard coordinator.alpha(marker.labelKey) >= Float(1) / 256 else { continue }
            let direction = Vec2(Double(marker.centerDirection.x), Double(marker.centerDirection.y))
            let centre = camera.view(marker.anchor + direction *
                (Double(marker.centerPx) / camera.contentScale * camera.mapPointsPerPoint))
            let distance = hypot(centre.x - point.x, centre.y - point.y)
            guard distance <= reach, bounds.contains(CGPoint(x: centre.x, y: centre.y)) else { continue }
            let record = graph.stations[marker.station]
            guard marker.key == "st:" + record.id else { continue }
            reach = distance
            best = record
        }
        return best.map { StationHit(region: region, recordID: $0.id, zoom: zoom, tiles: slot.store.pack, trips: trips) }
    }

    /// Pack-native trip hit test at a view point (in `mapView` coordinates):
    /// fast AABB prefilter on `CompiledTrip.bounds`, then exact point-to-segment
    /// distance on `TripPack` polylines, sorted nearest-first.
    func hitTestTrips(at point: CGPoint, tolerancePt: CGFloat = 22) -> [(id: String, segment: Int, distance: Double)] {
        guard let camera = readCamera() else { return [] }
        let coord = mapView.convert(point, toCoordinateFrom: mapView)
        let mp = MKMapPoint(coord)
        let q = Vec2(mp.x, mp.y)
        let tolMp = Double(tolerancePt) * camera.mapPointsPerPoint
        let tol2 = tolMp * tolMp
        var hits: [(id: String, segment: Int, distance: Double)] = []
        // Stable distance sorting breaks exact ties in favour of the topmost trip.
        for input in tripInputs.reversed() {
            guard case .trip(let candidate)? = compiledCache[input.trainID]?.outcome else { continue }
            let b = candidate.bounds
            guard b.maxX >= b.minX, b.maxY >= b.minY,
                  q.x >= Double(b.minX) - tolMp, q.x <= Double(b.maxX) + tolMp,
                  q.y >= Double(b.minY) - tolMp, q.y <= Double(b.maxY) + tolMp else { continue }
            guard let (trip, pack) = currentGeometry(for: input) else { continue }
            var best2 = Double.infinity
            var segment = 0
            for (index, rf) in trip.refs.enumerated() {
                let poly = pack.riddenPolyline(rf, lod: 1)
                guard poly.count >= 2 else { continue }
                for i in 0..<(poly.count - 1) {
                    let a = poly[i], c = poly[i + 1]
                    let ab = c - a
                    let len2 = ab.x * ab.x + ab.y * ab.y
                    let t = len2 > 0 ? min(1, max(0, ((q.x - a.x) * ab.x + (q.y - a.y) * ab.y) / len2)) : 0
                    let dx = q.x - (a.x + ab.x * t)
                    let dy = q.y - (a.y + ab.y * t)
                    let d2 = dx * dx + dy * dy
                    if d2 < best2 { best2 = d2; segment = index }
                }
            }
            if best2 <= tol2 {
                hits.append((input.trainID, segment, sqrt(best2) / camera.mapPointsPerPoint))
            }
        }
        return hits.sorted { $0.distance < $1.distance }
    }

    private let mobileTripLabels = RailMapView.isolatesMobileTrips
    private let phoneLabels = UIDevice.current.userInterfaceIdiom == .phone
    /// Keep upright captions apart between asynchronous network layouts.
    /// Retain layout order so a fading caption never displaces a live hub.
    private func projectedNetworkLabels(_ camera: CameraState) -> LabelLayoutResult {
        guard mobileTripLabels, showsNetworkStationNames else { return labelResult }
        var names = labelResult
        // Clip against the unobscured map. Use horizontal bands to bound
        // the collision work on large iPad viewports during a pinch.
        let area = tripLabelViewport ?? bounds
        guard area.width > 0, area.height > 0 else {
            names.stations.removeAll()
            names.ghostStations.removeAll()
            return names
        }
        var bands = Array(repeating: [CGRect](), count: Int(area.height / 40) + 1)
        func visible(_ label: StationLabelPlacement) -> Bool {
            let c = camera.view(label.anchorMapPoint) + label.screenOffset
            let box = CGRect(x: c.x - label.size.x / 2, y: c.y - label.size.y / 2,
                             width: label.size.x, height: label.size.y).insetBy(dx: -1, dy: -1)
            guard area.contains(box) else { return false }
            let rows = Int((box.minY - area.minY) / 40)...Int((box.maxY - area.minY) / 40)
            for row in rows where bands[row].contains(where: { $0.intersects(box) }) { return false }
            for row in rows { bands[row].append(box) }
            return true
        }
        names.stations = names.stations.filter(visible)
        names.ghostStations = names.ghostStations.filter(visible)
        return names
    }

    private var tripInputs: [RiddenRouteStore.PackInput] = []
    var tripLabelViewport: CGRect? {
        didSet {
            if mobileTripLabels, oldValue != tripLabelViewport {
                tripLabelCamera = nil
                overlayDirty = true
                resume()
            }
        }
    }
    var tripLabelLayers = MapLayers() {
        didSet {
            if oldValue.categories != tripLabelLayers.categories {
                // A layer toggle changes visibility only. Retain all compiled
                // geometry and invalidate the published mesh and its sources.
                bumpTripEpoch()
                inFlightTripKey = nil
                tripSetRevision &+= 1
                renderer?.resetZoomTransition()
                renderer?.tripMesh = nil
                lastTripMeshKey = nil
                overlayDirty = true
                resume()
            } else if mobileTripLabels, oldValue != tripLabelLayers {
                invalidateTripLabels()
                resume()
            }
        }
    }
    private let tripLabelQueue = DispatchQueue(label: "RailMap.tripLabels", qos: .userInitiated)
    private var tripLabelSource: TripStationLabels?
    private var tripLabelCamera: CameraState?
    private var tripLabelResult = LabelLayoutResult()
    private var tripLabelEpoch: UInt64 = 0
    private var tripLabelBusy = false

    private func invalidateTripLabels() {
        #if DEBUG
        submittedLabels = nil
        #endif
        tripLabelEpoch &+= 1
        tripLabelSource = nil
        tripLabelCamera = nil
        tripLabelResult = LabelLayoutResult()
        overlayDirty = true
    }

    // One pass at a time. Never enqueue a backlog of intermediate pinch
    // positions. Reproject the last answer until the latest camera lands.
    private var lastTripLayoutTime: CFTimeInterval = 0

    private func scheduleTripLabels(_ camera: CameraState, moving: Bool, now: CFTimeInterval) {
        // Reproject on every frame. Coalesce candidate scans while the
        // camera moves, but always serve the final position and invalidations.
        // Reuse the collision layout between scans while pinching a large
        // multi-journey map. Projection still runs at display cadence.
        let denseGesture = activeGestureCount > 0 && tripSelectedTrainID == nil && tripInputs.count > 100
        let scanInterval = denseGesture ? 1.0 / 12 : 1.0 / 30
        if moving || denseGesture, tripLabelCamera != nil, !tripLabelResult.stations.isEmpty,
           now - lastTripLayoutTime < scanInterval { return }
        guard mobileTripLabels, !showsNetwork, !tripInputs.isEmpty, !tripLabelBusy,
              tripLabelCamera != camera, let slot = activeSlot, let entry = slot.tripEntry,
              let batch = prepareTrips(slot: slot, entry: entry) else { return }
        lastTripLayoutTime = now
        tripLabelBusy = true
        tripLabelCamera = camera
        let epoch = tripLabelEpoch
        let source = tripLabelSource
        let pack = entry.pack
        let selected = tripSelectedTrainID
        let language = labelLanguage
        let dark = traitCollection.userInterfaceStyle == .dark
        let viewport = tripLabelViewport
        let terminals = tripLabelLayers.terminals || selected != nil
        let stops = tripLabelLayers.stops
        let passes = tripLabelLayers.passThrough
        tripLabelQueue.async { [weak self] in
            let labels = source ?? TripStationLabels(inputs: batch.inputs, outcomes: batch.outcomes,
                pack: pack, selectedTrainID: selected, language: language,
                showTerminals: terminals, showStops: stops, showPassThrough: passes)
            let result = labels.layout(camera: camera, dark: dark, visibleRect: viewport)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.tripLabelBusy = false
                if self.tripLabelEpoch == epoch {
                    self.tripLabelSource = labels
                    self.tripLabelResult = result
                    self.overlayDirty = true
                }
                self.resume()
            }
        }
    }

    private var showsNetwork = false
    private var showsNetworkStations = true
    private var showsNetworkStationNames = true
    private var tripSelectedTrainID: String?
    private var tripDashDates = Set<String>()
    /// Last definitive working-set inventory the tombstone diff accepted
    /// (see `setTripInputs`): nil until the first eligible pass baselines
    /// it, so a cold launch tombstones nothing.
    private var previousWorkingSetTrainIDs: Set<String>?
    /// Train IDs deleted from the working set; checked by detached compile
    /// tasks before appending to `UserTripTileStore` so an in-flight compile
    /// can never resurrect a trip after its tombstone has been written.
    private let deletedTrainIDsLock = OSAllocatedUnfairLock<Set<String>>(initialState: [])
    private var tripInputsSignature = 0
    private var automaticTripRefinement = false
    private var tripSetRevision = 0 {
        didSet {
            automaticTripRefinement = false
            resumeTripPublication()
            preparedTrips = nil
            if mobileTripLabels { invalidateTripLabels() }
        }
    }
    // A partial batch is also stable until publication changes tripSetRevision.
    // Avoid rescanning every trip on each display tick during compilation.
    private nonisolated struct PreparedTrips: Sendable {
        let packName: String
        let inputs: [RiddenRouteStore.PackInput]
        let outcomes: [String: CompiledTripOutcome?]
        let signature: Int
        let complete: Bool
    }
    private var preparedTrips: PreparedTrips?
    private var compiledCache: [String: (signature: String, outcome: CompiledTripOutcome?)] = [:]
    /// Append-only persisted compiled-trip outcomes, loaded once (see
    /// the seeding in `scheduleTripMesh`).
    private var userTripStore: UserTripTileStore { UserTripTileStore.shared }
    private var userTripStoreLoaded = false
    /// The `CompiledTripSource` built for the last landed compiled set,
    /// reused read-only across pan/zoom rebuilds of the same set (so each
    /// trip is converted once per compiled-set version, not per rebuild).
    /// Keyed by `tripSourceCacheSignature` — a Hasher over the pack
    /// version and the ordered (trainID, fingerprint) pairs — plus pack
    /// name; a different set builds a fresh source and replaces the cache
    /// on landing. A cached source is never appended to: mutation happens
    /// only on a session-local source before it is published here.
    private var tripSourceCache: CompiledTripSource?
    private var tripSourceCacheSignature: Int?
    private var tripSourceCachePackName: String?
    private var lastTripMeshKey: TripMeshKey?
    private var lastTripPaddedRect: Rect2?
    private var inFlightTripKey: TripMeshKey?
    /// Dedicated high-priority serial queue for view-dependent `TripScene`
    /// mesh tessellation (matches demo `TripLayerModel.tripQueue`), keeping
    /// zoom transitions off Swift's cooperative pool so background work never
    /// delays a trip-mesh landing.
    private let tripMeshQueue = DispatchQueue(label: "RailMap.metalTripMesh", qos: .userInteractive)
    private var tripEpoch: UInt64 = 0
    /// Thread-safe mirror of `tripEpoch`: the off-main mesh build reads
    /// this to abandon a superseded view; the main-actor `tripEpoch`
    /// remains the landing guard.
    private let tripEpochLock = OSAllocatedUnfairLock<UInt64>(initialState: 0)
    /// Camera-independent compile epoch: pan/zoom never cancels
    /// `PackTripSolver` solves. Only a new pack or a superseded stale-set
    /// compile bumps this.
    private var tripCompileEpoch: UInt64 = 0
    private let tripCompileEpochLock = OSAllocatedUnfairLock<UInt64>(initialState: 0)
    // Only one automatic batch can be outstanding. Keep compiling true
    // while its results wait so callers cannot observe a false settled state.
    private var pendingPublication: CheckedContinuation<Void, Never>?

    private func resumeTripPublication() {
        let waiting = pendingPublication
        pendingPublication = nil
        waiting?.resume()
    }

    private var compiling = false
    private(set) var solveCount = 0
    private(set) var preloadCount = 0
    var readyForCompile: Bool { packsLoaded }
    var preparingTripInputs = false
    var tripsSettled: Bool {
        packsLoaded && previousWorkingSetTrainIDs != nil && !preparingTripInputs && !compiling
    }

    #if DEBUG
    func hasInventory(_ ids: Set<String>) -> Bool { previousWorkingSetTrainIDs == ids }
    #endif

    func cancelTripCompile() {
        bumpTripCompileEpoch()
        compiling = false
        // A stopped repair must leave the last successful batch on screen.
        scheduleTripCompileIfNeeded()
    }

    private func bumpTripEpoch() {
        tripEpoch &+= 1
        tripEpochLock.withLock { $0 &+= 1 }
    }

    private func bumpTripCompileEpoch() {
        resumeTripPublication()
        tripCompileEpoch &+= 1
        tripCompileEpochLock.withLock { $0 &+= 1 }
    }

    init(mapView: MKMapView) {
        self.mapView = mapView
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        let metalView = MTKView(frame: .zero, device: device)
        self.metalView = metalView

        // sRGB drawable (demo parity, MapContainerView.swift:221): the style
        // texels are linear bytes, so only an _srgb target converts them on
        // write. The Catalyst MTKView layer's pixelFormat is non-sRGB here,
        // which shipped every line colour as raw linear bytes (muted/dark).
        // Built before super.init: `renderer` is a let, initialized once.
        metalView.colorPixelFormat = .bgra8Unorm_srgb
        let pixelFormat: MTLPixelFormat = .bgra8Unorm_srgb
        let isCompact = ResourceProfile.current.tier == .compact
        tileCacheBudgets = isCompact ? .compact : .standard
        let renderer: MetalRailRenderer?
        if let device {
            do {
                renderer = try MetalRailRenderer(device: device, pixelFormat: pixelFormat, sampleCount: 4,
                                                 tileCacheBudgets: tileCacheBudgets)
            } catch {
                Self.logger.error("MetalRailRenderer init failed: \(String(describing: error), privacy: .public)")
                renderer = nil
            }
        } else {
            Self.logger.error("no Metal device; Metal rail layer disabled")
            renderer = nil
        }
        self.renderer = renderer
        spriteComposer = LabelSpriteComposer(device: device, compact: isCompact)

        super.init(frame: .zero)

        if renderer == nil { metalView.isHidden = true }

        // Demo `OverlayHostView:125`: sprites rasterise async on the sprite
        // queue (off-tick), so the link must wake once they land or the first
        // labels would wait for the next camera move.
        spriteComposer.onSpritesReady = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.overlayDirty = true
                self?.resume()
            }
        }

        // Pitch lock: the probe camera is a flat-map model (demo §4.1).
        mapView.isPitchEnabled = false
        mapView.frame = bounds
        addSubview(mapView)

        metalView.isUserInteractionEnabled = false
        metalView.backgroundColor = .clear
        metalView.isOpaque = false
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // The host display link owns every frame. Do not let a second
        // MTKView display link retain or rotate drawables independently.
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = false
        // Single-sample drawable on purpose: the renderer's 4× MSAA resolves
        // into it internally (`encodeOverDrawable` in the tick below).
        // The window can move between displays with different backing scales.
        // Size the drawable and project the camera with the same point scale.
        metalView.autoResizeDrawable = false
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: MetalRailHostView, _: UITraitCollection) in
            view.setNeedsLayout()
        }
        metalView.sampleCount = 1
        addSubview(metalView)

        // Resume sensors on the container: ancestor recognizers see touches
        // hit on the mapView subview, and with cancellation/delays off they
        // never consume or delay MapKit's own gestures — they only wake the
        // link so the first pan/zoom frame is drawn from the live camera.
        for sensor in [
            UIPanGestureRecognizer(target: self, action: #selector(resumeFromSensor(_:))),
            UIPinchGestureRecognizer(target: self, action: #selector(resumeFromSensor(_:))),
            UITapGestureRecognizer(target: self, action: #selector(resumeFromSensor(_:))),
        ] as [UIGestureRecognizer] {
            sensor.delegate = self
            sensor.cancelsTouchesInView = false
            sensor.delaysTouchesBegan = false
            sensor.delaysTouchesEnded = false
            addGestureRecognizer(sensor)
        }

        // The delegate slot is the JTM Coordinator's; KVO on `region` is the
        // passive camera-change signal available without touching it.
        regionObservation = mapView.observe(\.region, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.resume() }
        }

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.purgeForMemoryWarning() }
        }
        // iOS terminates apps that commit Metal command buffers while in the background.
        // Pause the display link and drop transient GPU targets on background entry, then
        // resume cleanly on foreground return.
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isBackgrounded = true
                self.activeGestureCount = 0
                self.resumeTripPublication()
                self.discardDrawable()
                self.idleWake = nil
                self.link?.isPaused = true
                self.lastTick = nil
                self.renderer?.purgeMemory()
            }
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isBackgrounded = false
                self.overlayDirty = true
                self.resume()
            }
        }

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MetalRailHostView, _: UITraitCollection) in
            view.appearanceChanged()
        }

        loadPacks()
    }

    required init?(coder: NSCoder) { fatalError("created in code only") }

    deinit {
        link?.invalidate()
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        regionObservation?.invalidate()
    }

    private var drawingScale: CGFloat {
        traitCollection.displayScale > 0 ? traitCollection.displayScale : UIScreen.main.scale
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // SwiftUI also lays out the host during unrelated panel animation.
        // Do not wake an idle renderer for a viewport that did not change.
        var changed = mapView.frame != bounds || metalView.frame != bounds
        if changed {
            mapView.frame = bounds
            metalView.frame = bounds
        }
        let pixels = Self.railPixels(bounds.size, scale: drawingScale)
        if Self.syncDrawableSize(of: metalView, pixels: pixels) {
            discardDrawable()
            overlayDirty = true
            changed = true
        }
        if changed { resume() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The run loop retains a paused display link and the link retains
        // this host. Waiting for deinit would keep detached maps alive.
        guard window != nil else {
            link?.invalidate()
            discardDrawable()
            link = nil
            lastTick = nil
            idleWake = nil
            activeGestureCount = 0
            resumeTripPublication()
            return
        }
        guard link == nil else { return }
        overlayDirty = true
        presentedEmptyOverlay = false
        let displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
        // ProMotion (F2): request 60–120, preferred 120. On iPhone the range
        // alone still tops out at 60 Hz — CADisableMinimumFrameDurationOnPhone
        // (INFOPLIST_KEY_ in both app-target configs of project.pbxproj)
        // lifts the OS display-link cap there. The macOS demo needs no such
        // key (NSView.displayLink runs at display refresh), which is why
        // MapContainerView sets no range at all.
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        displayLink.isPaused = true   // resumed by layout / pack load / sensors
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
        appearanceChanged()
    }

    // MARK: - Packs

    /// Map every bundle pack off the main thread; the active coordinator is
    /// then built lazily for the pack under the camera. A missing/unreadable
    /// pack is skipped (japan is the fallback; with none loaded the Metal
    /// layer simply never draws and the MKMapView neighbours carry the UI).
    private func loadPacks() {
        let decodedBudget = tileCacheBudgets.decodedBytes
        let names = ["japan", "taiwan", "hk", "mo"]
        let tripStore = userTripStore
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var slots: [PackSlot] = []
            for name in names {
                guard let url = Bundle.main.url(forResource: name, withExtension: "railpack") else {
                    Self.logger.error("pack \(name, privacy: .public).railpack missing from bundle")
                    continue
                }
                // Datum seam: the saved AppleMapDatum probe verdict (China-service MapKit
                // draws TW/HK/MO in GCJ-02; global/WGS84 otherwise) gates both readers.
                let regionCode = DatumShift.regionCode(filenameStem: name) ?? name
                let appliesGCJ02Shift = AppleMapDatum.gcj02Countries.contains(regionCode)
                let tripEntry = RailPackStore.shared.entry(for: name)
                if tripEntry == nil {
                    Self.logger.error("pack \(name, privacy: .public).trippack failed to map")
                }
                do {
                    let pack = try TilePack(url: url, appliesGCJ02Shift: appliesGCJ02Shift)
                    let store = PackTileStore(pack: pack, budget: decodedBudget)
                    slots.append(PackSlot(name: name, store: store, tripEntry: tripEntry))
                } catch {
                    Self.logger.error("pack \(name, privacy: .public) failed to map: \(String(describing: error), privacy: .public)")
                }
            }
            // Preload persisted compiled-trip outcomes off-main alongside pack
            // mapping so CADisplayLink.tick never blocks on disk I/O or JSON decode.
            var preloadedCache: [String: (signature: String, outcome: CompiledTripOutcome?)] = [:]
            do {
                let persisted = try tripStore.loadIfNeeded()
                preloadedCache.reserveCapacity(persisted.count)
                for record in persisted.values {
                    let outcome: CompiledTripOutcome?
                    switch record.kind {
                    case .trip: outcome = record.trip.map(CompiledTripOutcome.trip)
                    case .diagnostic:
                        outcome = .diagnostic(CompiledTripDiagnostic(
                            trainID: record.trainID, reason: record.reason ?? ""))
                    case .tombstone: outcome = nil
                    }
                    if let outcome {
                        preloadedCache[record.trainID] = (record.fingerprint, outcome)
                    }
                }
                Task.detached(priority: .utility) { try? tripStore.compactIfNeeded() }
            } catch {
                Self.logger.error("metal trips: user-trip store preload failed: \(String(describing: error), privacy: .public)")
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if !userTripStoreLoaded {
                    userTripStoreLoaded = true
                    preloadCount = preloadedCache.count
                    for (trainID, entry) in preloadedCache where compiledCache[trainID] == nil {
                        compiledCache[trainID] = entry
                    }
                }
                packSlots = slots
                packsLoaded = true
                if slots.isEmpty { metalView.isHidden = true }
                scheduleTripCompileIfNeeded()
                onTripsUpdated?()
                resume()
            }
        }
    }

    /// The pack whose bounds contain the camera centre (japan fallback), its
    /// RenderCoordinator built on first use. Switching packs drops the held
    /// frame/camera so the new coordinator's first frame is prepared fresh.
    private func renderCoordinator(containing centre: Vec2) -> RenderCoordinator? {
        // A selected mobile Trip owns the map even when a wide pinch
        // moves the camera centre outside its country.
        let selectedPack = mobileTripLabels && tripSelectedTrainID != nil
            ? tripInputs.first.flatMap { RailPackStore.stem(for: $0.country) } : nil
        guard let slot = selectedPack.flatMap({ name in packSlots.first { $0.name == name } })
            ?? packSlots.first(where: { $0.store.pack.bounds.contains(centre) })
            ?? packSlots.first(where: { $0.name == "japan" })
            ?? packSlots.first
        else { return nil }
        if activeSlot !== slot {
            activeSlot = slot
            renderer?.resetZoomTransition()
            styleFrame = nil
            stagedCamera = nil
            slot.renderCoordinator?.invalidatePublishedFrame()
            lastCamera = nil
            overlayDirty = true
            // A trip mesh built for the old pack's ordinals must not draw
            // over the new pack; stale builds are epoch-discarded.
            bumpTripEpoch()
            lastTripMeshKey = nil
            lastTripPaddedRect = nil
            inFlightTripKey = nil
            renderer?.tripMesh = nil

            invalidateTripLabels()
            // Demo generation switch: drop the held labels and any pass
            // staged for the old pack (its completion is epoch-discarded).
            labelResult = LabelLayoutResult()
            labelsDirty = true
            labelPassInFlight = false
            labelsLanded = false
            labelEpoch &+= 1
        }
        if let coordinator = slot.renderCoordinator {
            // Re-apply on return: a trait change while another slot was
            // active only restyled the then-active coordinator, so a
            // cached coordinator can carry the wrong period here.
            // `applyAppearance` early-returns when the period already
            // matches, so this is a compare on the hot path.
            applyAppearance(to: coordinator)
            return coordinator
        }
        // F1 tiering: the stored `tileCacheBudgets` (selected once in init)
        // is the same value the renderer was created with.
        let coordinator = RenderCoordinator(
            store: slot.store,
            retinaLoader: { StylePack.shared.sheet(contentScale: 2) },
            oneXLoader: { StylePack.shared.sheet(contentScale: 1) },
            profile: HostLabelProfile(stationDotsOnly: true, phoneStationLabels: phoneLabels),
            catalog: slot.name == "japan" ? JapaneseRailNames.shared.map {
                LabelNames.Catalog(stations: $0.stations, localizedStations: $0.localizedStations, lines: $0.lines, lineNames: $0.lineNames)
            } : nil,
            tileCacheBudgets: tileCacheBudgets)
        coordinator.onWorkFinished = { [weak self] in
            DispatchQueue.main.async { self?.resume() }
        }
        slot.renderCoordinator = coordinator
        applyAppearance(to: coordinator)
        return coordinator
    }

    /// Dark mode has its own style rows in the pack; follow the container's
    /// effective interface style (initial apply happens at creation, then on
    /// trait changes).
    private func appearanceChanged() {
        invalidateTripLabels()
        labelsDirty = true   // dark/light restyle changes label styles (demo bindModel)
        if let activeSlot, let coordinator = activeSlot.renderCoordinator {
            applyAppearance(to: coordinator)
        }
        resume()
    }

    private var labelLanguage: TransitCore.Language = .automatic

    func setLabelLanguage(_ language: RailCore.Localization.Language?) {
        let next: TransitCore.Language = switch language {
        case .en: .english
        case .ja: .japanese
        case .zhHant: .traditionalChinese
        case .zhHans: .simplifiedChinese
        case nil: .automatic
        }
        guard next != labelLanguage else { return }
        labelLanguage = next
        labelEpoch &+= 1
        labelPassInFlight = false
        labelResult = LabelLayoutResult()
        appearanceChanged()
    }

    private func applyAppearance(to coordinator: RenderCoordinator) {
        let period: Period = traitCollection.userInterfaceStyle == .dark ? .dark : .light
        // Per-coordinator guard: each pack slot owns a coordinator that starts
        // in .light, so a host-wide "applied" scalar left every later pack
        // (and every pack switch back) stuck in the light period rows.
        guard coordinator.settings.period != period || coordinator.settings.language != labelLanguage else { return }
        coordinator.update { settings, _ in
            settings.period = period
            settings.language = labelLanguage
        }
    }

    // MARK: - Metal trips

    func setTripInputs(
        packInputs: [RiddenRouteStore.PackInput], selectedTrainID: String?, dashDates: Set<String>, routesVisible: Bool,
        networkVisible: Bool, networkStations: Bool, networkStationNames: Bool,
        loading: Bool, workingSetTrainIDs: Set<String>?
    ) {
        if showsNetwork != networkVisible || showsNetworkStations != networkStations
            || showsNetworkStationNames != networkStationNames {
            renderer?.resetZoomTransition()
            invalidateTripLabels()
            #if DEBUG
            if showsNetwork != networkVisible {
                networkEnabledAt = networkVisible ? CACurrentMediaTime() : nil
                firstNetworkMs = nil
            }
            #endif
            showsNetwork = networkVisible
            showsNetworkStations = networkStations
            showsNetworkStationNames = networkStationNames
            if !networkVisible {
                labelEpoch &+= 1
                labelPassInFlight = false
                labelsLanded = false
                labelResult = LabelLayoutResult()
            }
            labelsDirty = networkVisible
            overlayDirty = true
            resume()
        }
        // Selection is a hard visibility boundary, even if the replacement
        // inputs are still being prepared. Never composite the previous mesh.
        if tripSelectedTrainID != selectedTrainID, mobileTripLabels || tripLabelLayers.categories.anyHidden || tripSelectedTrainID != nil {
            renderer?.resetZoomTransition()
            renderer?.tripMesh = nil
            bumpTripEpoch()
            lastTripMeshKey = nil
            inFlightTripKey = nil
            tripInputs = []
            tripInputsSignature = 0
            overlayDirty = true
            tripSelectedTrainID = selectedTrainID
            tripSetRevision &+= 1
            resume()
        }
        guard !loading || !routesVisible else { return }
        // Inventory is independent of layer visibility and date filters.
        if !loading, let workingSetTrainIDs, previousWorkingSetTrainIDs != workingSetTrainIDs {
            deletedTrainIDsLock.withLock { $0.subtract(workingSetTrainIDs) }
            if let previous = previousWorkingSetTrainIDs {
                let removed = previous.subtracting(workingSetTrainIDs).sorted()
                if !removed.isEmpty {
                    deletedTrainIDsLock.withLock { $0.formUnion(removed) }
                    bumpTripCompileEpoch()
                    compiling = false
                    tripSetRevision &+= 1
                    preparedTrips = nil
                    tripSourceCache = nil
                    tripSourceCacheSignature = nil
                    tripSourceCachePackName = nil
                    for trainID in removed {
                        compiledCache.removeValue(forKey: trainID)
                        tripMapRectCache.removeValue(forKey: trainID)
                    }
                    let store = userTripStore
                    let deleted = deletedTrainIDsLock
                    Task.detached(priority: .utility) {
                        for trainID in removed {
                            do {
                                _ = try store.appendTombstone(trainID: trainID) { deleted.withLock { $0.contains(trainID) } }
                            } catch {
                                Self.logger.error("metal trips: tombstone append failed for \(trainID, privacy: .public): \(String(describing: error), privacy: .public)")
                            }
                        }
                    }
                }
            }
            previousWorkingSetTrainIDs = workingSetTrainIDs
        }
        guard routesVisible else {
            if tripInputs.isEmpty, tripInputsSignature == 0, renderer?.tripMesh == nil { return }
            if renderer?.tripMesh != nil {
                renderer?.resetZoomTransition()
                overlayDirty = true
                resume()
            }
            tripInputs = []
            tripSelectedTrainID = nil
            tripInputsSignature = 0
            tripSetRevision &+= 1
            bumpTripEpoch()
            lastTripMeshKey = nil
            inFlightTripKey = nil
            renderer?.tripMesh = nil
            return
        }
        // Caller-built inputs: visibility, pending-confirmation and
        // region-enabled filtering and the map trip cap already happened
        // upstream (workspace → coordinator), replicating what
        // `visibleRides` + `DrawnRide.packInput` used to apply here.
        let inputs = packInputs
        var hasher = Hasher()
        for input in inputs {
            hasher.combine(input.trainID)
            hasher.combine(input.fingerprint)
        }
        hasher.combine(selectedTrainID ?? "")
        let signature = hasher.finalize()
        // A date-only change repaints the mesh without changing the compiled route or its cache key.
        if tripDashDates != dashDates {
            tripDashDates = dashDates
            if signature == tripInputsSignature {
                tripSetRevision &+= 1
                resume()
                return
            }
        }
        guard signature != tripInputsSignature else {
            if !compiling && preparedTrips == nil { scheduleTripCompileIfNeeded() }
            return
        }
        // Never hold deleted, filtered or edited geometry while a new
        // selection compiles. Pure additions may keep drawing the old subset.
        if Self.dropsVisibleTrips(previous: tripInputs, next: inputs) || inputs.isEmpty {
            renderer?.resetZoomTransition()
            renderer?.tripMesh = nil
            lastTripMeshKey = nil
            bumpTripEpoch()
            inFlightTripKey = nil
            overlayDirty = true
        }
        tripInputsSignature = signature
        tripInputs = inputs
        tripSelectedTrainID = selectedTrainID
        tripSetRevision &+= 1
        scheduleTripCompileIfNeeded()
        resume()
    }

    /// Drops in-memory compiled trip caches and cancels any in-flight compile.
    /// When `recompile` is true, schedules a fresh background compile pass.
    func invalidateCompiledCaches(recompile: Bool = true) {
        bumpTripCompileEpoch()
        compiling = false
        compiledCache.removeAll()
        tripMapRectCache.removeAll()
        preparedTrips = nil
        tripSourceCache = nil
        tripSourceCacheSignature = nil
        tripSourceCachePackName = nil
        tripSetRevision &+= 1
        lastTripMeshKey = nil
        overlayDirty = true
        if recompile {
            scheduleTripCompileIfNeeded()
        }
        resume()
    }

    static func dropsVisibleTrips(
        previous: [RiddenRouteStore.PackInput], next: [RiddenRouteStore.PackInput]
    ) -> Bool {
        guard !previous.isEmpty else { return false }
        let fingerprints = Dictionary(next.map { ($0.trainID, $0.fingerprint) },
                                      uniquingKeysWith: { _, latest in latest })
        return previous.contains { fingerprints[$0.trainID] != $0.fingerprint }
    }

    // Publish a small first result on cold loads. Each completion rechecks
    // the current selection and scope. Size subsequent batches against the
    // full input count so a stable library needs at most nine publications.
    static func automaticBatch(
        stale: [RiddenRouteStore.PackInput], total: Int, selectedID: String?
    ) -> [RiddenRouteStore.PackInput] {
        if let selectedID, let selected = stale.first(where: { $0.trainID == selectedID }) {
            return [selected]
        }
        let limit = stale.count == total && total > 16 ? 4 : max(16, (total + 7) / 8)
        return Array(stale.prefix(limit))
    }

    // Automatic and manual compiles share one publication path. Automatic
    // updates coalesce during a batch. A forced rebuild supersedes old work.
    private func scheduleTripCompileIfNeeded() {
        guard packsLoaded, !compiling, !tripInputs.isEmpty else { return }
        let stale = tripInputs.filter { input in
            guard let entry = entry(for: input) else { return false }
            return compiledCache[input.trainID]?.signature != entry.packFingerprint(trainFingerprint: input.fingerprint)
        }
        guard !stale.isEmpty else { return }
        let batch = Self.automaticBatch(stale: stale, total: tripInputs.count, selectedID: tripSelectedTrainID)
        compiling = true
        let epoch = tripCompileEpoch
        Task { [weak self] in
            guard let self, tripCompileEpoch == epoch else { return }
            await compile(batch, epoch: epoch, onProgress: nil)
        }
    }

    private func entry(for input: RiddenRouteStore.PackInput) -> RailPackStore.Entry? {
        let stem = RailPackStore.stem(for: input.country)
        return packSlots.first { $0.name == stem }?.tripEntry
    }

    func recompileTrips(
        mode: RiddenRouteStore.ReloadMode, trains: [Train],
        onProgress: (@MainActor @Sendable (Int, Int) -> Void)? = nil
    ) async {
        bumpTripCompileEpoch()
        compiling = true
        let epoch = tripCompileEpoch
        let prepared = await RiddenRouteStore.PackInput.prepare(trains, inDisplayOrder: false)
        guard tripCompileEpoch == epoch else { return }
        let inputs = prepared.filter { input in
            guard let entry = entry(for: input) else { return false }
            if mode == .repair, let cached = compiledCache[input.trainID],
               cached.signature == entry.packFingerprint(trainFingerprint: input.fingerprint),
               case .trip? = cached.outcome { return false }
            return true
        }
        // Force bypasses the solver memo. Keep the previous records and mesh
        // until the new batch commits, so cancellation never erases usable data.
        await compile(inputs, epoch: epoch, force: true, onProgress: onProgress)
    }

    private func compile(
        _ inputs: [RiddenRouteStore.PackInput], epoch: UInt64, force: Bool = false,
        onProgress: (@MainActor @Sendable (Int, Int) -> Void)?
    ) async {
        defer {
            if tripCompileEpoch == epoch {
                compiling = false
                scheduleTripCompileIfNeeded()
                onTripsUpdated?()
            }
        }
        let jobs = inputs.compactMap { input in entry(for: input).map { (input, $0) } }
        let total = jobs.count
        guard total > 0 else { onProgress?(1, 1); return }
        let epochLock = tripCompileEpochLock
        let deleted = deletedTrainIDsLock
        let store = userTripStore
        onProgress?(0, total)
        let outcomes = await Task.detached(priority: .userInitiated) {
            var results: [String: (signature: String, outcome: CompiledTripOutcome?)] = [:]
            var batch: [UserTripTileStore.BatchEntry] = []
            for (index, job) in jobs.enumerated() {
                guard epochLock.withLock({ $0 == epoch }) else { return results }
                let (input, entry) = job
                let id = input.trainID
                if deleted.withLock({ $0.contains(id) }) { continue }
                let fingerprint = entry.packFingerprint(trainFingerprint: input.fingerprint)
                let outcome = entry.compile(train: input.train, force: force)
                results[id] = (fingerprint, outcome)
                if id != "__draft_preview__" {
                    batch.append(entry.batchEntry(trainID: id, fingerprint: fingerprint, outcome: outcome))
                }
                let done = index + 1
                if let onProgress, done % 16 == 0 {
                    await onProgress(done, total)
                }
            }
            do {
                // Recheck inside the file lock so a tombstone cannot be
                // overtaken by an older batch waiting to append.
                try store.appendBatch(batch, skipUnchanged: !force) { epochLock.withLock { $0 == epoch } }
            } catch {
                Self.logger.error("Trip batch write failed: \(String(describing: error), privacy: .public)")
            }
            return results
        }.value
        guard tripCompileEpoch == epoch else { return }
        // On cold loads each batch invalidates labels and replaces the mesh.
        // Keep reprojecting the usable subset during a pinch. Do not delay
        // first paint, selected trips, explicit repairs or inventory changes.
        if !force, activeGestureCount > 0, tripSelectedTrainID == nil,
           window != nil, !isBackgrounded, renderer?.tripMesh?.vertices.isEmpty == false {
            await withCheckedContinuation { pendingPublication = $0 }
            guard tripCompileEpoch == epoch else { return }
        }
        solveCount += outcomes.count
        for (id, result) in outcomes {
            compiledCache[id] = result
            tripMapRectCache.removeValue(forKey: id)
        }
        preparedTrips = nil
        tripSourceCache = nil
        tripSourceCacheSignature = nil
        tripSourceCachePackName = nil
        tripSetRevision &+= 1
        // A drag may begin between this solver completion and the asynchronous
        // GPU upload. Keep the actual installed subset's key and coverage so
        // both scheduling and publication can defer that automatic refinement.
        automaticTripRefinement = !force && tripSelectedTrainID == nil
        if !automaticTripRefinement { lastTripMeshKey = nil }
        overlayDirty = true
        resume()
        onProgress?(total, total)
    }

    private func prepareTrips(slot: PackSlot, entry: RailPackStore.Entry) -> PreparedTrips? {
        if let preparedTrips, preparedTrips.packName == slot.name {
            return preparedTrips.outcomes.isEmpty ? nil : preparedTrips
        }
        let inputs = tripInputs.filter { RailPackStore.stem(for: $0.country) == slot.name }
        // Build the ordered cache key and snapshot together. A cached nil is
        // a completed compile, distinct from an absent or stale entry.
        var setHasher = Hasher()
        setHasher.combine(entry.packVersionKey)
        var cachedOutcomes: [String: CompiledTripOutcome?] = [:]
        cachedOutcomes.reserveCapacity(inputs.count)
        var hasStale = false
        for input in inputs {
            let fingerprint = entry.packFingerprint(trainFingerprint: input.fingerprint)
            setHasher.combine(input.trainID)
            setHasher.combine(fingerprint)
            guard let cached = compiledCache[input.trainID], cached.signature == fingerprint else {
                hasStale = true
                setHasher.combine(false)
                continue
            }
            if case .trip(let trip)? = cached.outcome, !visible(trip, id: input.trainID, in: slot) {
                setHasher.combine(false)
                continue
            }
            cachedOutcomes.updateValue(cached.outcome, forKey: input.trainID)
            if case .trip? = cached.outcome { setHasher.combine(true) }
            else { setHasher.combine(false) }
        }
        if hasStale { scheduleTripCompileIfNeeded() }
        // Wait for the batch compile session when nothing is compiled yet
        // (preserves batch-publish semantics without building an empty mesh).
        let batch = PreparedTrips(packName: slot.name, inputs: inputs, outcomes: cachedOutcomes,
                                  signature: setHasher.finalize(), complete: !hasStale)
        preparedTrips = batch
        guard !cachedOutcomes.isEmpty else {
            if !hasStale, renderer?.tripMesh != nil {
                renderer?.tripMesh = nil
                lastTripMeshKey = nil
                overlayDirty = true
            }
            return nil
        }
        return batch
    }

    /// A pinch to half scale doubles the visible span. With a focal point
    /// near one edge, the opposite edge can expose a full extra viewport.
    /// Cull to this envelope at every LOD so we can reproject the published
    /// mesh during the gesture, then refine its LOD after the pinch settles.
    static func tripBuildRect(visible: Rect2, camera: CameraState) -> Rect2 {
        let padX = max(visible.width, 64 * camera.mapPointsPerPoint)
        let padY = max(visible.height, 64 * camera.mapPointsPerPoint)
        return Rect2(minX: visible.minX - padX, minY: visible.minY - padY,
                     maxX: visible.maxX + padX, maxY: visible.maxY + padY)
    }

    private func tripMeshCovers(_ camera: CameraState) -> Bool {
        guard let padded = lastTripPaddedRect else { return false }
        let vis = camera.visibleMapRect.insetBy(-28.0 * camera.mapPointsPerPoint)
        return padded.minX <= vis.minX && padded.maxX >= vis.maxX
            && padded.minY <= vis.minY && padded.maxY >= vis.maxY
    }

    private func canReuseTripMesh(for key: TripMeshKey) -> Bool {
        guard let held = lastTripMeshKey else { return false }
        guard held.packName == key.packName, held.dark == key.dark,
              held.contentScale == key.contentScale else { return false }
        if held.tripRevision == key.tripRevision { return true }
        return automaticTripRefinement && activeGestureCount > 0
            && tripSelectedTrainID == nil && renderer?.tripMesh?.vertices.isEmpty == false
    }

    /// Per-tick trip schedule (after `coordinator.frame`): rebuilds the
    /// trip mesh only when the compiled set or the view changed (key above
    /// plus padded-rect coverage, demo `TripLayerModel` simplified). The
    /// build runs detached over already-compiled outcomes; camera moves
    /// never cancel or restart `PackTripSolver` compilation.
    private func scheduleTripMesh(camera: CameraState) {
        guard let slot = activeSlot, let entry = slot.tripEntry, let device = renderer?.device else { return }
        let tripPack = entry.pack
        guard !tripInputs.isEmpty else {
            lastTripMeshKey = nil
            if renderer?.tripMesh != nil {
                renderer?.tripMesh = nil
                overlayDirty = true
            }
            return
        }
        let dark = traitCollection.userInterfaceStyle == .dark
        let key = TripMeshKey(
            packName: slot.name,
            lodBucket: TripScene.lod(zoom: camera.selectionZoom + log2(camera.contentScale)),
            contentScale: camera.contentScale,
            dark: dark, tripRevision: tripSetRevision)
        let vis = camera.visibleMapRect.insetBy(-28.0 * camera.mapPointsPerPoint)
        let paddedCoversVis = tripMeshCovers(camera)
        if key == lastTripMeshKey, paddedCoversVis {
            // A zoom reversal can restore coverage while a different LOD is still building.
            if inFlightTripKey != nil {
                bumpTripEpoch()
                inFlightTripKey = nil
            }
            return
        }
        // MapKit can pause callbacks for several frames during a pinch.
        // Keep projecting the covered mesh until the fingers lift, even if
        // a callback gap exceeded the normal 120 ms settling interval.
        if paddedCoversVis, canReuseTripMesh(for: key),
           activeGestureCount > 0 || CACurrentMediaTime() - lastZoomChange < 0.12 { return }
        guard key != inFlightTripKey else { return }
        if inFlightTripKey != nil {
            bumpTripEpoch()
            inFlightTripKey = nil
        }
        // User trips always render on fixed, zoom-invariant compiled track geometry
        // (no parallel lane displacement, no All-Lines station snapping or merging).
        guard let batch = prepareTrips(slot: slot, entry: entry) else { return }
        let inputs = batch.inputs, cachedOutcomes = batch.outcomes
        let sourceSetSignature = batch.signature
        let hasStale = !batch.complete
        let reusableSource: CompiledTripSource? =
            (!hasStale
                && tripSourceCachePackName == slot.name
                && tripSourceCacheSignature == sourceSetSignature) ? tripSourceCache : nil
        let cacheCompleteSource = !hasStale

        let buildRect = Self.tripBuildRect(visible: vis, camera: camera)

        bumpTripEpoch()
        let epoch = tripEpochLock.withLock { $0 }
        inFlightTripKey = key
        let selectedTrainID = tripSelectedTrainID
        let dashDates = tripDashDates
        let epochLock = tripEpochLock
        let packName = slot.name
        let trackBridge = slot.trackBridge
        tripMeshQueue.async { [weak self] in
            if epochLock.withLock({ $0 != epoch }) { return }
            let started = Date()
            let built = Self.buildTripMeshBatch(
                inputs: inputs, outcomes: cachedOutcomes, tripPack: tripPack,
                buildRect: buildRect, camera: camera, dark: dark,
                selectedTrainID: selectedTrainID, reusedSource: reusableSource,
                trackBridge: trackBridge, dashDates: dashDates)
            if epochLock.withLock({ $0 != epoch }) { return }
            let elapsed = Date().timeIntervalSince(started)
            let finalEmitted = built.emitted
            let finalMesh = built.mesh
            let prepared = PreparedTripMesh(mesh: finalMesh, device: device)
            let finalSource = built.source
            let finalSourceReused = built.reusedSource
            let finalSourceBuildMs = built.sourceBuildMs
            let finalMeshBuildMs = built.meshBuildMs
            DispatchQueue.main.async { [weak self] in
                guard let self, self.tripEpoch == epoch, self.tripSetRevision == key.tripRevision else { return }
                // A new pinch can start after the previous one scheduled its
                // refinement. Only defer work if the live view is still covered.
                if self.activeGestureCount > 0, self.canReuseTripMesh(for: key),
                   let camera = self.lastCamera, self.tripMeshCovers(camera) {
                    self.inFlightTripKey = nil
                    return
                }
                if self.lastTripMeshKey?.tripRevision != key.tripRevision || self.lastTripMeshKey?.dark != key.dark {
                    self.renderer?.resetZoomTransition()
                }
                self.renderer?.installTripMesh(prepared)
                #if DEBUG
                self.publishedSelection = finalMesh.hasSelection ? selectedTrainID : nil
                if let target = self.readinessID {
                    // Source order omits failed compilations. Read the landed source,
                    // independent of which segments intersect this frame.
                    self.installedParts = 0
                    var index = 0
                    for input in inputs {
                        guard case .trip? = cachedOutcomes[input.trainID] ?? nil else { continue }
                        if input.trainID == target, index < finalSource.trips.count {
                            let trip = finalSource.trips[index]
                            self.installedParts = finalSource.refs(of: trip).count + finalSource.gaps(of: trip).count
                            break
                        }
                        index += 1
                    }
                }
                if self.renderer != nil { self.recordPublication() }
                #endif
                self.lastTripMeshKey = key
                self.lastTripPaddedRect = buildRect
                self.inFlightTripKey = nil
                if !finalSourceReused && cacheCompleteSource {
                    self.tripSourceCache = finalSource
                    self.tripSourceCacheSignature = sourceSetSignature
                    self.tripSourceCachePackName = packName
                }

                self.overlayDirty = true
                self.resume()
                Self.logger.info("metal trips compiled: pack=\(packName, privacy: .public) inputs=\(inputs.count, privacy: .public) stale=0 compiled=0 diagnostics=0 emitted=\(finalEmitted, privacy: .public) elapsed=\(String(format: "%.3f", elapsed), privacy: .public)s buildMs=\(String(format: "%.3f", finalMeshBuildMs), privacy: .public) sourceBuildMs=\(String(format: "%.3f", finalSourceBuildMs), privacy: .public) sourceReused=\(finalSourceReused, privacy: .public) vertices=\(finalMesh.vertices.count, privacy: .public) markers=\(finalMesh.markers.count, privacy: .public) publishes=1")
            }
        }
    }

    /// Build one mesh in chronological order with compact, sequential trip IDs.
    /// When `reusedSource` is non-nil the caller guarantees it already
    /// holds exactly these emitted trips for the same compiled set (the
    /// host's source-set signature match), so conversion is skipped and
    /// only the sequential positions are recomputed for `selected`.
    ///
    /// Bounds prefilter: deliberately not applied host-side. `TripScene`
    /// already culls by widened `tripBounds ∩ buildRect` (widening 32 mp,
    /// `TripPack.box`) before any tessellation, batching or marker work,
    /// so a host prefilter on raw `CompiledTrip.bounds` could only skip
    /// the field-copy conversion of trips that would be culled anyway —
    /// use the returned `sourceBuildMs` vs `meshBuildMs` split (final
    /// compile log) to revisit that trade if conversion ever shows up.
    /// Internal for TripMeshIncrementalTests.
    nonisolated static func buildTripMeshBatch(
        inputs: [RiddenRouteStore.PackInput],
        outcomes: [String: CompiledTripOutcome?],
        tripPack: TripPack,
        buildRect: Rect2,
        camera: CameraState,
        dark: Bool,
        selectedTrainID: String?,
        reusedSource: CompiledTripSource?,
        trackBridge: TripTrackBridge? = nil, dashDates: Set<String> = []
    ) -> (mesh: TripMesh, emitted: Int, source: CompiledTripSource,
          reusedSource: Bool, sourceBuildMs: Double, meshBuildMs: Double) {
        let sourceStart = Date()
        let source = reusedSource ?? CompiledTripSource(tables: tripPack)
        var selectedTripID: Int?
        var emitted = 0
        var dashedRefs: [Int: Set<Int>] = [:]
        if let reusedSource, selectedTrainID == nil, dashDates.isEmpty {
            emitted = reusedSource.trips.count
        } else {
            for input in inputs {
                guard let outcome = outcomes[input.trainID] ?? nil, case .trip(var trip) = outcome else { continue }
                emitted += 1
                if input.trainID == selectedTrainID { selectedTripID = emitted }
                if !dashDates.isEmpty, trip.kind != 0 {
                    let refs = MapDateScope.dashedRefs(train: input.train, trip: trip, selected: dashDates)
                    if !refs.isEmpty { dashedRefs[emitted] = refs }
                }
                if reusedSource == nil {
                    trip.id = Int32(emitted)
                    source.append(trip)
                }
            }
        }
        // Reuse builds no source; report 0 rather than the recount loop time.
        let sourceBuildMs = reusedSource != nil
            ? 0.0
            : Date().timeIntervalSince(sourceStart) * 1_000
        let meshStart = Date()
        let scene = TripScene(pack: source)
        let mesh = scene.buildMesh(
            buildRect: buildRect, camera: camera, dark: dark,
            selected: selectedTripID, included: nil, middleStations: true,
            trackBridge: trackBridge, dashedRefs: dashedRefs)
        let meshBuildMs = Date().timeIntervalSince(meshStart) * 1_000
        return (mesh, emitted, source, reusedSource != nil, sourceBuildMs, meshBuildMs)
    }

    // MARK: - Memory warning

    /// Purge what the public API exposes: the decoded-tile cache behind the
    /// active coordinator. The held StyleFrame stays valid (its GPU buffers
    /// are already uploaded), so mark the overlay dirty to re-encode it and
    /// release the GPU cache's absent tiles on the next buffer update.
    private func purgeForMemoryWarning() {
        for slot in packSlots {
            slot.store.decoded.removeAll()
            slot.trackBridge.purgeBridges()
        }
        preparedTrips = nil
        tripSourceCache = nil
        tripSourceCacheSignature = nil
        tripSourceCachePackName = nil
        tripMapRectCache.removeAll()
        renderer?.purgeMemory()
        spriteComposer.purgeMemory()
        RailPackStore.shared.purgeMemory()
        overlayDirty = true
        resume()
    }

    // MARK: - Display link

    func resume() {
        idleWake = nil
        guard packsLoaded, !isBackgrounded, link?.isPaused == true else { return }
        link?.isPaused = false
        // A wheel zoom or a programmatic camera move has no pinch sensor.
        // Acquire during the wake-up interval instead of losing its first tick.
        prefetchDrawable()
    }

    @objc private func resumeFromSensor(_ recognizer: UIGestureRecognizer) {
        // Track continuous gestures so `tick` cannot pause mid-gesture on a
        // tick whose probed camera happens to equal the previous one (the
        // gesture delta may not have reached MapKit's transform yet, or the
        // finger momentarily stops). Taps are discrete: they only wake.
        if recognizer is UIPanGestureRecognizer || recognizer is UIPinchGestureRecognizer {
            switch recognizer.state {
            case .began:
                #if DEBUG
                if activeGestureCount == 0 {
                    maximumGestureTickMs = 0
                    gestureSubmissions = 0
                    lastSubmissionTime = CACurrentMediaTime()
                    maximumSubmissionGapMs = 0
                    pendingCameraSince = nil
                    maximumCameraWaitMs = 0
                    maximumDrawableWaitMs = 0
                }
                #endif
                activeGestureCount += 1
                prefetchDrawable()
            case .ended, .cancelled, .failed:
                activeGestureCount = max(0, activeGestureCount - 1)
                if activeGestureCount == 0 { resumeTripPublication() }
            default: break
            }
        }
        resume()
    }

    /// Demo pause rule: camera unchanged, no new frame, nothing animating,
    /// overlay already presented, coordinator idle.
    ///
    /// The 1 s wake is demo-gated, not unconditional: it exists only so
    /// LD-5 idle prefetch can run once after settling (demo
    /// MapContainerView.pause: `idlePrefetch` + once per settled camera).
    /// Every camera-driven wake is covered without it — pan/pinch/tap
    /// sensors, `region` KVO, layout, `onWorkFinished`, label/trip
    /// landings and sprite readiness all resume the link, and the one
    /// camera DOF region KVO cannot see (heading) is pinned: pitch is
    /// locked in `init` and RailMapController forces `heading = 0` on
    /// every programmatic move, so pan/zoom/fit all change `region`.
    /// `idlePrefetch` defaults false and this host never enables it, so
    /// in practice the link now stays fully paused at idle instead of
    /// ticking at ~1 Hz forever; enabling the debug flag restores the
    /// once-per-settle wake, as in the demo.
    /// Arm the paused-state watchdog (idempotent): 30 Hz camera probe in
    /// common runloop modes; any change resumes the link.
    private func pause() {
        guard link?.isPaused == false else { return }
        link?.isPaused = true
        discardDrawable()
        lastTick = nil
        if activeSlot?.renderCoordinator?.debug.idlePrefetch == true,
           let cam = lastCamera, prefetchWake != cam {
            prefetchWake = cam
            let wake = UUID()
            idleWake = wake
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak self] in
                guard let self, self.idleWake == wake else { return }
                self.resume()
            }
        }
    }

    static func syncDrawableSize(of view: MTKView, pixels: CGSize) -> Bool {
        guard pixels.width > 0, pixels.height > 0, let layer = view.layer as? CAMetalLayer,
              view.drawableSize != pixels || layer.drawableSize != pixels else { return false }
        // On Catalyst a display change can leave MTKView reporting 2x
        // while the backing layer still issues 1x textures. Reassigning
        // only MTKView.drawableSize is a no-op when its cache is current.
        if view.drawableSize != pixels { view.drawableSize = pixels }
        if layer.drawableSize != pixels { layer.drawableSize = pixels }
        return true
    }

    static func railPixels(_ size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    static func matchesViewport(_ camera: CameraState, width: Int, height: Int) -> Bool {
        let expected = railPixels(CGSize(width: camera.viewportPt.x, height: camera.viewportPt.y),
                                  scale: camera.contentScale)
        return width > 0 && height > 0 && expected == CGSize(width: width, height: height)
    }

    private func readCamera() -> CameraState? {
        guard mapView.bounds.size == bounds.size, metalView.bounds.size == bounds.size else {
            setNeedsLayout()
            return nil
        }
        return Self.railCamera(on: mapView, scale: drawingScale)
    }

    // Use the same local space as trip hit testing, even while the parent
    // window or its safe area is being repositioned by Catalyst.
    static func railCamera(on mapView: MKMapView, scale: CGFloat) -> CameraState? {
        let b = mapView.bounds
        guard b.width > 0, b.height > 0 else { return nil }
        let span = min(100, b.width * 0.4)
        let a = CGPoint(x: b.midX, y: b.midY)
        let p = CGPoint(x: b.midX + span, y: b.midY)
        let mA = MKMapPoint(mapView.convert(a, toCoordinateFrom: mapView))
        let mB = MKMapPoint(mapView.convert(p, toCoordinateFrom: mapView))
        let dx = mB.x - mA.x, dy = mB.y - mA.y
        let len = (dx * dx + dy * dy).squareRoot()
        guard len > 0, len.isFinite else { return nil }
        return CameraState(
            center: Vec2(mA.x, mA.y),
            mapPointsPerPoint: len / span,
            axisX: Vec2(dx, -dy) / len,
            viewportPt: Vec2(Double(b.width), Double(b.height)),
            contentScale: Double(scale))
    }

    #if DEBUG
    // Count geometry publications, not display-link ticks or camera callbacks.
    private var geometryPublications = 0
    private var gesturePublications = 0

    private func recordPublication() {
        geometryPublications += 1
        if activeGestureCount > 0 { gesturePublications += 1 }
    }

    // Retain the layout used by a submitted frame, not a future label pass.
    // Only UI-test accessibility reads scan these rectangles.
    private let measureLabels = UITestLaunchConfiguration.current[.gestureTarget] == "1"
    private let measureYodoDecks = ProcessInfo.processInfo.arguments.contains("-measureYodoDecks")
    private let measureBackbones = ProcessInfo.processInfo.arguments.contains("-measureBackbones")
    private var submittedLines = (total: 0, backbones: 0)

    private func networkLineCounts(_ frame: StyleFrame) -> (total: Int, backbones: Int) {
        guard let lines = activeSlot?.renderCoordinator?.lines else { return (0, 0) }
        // One draw batch can hold many railways. Count distinct line identities
        // with visible fill in this frame, excluding invisible style rows.
        var drawn = Set<LineIndex>()
        for item in frame.drawItems where item.pass == .fill {
            guard let tile = frame.tiles[item.tile] else { continue }
            for segment in tile.mesh.batches[item.batch].segments {
                guard !drawn.contains(segment.line), let row = tile.mesh.rowOf[segment] else { continue }
                let pixel = tile.fill.pixels[row]
                if pixel.halfWidth > 0, pixel.color.a > 0 { drawn.insert(segment.line) }
            }
        }
        let backbones = drawn.filter { index in
            let line = lines[index]
            return line.name.contains("新幹線") || line.nameEn.contains("Shinkansen")
                || line.names["ja"]?.contains("新幹線") == true
        }
        return (drawn.count, backbones.count)
    }

    private var networkEnabledAt: CFTimeInterval?
    private var firstNetworkMs: Int?
    private let readinessID = UITestLaunchConfiguration.current[.readyRide]
    private var installedParts = 0
    private var publishedSelection: String?
    var stressMeshStatus: String {
        guard lastTripMeshKey?.tripRevision == tripSetRevision, let mesh = renderer?.tripMesh else {
            return ";meshSelection:;meshCoreIndices:0;meshCasingIndices:0;meshVertices:0"
        }
        // TripLayer draws this same range twice, first as casing then as core.
        let indices = mesh.hasSelection ? mesh.selectedIndexRange.count : 0
        return ";meshSelection:\(publishedSelection ?? "");meshCoreIndices:\(indices)"
            + ";meshCasingIndices:\(indices);meshVertices:\(mesh.vertices.count)"
    }

    private var readinessStatus: String {
        guard let id = readinessID else { return "" }
        let ready = tripMapRect(for: id) != nil
        var parts = 0
        if ready, case .trip(let trip)? = compiledCache[id]?.outcome {
            parts = trip.refs.count + trip.gaps.count
        }
        let installed = renderer?.tripMesh != nil && lastTripMeshKey?.tripRevision == tripSetRevision
        return ";targetRideReady:\(ready ? 1 : 0);targetRouteParts:\(parts);installedTargetRouteParts:\(installed ? installedParts : 0)"
    }
    private var networkSubmissions = 0
    private var submittedNetwork = (batches: 0, tiles: 0)
    private var submittedLabels: (CameraState, [StationLabelPlacement], Bool)?
    private var labelStatus: String {
        guard measureLabels else { return "" }
        guard let (camera, stations, network) = submittedLabels else { return ";railProjection:noFrame" }
        guard network == showsNetwork, camera == lastCamera else { return ";railProjection:pending" }
        var submission = ";tripInputs:\(tripInputs.count);networkSubmissions:\(networkSubmissions);railBatches:\(submittedNetwork.batches);railTiles:\(submittedNetwork.tiles)"
        submission += ";submittedScale:\(camera.mapPointsPerPoint);submittedSelectionZoom:\(camera.selectionZoom)"
        submission += ";submittedStyleZoom:\(camera.styleZoom);submittedContentScale:\(camera.contentScale)"
        if let firstNetworkMs { submission += ";firstNetworkMs:\(firstNetworkMs)" }
        if measureBackbones {
            submission += ";lines:\(submittedLines.total);backbones:\(submittedLines.backbones)"
        }
        if measureYodoDecks, !network, tripsSettled, inFlightTripKey == nil,
           lastTripMeshKey?.tripRevision == tripSetRevision, let mesh = renderer?.tripMesh {
            // The first published batch can contain only one of the two trains.
            // Sample each deck in the current mesh, before screen-space widening.
            var decks = 0
            var error = 0.0
            for vertex in mesh.vertices where abs(Int(vertex.deckOffset)) == 32767 {
                let bit = vertex.deckOffset > 0 ? 1 : 2
                if decks & bit != 0 { continue }
                let mp = mesh.originMp + Vec2(Double(vertex.x), Double(vertex.y))
                let expected = mapView.convert(MKMapPoint(x: mp.x, y: mp.y).coordinate, toPointTo: metalView)
                let actual = camera.view(mp)
                let delta = hypot(actual.x - expected.x, actual.y - expected.y)
                error = delta.isFinite ? max(error, delta) : .infinity
                decks |= bit
                if decks == 3 { break }
            }
            return submission + ";yodoDecks:\(decks);railErrorPt:\(error)"
        }
        #if targetEnvironment(macCatalyst)
        // Catalyst has no mobile trip labels. Check actual line vertices instead.
        if !network, let mesh = renderer?.tripMesh, !mesh.vertices.isEmpty {
            var worst = 0.0
            for index in [0, mesh.vertices.count / 2, mesh.vertices.count - 1] {
                let vertex = mesh.vertices[index]
                let mp = mesh.originMp + Vec2(Double(vertex.x), Double(vertex.y))
                let expected = mapView.convert(MKMapPoint(x: mp.x, y: mp.y).coordinate, toPointTo: metalView)
                let actual = camera.view(mp)
                let error = hypot(actual.x - expected.x, actual.y - expected.y)
                worst = error.isFinite ? max(worst, error) : .infinity
            }
            return submission + ";railErrorPt:\(worst);railVertices:\(mesh.vertices.count)"
        }
        #endif
        var frames: [CGRect] = []
        var collisions = 0
        var alignmentError = 0.0
        var endpoints = [TransitCore.StationIndex: String]()
        for station in stations where !station.text.isEmpty {
            if network && (!showsNetworkStationNames || (activeSlot?.renderCoordinator?.alpha(station.key) ?? 0) < Float(1) / 256) { continue }
            let center = camera.view(station.anchorMapPoint) + station.screenOffset
            let frame = CGRect(x: center.x - station.size.x / 2, y: center.y - station.size.y / 2,
                               width: station.size.x, height: station.size.y)
            guard (tripLabelViewport ?? bounds).contains(frame) else { continue }
            if frames.contains(where: { $0.intersects(frame) }) { collisions += 1 }
            // Check physical station anchors, never the offset text box.
            if frames.count < 3 {
                let mp = station.anchorMapPoint
                let expected = mapView.convert(MKMapPoint(x: mp.x, y: mp.y).coordinate, toPointTo: metalView)
                let actual = camera.view(mp)
                let error = hypot(actual.x - expected.x, actual.y - expected.y)
                alignmentError = error.isFinite ? max(alignmentError, error) : .infinity
            }
            frames.append(frame)
            if !network && station.minZoomRank < 0 { endpoints[station.station] = station.text }
        }
        return submission
            + ";railErrorPt:\(alignmentError);stationLabels:\(frames.count);labelCollisions:\(collisions);tripEndpoints:\(endpoints.count)"
            + ";endpointNames:" + endpoints.values.sorted().joined(separator: "|").replacingOccurrences(of: ";", with: " ")
    }

    var geometryStatus: String {
        let network = showsNetwork ? (styleFrame?.drawItems.isEmpty == false ? "rendered" : "pending") : "hidden"
        let wait = pendingCameraSince.map { (CACurrentMediaTime() - $0) * 1000 } ?? 0
        return ";tripsSettled:\(tripsSettled ? 1 : 0);railCameraWaitMs:\(max(wait, maximumCameraWaitMs));rebuilds:\(geometryPublications);gestureBuilds:\(gesturePublications);network:\(network)" + readinessStatus + labelStatus
    }

    private var pendingCameraSince: CFTimeInterval?
    private var maximumCameraWaitMs = 0.0
    private var lastSubmissionTime: CFTimeInterval = 0
    private(set) var maximumSubmissionGapMs = 0.0
    private(set) var gestureSubmissions = 0
    private(set) var maximumGestureTickMs = 0
    private(set) var maximumDrawableWaitMs = 0
    #endif

    @objc private func tick(_ sender: CADisplayLink) {
        #if DEBUG
        let measuredStart = activeGestureCount > 0 ? CACurrentMediaTime() : nil
        defer {
            if let measuredStart {
                maximumGestureTickMs = max(maximumGestureTickMs, Int((CACurrentMediaTime() - measuredStart) * 1000))
            }
        }
        #endif
        guard !isBackgrounded, UIApplication.shared.applicationState != .background else {
            link?.isPaused = true
            lastTick = nil
            return
        }
        guard packsLoaded, let renderer, let camera = readCamera() else { return }
        guard let coordinator = renderCoordinator(containing: camera.center) else { return }
        let now = CACurrentMediaTime()
        let dt = lastTick.map { max(now, $0) - $0 } ?? 0
        lastTick = now

        let cameraChanged = camera != lastCamera
        if let prior = lastCamera, abs(camera.selectionZoom - prior.selectionZoom) > 0.0001 {
            lastZoomChange = now
        }
        lastCamera = camera
        if cameraChanged {
            lastCameraChangeTime = now
            #if DEBUG
            // MapKit may hold its camera still for many ticks within a pinch.
            // Start at the first changed projection and keep its timestamp
            // through back pressure, even if newer cameras supersede it.
            if measuredStart != nil, pendingCameraSince == nil { pendingCameraSince = now }
            #endif
        }

        // Under thermal pressure, skip intermediate staging while moving.
        // Always drain the final camera before the display link pauses at 300 ms.
        // Otherwise a fresh store can finish compiling but never send its
        // first mesh to Metal, or a dirty label pass can prevent sleep forever.
        let thermalState = ProcessInfo.processInfo.thermalState
        let thermallyThrottled = thermalState == .serious || thermalState == .critical
        let mayStage = Self.mayStageOverlay(throttled: thermallyThrottled, stationaryFor: now - lastCameraChangeTime)

        var frameChanged = false
        // Catalyst wheel bursts often arrive without a continuous gesture.
        // Reproject every tick, but coalesce expensive intermediate style passes.
        // Bound the work during long sweeps, with faster coverage updates when
        // zooming out. Always drain the scheduler at the exact settled camera.
        let zoomDelta = camera.selectionZoom - (stagedCamera?.selectionZoom ?? camera.selectionZoom)
        let interval = zoomDelta < -0.65 ? 0.12 : 0.20
        // A zoom-in needs no new coverage while it stays inside the
        // published level. Keep projecting its geometry with the live
        // camera instead of uploading intermediate atlases mid-pinch.
        // Advancing one level, moving outside coverage, or lifting the
        // fingers restores the ordinary scheduler and final label pass.
        let coveredPinch: Bool
        if showsNetwork, activeGestureCount > 0, let frame = styleFrame,
           !frame.holdingDots,
           frame.camera.contentScale == camera.contentScale {
            let delta = camera.selectionZoom - frame.camera.selectionZoom
            let held = frame.camera.visibleMapRect
            let live = camera.visibleMapRect
            coveredPinch = delta > 0 && delta <= 1
                && held.minX <= live.minX && held.maxX >= live.maxX
                && held.minY <= live.minY && held.maxY >= live.maxY
        } else {
            coveredPinch = false
        }
        let coalescing = coveredPinch
            || (now - lastZoomChange < 0.12 && now - lastStylePass < interval && styleFrame != nil)
        if showsNetwork, !coalescing {
            lastStylePass = now
            stagedCamera = camera
        }
        // Let outstanding work for the staged viewport land even during a sustained
        // pinch. Feeding it the live fractional zoom would create a new style request.
        if showsNetwork, !coveredPinch, (!coalescing || !coordinator.isIdle),
           let frame = coordinator.frame(camera: stagedCamera ?? camera, now: now) {
            #if DEBUG
            if styleFrame?.revision != frame.revision { recordPublication() }
            #endif
            styleFrame = frame
            frameChanged = true
            overlayDirty = true
        }
        // Labels (demo MapContainerView.swift:587-604): dirty on camera/frame
        // change (contentScale rides in the camera), staged on the
        // coordinator's serial label queue ≤ every 0.12 s while moving and
        // once when settled; the result lands on main and the next encode
        // shows it. The completion also resumes the link (demo parity):
        // `willPause` keeps the link alive while a pass is in flight, but
        // resuming on landing closes the race where the landing tick is
        // the one that would have paused.
        labelsDirty = showsNetwork && (labelsDirty || cameraChanged || frameChanged)
        var labelsRan = false
        if mayStage, !coalescing, labelsDirty, !labelPassInFlight, let f = styleFrame, !f.holdingDots,
           !cameraChanged || now - lastLabelTime >= 0.12 {
            lastLabelTime = now
            labelsDirty = false
            labelPassInFlight = true
            let epoch = labelEpoch
            coordinator.labels(frame: f, camera: camera, measurer: measurer) { [weak self] result in
                guard let self, self.labelEpoch == epoch else { return }
                self.labelPassInFlight = false
                guard let result else {
                    self.labelsDirty = self.showsNetwork
                    self.resume()
                    return
                }
                self.labelResult = result
                self.labelsLanded = true
                self.resume()
                Self.logger.debug(
                    "labels landed: stations=\(result.stations.count, privacy: .public) lines=\(result.lineLabels.count, privacy: .public) ghosts=\(result.ghostStations.count + result.ghostLineLabels.count, privacy: .public) candidates=\(result.candidates, privacy: .public) rejected=\(result.rejected, privacy: .public)")
            }
        }
        if labelsLanded {
            labelsLanded = false
            labelsRan = true
        }

        // Demo gate (MapContainerView.tick): the animator only advances
        // while the network is shown. Ticking it while hidden kept the
        // link awake for fades nobody can see (markers/labels are filtered
        // out below); on re-show, `setTripInputs` marks labels/overlay
        // dirty and the next pass re-applies animator events.
        let animating = showsNetwork && coordinator.tick(dt: dt, zoom: camera.styleZoom)
        // tick() returns false on the very tick that reaches the final alpha.
        if labelsRan || wasAnimatingMarkers { overlayDirty = true }
        wasAnimatingMarkers = animating

        // Metal trips (step 4): schedule off-main when the compiled set or
        // the view moved; the held mesh stays bound until the new one lands.
        if mayStage {
            scheduleTripMesh(camera: camera)
            scheduleTripLabels(camera, moving: cameraChanged, now: now)
        }

        // The synchronous tick never yields the main actor. Use one MapKit
        // projection for staging, labels and drawing instead of converting
        // two additional coordinates on every frame.
        let encodeCamera = camera
        // A selected trip can be entirely outside the padded viewport.
        // Keep staging meshes and labels above, but once a clear has been
        // submitted, avoid acquiring another full-screen drawable for it.
        let drawNetwork = showsNetwork && styleFrame != nil
        let drawTrips = mobileTripLabels && !showsNetwork && !tripLabelResult.stations.isEmpty
        let emptyOverlay = !drawNetwork && !drawTrips
            && (renderer.tripMesh?.vertices.isEmpty ?? true)
            && (renderer.tripMesh?.markers.isEmpty ?? true)
        if emptyOverlay && presentedEmptyOverlay && !renderer.isZoomTransitionActive {
            #if DEBUG
            pendingCameraSince = nil
            #endif
            overlayDirty = false
        } else if cameraChanged || frameChanged || animating || overlayDirty {
            // Keep the final camera dirty across back pressure, resize or
            // a missing drawable, even when no more gestures arrive.
            overlayDirty = true
            guard submissionSlots.wait(timeout: .now()) == .success else { return }
            var submitted = false
            defer { if !submitted { submissionSlots.signal() } }
            guard let drawable = takeDrawable() else {
                // overlayDirty prevents pause. Retry with the latest projection
                // on the next display tick, including after a nil acquisition.
                prefetchDrawable()
                return
            }
            // A drawable from before a resize would scale trip positions
            // against a different viewport than the underlying map. Keep
            // overlayDirty set so even an otherwise idle map retries.
            guard Self.matchesViewport(encodeCamera, width: drawable.texture.width,
                                       height: drawable.texture.height) else {
                setNeedsLayout()
                return
            }
            guard let commandBuffer = renderer.commandQueue.makeCommandBuffer() else { return }
            var placed = LabelLayoutResult()
            if drawTrips {
                placed = !tripLabelBusy && tripLabelCamera == encodeCamera
                    ? tripLabelResult
                    : TripStationLabels.reproject(tripLabelResult, camera: encodeCamera, visibleRect: tripLabelViewport)
                spriteComposer.update(.init(result: placed, camera: encodeCamera, alpha: { _ in 1 },
                                            showStations: true, showLines: false),
                                      scale: encodeCamera.contentScale)
            } else if drawNetwork {
                placed = projectedNetworkLabels(encodeCamera)
                spriteComposer.update(
                    LabelSpriteComposer.Content(
                        result: placed, camera: encodeCamera,
                        alpha: { key in coordinator.alpha(key) },
                        showStations: showsNetworkStationNames, showLines: true),
                    scale: encodeCamera.contentScale)
            }
            let encoding = RailSignpost.map.begin("map.encode")
            defer { RailSignpost.map.end("map.encode", encoding) }
            if renderer.encodeOverDrawable(
                    drawable.texture, commandBuffer: commandBuffer,
                    frame: showsNetwork ? styleFrame : nil, camera: encodeCamera,
                    markerAlpha: { [weak coordinator] key in coordinator?.alpha(key) ?? 1 },
                    filter: DrawFilter(ribbons: drawNetwork, markers: drawNetwork && showsNetworkStations),
                    labels: (drawNetwork || drawTrips) ? spriteComposer.quads(contentScale: encodeCamera.contentScale) : [],
                    zoomTime: thermallyThrottled || UIAccessibility.isReduceMotionEnabled ? nil : now,
                    tripLOD: lastTripMeshKey?.lodBucket) {
                commandBuffer.addCompletedHandler { [submissionSlots] _ in submissionSlots.signal() }
                commandBuffer.present(drawable)
                submitted = true
                commandBuffer.commit()
                if cameraChanged || activeGestureCount > 0 || animating || renderer.isZoomTransitionActive {
                    prefetchDrawable()
                }
                #if DEBUG
                if measuredStart != nil {
                    let submissionTime = CACurrentMediaTime()
                    maximumSubmissionGapMs = max(maximumSubmissionGapMs, (submissionTime - lastSubmissionTime) * 1000)
                    lastSubmissionTime = submissionTime
                    gestureSubmissions += 1
                }
                // Back pressure can carry the final changed camera past lift.
                if let pendingCameraSince {
                    maximumCameraWaitMs = max(maximumCameraWaitMs, (CACurrentMediaTime() - pendingCameraSince) * 1000)
                    self.pendingCameraSince = nil
                }
                if measureLabels {
                    submittedLabels = (encodeCamera, placed.stations, drawNetwork)
                    if drawNetwork {
                        networkSubmissions += 1
                        if let networkEnabledAt, firstNetworkMs == nil, styleFrame?.drawItems.isEmpty == false {
                            firstNetworkMs = Int((CACurrentMediaTime() - networkEnabledAt) * 1000)
                        }
                    }
                    if measureBackbones {
                        if drawNetwork, let styleFrame {
                            submittedLines = networkLineCounts(styleFrame)
                        } else {
                            submittedLines = (0, 0)
                        }
                    }
                    submittedNetwork = drawNetwork
                        ? (styleFrame?.drawItems.count ?? 0, styleFrame?.tiles.count ?? 0) : (0, 0)
                }
                #endif
                // Include the final unblended frame even after the camera stops.
                overlayDirty = renderer.isZoomTransitionActive
                presentedEmptyOverlay = emptyOverlay && !overlayDirty
            }
        }

        let willPause = !cameraChanged && !frameChanged && !labelsDirty && !labelPassInFlight
            && !animating && !overlayDirty && (!showsNetwork || coordinator.isIdle)
            && activeGestureCount == 0
            && now - lastCameraChangeTime > 0.3
        if willPause { pause() }
    }

    // Sensors must never block MapKit's own recognizers.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }
}
