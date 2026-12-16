# Static code comparison — demo (transit-style-test-app) vs JTM copies and host logic (2026-12-12)

Scope: exhaustive static comparison of the demo tree
`/Users/sager/GitHub/transit-style-test-app/Sources/{RailCore,RailMetal,TransitStyleTestApp}`
(+ `Resources/Style`, shaders inside `RailMetal/Shaders`, plus `Sources/RailPack{,Kit}` and
`tools/trip-prototype/swift` where the solver comparison requires them) against the JTM copies
`ios/RailKit/Sources/{TransitCore,RailMetal}` (demo `RailCore` ↔ JTM `TransitCore`) and host logic in
`ios/RailMap/Map/{MetalRailHost,CompiledTripSource,RailMapCoordinator}` (trip wiring only).

This register **builds on** `ios/docs/style-transfer-audit-2026-12-12.md` (cited below as "audit §n"):
the md5 inventory (audit §1–2), sheet/art scale analysis (§5) and the two already-fixed host bugs
(pixelFormat, dark-period guard; audit §3/§6) are **not redone**. What is new here is the deeper
logic-level comparison: every differing file's semantics, the full host parameter surface, the
demo-offline-solver ↔ JTM `PackTripSolver` algorithm mapping, and a ranked fix list for the running
fix owners (**A** = dark mode, **B** = logo/dot/station art, **F** = perf, **G** = flicker).

Method: pure static reading/diffing/grep (`diff -u`, python difflib counts). No app launches, no
simulator, no screenshots, **no builds run** (not even `swiftc -parse` — this register only reads).
Read-only on sources; this document is the only file written.

**Snapshot warning (important):** the JTM working tree was being edited by the running agents
during this comparison. `MetalRailHost.swift` changed under the reader (mtime 2026-12-12 00:25 EST;
its sheet-loader lines moved 383–384 → 395–396 and pack-load block shifted +12), and two G fixes
landed in-tree mid-compare (`beginPass`, trip-mesh keep-bound; §5 items 1 and 3). All line numbers
below were re-grepped at write time (00:26 EST snapshot); **re-grep before applying any fix.**

Counting basis for the headline counts: one row = one semantic divergence in the §1 register
(D-rows). §2 parameter rows (P-rows) are counted separately and cross-referenced, not double-counted.

| Classification (§1 D-rows) | Count |
|---|---|
| intentional-platform | 6 |
| intentional-product (user decisions: `stationDotsOnly`, batch publish, `PackTripSolver`, append store) | 5 |
| accidental-drift | 2 |
| JTM-only | 7 |
| demo-only-unported | 8 |
| **Total §1 divergences** | **28** |

Plus, at parameter level (§2): 2 further accidental-drift items (period re-apply gap, trip-mesh
clear-on-key-change — the second fixed in-tree during the compare window, §5.3).

---

## 1. File-level diff register

### 1.1 Common-tree inventory (demo ↔ JTM copies)

`RailCore` (demo, 33 files) ↔ `TransitCore` (JTM, 34 files); `RailMetal` 11 = 11 files (incl. 5 shaders).
Identical (md5, audit §2.1–2.2 — not redone): 29 TransitCore files and `SpriteRenderer.swift` + all
5 shaders. Differing: `RenderCoordinator`, `RibbonCenterlines`, `TripPack`, `TripScene` (TransitCore)
and `LabelSprites`, `MetalRailRenderer`, `RibbonBuffers`, `StationIconRenderer`, `TripLayer` (RailMetal).
Present in one tree only (within these two modules): `TripDataSource.swift` (JTM only).
JTM's other RailKit modules (`RailCore` proper, `RailApplication`, `RailPresentation`) have no demo
counterpart and are out of this register's scope except `PackTripSolver` (§3).

### 1.2 Differing files (diffstat + semantics, ≤3 lines each)

