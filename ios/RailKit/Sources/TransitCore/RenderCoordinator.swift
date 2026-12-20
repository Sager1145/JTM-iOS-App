import Foundation
import simd

// RenderCoordinator.swift (U11; CONTRACT §2.10, A1 §2 "Queries" / "Draw items", A2 Z-1 / D-24 / K-2 / K-3,
// CONTRACT-AMENDMENT-3 §1–§7, §10). `RenderCoordinator.Hit` and `.Level` are declared in Types.swift.
// The coordinator supplies WHAT (the three pure builders: restyle, tile, view); `TileScheduler` decides WHEN (D-28).
// All public calls come from one thread (the main thread in the app). Builders run on the tile / layout queues and read
// immutable values only (`Restyle`, `Level`, the style tables); `StationLayout` is used on the layout queue only,
// `LabelLayout` on the label queue only (PERF-020), `LabelAnimator` on the calling thread only.

public final class RenderCoordinator: @unchecked Sendable {
    /// The tiled package and its decoded-tile cache (TILE-DESIGN §3): tiles are decoded on the tile queue when selected.
    public let store: PackTileStore
    /// The tile-cache byte caps injected by the host (F1 tiering): `decodedBytes` is the store's decoded-tile budget
    /// (enforced when the store is created and preconditioned equal in `init`), `buildBytes` bounds the scheduler's
    /// stored builds, and `gpuBytes` carries the same tier for RailMetal's GPU cache.
    public let tileCacheBudgets: TileCacheBudgets
    public var pack: TilePack { store.pack }
    /// The pack's line table (every tile references it).
    public let lines: [GraphLine]
    /// mp: bounds of the full-detail level.
    public var bounds: Rect2 { store.pack.bounds }
    public private(set) var settings = RenderSettings()
    public private(set) var debug = DebugSettings()
    /// Called on main after an inbox entry lands (W-5).
    public var onWorkFinished: (@Sendable () -> Void)? {
        get { scheduler.onWorkFinished }
        set { scheduler.onWorkFinished = newValue }
    }

    let scheduler: TileScheduler
    /// A graph with the line table and nothing else (label passes without a level).
    private let emptyGraph: RailGraph
    private let sheetLock = NSLock()
    private let retinaLoader: () -> RailStyleSheet
    private let oneXLoader: () -> RailStyleSheet
    private var retinaSheet: RailStyleSheet?
    private var oneXSheet: RailStyleSheet?
    private var revision = 0
    /// Sheet of the last restyle request (S2): `RailStyleResources.isRetina(contentScale:)`; a change bumps revision.
    private var retina = true
    private let animator = LabelAnimator()
    private let labelLayout: LabelLayout
    private let profile: HostLabelProfile
    private var labelLines: (key: LabelLinesKey, lines: [LabelLine])?
    // The gate moves continuously, but membership only changes at a drawable line's minimum zoom.
    private var visibilityCache: (range: Range<Double>, present: [Bool])?
    private var styleCache: (revision: Int, floor: Int, drawable: [Bool])?   // match ≠ nil ∧ visible, per line

    private struct LabelLinesKey: Equatable {
        var tileZoom: Int, revision: Int, camera: CameraState, state: ApplicationState, view: Int
    }

    /// Serial layout-queue state for `buildView`: `StationLayout` mode hysteresis and the last merged `TileView`
    /// (reused while the drawn tiles and their builds are unchanged, so a W-8 `0.01` zoom step re-runs only markers).
    private final class ViewState: @unchecked Sendable {
        let stationLayout = StationLayout()
        var nextMergeId = 1
        var lastMerge: (mergeId: Int, signature: [Int], result: TileViewMerge.Result, ribbonCache: RibbonCenterlines.Cache)?
    }

    /// `retina` applies when `RailStyleResources.isRetina(contentScale:)` (S > 1.9), `oneX` otherwise; the camera's
    /// contentScale picks one per restyle (S2).
    public convenience init(store: PackTileStore, retina: RailStyleSheet, oneX: RailStyleSheet,
                            tileCacheBudgets: TileCacheBudgets = .standard) {
        self.init(store: store, retinaLoader: { retina }, oneXLoader: { oneX }, tileCacheBudgets: tileCacheBudgets)
    }

