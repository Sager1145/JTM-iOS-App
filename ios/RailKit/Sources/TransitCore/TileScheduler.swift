import Foundation
import simd

// TileScheduler.swift (U11, CONTRACT-AMENDMENT-3 §3, §4, §10; D-28). Internal. The scheduler decides WHEN work runs:
// heavy-frame gate (LD-1), selection and stamps (LD-2), auto-cancel (LD-3), idle prefetch (LD-5), stand-ins (LD-6),
// the tile store (LD-7), the restyle / marker gates (W-6, W-8) and the three queues (W-5). `RenderCoordinator` supplies
// WHAT through direct `@Sendable` builder closures (`restyle`, `tile`, `view`), which read immutable `Restyle` / `Level` values only.

// MARK: - LD-1 heavy-frame gate

/// `VectorLayerRequester` heavy-frame test (A3 LD-1). The reference (centre, zoom) moves only on heavy frames.
struct HeavyFrameGate {
    /// `0x3a83126f@0x1cb85999c` (Float 0.001), compared `fabd; b.ge` (EXACT).
    static let zoomThreshold = Float(0.001)
    /// `0x3fc999999a000000` = Double(Float(0.2)), `b.lt skip@0x1cb859bb4` (EXACT).
    static let tilesCrossedThreshold = Double(Float(0.2))

    private(set) var reference: (center: Vec2, zoom: Float)?
    private var viewportPt: Vec2?
    private var contentScale: Double?

    /// The VLR zoom is `camera.styleZoom` (I-29).
    mutating func check(_ camera: CameraState, force: Bool = false) -> Bool {
        let zoom = camera.styleZoom
        var heavy = force || zoom < 2                                               // (d) `@0x1cb859950`
            || camera.viewportPt != viewportPt || camera.contentScale != contentScale   // (e) H-22
        if !heavy {
            if let r = reference {
                if abs(Float(zoom) - r.zoom) >= Self.zoomThreshold { heavy = true }      // (b)
                else {                                                                   // (c)
                    var dx = (camera.center.x - r.center.x) / Geo.worldMapPoints
                    dx -= dx.rounded()                                                   // wrap into [−0.5, 0.5]
                    let dy = (camera.center.y - r.center.y) / Geo.worldMapPoints
                    if (dx * dx + dy * dy).squareRoot() * pow(2.0, zoom) >= Self.tilesCrossedThreshold { heavy = true }
                }
            } else {
                heavy = true                                                             // (a)
            }
        }
        if heavy {
            reference = (camera.center, Float(zoom))                                     // `@0x1cb859bc8`
            viewportPt = camera.viewportPt; contentScale = camera.contentScale
        }
        return heavy
    }
}

// MARK: - Work values

/// W-6 restyle epoch: `(revision, min(⌊styleZoom⌋, 23), contentScale, present set P, selection.tileZoom)`.
struct RestyleEpoch: Equatable, Sendable {
    var revision: Int
    var floor: Int                      // z
    var contentScale: Double            // px / pt
    var present: [Bool]                 // per line, RG-1
    var tileZoom: Int?                  // z
}

/// Everything a restyle reads, snapshotted on main.
struct RestyleRequest: Sendable {
    var epoch: RestyleEpoch
    var settings: RenderSettings
    var debug: DebugSettings
    var sheet: RailStyleSheet           // S2: the sheet of epoch.contentScale (a swap also bumps epoch.revision)
}

/// One landed restyle (immutable; read by tile and view builders on other threads). Styles only: the layout is per
/// tile (TILE-DESIGN §4.2), built with the tile.
final class Restyle: @unchecked Sendable {
    let id: Int
    let epoch: RestyleEpoch
    let settings: RenderSettings
    let debug: DebugSettings
    let sheet: RailStyleSheet           // S2: the request's sheet (markers read its icon styles)
    let camera: CameraState             // camera of the moment the restyle was enqueued (collapse, CS-1)
    let state: ApplicationState
    let selectedLine: LineIndex?
    let styles: [[ResolvedLineStyle]]   // [mergeType][line], every line, at epoch.floor
    let lineStyles: [ResolvedLineStyle?] // mergeType 0, nil = not present
    let milliseconds: Double
    init(id: Int, epoch: RestyleEpoch, settings: RenderSettings, debug: DebugSettings, sheet: RailStyleSheet,
         camera: CameraState, state: ApplicationState, selectedLine: LineIndex?,
         styles: [[ResolvedLineStyle]], lineStyles: [ResolvedLineStyle?], milliseconds: Double) {
        self.id = id; self.epoch = epoch; self.settings = settings; self.debug = debug; self.sheet = sheet
        self.camera = camera; self.state = state; self.selectedLine = selectedLine; self.styles = styles
        self.lineStyles = lineStyles; self.milliseconds = milliseconds
    }
}