| ID | File (demo → JTM) | Diff | Semantic difference | Classification | Owner |
|---|---|---|---|---|---|
| D01 | `RenderCoordinator.swift` 563→566 lines | +8/−5 | `profile` becomes an init parameter (default `HostLabelProfile()`) plumbed to `buildView` → `StationLayout.Inputs.stationDotsOnly` (JTM `RenderCoordinator.swift:63-64,84,543-551`). No style-pixel/border code touched (audit §2.1). Demo host never passes a profile, so demo always runs `stationDotsOnly == false`. | intentional-product | B |
| D02 | `RibbonCenterlines.swift` (part) | +10/−17 total | Module rename `RailCore.Polyline` → `TransitCore.Polyline` (5 sites). | intentional-platform | — |
| D03 | `RibbonCenterlines.swift` (part) | (above) | Cache key uses **exact** `tpp.bitPattern` (JTM:165 `tppBits`) vs demo quantised to top-14 mantissa bits (demo:164-167, ~0.006%, <0.002px). Geometry maths then uses exact `tpp` in JTM vs quantised `qTpp` in demo. JTM comment claims parity with the network vertex stage; consequence is cache misses on float jitter (perf). | intentional-product | F |
| D04 | `RibbonCenterlines.swift` (part) | (above) | Strict empty runs: JTM returns `runs: []` / `isFullLink: isFull && polys.count == 1` (JTM:208,299-300) where demo falls back to `[unshifted]` (demo:190,206-210,306-308). A degenerate displaced link that demo still draws on its unshifted centreline draws **nothing** in JTM. No JTM comment justifies the change. | accidental-drift | G (gaps) / F |
| D05 | `TripPack.swift` 980→1017 | +37/−0 | Public memberwise inits on `Trip/Ref/Stop/Pass/Gap` records (JTM:91-145) so the app-side `CompiledTripSource` can synthesise records outside TransitCore. Reader logic untouched (audit §2.1). | intentional-product | — |
| D06 | `TripScene.swift` 1142→924 | +71/−289 total | Input abstracted `TripPack` → `any TripDataSource` (new JTM-only `TripDataSource.swift`, protocol = exactly the members `TripScene` uses; `TripPack` conforms via extension). Enables the compiled-trip bridge; signature changes at `bestLiveMarker`/`liveSeparateDotPoint`/`levelStationNodePoint`/`init` (JTM:71-153). | intentional-product | — |
| D07 | `TripScene.swift` (part) | (above) | Demo marker/endpoint intelligence **not ported**: `liveMarkerPoint`/`liveMarkerCandidatePoint` (demo:105-139), `endpointCandidatePreference` distance competition marker-vs-lane-vs-reference-projection with slack + serving preference (demo:267-315, used :561/:580/:600), `smoothAttachEndpoints` cubic ramps (demo:402-440), soft-stitch junction ramp ≤2pt (demo:751-775). JTM deletes all of it; transfer-station trip dots are placed by the simpler lane rules below. User-visible trip-dot placement difference. | demo-only-unported | B (dots) / G (stitch) |
| D08 | `TripScene.swift` (part) | (above) | Strict-nil fallbacks (JTM deliberate, commented "A live pass marker requires a visible serving lane" JTM:374, "never bend that lane" JTM:506): `eraMin` endpoints return nil in-view (JTM:376-377), `guard let cp/slot else nil/continue` (JTM:388,395,450), no aligned-polyline fallback in-view (demo:724-728 deleted), gaps suppressed in-view (JTM:591). Demo draws gated fallbacks almost everywhere. JTM omits markers/strokes demo would draw. | intentional-product | B |
| D09 | `TripScene.swift` (part) | (above) | JTM-only `stopPoint` reuse (JTM:800-820): trip dots reuse the exact stroke cut (`sliceRefInterval(…, endpointCm:)`, JTM:443 filter) incl. lane override, gated to 64·mpp (min 680mp) of the pack point — fixes dot/stroke mismatch at transfers that demo's separate `resolveEndpointMp` path could show. Plus `inspectCenterline` hook (JTM:240,676,718) with **no caller anywhere in JTM** (grep, 2026-12-12). | JTM-only | — (hook: dead code, tidy owner G) |
| D10 | `LabelSprites.swift` 608→655 | +49/−2 | `#if canImport(UIKit)` UIFont/`UIColor` split; postScriptName path identical. Documented approximation inside the diff: `.compact`/`.condensed` both → `.traitCondensed`, `.rounded` supported, `.default` plain (JTM:477-510). Rasterisation otherwise identical (audit §2.2). | intentional-platform | B (metrics consequence) |
| D11 | `MetalRailRenderer.swift` 438→445 | +9/−2 | (i) `import RailCore→TransitCore` only, originally (audit §2.2). (ii) **New in compare window:** `beginPass` made `public` with a doc comment (JTM:234-244) because the JTM host owns its command buffer and must call it before `encode`; without it `passIndex` never advances and pooled buffers (icon instances/alphas, label sprites, trip vertices) look reusable immediately — CPU overwrite races the previous GPU read. | (i) intentional-platform; (ii) accidental-drift — **fixed in-tree during compare** (host call at `MetalRailHost.swift:950`) | G |
| D12 | `RibbonBuffers.swift` | +2/−2 | Rename + storage `.shared` unconditionally (demo: `hasUnifiedMemory ? .shared : .managed`, demo:116 → JTM:116). | intentional-platform | — |
| D13 | `StationIconRenderer.swift` | +2/−2 | Rename + atlas `.shared` (demo:135 → JTM:135). | intentional-platform | — |
| D14 | `TripLayer.swift` | +1/−1 | Rename only. (`drawOver` remains in JTM's renderer but the JTM host never calls it — §2 P16.) | intentional-platform | — |

### 1.3 Files present in one tree only

**JTM-only (within scoped trees):**

| ID | File | Role / notes | Classification |
|---|---|---|---|
| D15 | `RailKit/Sources/TransitCore/TripDataSource.swift` (41 lines) | Protocol seam for D06; `extension TripPack: TripDataSource {}`. | JTM-only (intentional-product) |
| D16 | `ios/RailMap/Map/MetalRailHost.swift` (1022+ lines) | JTM host replacing demo `AppModel`+`OverlayHostView`+`TripLayerModel`: multi-pack slots, MTKView sibling, batch trip compile/publish, `TripPackTables` (`PackTripSolverTables` over the bundled demo `TripPack`) at file end. See §2 for every parameter delta. | JTM-only (intentional-platform host shape; product decisions itemised in §2) |
| D17 | `ios/RailMap/Map/CompiledTripSource.swift` (297 lines) | `TripDataSource` bridge: converts `RailCore.CompiledTrip` → `TripPack` records (whole-table offsets, `globalRef` trip-local→global, clamped counts), **append** growth ≥2× (the "append store" user decision), shared tables delegated to the wrapped demo pack. Bulk init and `append` share one `convertAppend` path (element-identical). | JTM-only (intentional-product) |
| D18 | `ios/RailMap/Map/RailMapCoordinator.swift` trip wiring (file is 5823 lines; trip parts only) | Two touchpoints: `ownsRideDrawing` suppression gate (`Coordinator:114-116`: no independent MK ride path while Metal owns drawing) and the `setTripInputs(...)` feed (`Coordinator:673-676`, rides/selectedTrainID/routesVisible/networkVisible/loading) inside its `update`. Everything else in the file is JTM product logic with no demo counterpart. | JTM-only |
| D19 | `ios/RailKit/Sources/RailCore/Routing/PackTripSolver.swift` (1258 lines) + `CompiledTrip.swift` | Online onboard solver (user decision) replacing the demo's offline prototype solver at display time. Full mapping in §3. Instantiated per pack slot in `MetalRailHost` (`PackTripSolver(tables: TripPackTables(pack:), region:)`, host ~:614), outcomes persisted via `UserTripTileStore` append store (`ios/RailMap/Infrastructure/Persistence/UserTripTileStore.swift`). | JTM-only (intentional-product) |
| D20 | `ios/RailMap/Map/BaseMapDimming.swift` | 15% full-viewport wash `.aboveRoads`, black-in-dark/white-in-light (permanent JTM constraint, `ios/AGENTS.md`). Demo has no equivalent (MapKit emphasis only). | JTM-only (intentional-product) |

**Demo-only:**

| ID | File(s) | Role / notes | Classification |
|---|---|---|---|
| D21 | `Sources/TransitStyleTestApp/{AppModel,ContentView,Automation,PerfMode,LabelLayerView,TransitStyleTestApp}.swift` | Demo app shell: launch options, inspector/HUD (`ContentView`), capture-plan automation runner, `--perf` driver, CG topology debug view, `@main` scene. No JTM counterparts needed; debug/inspector surface itemised in §5.2. (`AppModel`/`TripLayerModel` host roles map to D16 — see §1.4.) | demo-only-unported (debug tooling) |
| D22 | `Sources/TransitStyleTestApp/MapFrameHook.swift` (178 lines) | Isa-swizzles MapKit's `CAMetalLayer.nextDrawable`/`present` so the overlay draws **into MapKit's own drawable** in MapKit's frame (§19 sync). JTM deliberately uses an MTKView sibling instead (no private hooks) — cost: one extra composite, possible one-frame basemap/overlay skew (§2 P16). | demo-only-unported (intentional-platform choice on JTM side) |
| D23 | `Sources/RailPack/main.swift` + `Sources/RailPackKit/NativePackage.swift` | Offline CLI (`railpack pack|dump|bench`) converting `native-package.v3` JSON → `.railpack` v7. JTM consumes finished packs (bundle copy step); no on-device builder needed. | demo-only-unported |
| D24 | `Resources/Style/style.pack` | Vendored source of truth (796,782 B). **JTM has no vendored copy**: `ios/build-scripts/06-packs.sh` `cp -p`s the demo file into the bundle (audit §2.3). Byte-exact by construction. | demo-only-unported (by design) |
| D25 | `tools/trip-prototype/swift/Sources/TripCore/*` (incl. `Solver.swift`, `Rail.swift`, `Alternatives.swift`, `Direction.swift`, `Hist.swift`, SQL/binary-DB graph) | Offline prototype that **pre-solves** trips into `.trippack` files; demo display only tessellates them (`TripLayerModel` loads `<dataset>.trippack`). Superseded online by D19. Mapping in §3. | demo-only-unported |
| D26 | `TripLayerModel.swift` itinerary player parts (`ItineraryDay`, itinerary JSON/refs/fit, `ItineraryReframe` animation in `MapContainerView:246-318`) | Demo showcase UI: loads an external itinerary `rail.json`, auto-reframes the camera to days/legs. JTM's product equivalent is the user's own ride store; no port needed. (The scheduling core of `TripLayerModel` *is* ported in spirit — §1.4, §2 P12–P14.) | demo-only-unported |
| D27 | `Sources/TransitStyleTestApp/MapContainerView.swift` + `TripLayerModel.swift` (host cores) | Counted in D16's host mapping (§1.4) rather than here: `OverlayHostView.tick/draw` and `TripLayerModel.scheduleUpdate` are the direct ancestors of `MetalRailHostView.tick`/`scheduleTripMesh`. Parameter-level deltas are §2. | demo-only-unported (host shape; see D16) |

### 1.4 Host mapping (demo → JTM)

| Role | Demo | JTM |
|---|---|---|
| Coordinator factory + sheet loaders | `AppModel.makeCoordinator` (`AppModel.swift:148-166`) | `MetalRailHostView.renderCoordinator(containing:)` (`MetalRailHost.swift:353-392` + slot cache) |
| Settings/period owner | `AppModel.settings` + `setAppearance`/`setPeriodOverride` (`AppModel.swift:183-204`) | trait-driven `applyAppearance` per coordinator (`MetalRailHost.swift:409-424`); no other setting is ever mutated (§2 P17) |
| Display-link tick | `OverlayHostView.tick` (`MapContainerView.swift:517-624`) | `MetalRailHostView.tick` (`MetalRailHost.swift:~870-987`) |
| Overlay draw | `OverlayHostView.draw` → `renderer.drawOver(...)` into MapKit drawable (`MapContainerView.swift:641-669`) | host-owned pass → `renderer.encode(...)` + `present` on its own MTKView drawable (`MetalRailHost.swift:~940-975`) |
| Trip mesh cache/schedule | `TripLayerModel.scheduleUpdate/mesh` (`TripLayerModel.swift:158-268`) | `MetalRailHostView.scheduleTripMesh` + `buildTripMeshBatch` (`MetalRailHost.swift:469-779`) |
| Trip data | `<dataset>.trippack` file → `TripScene(pack: TripPack)` (`TripLayerModel.swift:124-149`) | onboard `PackTripSolver.compile` → `CompiledTripSource` bridge over the bundled demo pack **as tables only** (`MetalRailHost.swift:509-629`, `CompiledTripSource.swift:58-186`) |
| Map/line sync | `MapFrameHook` (D22) | none — sibling MTKView; camera re-read immediately before encode (`MetalRailHost.swift:~930`) |
| Selection/hit-test into RenderSettings | click → `coordinator.hitTest` → `AppModel.select` (`MapContainerView.swift:734-738`, `AppModel.swift:208-214`) | JTM `Coordinator` owns selection/cards; `RenderSettings.selectedLine/Station` never set by MetalRailHost |

---

## 2. Parameter / behavior table

Headline rows are P01–P05 (the ones the task names); the rest are the remaining host surface found
by reading both hosts end-to-end. "Demo" = `MapContainerView.swift` (OverlayHostView) + `AppModel.swift`
unless noted; "JTM" = `MetalRailHost.swift` at the 00:26 snapshot.

| ID | Parameter | Demo | JTM | Verdict |
|---|---|---|---|---|
| P01 | **sampleCount (MSAA)** | Renderer default **4** (`MetalRailRenderer.swift:67`, identical file both trees); host passes nothing (`MapContainerView.swift:221`) → 4× MSAA resolve via offscreen `msaa`+`layer` composite in `drawOver` | **1** at both sites: renderer init (`MetalRailHost.swift:215`) and `metalView.sampleCount = 1` (:251). Pipelines built with rasterSampleCount 1; resolve path never exercised. | intentional-product (documented perf decision, audit §3). Aliasing is user-visible; owner **F**. |
| P02 | **pixelFormat** | `.bgra8Unorm_srgb` hardcoded at renderer creation (`MapContainerView.swift:221`); renderer default also sRGB (both trees `MetalRailRenderer.swift:67`) | `metalView.colorPixelFormat = .bgra8Unorm_srgb` **before** renderer creation + hardcoded `.bgra8Unorm_srgb` (`MetalRailHost.swift:210-211`) with parity comment | Parity (was a transfer bug, fixed pre-audit; audit §3). No open action. |
| P03 | **Sheet loaders** | `AppModel.swift:156-162`: `isRetina` from `NSScreen.main.backingScaleFactor`; the loader for the active scale returns the prebuilt `initialSheet` object, the other loader lazily calls `styleSheet(contentScale: 2/1)` | Literal closures `{ StylePack.shared.sheet(contentScale: 2) }` / `{ …(contentScale: 1) }` (`MetalRailHost.swift:395-396`) | Equivalent: `sheet(contentScale:)` only thresholds at >1.9 (audit §5.1 harness proof). Cosmetic only. |
| P04 | **Period application** | `model.settings.period` driven by appearance (`AppModel.setAppearance:193-198`) with inspector override (`setPeriodOverride:201-204`); basemap forced via `mapView.appearance = …` override line (`MapContainerView.swift:206`, nil = inherit window); dataset switch re-applies period/language/contrast/labelScale (`AppModel.swift:175-176`) | Trait-following only: `traitCollection.userInterfaceStyle` → per-coordinator guard `coordinator.settings.period != period` (`MetalRailHost.swift:418-423`), applied at coordinator creation (`:402`) and on trait changes (`registerForTraitChanges`). **Residual gap:** `appearanceChanged` applies only to the *active* slot (`:409-414`) and the existing-coordinator path returns without re-applying (`:392`) — toggle appearance while pack X is active, then switch to previously-created pack Y: Y stays in stale light/dark rows. | Guard itself = correct (audit §3). Residual gap = **accidental-drift**, owner **A** (§5.2). No override/basemap-forcing = feature diff, not a bug. |
| P05 | **Display link creation + rate** | `NSView.displayLink(target:selector:)` in `viewDidMoveToWindow` when window appears (`MapContainerView.swift:164-168`), added `.main/.common`, starts **unpaused**. **No** `preferredFrameRateRange`, **no** `CADisableMinimumFrameDuration*` anywhere in demo Sources (grep: zero hits). macOS link follows the display refresh. | `CADisplayLink(...)` in `didMoveToWindow` (`MetalRailHost.swift:~313`), `preferredFrameRateRange` = 60–120, preferred **120** (`:317`), `isPaused = true` initially, plus `CADisableMinimumFrameDurationOnPhone` plist key in both app-target configs (comment `:311-316`, key verified in `project.pbxproj`). | intentional-product on iOS (ProMotion needs both), owner **F** if 120Hz tick cost matters. Behavioural delta: JTM ticks at up to 120Hz whenever unpaused; demo inherits display rate. |
| P06 | **Pause rule** | `willPause` (`MapContainerView.swift:619-620`): `!isReframing && !cameraChanged && !frameChanged && !labelsDirty && !labelPassInFlight && !animating && !overlayDirty && coordinator.isIdle`. `pause()` clears `lastTick` (next `dt = 0`); the 1s idle-prefetch wake fires **only if** `model.debug.idlePrefetch` (default false, `MapContainerView.swift:398-409`). | Same core predicate + `&& !tripBuildInFlight` (`MetalRailHost.swift:984-985`). `pause()` (`:834-848`) schedules an **unconditional** 1.0s UUID-guarded wake (catches programmatic camera moves). No itinerary-reframe concept exists. | Equivalent intent; JTM wake is unconditional (≤1 extra tick/sec at idle — negligible), trip-build term is JTM-only and correct. |
| P07 | **Resume sources** | layout, backing-properties change, MKMapView region callbacks (demo is its own delegate), `onWorkFinished`, sprites-ready, trips `objectWillChange`, automation end (`MapContainerView.swift:138-142,181-184,200-202,731-732`) | `resume()` gated on `packsLoaded` (`MetalRailHost.swift:829-833`); sources: layout, gesture sensors (pan/pinch/tap, non-consuming `:252-262`), KVO on `region` (`:266-268`), trait changes, `onWorkFinished`, sprites-ready (main-hop `:228-233`), pack load, 1s idle wake | intentional-platform (delegate slot belongs to JTM Coordinator). No functional gap found. |
| P08 | **Label cadence** | Staged pass ≤ every **0.12s** while moving, once when settled (`MapContainerView.swift:590`); result lands on main, `labelsLanded` re-dirties overlay; link kept alive by `labelPassInFlight` in pause rule | Identical 0.12s gate (`MetalRailHost.swift:898`), staged on coordinator label queue, epoch-guarded against pack switch (`:872-880`); completion does **not** resume (piggybacks tick, pause rule keeps link alive) | Parity. |
| P09 | **Label visibility gating** | `spriteComposer.update` every draw with `showStations/showLines = debug flag && trips.allLines` (`MapContainerView.swift:648-651`); animator tick also gated by `showsNetwork` (`:605`) | `update` called with `true,true` every encode (`MetalRailHost.swift:960-965`) but quads gated by `showsNetwork` at encode (`:972`); animator tick **unconditional** (`:918`) | Result-equivalent on screen; JTM still rasterises sprite content and advances fades while the network is hidden — wasted work, owner **F** (audit §3). |
| P10 | **markerAlpha wiring** | One strong closure `{ coordinator.alpha($0) }` (`MapContainerView.swift:644`) used for both sprite content and `drawOver(markerAlpha:)` (`:659`) | Sprite alpha `{ key in coordinator.alpha(key) }` (`MetalRailHost.swift:962`); markerAlpha `{ [weak coordinator] key in coordinator?.alpha(key) ?? 1 }` (`:968`) | Equivalent; `?? 1` fires only at teardown. |
| P11 | **Draw filter** | `DrawFilter(ribbons: debug.showRibbons, markers: debug.showMarkers, hiddenLines: debug.hiddenLines) ∧ trips.network(allLines)` (`MapContainerView.swift:626-636`) | `DrawFilter(ribbons: showsNetwork, markers: showsNetwork)` (`MetalRailHost.swift:969`) | Feature subset (no per-line hiding/debug toggles — §5.2). Style values unaffected. |
| P12 | **Trip mesh key** | `TripCacheKey`: viewId, tileZoom, `quantZoom = round(styleZoom·8)` (0.125z tolerance), `contentScale×4` rounded, dark, selected, allLines, included, middleStations, directionArrows, separateStations (`TripLayerModel.swift:12-24,167-179`) + padded-rect coverage of the visible rect | `TripMeshKey`: packName, viewId, tileZoom, **exact** `mapPointsPerPoint` Double, **exact** `contentScale` Double, dark, `tripRevision` (signature over trainIDs+fingerprints+selection, `MetalRailHost.swift:136-144,480-484,444-462`) + same padded-rect idea | intentional-product shape, but exact-Double mpp means *any* zoom epsilon changes the key → rebuild (and in-flight cancel, P13) where demo tolerates 0.125z. Owner **F/G** (§5.4). |
| P13 | **Trip scheduling / clear-on-key-change** | Builds off-main on serial `tripQueue` only when key/content changes; throttle: during itinerary reframe ≤30Hz (`MapContainerView.swift:562-586`); **previous mesh keeps projecting** (GPU camera uniforms) until the new one lands (`TripLayerModel.swift:193-195,229-242`) | `Task.detached(.userInitiated)` per tick-schedule; compiles stale trips (per-trip solver call + append-store write), then **one batch publish** (`buildTripMeshBatch`, one `renderer.tripMesh =` assignment + one log line `publishes=1`) — the user-decided batch publish fixing O(N²) republish. **Was** clearing `renderer.tripMesh = nil` on key change (trips blanked for whole zoom gestures; exact-mpp key changes every zoom tick); **fixed in-tree during compare** to keep the held mesh bound (`MetalRailHost.swift:499-518` comment). Different in-flight key still cancels the build (epoch bump `:512-516`) — mesh stays until a build finally lands. | Batch publish = intentional-product. Clear-on-key = accidental-drift, fixed in-tree (§5.3). Rebuild-starvation risk under continuous zoom remains, owner **F**. |
| P14 | **Trip mesh parameters** | `middleStations`/`directionArrows` user-toggleable (defaults: middle = itineraryDir==nil, arrows false), `canonicalItinerary` for itinerary mode, `included` = itinerary day set, selected-trip dimming 0.25 (`TripLayerModel.swift:28-35,229-231`) | Hardcoded `middleStations: true, directionArrows: false, canonicalItinerary: false, included: nil` (`MetalRailHost.swift:707-708,773-776`; `buildTripMeshBatch` comment explains `included: nil` preserves whole-set `strokeScale`/dimming semantics); selection via re-sequentialised trip id (`:747-765`) | intentional-product (JTM product surface). `separateStations` follows RenderSettings default (true both sides; demo toggle only). |
| P15 | **Trip data source at display** | Pre-solved `<dataset>.trippack` (TRPK v1/v2) read directly; ordinals = drawn railpack's (aligned) or japan fallback (unaligned offline polylines) (`TripLayerModel.swift:121-149`) | Onboard compile from `Train` + bundled demo pack **tables** (`TripPackTables`, `MetalRailHost.swift:964-1022`); converted rows via `CompiledTripSource`; missing pack → `ownsRideDrawing == false` → legacy MK ride path retained (`MetalRailHost.swift:150-154`, Coordinator gate D18) | intentional-product (online solving is the JTM product). Failure semantics differ from demo solver — §3. |
| P16 | **Drawable handling / encode order** | Overlay drawn **into MapKit's drawable** (`drawOver`, `MapContainerView.swift:659-662`): `.load` (or MSAA clear+resolve+composite when sampleCount>1), waits on MapKit's `MTLSharedEvent`, MapKit presents. Internal order ribbons→icons→trips→labels (`MetalRailRenderer.encode`). Camera frozen at MapKit frame take (`mapFrame`, `:447-451`) | Own MTKView drawable: host pass `.clear (0,0,0,0)/.store` → `renderer.beginPass(cb)` (`:950`) → `renderer.encode(...)` (same internal order) → `commandBuffer.present(drawable)` (`:974`). Camera **re-read** immediately before encode (`encodeCamera`, `:~930`) so lines track fast pans ahead of new tiles. `drawOver`/`Composite.metal` unused on this path. | intentional-platform (no private hooks on iOS). Extra composite + possible 1-frame skew vs basemap is the accepted cost (host header `:19-23`). `beginPass` omission was accidental (D11, fixed). |
| P17 | **Settings surface actually driven** | Full `RenderSettings` + `DebugSettings` mutable from inspector/attribution (`AppModel.apply/mutateSettings/mutateDebug`); defaults from `Types.swift:913-955` (identical file both trees) | MetalRailHost mutates **only** `settings.period` (single `coordinator.update`, `:423`). Everything else stays at shared defaults: language `.automatic`, increaseContrast false, labelScaleFactor `.medium`, mergedLineNames/separateStations/smoothCorridorJoins true, selectedLine/Station nil, all DebugSettings defaults (styleZoomBias 0, idlePrefetch false…) | Defaults parity; demo-only *toggles* are §5.2. Note JTM silently inherits demo's non-Apple MOD defaults (merged names, separate stations, smooth joins = true) because `Types.swift` is md5-identical. |
| P18 | **Camera contentScale source** | `Double(window?.backingScaleFactor ?? 2)` (`MapContainerView.swift:339`); pack/coordinator per single dataset | `traitCollection.displayScale` fallback `UIScreen.main.scale` (`MetalRailHost.swift:~860`) | intentional-platform equivalent. |
| P19 | **Clear colour** | MSAA branch clears (0,0,0,0) (`MetalRailRenderer.swift:278`); non-MSAA `.load` (MapKit content kept); offscreen `render` clears (0,0,0,0) (`:420`) | Host pass clears (0,0,0,0) (`MetalRailHost.swift:944`); `metalView.clearColor` (0,0,0,0) (`:249`) | Parity (transparent). |
| P20 | **Pack selection / lifetime** | One dataset at a time; `switchDataset` builds a fresh coordinator, drops frame/labels/topology, re-applies carried settings (`MapContainerView.swift:195-204`, `AppModel.swift:168-179`) | All 4 packs mapped off-main at launch (`loadPacks`, `:330-360`); slot per pack incl. lazily-built coordinator + solver, **persist across switches**; active = pack containing camera centre, japan fallback (`:353-357`); switch drops frame/camera/labels/trip mesh + epoch-bumps (`:358-392`) | intentional-product (multi-region product). Persistence is what creates the P04 residual gap. |
| P21 | **Basemap dimming** | None (MKStandardMapConfiguration emphasis `.muted` only, `MapContainerView.swift:107-109`) | `BaseMapDimming` wash (D20) under the railway, above roads | intentional-product (permanent constraint). Not a style delta. |
| P22 | **Memory warning** | No equivalent (desktop) | Purges active coordinator's decoded-tile cache + re-dirty (`purgeForMemoryWarning`, `:787-791`) | JTM-only, platform-necessary. |

---

## 3. Solver logic mapping — demo `TripCore/Solver.swift` (offline) vs JTM `PackTripSolver.swift` (online)

Demo side is a *prototype*: `Solver.swift` (288 lines) is the per-leg core over a graph (`Rail`,
`Rail.swift`) built from an SQL/binary DB, with candidate enumeration in `Alternatives.swift` and
turn/validation rules in `Rail.swift:298-330`. It runs **offline** to produce `.trippack` files.
JTM side (`PackTripSolver.swift`, 1258 lines) runs **onboard, per train**, over a graph built in
`init` from `PackTripSolverTables` (the bundled demo `TripPack` via `TripPackTables`). Both solve
one leg between two stations; everything above the leg (trip assembly, JSON/SQLite I/O) differs.

### 3.1 Step-by-step correspondence

| Step | Demo (`Solver.solveCore`, `Solver.swift:189-258` + helpers) | JTM (`solveLeg` `:783-938`, `compile` `:947-1180`) | Divergence |
|---|---|---|---|
| 0. Guards | `groupPlats[a/b] == nil` → `unmapped/no_station`; `a==b` → `impossible/same_station` | Whole-trip: unresolved station ord → diagnostic `unresolvedStation:<code>` / `unmappedStation:<name>` (`:985-987`); `fromOrd==toOrd` → **successful zero leg** `sameStation` (`:1030-1033`); not-ridden leg → `notRidden` (`:1025-1029`, no demo analogue — demo legs are pre-filtered by its caller) | ⚠️ Failure-code and same-station semantics differ (see §3.2) |
| 1. First attempt | **`line_run`**: hint lines (filtered by `allowedLines(policy)`) → `lineLookup` scans all (run, si, sj) slices on that line between the groups, sorts by (cm, run, si, sj), returns first slice whose consecutive refs pass `pairOK` chain; else the shortest slice (so `validate` can name the error) (`Solver.swift:118-145,207-209`) | **`authored`**: exact `sectionCodes` in order, must be contiguous (`connects`, era-OK) and end at `to`; any break → `failed/authoredPathBroken`, **no fallback** (`:800-833`) | ⚠️ No correspondence: demo has no authored-code tier; JTM has no single-line-run slice tier. Different trust models (demo: line name is a hint; JTM: authored codes are ground truth) |
| 2. Second attempt | **`hint_dijkstra`**: Dijkstra restricted to hint lines; candidate **validated** before acceptance (`:210-218`) | **`manualLineIDs`**: hard restriction to exact lineKey string or pack-int n02 (penalty 0); no path → `failed/hintRestricted`, **no fallback** (`:836-849`) | ⚠️ Same slot, opposite fall-through: demo falls through to operator/unrestricted on failure; JTM fails closed by design (identity is user-asserted, not guessed) |
| 3. Third attempt | **`hint_operator`**: Dijkstra over all lines sharing a hint line's operator (`lineOp`), still `allowedLines`-filtered (`:219-226`) | **`similarityRestricted`**: user line/operator **names** fuzzy-matched (≥ threshold, `PackTextSimilarity`) to pack lineKeys + best pattern's matched keys; Dijkstra penalty 0; miss → falls through with note `similarityRestrictedMiss`, counters (`:851-894`) | ⚠️ Operator *expansion* (demo, exact operator id) vs name *similarity* (JTM, spelling guess). JTM is the only tier allowed to fall through, for exactly this reason (comment `:248-254`) |
| 4. Unrestricted | **`dijkstra`**: `findCandidates` = Yen-style k-shortest (corridor cap = best×`CORRIDOR`, spur banned edges/groups, `KCAND`/`MAX_POPS` caps, `Alternatives.swift:121-175`) returning **multiple** candidates, validated, deduped by exact ref sequence | **Purecm Dijkstra, then penalised Dijkstra**: soft penalties per edge (company 0.5, preferred-operator 0.5, preferred-line 0.25, pattern 0.5; cap 1.0×cm, `:749-773`); penalised path accepted only if `pureCm ≤ 3.0 × pure-best pureCm`, else keep pure + note `detourGuardPureFallback` (`:912-937`) | ⚠️ Demo enumerates alternatives and resolves ambiguity explicitly (step 6); JTM commits to one best path. Demo has **no soft penalties**; JTM has **no candidate list** |
| 5. Detour / suspect guard | **`suspect` filter applied to all candidates**: `cm > official×1.10` OR (`cm > 3×straightCm` AND excess > 5km) where `official` = N02 pro-rata length along shortest line-run serving both (`Solver.swift:148-178,233-236`). **All suspect → whole leg refused** `suspect/suspect_detour` (method blanked); else suspect candidates dropped | **Detour guard only arbitrates penalised-vs-pure** (step 4 above). The pure path is **never rejected** for being a detour; there is no official-distance or straight-line computation anywhere in `PackTripSolver` | ⚠️ A leg demo would refuse as `suspect_detour`, JTM emits (possibly with a gap-free but absurd route). User-visible via long-way-round trip strokes |
| 6. Ambiguity / composition | If method=dijkstra & >1 cand: `conflictSections` → `markParallel` (same lines + nested stations + Hausdorff ≤100m = parallel tracks, decided silently) → `compose` chooses per-section alternatives by stored choice > hinted lines > hinted operator > via-hits, never unhinted Shinkansen; tie → `ambiguous` (`Solver.swift:242-256`, `Alternatives.swift:200-292`). Non-dijkstra methods: `ambiguous` iff runner-up ties viaHit and `cm ≤ 1.05×best` | No equivalent: single path returned with `method`/`notes` counters only (`PackTripLegOutcome`, `:197-218`). Ambiguity is invisible to the host/caller | ⚠️ Demo surfaces ambiguity to its caller (offline curation); JTM silently picks the penalised best |
| 7. Via handling | `viaHit = |groups ∩ via|` computed **post-hoc**; primary sort key (viaHit desc, cm asc) with stable insertion sort (`Solver.swift:239-240,277-287`) | `viaOrds` (pattern stopRefs only, `:992`) folded into Dijkstra as secondary key `−viaHits` in dist/heap ordering (`:643-654,724-727`) | ⚠️ Different via source (explicit user via set vs pattern-derived only) and different mechanics (post-sort vs in-search tie-break) |
| 8. Costs | Edge = physical cm; platform change within group = `TRANSFER_CM = 10_000` (`Solver.swift:3,93-99`); state = (platform, incoming directed interval); bans same-run backtrack; `turnOK(din,de,rev)` platform U-turn rules unless `relax`; goal requires arrival interval's dest == target platform (`:71-113`) | Edge = physical chain cm; lineKey change = `transferCm = 10_000` (`:272,722-723`) — **same constant**; state = (station, lineKeyId, arrivalEdge); continuity = `connects` (same lineKey **or** same endpoint (slot,cm), `:305-307,718-719`); no turn/rev rules; era pieces filtered by leg date vs `eraValidity` (`edgeEraOK`, `:720`) | ✅ Transfer cost identical. ⚠️ Continuity model differs: demo forbids platform U-turns inside a run (立野-type) via `rev` sets; JTM's `connects` permits them if endpoint cm matches, and has era filtering demo handles via dated network overlay (next row) |
| 9. Date/epoch | `solve(..., date)` builds/caches a dated network epoch overlay (`R.at(date)`, `Hist.swift`/`Epochs.swift`); `result.epoch` recorded per leg; `validate(refs, date, rev)` rejects candidates using sections invalid at that date (`Solver.swift:182-187,199`) | Era slots (≥ `eraMin`) filtered per-edge by `dateInt(train.date)` vs pack `eraValidity` rows; undated legs ignore windows; current-section validity "not in the pack — treated as valid (documented gap)" (`:261-264`). No epoch recorded on output | ⚠️ Demo can solve on historical topology; JTM only excludes era pieces whose validity rows exclude the date. Trips on since-reconfigured non-era sections behave differently |
| 10. Candidate validation | `accept()` runs `validate` on **every** candidate of the winning method; first error kept as `firstErr` and surfaced if all fail (`impossible/<firstErr|no_connection>`) | No per-candidate validation; failure surfaces later as `platformMismatch` if `buildLegRefs` cannot stamp platform stations onto a found path (`:1053-1060`), or whole-trip `unresolvedPlatform` (`:1094-1096`) | ⚠️ Different failure layer and codes (§3.2) |
| 11. Trip assembly | Outside `Solver.swift` (prototype caller assembles legs into TRPK; per-leg `SolveResult.status ∈ ok/ambiguous/impossible/unmapped/suspect`) | `compile`: legs between consecutive user stops; ridden rule (`Statistics.effectiveStopRide` both ends); one **gap per unsolved leg** from quantised station fallbacks; partial trips **emit** if any ref exists (`guard !refs.isEmpty`, `:1078-1081`); platform stamping (jp: bare station; else `station@line`); stops/passes/day-break roles; bounds union incl. fallbacks | ⚠️ JTM emits partially-solved trips with gaps; demo per-leg statuses push that decision to its offline caller. A JTM trip with 1 of 5 legs solved still draws |

### 3.2 Failure codes side-by-side

| Demo (`SolveResult.status/error`) | JTM equivalent | Notes |
|---|---|---|
| `unmapped / no_station` | diagnostic `unmappedStation:<name>` or `unresolvedStation:<code>` (whole-trip abort) | JTM distinguishes "had a code that didn't resolve" from "no code/name match" |
| `impossible / same_station` | *success*: `sameStation` zero leg | ⚠️ Semantic inversion |
| `impossible / no_connection` (or first `validate` error string) | leg `failed/noConnection`; trip diagnostic reason = first failed leg's reason (`:917,1079-1080`) | JTM reuses `hintRestricted` for "unrestricted also failed after a restricted miss" (`:915`) — same code, different meaning |
| `impossible / <validate error>` (date/rev/pair violations) | leg `failed/platformMismatch`; trip `authoredPathBroken`, `hintRestricted`, `unresolvedPlatform`, `awaitingConfirmation`, `fewerThanTwoUserStops`, `unavailable` | No shared vocabulary except concepts; log/histogram consumers must translate |
| `suspect / suspect_detour` | — (no equivalent; §3.1 step 5) | ⚠️ Missing guard |
| `ambiguous` (status, candidates retained) | — (single path; counters/notes only) | ⚠️ Missing signal |
| methods: `line_run`, `hint_dijkstra`, `hint_operator`, `dijkstra` | methods: `authored`, `manualLineIDs`, `similarityRestricted`, `unrestricted`, `penalizedUnrestricted`, `sameStation`, `notRidden`, `failed` | Method strings are not comparable across trees; any census joining the two must map explicitly |

**Net assessment:** the two solvers share exactly one constant (`transferCm = 10_000`) and the
physical-cm edge cost. Attempt order, fall-through policy, validation, detour rejection,
ambiguity handling and failure codes are all independently designed. This is a reimplementation
against a product contract (fail-closed on asserted identity, guess only via similarity/penalties,
emit partial trips with gaps), **not** a port of the prototype — divergences here are
intentional-product (D19) except where the prototype had a guard with no JTM analogue
(`suspect_detour`, ambiguity), which are flagged ⚠️ above for product decision, owner: none of
A/B/F/G (solver/product owner required).

---

## 4. Shader / data

**Shaders identical — cited, not redone:** all five `RailMetal/Shaders/*.metal` files are
byte-identical between demo and JTM (audit §1.4 md5s: `TransitLine` c93c5b44…, `TransitNode`
b0f0739c…, `LabelSprite` 62257a33…, `Composite` dbd8291f…, `TripLine` 445ec45d…; audit §5.5 sampling
table). Note `Composite.metal` (the MSAA resolve-composite, demo `drawOver` path) is dead code on
the JTM host path since P01/P16 (sampleCount 1, own drawable) — present but never bound.

**`style.pack` section usage** (`StylePack.swift` is md5-identical both trees, audit §2.1; section
layout audit §1.1). `StylePack.init` indexes **all** sections 5/6/7 at load on both sides
(`StylePack.swift:181-201`); sheets decode lazily per scale. The only usage differences are
host/profile-driven, downstream of identical code:

| Section | Content | Demo host draws | JTM host draws |
|---|---|---|---|
| 1 strings, 2 attrSets | string pool; matcher attribute sets | via `sheet(...)` decode (both) | identical |
| 3 sheet1x / 4 sheet2x | line/icon/text styles | loaders P03; coordinator picks per restyle from live camera scale | identical mechanism, literal loaders (P03) |
| 5 logoMasks (audit §1.1: 132 keys/scale) | grayscale logo/shield masks | `LabelSprites` logo quads (`LabelSprites.swift:405,416-418`) fed by layout | Same code, but `stationDotsOnly` suppresses shield labels in layout (`LabelLayout.swift:212` — identical file, profile-gated), so sec5 demand drops to whatever line-label logos remain |
| 6 dotArt (67 keys/scale) | station-dot RGBA art | `StationArtwork.allArt` → icon atlas (`StationIconRenderer:104-109`, identical except `.shared`) | identical — ordinary dots still use sec6 art |
| 7 mpoiArt (780 entries/scale) | operator/multiPOI art | `StationLayout` multiPOI markers + atlas groups (`StationIconStyle.swift:147-178`, `StationIconRenderer:109`) | **Indexed and atlas-uploaded identically, but never emitted**: under `stationDotsOnly` every station record takes the ordinary-dot branch and orphans draw nothing (`StationLayout.swift:88-104`). Sec7 pixels are uploaded into the atlas and never referenced by a marker — pure upload/memory waste, owner **F** |

**`style.pack` file itself:** demo vendors `Resources/Style/style.pack`; JTM ships a byte copy
placed by `ios/build-scripts/06-packs.sh` from the demo path — there is no JTM-side copy to drift
(audit §2.3). **Trip data files** differ in role, not format: the TRPK reader is the same code
(± D05 inits); demo reads solved trips from `<dataset>.trippack`, JTM reads the same files as
shared *tables* only and synthesises trip rows onboard (§2 P15, D17).

---

## 5. Ranked fix list (by owner) + out-of-scope debug surface

Owners: **A** dark, **B** logo/dot, **F** perf, **G** flicker. Each item cites both sides.
Items 1–3 are the progress made *during* this compare window; the rest are open.

### 5.1 Owner G (flicker)

1. **`beginPass` pooled-buffer race — FIXED in-tree during compare, verify it lands complete.**
   Demo calls it internally (`MetalRailRenderer.swift:237,268,409`); JTM host owns the command
   buffer so it must call the (now public) `beginPass` before `encode` (JTM
   `MetalRailRenderer.swift:234-244`, host `MetalRailHost.swift:950`). Before the fix, every pooled
   buffer looked reusable immediately → CPU overwrite racing GPU reads (icon/label/trip flicker
   and corruption). Action: confirm both halves are committed together (host call without the
   `public` change does not compile; renderer change alone changes nothing).
2. **Trip mesh blanking on key change — FIXED in-tree during compare.** JTM cleared
   `renderer.tripMesh = nil` whenever the key changed; with the exact-mpp key (P12) that is every
   zoom tick, and each change also epoch-cancelled the in-flight build, so trips vanished for
   whole gestures. Demo keeps the previous mesh projecting (`TripLayerModel.swift:193-195`).
   Fixed to keep-bound (`MetalRailHost.swift:499-518`). Remaining related risk is F's (item 8):
   builds still restart (epoch-cancel) on every zoom-tick key change and may starve mid-gesture.
3. **`RibbonCenterlines` strict empty runs (D04)** — JTM:208,299-300 vs demo:190,306-308 fallback
   to `[unshifted]`. Degenerate links may drop out entirely in JTM. Either restore the demo
   fallback or add a counter/log proving empty runs never occur on shipped packs. Owner G
   (missing-segment flicker/gaps), F to measure occurrence.

### 5.2 Owner A (dark)

4. **Period re-apply gap for inactive pack slots (P04)** — `MetalRailHost.swift:392` returns an
   existing coordinator without `applyAppearance`; `:409-414` applies trait changes only to the
   active slot; guard at `:422`. Scenario: create japan+taiwan coordinators (light), toggle dark
   while on japan (taiwan stays light), switch to taiwan → light style rows in dark mode (dark
   casing/text colours wrong). Demo cannot hit this (single coordinator + re-apply on switch,
   `AppModel.swift:175-176,193-198`). Fix is one line: call `applyAppearance(to:)` on the
   existing-coordinator return path too (the guard makes it a no-op when already correct).
5. No other dark deltas found: sheet selection, period rows and casing colours flow through
   md5-identical code (audit §3–4); pixelFormat parity holds (P02). The demo's period *override*
   picker + basemap-appearance forcing (`MapContainerView.swift:206`) is a demo inspector feature
   (§5.5), not a JTM bug.

### 5.3 Owner B (logo/dot)

6. **`stationDotsOnly` consequences are the standing product decision — no fix, listed for
   ownership.** JTM `profile: HostLabelProfile(stationDotsOnly: true)` (`MetalRailHost.swift:397`)
   vs demo default false (D01). Effects: no MultiPOI operator logos, no capsule/overlay art
   switching, orphans draw nothing (`StationLayout.swift:88-104`), shield labels suppressed
   (`LabelLayout.swift:212`). Sec7 atlas upload waste is F's item 9.
7. **Trip-dot placement regime change (D07+D08)** — demo endpoint competition/smooth-attach/
   soft-stitch (`TripScene.swift:105-139,267-315,402-440,751-775`) vs JTM strict lane cuts +
   `stopPoint` reuse (JTM `TripScene.swift:374-412,443,506,541,800-820`). Where demo would snap a
   transfer dot to a serving marker within slack, JTM either cuts on-lane or omits the marker.
   This is the user-visible difference most likely to be reported as "dots in the wrong place /
   missing at interchange". Owner B to decide per-case port vs accept; the JTM comments
   ("never bend that lane") state a deliberate rule, so treat as product decision, not drift.
8. **Label font approximation (D10)** — `.compact`/`.condensed` collapse to `.traitCondensed`
   (JTM `LabelSprites.swift:477-510` vs demo NSFont design names). Glyph widths/metrics differ
   from demo/Apple on iOS; accept, or bundle the two faces. Owner B.

### 5.4 Owner F (perf)

9. **sampleCount 1 vs demo 4× MSAA (P01)** — `MetalRailHost.swift:215,251` vs
   `MetalRailRenderer.swift:67` + `MapContainerView.swift:221`. Documented deliberate (audit §3),
   but it is the largest remaining visual delta (line-edge aliasing). If changed, both JTM sites
   must move together; the renderer resolve path already supports 4. Owner F to decide with
   device captures.
10. **Exact-`tpp` ribbon cache key (D03)** — JTM `RibbonCenterlines.swift:165` vs demo quantised
    key (demo:164-167). Float jitter between camera ticks thrashes `linkRibbons` (4096-entry
    cache flushes whole when exceeded). Quantise the *key* only (geometry can keep exact `tpp`)
    if hit-rate matters. Owner F.
11. **Trip key exactness + rebuild starvation (P12/P13)** — exact Double `mapPointsPerPoint`/
    `contentScale` in `TripMeshKey` (`MetalRailHost.swift:136-144,493-496`) vs demo quantised
    `quantZoom`/`contentScaleX4` (`TripLayerModel.swift:15-16,170-171`); plus epoch-cancel of the
    in-flight build on every key change (`:512-516`). During continuous zoom no build can land
    until the gesture pauses (mesh stays bound now, item 2, but stale). Quantise the key like
    demo. Owner F (with G).
12. **Wasted label rasterisation while network hidden (P09)** — JTM `MetalRailHost.swift:960-965`
    updates sprites with `true,true` regardless of `showsNetwork` (quads gated later at `:972`);
    animator ticks unconditionally (`:918`). Demo gates both (`MapContainerView.swift:605,648-651`).
    Gate the update + tick on `showsNetwork` (keep the `true,true` content once visible). Owner F.
13. **Sec7 mpoiArt atlas upload under `stationDotsOnly` (§4)** — `StationIconRenderer:109` appends
    all operator groups into the atlas on both trees (identical code); JTM layout never emits
    those markers. Skip the append (or the whole sec7 index) when the profile is dots-only.
    Owner F.
14. **Display-link 120Hz preference (P05)** — `MetalRailHost.swift:317` + plist key vs demo's
    unforced link. Correct for ProMotion smoothness, but the tick runs `coordinator.frame` +
    camera reads at up to 120Hz whenever unpaused; pause rule (P06) bounds idle cost. Owner F
    to confirm no thermal/perf regression vs a 60Hz cap on non-ProMotion-scrolling content.

### 5.5 Explicitly out of scope: demo-only debug/showcase features (do not port unless user-visible)

These exist only in the demo tree (D21/D26, §2 P11/P17) and have **no JTM counterpart by design**.
Listed so they are not mistaken for missing features in future audits:

- `hiddenLines` per-line hiding, `showRibbons/showMarkers/showStationLabels/showLineLabels`
  draw-filter toggles, `animateLabels` toggle (`Types.swift:940-943`, `ContentView.swift:188-199`,
  `MapContainerView.swift:626-636`).
- `routeTypeOverride`, `styleZoomBias` (fed into every demo `readCamera`, `MapContainerView.swift:340`),
  `mergeDisableMask`, `debugTopology` + `LabelLayerView` CG overlay, `idlePrefetch` (P06).
- Inspector toggles for `increaseContrast`, `language`, `labelScaleFactor`, `mergedLineNames`,
  `separateStations`, `smoothCorridorJoins`, and the **period override** picker (P04/P17) —
  JTM inherits their defaults (P17) but exposes no UI.
- `PerfMode.swift` (`--perf` scripted camera driver + timing records), `Automation.swift`
  (capture-plan runner), HUD/inspector strings, hit-test selection into RenderSettings.
- Gesture/camera player showcase: itinerary JSON loading, variant/date/fallback pickers,
  `ItineraryReframe` spring animation, `presentTripChange` sub-point zoom nudge
  (`MapContainerView.swift:506-515`), auto-reframe on selection change (`TripLayerModel.swift:61-81`).
- `MapFrameHook` private-API swizzle (D22) — JTM's MTKView sibling is the deliberate replacement.

### 5.6 Solver items with no A/B/F/G owner (product decision required)

From §3: (a) no `suspect_detour` rejection — JTM emits detour routes demo would refuse;
(b) no ambiguity signal to callers; (c) `sameStation` success vs demo `impossible`;
(d) era handling limited to pack validity rows vs demo dated-network epochs. None of these is a
copy mistake; each needs a product decision before any fix is attempted. Suggested owner: the
PackTripSolver product owner (JTM RailCore routing), not the four running fix agents.

---

## Verification

Static only: file inventories and md5-identity inherited from `style-transfer-audit-2026-12-12.md`
§2 (29+6 identical files, 5 identical shaders — not recomputed); all diffs above from `diff -u` /
difflib on the current working trees; every cited line re-grepped at 2026-12-12 00:26 EST.
Caveat: `MetalRailHost.swift` and JTM `MetalRailRenderer.swift` were edited by running agents
during the compare (mtimes 00:24–00:25); items 1–2 in §5.1 describe fixes observed landing in-tree.
No builds, no simulator, no screenshots were run for this register.