    /// Lazy stylesheet constructor: loads only the active contentScale sheet on startup and materializes the sibling
    /// scale only if the window moves across a 1×/2× display boundary.
    public init(store: PackTileStore, retinaLoader: @escaping () -> RailStyleSheet, oneXLoader: @escaping () -> RailStyleSheet,
                profile: HostLabelProfile = HostLabelProfile(),
                catalog: LabelNames.Catalog? = nil,
                tileCacheBudgets: TileCacheBudgets = .standard) {
        self.labelLayout = LabelLayout(catalog: catalog)
        self.profile = profile
        self.tileCacheBudgets = tileCacheBudgets
        precondition(!store.pack.levels.isEmpty, "RenderCoordinator needs at least one level")
        precondition(store.decoded.budget == tileCacheBudgets.decodedBytes,
                     "tileCacheBudgets.decodedBytes (\(tileCacheBudgets.decodedBytes)) must match the store's decoded-tile budget (\(store.decoded.budget)); create the store with PackTileStore(pack:budget:) using the same budgets")
        let lines = store.pack.lines
        let viewState = ViewState()
        self.store = store
        self.lines = lines
        self.emptyGraph = RailGraph(uncheckedLines: lines, nodes: [], links: [], stations: [],
                                    tileZoom: store.pack.offered.last!)
        self.retinaLoader = retinaLoader
        self.oneXLoader = oneXLoader
        self.scheduler = TileScheduler(
            offered: store.pack.offered,
            restyle: { id, request, camera in
                Self.buildRestyle(id: id, request: request, camera: camera, lines: lines)
            },
            tile: { restyle, key, stored in
                Self.buildTile(restyle, key: key, stored: stored, store: store)
            },
            view: { restyle, styleZoom, tiles, id in
                Self.buildView(restyle, styleZoom: styleZoom, tiles: tiles, id: id, lines: lines, state: viewState, stationDotsOnly: profile.stationDotsOnly)
            }
        )
        scheduler.phoneOverview = profile.phoneStationLabels
        scheduler.byteBudget = tileCacheBudgets.buildBytes   // injected build cap (F1); the scheduler's eviction is unchanged
        labelLayout.displayState = { [unowned self] in stagedStates[$0] ?? .hidden }   // K-2, states at the pass start
    }

    /// The merged view of the drawn tiles of the frame's level (TILE-DESIGN §4.4): `frame.layout`, `frame.markers` and
    /// `frame.tiles[k].mesh.rowOf` index into it. nil when the frame has no level or no view of it has landed.
    public func level(for frame: StyleFrame) -> Level? {
        guard let z = frame.tileZoom, let l = scheduler.lastView?.level, l.graph.tileZoom == z else { return nil }
        return l
    }

    /// The graph of the current view (inspector): the drawn tiles of the current level, records included.
    public var viewGraph: RailGraph? { scheduler.lastView?.level?.graph }
    /// Monotone identity of the current merged `TileView` (0 when none has landed); O(1) cache key for consumers.
    public var currentViewId: Int { scheduler.lastView?.id ?? 0 }
    /// Monotone identity of the underlying tile/layout merge — invariant across 0.01-zoom marker-only refreshes.
    public var currentMergeId: Int { scheduler.lastView?.mergeId ?? 0 }
    /// Shared displaced centerline cache of the current `TileView` when it matches `frame.tileZoom`.
    public func ribbonCache(for frame: StyleFrame) -> RibbonCenterlines.Cache? {
        guard let z = frame.tileZoom, let v = scheduler.lastView, v.level?.graph.tileZoom == z else { return nil }
        return v.ribbonCache
    }
    /// Bytes of the stored tile builds (LD-7 byte bound, TILE-DESIGN §3).
    public var storedBuildBytes: Int { scheduler.storeBytes }

    /// Bumps revision.
    public func update(_ mutate: (inout RenderSettings, inout DebugSettings) -> Void) {
        var s = settings, d = debug
        mutate(&s, &d)
        settings = s; debug = d
        revision += 1
        animator.animated = d.animateLabels                                       // K-6
    }

    /// Call when reattaching a cached coordinator to an empty host.
    public func invalidatePublishedFrame() {
        scheduler.invalidatePublishedFrame()
    }

    /// Once per tick; `now` in s. nil = unchanged since the last call.
    public func frame(camera: CameraState, now: Double) -> StyleFrame? {
        scheduler.pass(camera: camera, now: now, forceHeavy: false, idlePrefetch: debug.idlePrefetch, compose: true,
                       request: restyleRequest).map(publishDots)
    }

    /// Settled frame: the same path with LD-1 forced heavy, waiting for every build. Automation and tests.
    public func styleFrame(for camera: CameraState) -> StyleFrame {
        publishDots(scheduler.settle(camera: camera, idlePrefetch: debug.idlePrefetch, request: restyleRequest))
    }