/// Result of one tile build: the decoded slice, its layout under the restyle, the frame and draw items.
struct BuiltTile: @unchecked Sendable {
    var frame: TileFrame
    var items: [DrawItem]
    var empty: Bool                     // no own piece in this tile: stored, never put in `frame.tiles`
    var slice: PackTile?                // nil = the pack has no data there
    var layout: LayoutResult
    var stationTopology: StationLayout.PreparedTopology? = nil
    /// Estimated resident bytes of this build (mesh, textures, layout); the slice is counted by the decoded cache.
    var bytes: Int {
        let m = frame.mesh
        return m.vertices.count * MemoryLayout<RibbonVertex>.stride + m.indices.count * 2 + m.rowOf.count * 48
            + (frame.fill.bytes.count + frame.casing.bytes.count) + layout.offsets.count * 80 + layout.endNormals.count * 64
            + layout.links.count * 256 + 512
    }
}

// MARK: - Scheduler

final class TileScheduler: @unchecked Sendable {
    typealias RestyleBuilder = @Sendable (Int, RestyleRequest, CameraState) -> Restyle
    typealias TileBuilder = @Sendable (Restyle, TileKey, TileMesh?) -> BuiltTile
    typealias ViewBuilder = @Sendable (Restyle, Double, [ViewInput], Int) -> TileView
    /// Tile decode/layout concurrency: scales across multi-core Apple Silicon (4–8 workers)
    /// so viewport tile bursts complete in 1–2 parallel waves instead of serializing at 3.
    static var tileQueueWidth: Int {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        return cores > 1 ? min(max(cores - 2, 4), 8) : 2
    }
    /// LD-7 store capacity (H-20).
    static let defaultCapacity = 512
    /// LD-5: delay 1000 ms (`mov w9,#0x3e8@0x1cbc471b0`), P = 3 screens (`tilePrefetchNumberOfScreens@0x1cad88418`).
    static let prefetchDelay = 1.0
    static let prefetchScreens = 3
    /// W-8 / H-12 marker refresh cadence and RG-1 gate refresh (`0x3c23d70a@0x1cbb175bc`).
    static let markerStep = 0.01
    static let gateStep = 0.01

    enum JobKind: String { case restyle, markers, tile }
    /// Test hooks, called on the worker thread at the start of each job.
    struct Hooks {
        var onJob: ((JobKind, Bool) -> Void)?           // kind, Thread.isMainThread
        var beforeTile: ((TileKey) -> Void)?
    }

    let width: Int
    var capacity = TileScheduler.defaultCapacity
    /// LD-7 byte bound (TILE-DESIGN §3, host H-TILE-2): the stored builds (mesh, textures, layout; the slice is shared
    /// with the decoded-tile cache) stay under this as well as under `capacity`. Drawn and selected builds are kept.
    var byteBudget = TileCacheBudget.buildBytes
    private(set) var storeBytes = 0
    let offered: [Int]
    var phoneOverview = false
    private let buildRestyle: RestyleBuilder
    private let buildTile: TileBuilder
    private let buildView: ViewBuilder
    var hooks = Hooks()                                  // set before work starts (tests)
    var onWorkFinished: (@Sendable () -> Void)?          // main only