    private var dotSnapshot: (view: Int, markers: [StationMarker], keys: Set<String>)?

    /// Publish geometry and its window events together. A transient missing home tile
    /// cannot hide a station, and a late caption pass cannot reset its opacity.
    private func publishDots(_ frame: StyleFrame) -> StyleFrame {
        guard profile.stationDotsOnly else { return frame }
        guard scheduler.hasCompleteMarkerView else {
            var pending = frame
            pending.heldDots = dotSnapshot?.markers ?? []
            return pending
        }
        guard dotSnapshot?.view != currentViewId else { return frame }
        var keys = Set<String>()
        var events: [(key: String, trigger: LabelTrigger)] = []
        for marker in frame.markers where marker.icon != .none {
            keys.insert(marker.key)
            events.append((marker.key, marker.zone == .inside ? .placed : .zoomBand))
        }
        for key in dotSnapshot?.keys ?? [] where !keys.contains(key) {
            events.append((key, .zoomOutside))
        }
        animator.apply(events, zoom: frame.zoom.z)
        dotSnapshot = (currentViewId, frame.markers, keys)
        return frame
    }

    /// Nothing queued or running.
    public var isIdle: Bool { scheduler.isIdle }
    /// Whether every tile in the current viewport selection is loaded and joined into the active view.
    public var hasCompleteView: Bool { scheduler.hasCompleteMarkerView }
    public var stats: LoadStats {
        var s = scheduler.stats
        s.labelPasses = labelPasses; s.labelMs = labelMs
        return s
    }
    private var labelPasses = 0, labelMs = 0.0             // home thread

    // MARK: W-6 epoch (main thread)

    private func sheet(retina: Bool) -> RailStyleSheet {
        sheetLock.lock()
        if retina, let s = retinaSheet { sheetLock.unlock(); return s }
        if !retina, let s = oneXSheet { sheetLock.unlock(); return s }
        sheetLock.unlock()
        let loaded = retina ? retinaLoader() : oneXLoader()
        sheetLock.lock()
        if retina {
            if retinaSheet == nil { retinaSheet = loaded }
            let out = retinaSheet!
            sheetLock.unlock()
            return out
        } else {
            if oneXSheet == nil { oneXSheet = loaded }
            let out = oneXSheet!
            sheetLock.unlock()
            return out
        }
    }

    /// RG-1: `present(l) = (gateZoom ≥ l.minZoom ∨ selected(l)) ∧ match ≠ nil ∧ visible`.
    /// S2: contentScale crossing 1.9 swaps the sheet and bumps revision (VectorKit resets StyleLogic and reloads).
    private func restyleRequest(camera: CameraState, gateZoom: Double, tileZoom: Int?) -> RestyleRequest {
        let r = RailStyleResources.isRetina(contentScale: camera.contentScale)
        if r != retina { retina = r; revision += 1 }
        let activeSheet = sheet(retina: retina)
        let floor = StyleZoom(camera: camera).floor
        if styleCache?.revision != revision || styleCache?.floor != floor {
            styleCache = (revision, floor, Self.drawable(lines: lines, settings: settings, debug: debug,
                                                         floor: floor, sheet: activeSheet))
            visibilityCache = nil
        }
        let present: [Bool]
        if let cached = visibilityCache, cached.range.contains(gateZoom) {
            present = cached.present
        } else {
            let selected = Self.selectedLine(settings, lines: lines)
            var mask = styleCache!.drawable
            var lower = -Double.infinity, upper = Double.infinity
            for l in lines.indices where mask[l] && l != selected {
                let threshold = Double(lines[l].minZoom)
                if gateZoom >= threshold {
                    lower = max(lower, threshold)
                } else {
                    mask[l] = false
                    upper = min(upper, threshold)
                }
            }
            visibilityCache = (lower..<upper, mask)
            present = mask
        }
        return RestyleRequest(epoch: RestyleEpoch(revision: revision, floor: floor, contentScale: camera.contentScale,
                                                  present: present, tileZoom: tileZoom),
                              settings: settings, debug: debug, sheet: activeSheet)
    }

    // MARK: Labels (K-2 … K-7; staging off the main thread, PERF-020)

    /// Serial label staging queue (PERF-020: `LabelManager::layout` hands staging to a background queue and
    /// `CompositeLabeler::synchWithHomeQueue` reconciles on the home queue). `labelLayout`, `labelLines` and the
    /// measurer are used on this queue only; the animator only on the calling (home) thread.
    private let labelQueue = DispatchQueue(label: "RailCore.labels", qos: .userInitiated)
    /// Display states as of the pass's start (read by the layout for the two display-dependent rules).
    private var stagedStates: [String: DisplayState] = [:]