    // Main-thread state.
    private var gate = HeavyFrameGate()
    private(set) var gateZoom: Double?                   // RG-1
    private(set) var selection = TileSelection(selectionZoom: 0, requestedZoom: 1, tileZoom: nil, keys: [])
    private var stamps: [TileKey: Double] = [:]          // lastSelected (s)
    private(set) var current: Restyle?
    private var enqueuedEpoch: RestyleEpoch?
    private var nextRestyleId = 1
    private var markerZoomRequested: Double?
    private var cachedViewSignature: [Int]?
    private var markerDue = false
    private(set) var lastView: TileView?
    private var viewRequested: [Int]?                    // signature of the last enqueued view job
    private var nextViewId = 1
    private var lastViewEnqueue = -Double.infinity
    /// Live-frame spacing of view jobs (marker refresh + merge) [host H-TILE-4]: 33 ms ≈ 30 Hz.
    static let viewInterval = 0.033
    struct Stored { var built: BuiltTile; var bytes: Int; var restyleId: Int; var lastUsed: Int }
    private(set) var store: [TileKey: Stored] = [:]
    private struct InFlight { var job: Int; var restyleId: Int; var requestedAt: UInt64; var prefetch: Bool }
    private var inFlight: [TileKey: InFlight] = [:]
    private var useCounter = 0
    private var nextJob = 1
    private var lastCamera: CameraState?
    private var lastCameraChange = 0.0
    private var prefetchFired = false
    private var clock = 0.0                              // s, monotonic
    private var dirty = true
    private var drawn: Set<TileKey> = []
    private var lastSignature: [Int]?

    // The consumer may have discarded its frame while this pack was inactive.
    // Republish even when the camera and tile generation are unchanged.
    func invalidatePublishedFrame() {
        lastSignature = nil
    }
    private var counters = LoadStats()
    private var latencies: [Double] = []                 // ms, last 256

    // Lock-protected work state.
    private let lock = NSCondition()
    private struct TileJob { var id: Int; var key: TileKey; var restyle: Restyle; var stored: TileMesh?; var prefetch: Bool
                             var requestedAt: UInt64 }
    private enum LayoutJob { case restyle(Int, RestyleRequest, CameraState); case markers(Restyle, Double, [ViewInput], Int) }
    private enum Entry { case tile(TileJob, BuiltTile, Double); case restyle(Restyle); case view(TileView) }
    private var tilePending: [TileJob] = []
    private var tileRunning = 0
    private var layoutPending: [LayoutJob] = []
    private var layoutRunning = false
    private var inbox: [Entry] = []
    private var builtCount = 0
    private let tileQueue = DispatchQueue(label: "RailCore.tile", qos: .userInitiated, attributes: .concurrent)
    private let layoutQueue = DispatchQueue(label: "RailCore.layout", qos: .userInitiated)

    init(offered: [Int], width: Int = TileScheduler.tileQueueWidth,
         restyle: @escaping RestyleBuilder, tile: @escaping TileBuilder, view: @escaping ViewBuilder) {
        self.offered = offered
        self.width = width
        self.buildRestyle = restyle
        self.buildTile = tile
        self.buildView = view
    }

    /// Nothing queued or running and nothing waiting to be installed.
    var isIdle: Bool {
        lock.lock(); defer { lock.unlock() }
        return tilePending.isEmpty && tileRunning == 0 && layoutPending.isEmpty && !layoutRunning && inbox.isEmpty
    }

    var stats: LoadStats {
        var s = counters
        lock.lock(); s.built = builtCount; lock.unlock()
        let sorted = latencies.sorted()
        func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1)] }
        s.installMsP50 = pct(0.5); s.installMsP95 = pct(0.95)
        return s
    }

    // MARK: Pass (A3 §10 "Per call of frame(camera:now:)")

    /// One pass. `request` builds the W-6 epoch of this camera for a gate zoom and a tile zoom (main thread).
    func pass(camera: CameraState, now: Double?, forceHeavy: Bool, idlePrefetch: Bool, compose: Bool,
              request: (CameraState, Double, Int?) -> RestyleRequest) -> StyleFrame? {
        let live = now != nil
        let now = advanceClock(now)
        counters.frames += 1
        // 1. Install.
        let stale = drain()
        // 2. RG-1 gate refresh (|styleZoom − gateZoom| > 0.01).
        let sz = camera.styleZoom
        if gateZoom == nil || abs(sz - gateZoom!) > Self.gateStep { gateZoom = sz }
        // 3. LD-1; LD-2 / LD-3 on heavy frames. W-7 re-requests after a restyle or a stale result landed.
        let heavy = gate.check(camera, force: forceHeavy)
        if heavy {
            counters.heavyFrames += 1
            var sel = TileNetwork.selection(camera: camera, offered: offered)
            // World zoom on a phone can request a level below the pack.
            // Only a coarse overview is safe to load across a whole country.
            if phoneOverview, sel.tileZoom == nil, let first = offered.min(), first <= 3 {
                sel.tileZoom = first
                sel.keys = TileNetwork.keysMeeting(camera, zoom: first)
            }
            if sel.keys != selection.keys || sel.tileZoom != selection.tileZoom {
                dirty = true
                cachedViewSignature = nil
            }
            selection = sel
            useCounter += 1
            for k in sel.keys { stamps[k] = now; store[k]?.lastUsed = useCounter }
        }
        // Avoid building newly visible keys twice when the style floor changes at the same tile level.
        let req = request(camera, gateZoom!, selection.tileZoom)
        if (heavy || stale), current?.epoch == req.epoch { requestSelected(camera: camera) }
        if heavy {
            cancel(before: now)
            let selected = Set(selection.keys)
            stamps = stamps.filter { inFlight[$0.key] != nil || selected.contains($0.key) }
        }
        // 4. W-6 epoch check.
        if req.epoch != enqueuedEpoch {
            enqueuedEpoch = req.epoch
            let id = nextRestyleId; nextRestyleId += 1
            enqueueLayout(.restyle(id, req, camera), supersede: true)
        }
        // 5. W-8 marker refresh (skipped while a restyle is pending: its landing refreshes them), now also when the
        //    drawn tiles of the level changed (TILE-DESIGN §4.4).
        if let r = current, r.epoch == enqueuedEpoch {
            let sig = viewSignature()
            let due = markerDue || sig != viewRequested || markerZoomRequested.map({ abs(sz - $0) >= Self.markerStep }) ?? true
            // Moving live frames (heavy, LD-1): at most one view job per `viewInterval` (each install of a zoom burst
            // changed the drawn set and re-merged the view; TILE-REPORT). A still camera and `styleFrame` never wait.
            if due && (!live || !heavy || now - lastViewEnqueue >= Self.viewInterval) {
                lastViewEnqueue = now
                markerDue = false
                markerZoomRequested = sz
                viewRequested = sig
                let id = nextViewId; nextViewId += 1
                enqueueLayout(.markers(r, sz, viewInputs(), id), supersede: false)
            }
        }
        // 6. LD-5 idle prefetch.
        if camera != lastCamera { lastCamera = camera; lastCameraChange = now; prefetchFired = false }
        if idlePrefetch, !prefetchFired, now - lastCameraChange >= Self.prefetchDelay, nothingPending {
            prefetchFired = true
            prefetch(camera: camera, now: now)
        }
        // 7. Compose.
        guard compose, dirty || lastSignature == nil else { return nil }
        return composeFrame(force: false)
    }

    /// `styleFrame(for:)`: the same path with LD-1 forced heavy, repeated until every build has landed.
    func settle(camera: CameraState, idlePrefetch: Bool, request: (CameraState, Double, Int?) -> RestyleRequest) -> StyleFrame {
        var force = true
        var idleRounds = 0
        while true {
            _ = pass(camera: camera, now: nil, forceHeavy: force, idlePrefetch: idlePrefetch, compose: false, request: request)
            force = false
            if settled { break }
            lock.lock()
            while inbox.isEmpty && (tileRunning > 0 || !tilePending.isEmpty || layoutRunning || !layoutPending.isEmpty) { lock.wait() }
            let progress = !inbox.isEmpty
            lock.unlock()
            idleRounds = progress ? 0 : idleRounds + 1
            if idleRounds > 2 { break }
        }
        return composeFrame(force: true)!
    }

    private var settled: Bool {
        lock.lock(); let idle = tilePending.isEmpty && tileRunning == 0 && layoutPending.isEmpty && !layoutRunning
            && inbox.isEmpty; lock.unlock()
        return idle && inFlight.isEmpty && current != nil && current!.epoch == enqueuedEpoch && !markerDue
            && lastView?.signature == viewSignature()
    }

    // A view may land after more home tiles arrive, or while the ribbons still use
    // ancestor stand-ins. A complete empty selection is a real eviction of all dots.
    var hasCompleteMarkerView: Bool {
        guard let r = current, r.epoch == enqueuedEpoch, r.epoch.tileZoom == selection.tileZoom,
              let view = lastView, view.restyleId == r.id,
              selection.keys.allSatisfy({ store[$0] != nil }) else { return false }
        return view.signature == viewSignature()
    }

    // Selection changes and installs are the only mutations affecting this signature.
    // Eviction protects selected tiles. Avoid copying complete ViewInputs on every display tick.
    private func viewSignature() -> [Int] {
        if let cachedViewSignature { return cachedViewSignature }
        guard let z = current?.epoch.tileZoom, selection.tileZoom == z else { return [] }
        let result = TileView.signature(selection.keys.compactMap { k in
            guard let s = store[k], s.built.slice != nil else { return nil }
            return (k, s.restyleId)
        })
        cachedViewSignature = result
        return result
    }

    /// Stored builds of the selected keys at the current restyle's level that carry a slice (pieces or home records).
    private func viewInputs() -> [ViewInput] {
        guard let z = current?.epoch.tileZoom, selection.tileZoom == z else { return [] }
        return selection.keys.compactMap { k in
            guard let s = store[k], let slice = s.built.slice else { return nil }
            return ViewInput(key: k, restyleId: s.restyleId, slice: slice, layout: s.built.layout,
                             frame: s.built.frame, stationTopology: s.built.stationTopology)
        }
    }

    private var nothingPending: Bool {
        lock.lock(); let idle = layoutPending.isEmpty && !layoutRunning; lock.unlock()
        return idle && inFlight.isEmpty && current?.epoch == enqueuedEpoch
    }

    private func advanceClock(_ now: Double?) -> Double {
        clock = now.map { max($0, clock) } ?? clock + 0.001
        return clock
    }

    // MARK: Install

    /// Drains the inbox in arrival order. Returns true when the selected keys need re-requesting (W-7).
    private func drain() -> Bool {
        lock.lock(); let entries = inbox; inbox = []; lock.unlock()
        var stale = false
        let t = DispatchTime.now().uptimeNanoseconds
        for e in entries {
            dirty = true
            switch e {
            case .restyle(let r):
                cachedViewSignature = nil
                current = r
                counters.restyles += 1
                counters.restyleMs += r.milliseconds
                markerDue = true
                stale = true
            case .view(let v):
                if lastView.map({ $0.id < v.id }) ?? true { lastView = v }
                counters.markerRefreshes += 1
                counters.markersMs += v.milliseconds
            case .tile(let job, let built, let ms):
                counters.tileMs += ms
                if inFlight[job.key]?.job == job.id { inFlight[job.key] = nil }
                if let s = store[job.key], s.restyleId > job.restyle.id { continue }   // a newer build is stored
                useCounter += 1
                let newBytes = built.bytes
                if let old = store[job.key] { storeBytes -= old.bytes }
                cachedViewSignature = nil
                store[job.key] = Stored(built: built, bytes: newBytes, restyleId: job.restyle.id, lastUsed: useCounter)
                storeBytes += newBytes
                counters.installed += 1
                latencies.append(Double(t &- job.requestedAt) / 1e6)
                if latencies.count > 256 { latencies.removeFirst(latencies.count - 256) }
                if job.restyle.id != current?.id { stale = true }
            }
        }
        evict()
        return stale
    }

    /// LD-7: least-recently selected-or-drawn first; drawn and selected tiles are never evicted (J T6).
    private func evict() {
        guard store.count > capacity || storeBytes > byteBudget else { return }
        let keep = drawn.union(selection.keys)
        let victims = store.filter { !keep.contains($0.key) }.sorted { ($0.value.lastUsed, $0.key) < ($1.value.lastUsed, $1.key) }
        var released: [BuiltTile] = []
        for v in victims {
            guard store.count > capacity || storeBytes > byteBudget else { break }
            storeBytes -= v.value.bytes
            released.append(v.value.built)
            store[v.key] = nil
        }
        if !released.isEmpty {
            DispatchQueue.global(qos: .utility).async { _ = released }
        }
    }

    // MARK: Requests (LD-2, LD-3, LD-5)

    private func isCurrent(_ k: TileKey) -> Bool { store[k]?.restyleId == current?.id && current != nil }

    /// Requests every selected key that is neither current nor in flight, against the current restyle (only when the
    /// current restyle is of the selection's level; otherwise the level's restyle requests them when it lands).
    private func requestSelected(camera: CameraState) {
        guard let r = current, r.epoch.tileZoom != nil, r.epoch.tileZoom == selection.tileZoom else { return }
        let orderedKeys: [TileKey]
        if let z = selection.tileZoom, selection.keys.count > 1 {
            let n = Double(1 << z)
            let cx = camera.center.x / Geo.worldMapPoints * n
            let cy = camera.center.y / Geo.worldMapPoints * n
            orderedKeys = selection.keys.sorted { a, b in
                let dax = (Double(a.x) + 0.5) - cx, day = (Double(a.y) + 0.5) - cy
                let dbx = (Double(b.x) + 0.5) - cx, dby = (Double(b.y) + 0.5) - cy
                return dax * dax + day * day < dbx * dbx + dby * dby
            }
        } else {
            orderedKeys = selection.keys
        }
        let n = request(orderedKeys, restyle: r, prefetch: false)
        if n > 0 { counters.requestPasses += 1 }
    }

    private func request(_ keys: [TileKey], restyle r: Restyle, prefetch: Bool) -> Int {
        var jobs: [TileJob] = []
        let t = DispatchTime.now().uptimeNanoseconds
        for k in keys where inFlight[k] == nil && !isCurrent(k) {
            let id = nextJob; nextJob += 1
            inFlight[k] = InFlight(job: id, restyleId: r.id, requestedAt: t, prefetch: prefetch)
            jobs.append(TileJob(id: id, key: k, restyle: r, stored: store[k]?.built.frame.mesh, prefetch: prefetch, requestedAt: t))
        }
        guard !jobs.isEmpty else { return 0 }
        counters.requested += jobs.count
        lock.lock()
        if prefetch {
            tilePending += jobs                                                  // lowest priority
        } else {
            let i = tilePending.firstIndex { $0.prefetch } ?? tilePending.count
            tilePending.insert(contentsOf: jobs, at: i)
        }
        pumpTiles()
        lock.unlock()
        return jobs.count
    }

    /// LD-3: every unstarted request whose key stamp < now is removed and never built; running builds finish and are stored.
    private func cancel(before now: Double) {
        lock.lock()
        var removed: [TileJob] = []
        tilePending.removeAll { job in
            let drop = (stamps[job.key] ?? -.infinity) < now
            if drop { removed.append(job) }
            return drop
        }
        lock.unlock()
        for j in removed where inFlight[j.key]?.job == j.id { inFlight[j.key] = nil }
        counters.cancelled += removed.count
    }

    /// LD-5: the 2P × 2P block around the camera centre at `selection.tileZoom`, minus current and in-flight keys.
    private func prefetch(camera: CameraState, now: Double) {
        guard let z = selection.tileZoom, let r = current, r.epoch.tileZoom == z else { return }
        let n = 1 << z, p = Self.prefetchScreens
        let cx = Int((camera.center.x / Geo.worldMapPoints * Double(n)).rounded(.down))
        let cy = Int((camera.center.y / Geo.worldMapPoints * Double(n)).rounded(.down))
        var keys: [TileKey] = []
        for y in max(cy - p, 0)..<min(cy + p, n) {
            for x in max(cx - p, 0)..<min(cx + p, n) { keys.append(TileKey(x: Int32(x), y: Int32(y), z: UInt8(z))) }
        }
        for k in keys where inFlight[k] == nil && !isCurrent(k) { stamps[k] = now }
        counters.prefetchPasses += 1
        _ = request(keys, restyle: r, prefetch: true)
    }

    // MARK: Queues (W-5)

    private func pumpTiles() {   // lock held
        while tileRunning < width && !tilePending.isEmpty {
            let job = tilePending.removeFirst()
            tileRunning += 1
            tileQueue.async { [self] in
                hooks.onJob?(.tile, Thread.isMainThread)
                hooks.beforeTile?(job.key)
                let t0 = DispatchTime.now().uptimeNanoseconds
                let built = buildTile(job.restyle, job.key, job.stored)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
                lock.lock()
                inbox.append(.tile(job, built, ms))
                tileRunning -= 1
                builtCount += 1
                pumpTiles()
                lock.broadcast()
                lock.unlock()
                notifyMain()
            }
        }
    }

    private func enqueueLayout(_ job: LayoutJob, supersede: Bool) {
        lock.lock()
        if supersede {
            // A restyle epoch change supersedes BOTH pending restyles AND stale pending
            // marker views from the old epoch, and runs first so new-zoom tiles start decoding immediately.
            layoutPending.removeAll()
            layoutPending.append(job)
        } else {
            layoutPending.removeAll { if case .markers = $0 { return true } else { return false } }
            layoutPending.append(job)
        }
        pumpLayout()
        lock.unlock()
    }

    private func pumpLayout() {   // lock held
        guard !layoutRunning, !layoutPending.isEmpty else { return }
        let job = layoutPending.removeFirst()
        layoutRunning = true
        layoutQueue.async { [self] in
            let entry: Entry
            switch job {
            case .restyle(let id, let req, let camera):
                hooks.onJob?(.restyle, Thread.isMainThread)
                entry = .restyle(buildRestyle(id, req, camera))
            case .markers(let r, let z, let inputs, let id):
                hooks.onJob?(.markers, Thread.isMainThread)
                entry = .view(buildView(r, z, inputs, id))
            }
            lock.lock()
            inbox.append(entry)
            layoutRunning = false
            pumpLayout()
            lock.broadcast()
            lock.unlock()
            notifyMain()
        }
    }

    private func notifyMain() {
        DispatchQueue.main.async { [weak self] in self?.onWorkFinished?() }
    }

    // MARK: Compose

    /// Drawn tiles = stored selected keys with pieces, minus those inside an ancestor stand-in (H-19), plus the LD-6
    /// stand-ins of the holes. Items stable-sorted by (drawKey, tile, batch.layer).
    private func composeFrame(force: Bool) -> StyleFrame? {
        guard let r = current else { return nil }
        dirty = false
        let holes = selection.keys.filter { store[$0] == nil }
        let (ancestors, descendants) = TileNetwork.standIns(holes: holes, isStored: { self.store[$0] != nil }, offered: offered)
        func inside(_ k: TileKey, _ a: TileKey) -> Bool {
            k.z > a.z && k.x >> Int32(k.z - a.z) == a.x && k.y >> Int32(k.z - a.z) == a.y
        }
        var keys: [TileKey] = []
        for k in selection.keys where store[k] != nil && !ancestors.contains(where: { inside(k, $0) }) { keys.append(k) }
        keys += ancestors + descendants
        let uncovered = holes.filter { h in
            !ancestors.contains { inside(h, $0) } && !descendants.contains { inside($0, h) }
        }
        counters.standIns = ancestors.count + descendants.count
        counters.holes = uncovered.count
        useCounter += 1
        var tiles: [TileKey: TileFrame] = [:]
        var items: [(item: DrawItem, layer: UInt8, order: Int)] = []
        let view = lastView
        var signature = [r.id, counters.markerRefreshes, selection.keys.count, selection.tileZoom ?? -1, view?.id ?? 0]
        drawn = []
        for k in keys {
            guard var s = store[k] else { continue }
            s.lastUsed = useCounter; store[k] = s
            signature += [Int(k.x), Int(k.y), Int(k.z), s.restyleId]
            guard !s.built.empty else { continue }
            drawn.insert(k)
            // The view's copy (mesh rows keyed by view pieces) when it was made from this very build.
            if let v = view?.frames[k], v.restyleId == s.restyleId { tiles[k] = v.frame } else { tiles[k] = s.built.frame }
        }
        // Most fractional zoom changes keep the same ordered tiles and marker view.
        if !force, signature == lastSignature { return nil }
        lastSignature = signature
        for k in keys {
            guard let s = store[k], !s.built.empty else { continue }
            for it in s.built.items {
                items.append((it, s.built.frame.mesh.batches[it.batch].layer, items.count))
            }
        }
        items.sort { a, b in
            if a.item.drawKey != b.item.drawKey { return a.item.drawKey < b.item.drawKey }
            if a.item.tile != b.item.tile { return a.item.tile < b.item.tile }
            if a.layer != b.layer { return a.layer < b.layer }
            return a.order < b.order
        }
        let sameLevel = view.map { $0.level?.graph.tileZoom == r.epoch.tileZoom } ?? false
        return StyleFrame(revision: r.epoch.revision, zoom: view?.zoom ?? StyleZoom(camera: r.camera),
                          tileZoom: r.epoch.tileZoom, selection: selection, camera: r.camera, state: r.state,
                          lineStyles: r.lineStyles, layout: sameLevel ? view!.layout : .empty, tiles: tiles,
                          drawItems: items.map(\.item), markers: sameLevel ? view!.markers : [],
                          buildMilliseconds: r.milliseconds)
    }
}