    // Layout advances its previous-key sets on the worker even for discarded passes.
    // Reconcile any missed removals against the next accepted pass on the home thread.
    private var skippedLabelKeys = Set<String>()
    private func applyLabels(_ result: LabelLayoutResult, zoom: Double) {
        if !skippedLabelKeys.isEmpty {
            for event in result.events { skippedLabelKeys.remove(event.key) }
            animator.apply(skippedLabelKeys.map { ($0, .zoomOutside) }, zoom: zoom)
            skippedLabelKeys.removeAll()
        }
        animator.apply(result.events, zoom: zoom)
    }

    /// Labels on the frame's level, from its layout and markers; events are forwarded to the animator unchanged (K-5).
    /// Synchronous (automation and tests): the pass runs on the label queue while the caller waits.
    public func labels(frame: StyleFrame, camera: CameraState, measurer: TextMeasurer) -> LabelLayoutResult {
        let pass = labelPass(frame: frame, camera: camera, measurer: measurer)
        let (result, ms) = labelQueue.sync(execute: pass)
        labelPasses += 1; labelMs += ms
        applyLabels(result, zoom: camera.styleZoom)
        return result
    }

    /// The same pass staged on the label queue; on the calling (main) queue the events are applied to the animator and
    /// `completion` receives nil if the view or settings changed before the pass landed.
    public func labels(frame: StyleFrame, camera: CameraState, measurer: TextMeasurer,
                       completion: @escaping (LabelLayoutResult?) -> Void) {
        let view = currentViewId
        let pass = labelPass(frame: frame, camera: camera, measurer: measurer)
        labelQueue.async {
            let (result, ms) = pass()
            DispatchQueue.main.async { [self] in
                labelPasses += 1; labelMs += ms
                // Release the host's in-flight slot even when a newer view won the race.
                guard view == currentViewId, frame.revision == revision, !frame.holdingDots else {
                    skippedLabelKeys.formUnion(result.events.map(\.key))
                    completion(nil)
                    return
                }
                applyLabels(result, zoom: camera.styleZoom)
                completion(result)
            }
        }
    }

    /// Captures every input on the calling thread; the returned closure runs on the label queue.
    private func labelPass(frame: StyleFrame, camera: CameraState, measurer: TextMeasurer)
        -> () -> (LabelLayoutResult, Double) {
        let states = animator.states()
        let level = level(for: frame), last = emptyGraph, viewId = scheduler.lastView?.id ?? 0
        let settings = settings, debug = debug, activeSheet = sheet(retina: retina), profile = profile
        return { [self] in
            let t0 = DispatchTime.now().uptimeNanoseconds
            let r = layoutPass(frame: frame, camera: camera, measurer: measurer, states: states, level: level, last: last,
                               viewId: viewId, settings: settings, debug: debug, sheet: activeSheet, profile: profile)
            return (r, Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
        }
    }

    private func layoutPass(frame: StyleFrame, camera: CameraState, measurer: TextMeasurer, states: [String: DisplayState],
                            level: Level?, last: RailGraph, viewId: Int, settings: RenderSettings, debug: DebugSettings,
                            sheet: RailStyleSheet, profile: HostLabelProfile) -> LabelLayoutResult {
        stagedStates = states
        guard let level else {
            // No level: an empty pass, so every label shown before leaves through its own event.
            return labelLayout.layout(camera: camera, zoom: frame.zoom, lines: [], markers: [], graph: last,
                                      labelStyle: { _ in nil },
                                      textStyles: .none, tileLanguage: settings.language.tileLanguage, profile: profile,
                                      measurer: measurer, mergedLineNames: settings.mergedLineNames)
        }
        let key = LabelLinesKey(tileZoom: level.graph.tileZoom, revision: frame.revision, camera: frame.camera,
                                state: frame.state, view: viewId)
        if labelLines?.key != key { labelLines = (key, LabelLines.build(graph: level.graph, layout: frame.layout)) }
        let packLines = lines
        var labelStyleCache: [LineIndex: LineLabelStyle?] = [:]
        labelStyleCache.reserveCapacity(packLines.count)
        return labelLayout.layout(camera: camera, zoom: frame.zoom, lines: labelLines!.lines, markers: frame.markers,
                                  graph: level.graph,
                                  labelStyle: { idx in
                                      if let cached = labelStyleCache[idx] { return cached }
                                      let resolved = Self.labelStyle(idx, lines: packLines, settings: settings, debug: debug, sheet: sheet)
                                      labelStyleCache[idx] = resolved
                                      return resolved
                                  },
                                  textStyles: Self.textStyles(lines: packLines, graph: level.graph, settings: settings,
                                                              debug: debug, sheet: sheet, styleZoom: camera.styleZoom),
                                  tileLanguage: settings.language.tileLanguage, profile: profile, measurer: measurer,
                                  mergedLineNames: settings.mergedLineNames)
    }

    /// `zoom` = camera.styleZoom (K-6). True while anything animates.
    public func tick(dt: Double, zoom: Double) -> Bool { animator.tick(dt: dt, zoom: zoom) }
    public func alpha(_ key: String) -> Float { animator.alpha(key) }

    // MARK: Hit test (SELECT-001, K-7)

    /// viewPoint and tolerance in pt. Candidates: marker discs of `radiusPx`, ribbons within `hw + tolerance` of the
    /// vertex-stage centre line, on the tiles of `frame.tileZoom` only; sorted by (distance, kind, id).
    public func hitTest(viewPoint: Vec2, camera: CameraState, frame: StyleFrame, tolerancePt: Double = 6) -> Hit? {
        guard let level = level(for: frame), let z = frame.tileZoom else { return nil }
        let graph = level.graph
        var hits: [(d: Double, kind: Int, id: String, hit: Hit)] = []
        for m in frame.markers {
            let c = camera.view(LabelLayout.iconCentre(m, camera: camera))
            let d = simd_length(c - viewPoint)
            if d <= Double(m.radiusPx) / camera.contentScale {
                let id = graph.stations[m.station].id
                hits.append((d, 0, id, .station(id)))
            }
        }
        let p = camera.map(viewPoint)
        for (key, v) in scheduler.lastView?.frames ?? [:] where Int(key.z) == z && frame.tiles[key] != nil {
            let tf = v.frame
            let tpp = camera.tilePerPoint(zoom: Int(key.z))
            var segOfRow: [Int: SegmentKey] = [:]
            for (seg, row) in tf.mesh.rowOf { segOfRow[row] = seg }
            let rowCount = Float(tf.mesh.rowOf.count)
            var run: (row: Int, points: [Vec2])?
            func close() {
                guard let r = run, let seg = segOfRow[r.row] else { return }
                let hw = Double(tf.fill.decoded(row: r.row).halfWidth)
                var best = Double.infinity
                if r.points.count == 1 { best = simd_length(r.points[0] - p) }
                for i in 1..<max(r.points.count, 1) { best = min(best, Polyline.segmentDistance(from: p, r.points[i - 1], r.points[i])) }
                let dPt = best / camera.mapPointsPerPoint
                if dPt <= hw + tolerancePt {
                    let link = level.tiles.pieces[seg.piece].link
                    let lay = frame.layout.links[link]
                    let drawn = lay.merge[seg.line]?.representative ?? seg.line
                    let id = graph.lines[drawn].id
                    hits.append((dPt, 1, id, .line(id)))
                }
            }
            for v in tf.mesh.vertices {
                let row = Int((v.styleCoord.y * rowCount - 0.5).rounded())
                let c = RibbonVertexStage.centre(v, tile: key, texture: tf.fill, tilePerPoint: tpp)
                if run?.row == row { if run!.points.last != c { run!.points.append(c) } }
                else { close(); run = (row, [c]) }
            }
            close()
        }
        return hits.min { ($0.d, $0.kind, $0.id) < ($1.d, $1.kind, $1.id) }?.hit
    }

    // MARK: - Queries (CONTRACT §2.10, A1 A-1)

    private static func selectedLine(_ s: RenderSettings, lines: [GraphLine]) -> LineIndex? {
        s.selectedLine.flatMap { id in lines.firstIndex { $0.id == id } }
    }

    private static func state(_ s: RenderSettings) -> ApplicationState {
        s.selectedLine == nil ? .browse : .featureSelection
    }

    private static func query(_ l: LineIndex, lines: [GraphLine], settings: RenderSettings, debug: DebugSettings,
                              mergeType: UInt8) -> LineStyleQuery {
        let line = lines[l], st = state(settings)
        return LineStyleQuery(routeType: debug.routeTypeOverride[line.id] ?? line.routeType, period: settings.period,
                              state: st, selected: st == .browse ? nil : line.id == settings.selectedLine,
                              attr10: line.attr10, attr57: line.attr57, mergeType: mergeType,
                              increaseContrast: settings.increaseContrast)
    }

    /// Per line: `match ≠ nil ∧ style.visible` at `floor` (the style half of RG-1).
    private static func drawable(lines: [GraphLine], settings: RenderSettings, debug: DebugSettings, floor: Int,
                                 sheet: RailStyleSheet) -> [Bool] {
        let table = sheet.lineStyles
        return lines.indices.map { l in
            let q = query(l, lines: lines, settings: settings, debug: debug, mergeType: 0)
            return table.match(q) != nil && table.resolve(q, zoom: floor, feature: lines[l].rgba).visible
        }
    }

    private static func labelStyle(_ l: LineIndex, lines: [GraphLine], settings: RenderSettings, debug: DebugSettings,
                                   sheet: RailStyleSheet) -> LineLabelStyle? {
        sheet.lineStyles.labelStyle(query(l, lines: lines, settings: settings, debug: debug, mergeType: 0))
    }

    /// Text styles (TXT2, R-40) at the label style zoom = camera.styleZoom (R-36), each looked up by its exact attribute
    /// set: a station name by its record's node attributes; a line name by the line's attributes (attr 37 with the
    /// debug route-type override) plus the class's per-link attributes. The state is the station's / line's own
    /// selection in Feature Selection. Logos (R-39b) by the line's family at the same zoom and state.
    private static func textStyles(lines: [GraphLine], graph: RailGraph, settings: RenderSettings, debug: DebugSettings,
                                   sheet: RailStyleSheet, styleZoom: Double) -> LabelTextStyles {
        let table = sheet.textStyles, period = settings.period, st = state(settings)
        let selected = selectedLine(settings, lines: lines)
        let ic = settings.increaseContrast, factor = settings.labelScaleFactor
        var styles = LabelTextStyles(
            station: { m in
                let r = graph.stations[m.station]
                let s = TextStyleState(st, selected: selected.map { r.lines.contains($0) } ?? false)
                return table.element(kind: .stationName, attributes: r.attributes).flatMap {
                    table.resolve($0, period: period, state: s, styleZoom: styleZoom, increaseContrast: ic,
                                  scaleFactor: factor, lineColor: nil)
                }
            },
            line: { l, link in
                let q = query(l, lines: lines, settings: settings, debug: debug, mergeType: 0)
                let s = TextStyleState(st, selected: q.selected ?? false)
                var a = lines[l].attributes.merging(link) { _, new in new }
                if let o = debug.routeTypeOverride[lines[l].id] { a[37] = o }
                return table.element(kind: .lineName, attributes: a).flatMap {
                    table.resolve($0, period: period, state: s, styleZoom: styleZoom, increaseContrast: ic,
                                  scaleFactor: factor, lineColor: ColorSpace.linearBytes(lines[l].rgba))   // F4
                }
            },
            logo: { l in
                let q = query(l, lines: lines, settings: settings, debug: debug, mergeType: 0)
                return table.logo(family: LogoFamily(routeType: q.routeType, attr57: q.attr57),
                                  operator49: lines[l].attributes[49],
                                  state: TextStyleState(st, selected: q.selected ?? false), styleZoom: styleZoom,
                                  lineColor: lines[l].rgba)
            },
            breakSets: table.breakSets)
        styles.period = period
        return styles
    }

    // MARK: - Builders (WHAT: restyle, tile, view; A3 §10)

    /// Restyle (layout queue): styles at the floor and the present set; the layout is per tile (TILE-DESIGN §4.2).
    private static func buildRestyle(id: Int, request: RestyleRequest, camera: CameraState, lines: [GraphLine]) -> Restyle {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let e = request.epoch, settings = request.settings, debug = request.debug
        let st = state(settings), selected = selectedLine(settings, lines: lines), styleTable = request.sheet.lineStyles
        let styles: [[ResolvedLineStyle]] = (0...3).map { mt in
            lines.indices.map { l in
                styleTable.resolve(query(l, lines: lines, settings: settings, debug: debug, mergeType: UInt8(mt)),
                                   zoom: e.floor, feature: lines[l].rgba)
            }
        }
        let lineStyles = lines.indices.map { e.present[$0] ? styles[0][$0] : nil }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
        return Restyle(id: id, epoch: e, settings: settings, debug: debug, sheet: request.sheet,
                       camera: camera, state: st, selectedLine: selected, styles: styles, lineStyles: lineStyles,
                       milliseconds: ms)
    }

    /// The tile's layout under a restyle (TILE-DESIGN §4.2): `JunctionLayout.compute` on the slice. Its own pieces get
    /// exactly the whole-level values (stored lane order D-6, junction context packed with the tile; TilePackTests T5).
    private static func tileLayout(_ r: Restyle, slice: PackTile, pack: TilePack) -> LayoutResult {
        let lines = pack.lines
        let japan = pack.datumRegion == "jp"
        let e = r.epoch, styles = r.styles, selected = r.selectedLine
        return JunctionLayout.compute(
            graph: slice.graph, tiles: slice.network,
            present: { e.present[$0] },
            style: { styles[Int($1)][$0] },
            mergeInputs: { l in
                let s = styles[0][l]
                return MergeLineInputs(system: lines[l].system, rgba: MergeGrouping.colorKey(lines[l].rgba),
                                       group53: lines[l].group53, selected: l == selected,
                                       visible: e.present[l] && s.mergeVisible, sameSysColor: s.sameSysColor,
                                       sysThresh: s.sysThresh, group: s.group, groupThresh: s.groupThresh,
                                       // Japan encodes every Shinkansen, including the mini lines, as type 101.
                                       isShinkansen: japan && lines[l].routeType == 101)
            },
            disable: MergeDisableMask(rawValue: r.debug.mergeDisableMask),
            collapseScale: r.camera.collapseScale(zoom: Int(slice.key.z)),                    // CS-1
            smoothJoins: r.settings.smoothCorridorJoins                                      // MOD-3 (not Apple)
                ? SmoothJoins(tilePerPoint: r.camera.tilePerPoint(zoom: Int(slice.key.z))) : nil,
            pieceOrdinal: slice.pieceOrdinal)
    }

    /// Tile (tile queue): mesh, fill / casing textures, patterns, draw items.
    private static func buildTile(_ r: Restyle, key: TileKey, stored: TileMesh?, store: PackTileStore) -> BuiltTile {
        // A corrupt blob is drawn as an empty tile (the pack was validated by its tests; nothing to recover here).
        let slice = (try? store.tile(key)) ?? nil
        guard let slice, !slice.ownPieces.isEmpty else {
            let emptyLayout = slice.map { tileLayout(r, slice: $0, pack: store.pack) } ?? .empty
            let stTopo = slice.flatMap {
                $0.homeStations.isEmpty ? nil : StationLayout.prepareTopology(graph: $0.graph, tiles: $0.network, layout: emptyLayout)
            }
            let mesh = TileMesh(tile: key, meshKey: 0, vertices: [], indices: [], sections: [], batches: [], rowOf: [:])
            return BuiltTile(frame: TileFrame(mesh: mesh, fill: .build([]), casing: .build([]), patterns: [:]), items: [],
                             empty: true, slice: slice, layout: emptyLayout, stationTopology: stTopo)
        }
        let layout = Self.tileLayout(r, slice: slice, pack: store.pack)
        let stTopo = slice.homeStations.isEmpty
            ? nil
            : StationLayout.prepareTopology(graph: slice.graph, tiles: slice.network, layout: layout)
        let styles = r.styles[0]
        let sortKey: (LineIndex) -> UInt32 = { styles[$0].sortKey }
        let layer: (LineIndex) -> UInt8 = { styles[$0].batchLayer }
        let patterned: (LineIndex) -> Bool = { !styles[$0].dash.isEmpty }
        let mesh = RibbonMesh.buildOrReuse(stored: stored, tile: key, tiles: slice.network, layout: layout,
                                           graph: slice.graph, sortKey: sortKey, layer: layer, patterned: patterned)
        // Rows: one per drawn segment; the slot's style (representative, its mergeType) sizes and colours the pixel.
        var rows = [SegmentKey?](repeating: nil, count: mesh.rowOf.count)
        for (seg, row) in mesh.rowOf { rows[row] = seg }
        var fill: [StylePixel] = [], casing: [StylePixel] = []
        for seg in rows {
            guard let seg, let o = layout.offsets[seg] else { continue }
            let lay = layout.links[slice.network.pieces[seg.piece].link]
            let st = lay.slotStyles[lay.slotIndex[seg.line]!]
            fill.append(StylePixel(halfWidth: st.fill * 0.5, start: o.start, end: o.end, middle: o.middle, color: st.fillColor))
            casing.append(StylePixel(halfWidth: st.outer * 0.5, start: o.start, end: o.end, middle: o.middle,
                                     color: st.casingColor))
        }
        // A-5: solid batch → |1 and |2 always; patterned batch → one |3 item with a uniform.
        var patterns: [Int: PatternStyle] = [:]
        var items: [DrawItem] = []
        for (b, batch) in mesh.batches.enumerated() {
            let base = UInt64(batch.sortKey) << 2
            if batch.patterned, let l = batch.line {
                let s = styles[l]
                patterns[b] = PatternStyle(color: s.accentColor, halfWidth: s.patternWidth / 2, dash: s.dash)
                items.append(DrawItem(drawKey: base | UInt64(RenderPass.patterned.rawValue), pass: .patterned, tile: key, batch: b))
            } else {
                items.append(DrawItem(drawKey: base | UInt64(RenderPass.casing.rawValue), pass: .casing, tile: key, batch: b))
                items.append(DrawItem(drawKey: base | UInt64(RenderPass.fill.rawValue), pass: .fill, tile: key, batch: b))
            }
        }
        return BuiltTile(frame: TileFrame(mesh: mesh, fill: .build(fill), casing: .build(casing), patterns: patterns),
                         items: items, empty: false, slice: slice, layout: layout, stationTopology: stTopo)
    }

    /// View (layout queue): markers per tile, home records only; then the merged view (TILE-DESIGN §4.3–4.4).
    private static func buildView(_ r: Restyle, styleZoom: Double, tiles: [ViewInput], id: Int,
                                  lines: [GraphLine], state viewState: ViewState, stationDotsOnly: Bool) -> TileView {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let zoom = StyleZoom(styleZoom: styleZoom)
        let appState = r.state, period = r.settings.period, selected = r.selectedLine
        let styles = r.styles[0], lineStyles = r.lineStyles
        let inputs = tiles.sorted { $0.key < $1.key }
        let signature = TileView.signature(inputs.map { ($0.key, $0.restyleId) })
        func done(_ mergeId: Int, _ level: RenderCoordinator.Level?, _ layout: LayoutResult, _ markers: [StationMarker],
                  _ ribbonCache: RibbonCenterlines.Cache?,
                  _ frames: [TileKey: (restyleId: Int, frame: TileFrame)]) -> TileView {
            TileView(id: id, mergeId: mergeId, restyleId: r.id, zoom: zoom, level: level, layout: layout, markers: markers,
                     ribbonCache: ribbonCache, frames: frames, signature: signature,
                     milliseconds: Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
        }
        guard let z = inputs.first.map({ Int($0.key.z) }) else { return done(0, nil, .empty, [], nil, [:]) }
        let mergeId: Int
        let merged: TileViewMerge.Result
        let ribbonCache: RibbonCenterlines.Cache
        if let m = viewState.lastMerge, m.signature == signature {
            mergeId = m.mergeId
            merged = m.result
            ribbonCache = m.ribbonCache
        } else {
            guard let m = try? TileViewMerge.merge(inputs, lines: lines, tileZoom: z) else { return done(0, nil, .empty, [], nil, [:]) }
            mergeId = viewState.nextMergeId
            viewState.nextMergeId += 1
            merged = m
            ribbonCache = RibbonCenterlines.Cache(level: m.level, layout: m.layout)
            viewState.lastMerge = (mergeId, signature, m, ribbonCache)
        }
        var markers: [StationMarker] = []
        var marked = Set<String>()
        for (n, t) in inputs.enumerated() where !t.slice.homeStations.isEmpty {
            let records = t.slice.graph.stations
            var stationInputs = StationLayout.Inputs(
                zL: Float(zoom.z), styleFloor: zoom.floor, contentScale: r.camera.contentScale,
                iconQuery: { s in
                    StationIconQuery(attributes: records[s].attributes, period: period, state: appState,
                                     selected: appState == .browse ? nil : selected.map { records[s].lines.contains($0) } ?? false)
                },
                lineColor: { (lineStyles[$0] ?? styles[$0]).fillColor },
                isSelected: { $0 == selected }, separateStations: r.settings.separateStations)
            stationInputs.stationDotsOnly = stationDotsOnly
            for var m in viewState.stationLayout.layout(graph: t.slice.graph, tiles: t.slice.network, layout: t.layout,
                                                        iconStyles: r.sheet.iconStyles, inputs: stationInputs,
                                                        only: Set(t.slice.homeStations), prepared: t.stationTopology) {
                marked.insert(records[m.station].id)
                m.station = merged.stationOf[n][m.station]
                markers.append(m)
            }
        }
        viewState.stationLayout.retainModes(marked)
        // Level record order, as the whole-level pass emitted them.
        markers.sort { $0.station < $1.station }
        return done(mergeId, merged.level, merged.layout, markers, ribbonCache, merged.frames)
    }
}
