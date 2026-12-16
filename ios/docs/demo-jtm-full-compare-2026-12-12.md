# Demo vs JTM full compare — Phase 1 (static) + Phase 2 visual protocol (deferred)

Date: 2026-12-12. Status: **Phase 1 only — visuals deferred.**

A redirect arrived mid-task: "static code comparison FIRST, no computer
control this stage… no screenshots until user lifts this stage." Work
stopped at that point. Consequences, stated plainly:

- No further build, launch, or GUI control was performed after the
  redirect. Any app instance started before it was left untouched
  (not driven, not terminated by this task).
- Captures taken before the redirect exist in the session temp dir
  (`…/T/opencode/full-compare-2026-12-12/`, plus a fresh demo build in
  the demo repo's `build/FullCompareDD`). They are **set aside, not used
  as evidence below**, and must be retaken/discarded per the Phase 2
  protocol when the stage is lifted. Do not cite them.
- Pre-existing JTM evidence shots (`jtm-mac*.png`, listed in §4) were
  only *read as files* for scale-bar tick positions in §4; that is
  static file analysis, and Phase 2 will re-derive them anyway.
- The exhaustive code/data register is owned by the dedicated
  static-compare agent (`ios/docs/static-code-compare-2026-12-12.md`,
  not present at time of writing). This file does **not** duplicate it:
  §2–§3 cover only (a) host-logic behaviour the register is likely to
  miss (tick/pause/label cadence/trip scheduling), (b) the Phase 2
  visual protocol, and (c) fix recommendations to the owning agents.
- Line numbers are as read on 2026-12-12 ~00:25. `MetalRailHost.swift`
  was being edited concurrently by its owning agent during this task
  (mtime moved while reading; e.g. the animator tick moved ~28 lines).
  Re-grep before applying any fix.

Repos: demo `/Users/sager/GitHub/transit-style-test-app`
(symlink-canonical `/Users/sager/GitHub/JTM/transit-style-test-app`),
JTM `/Users/sager/GitHub/JTM-iOS-App`. Read-only: no app sources edited
by this task. No simulator used at any point.

## 1. Static invariants (pointer only — register owns the proof)

Already established by `style-transfer-audit-2026-12-12.md` and
`apple-dark-style-re-2026-12-12.md`; not re-derived here:

- `style.pack` byte-identical demo↔JTM (md5 `70a95b50931b676415131ec68973d2d1`);
  style-resolution/render code and all five shaders md5-identical except
  the documented intentional divergences.
- JTM tree already contains the sRGB drawable fix
  (`MetalRailHost.swift:204-205`, `colorPixelFormat`/renderer =
  `.bgra8Unorm_srgb`, demo parity `MapContainerView.swift:221`) and the
  per-coordinator dark-period guard (`MetalRailHost.swift:407-411` at
  read time; now ~:420s after concurrent edits — re-grep). Phase 2 must
  still *verify these visually*; static presence ≠ pixels proven.
- Remaining known intentional deltas: `stationDotsOnly`
  (`MetalRailHost.swift:385`/now :397), `sampleCount 1` vs demo 4
  (`MetalRailHost.swift:209,245`/now :215,251;
  `MetalRailRenderer.swift:67`), basemap dimming (JTM-only, under the
  Metal layer), no @3× sheet/art (shared).

## 2. Host-logic behaviour deltas (the register-miss candidates)

Demo host = `Sources/TransitStyleTestApp/MapContainerView.swift`
(`OverlayHostView`) + `TripLayerModel.swift` + `AppModel.swift`.
JTM host = `ios/RailMap/Map/MetalRailHost.swift`. Shared core
(`RenderCoordinator.frame/labels/tick`) is identical; everything below
is host scheduling/encode behaviour around it.

### 2.1 Tick loop and encode path

| Aspect | Demo | JTM | Effect |
|---|---|---|---|
| Encode site | Only inside MapKit's present hook (`draw(camera:into:)` :454-473,:641-669), into MapKit's own drawable with the **frame's** camera (`mapCamera` captured at drawable-take :447-451). Lines/dots/labels cannot be on a different refresh than the basemap. | Encode in the tick itself (:935-972 at latest read) into a sibling `MTKView` drawable, clear+store pass, with `encodeCamera = readCamera() ?? camera` **re-read immediately before encode** (:935). | JTM lines are glued to the newest probe camera while the basemap texture is MapKit's last presented frame — during a fast pan the two can disagree by a tick's motion (the re-read comment at :928-934 acknowledges the trailing problem it trades against). Demo's mismatch is impossible by construction. Prime flicker-hypothesis #1 for the flicker owner: sibling layer compositing + per-tick clear + encodeCamera ≠ presented basemap camera. |
| Overlay-change wake | If overlay dirty but MapKit hasn't drawn for >2/60 s, tick re-sets MapKit's own camera to elicit a frame (`requestMapFrame` :501-504). | No equivalent: the sibling MTKView needs no MapKit frame. | Equivalent intent, different mechanism. JTM encode is skipped entirely if `metalView.currentDrawable` or a command buffer is nil (:938) — `overlayDirty` then stays set (see 2.3). |
| Frame request on trip-only change | `presentTripChange` (:508-515): sub-point zoom ×1.001, restored after the updated mesh presents (:458-471), because MapKit suppresses frames for an unchanged camera. | Not needed (own drawable); landing sets `overlayDirty` + `resume()` (:666-667). | JTM cleaner here; no camera jiggle. |
| Tick order | frame → trip-mesh schedule → labels schedule → animator `tick` → HUD → pause check (:549-623). | frame → labels schedule → animator `tick` → trip schedule → encode → pause check (:853-987). | Animator-vs-labels order is the same (labels staged, then animator advances). Trip scheduling position is immaterial (snapshot inputs). No delta claimed. |
| Display link rate | Plain `CADisplayLink` (.common) (:165-167) — display refresh. | `preferredFrameRateRange 60…120, preferred 120` (:317). | On a 120 Hz Catalyst display JTM ticks at 120 Hz while the demo follows the display; label/animator cadence in wall-time is identical (dt-based), but JTM does 2× the idle-ish tick work during motion. Perf/battery note, not a pixel delta. |
| Frozen/off modes | `overlay=off` (MapKit only) and `=frozen` (cached overlay, live camera, no coordinator work) return early in tick (:535-546). | None. | Demo-only debug/perf surface; no product delta. |

### 2.2 Pause / resume

| Aspect | Demo | JTM |
|---|---|---|
| Pause rule | `!cameraChanged && !frameChanged && !labelsDirty && !labelPassInFlight && !animating && !overlayDirty && coordinator.isIdle` (:619-620). | Same **plus `!tripBuildInFlight`** (:984-985). |
| Idle wake after pause | Only if `debug.idlePrefetch` (debug flag, default off): one wake 1.05 s after settle (:405-408). Otherwise the link stays paused until an event resumes it. | **Unconditional** one-shot wake 1.0 s after every pause, UUID-guarded (:834-844); `resume()` clears the token (:810-811). The link therefore wakes ~1 Hz forever at idle (one tick, re-pause, re-wake). Harmless visually (nothing dirty ⇒ no encode) but it is a permanent backlight/CPU heartbeat the demo does not have. |
| Trip-build spin | Pause does not wait for trip builds; the landing callback resumes the link and forces a MapKit frame (`presentTripChange`), so a landed mesh becomes visible even from paused. | While a compile/build is in flight the link **never pauses** (:984), so during a long batch compile (solver + tessellation, off-main) the main thread ticks at up to 120 Hz doing `frame()` polls with no encode. Landed mesh resumes+dirties similarly (:666-667). |
| Resume sources | camera-change delegate callbacks (:731-732), `onWorkFinished` (:200-202), sprite raster ready (:125), trips `objectWillChange` (:127-131), layout/backing change (:138-184), `bindModel`, label landing (:600). | Gesture sensors pan/pinch/tap (:259-261, non-consuming :252-262/:944-948), KVO on `region` (:272), layout (:294-299), trait appearance (:277/:397-403), `onWorkFinished` (:386-388), sprite ready (:234-239), trip landing (:667), pack load (:345). Delegate slot belongs to JTM's Coordinator, hence sensors+KVO instead of delegate resumes — documented at :45-49. |
| dt after pause | `lastTick=nil` on pause ⇒ next tick `dt=0` (:398-403,:528). | Identical (:809,:846). |

Stuck-spin edge (both, different shape): if `overlayDirty` can never
clear — demo: MapKit never presents again; JTM: `currentDrawable`
stays nil — `willPause` stays false and the link spins indefinitely.
Demo mitigates via `requestMapFrame`; JTM has no mitigation in the
tick (the 1 s wake does not clear `overlayDirty`). Flicker/perf owner:
consider clearing/logging after N failed encodes, or excluding
`overlayDirty` when no drawable exists.

### 2.3 Label cadence

Both hosts implement the demo H-12 rule identically in structure:
dirty on camera/frame change, single pass in flight, staged on the
coordinator's label queue, gated `!cameraChanged || now-lastLabelTime
>= 0.12`, generation/epoch guard on landing (demo `generation`
:594-597; JTM `labelEpoch` :872-880). Real deltas:

1. **Animator gating when the network is hidden.** Demo:
   `animating = showsNetwork && coordinator.tick(...)` (:605) — with
   "All lines" off the label animator freezes (dt still advances, so
   no jump on re-show; alphas simply stop where they were). JTM calls
   `coordinator.tick` **unconditionally** (:918): fades keep running
   unseen while `showsNetwork == false`; on re-show, label alphas are
   wherever the hidden animation left them. Visual delta: labels can
   pop/fade differently after toggling the network off/on.
2. **Work while hidden.** JTM still runs the full label pass and
   `spriteComposer.update(...)` with `showStations/showLines: true`
   (:962-965) every encode, then discards the quads
   (`labels: showsNetwork ? … : []`, :972). Demo gates sprite content
   by `debug.showStationLabels && trips.allLines` (:650-651) at
   update time. CPU-only delta in JTM (rasterisation continues while
   hidden); also means JTM's `labelsDirty` bookkeeping runs while
   hidden, demo's is forced false (`labelsDirty = showsNetwork && …`
   in both — actually identical there).
3. **Landing resume.** Demo completion calls `resume()` (:600); JTM
   deliberately does not (:892-895 comment) because `willPause`
   already excludes in-flight passes. Behaviourally equivalent —
   the link cannot pause mid-pass in either host. Not a delta; noted
   so Phase 2 doesn't chase it.
4. **Dirty sources.** Demo also dirties labels on trip-settings
   changes (:560 `tripSettingsDirty`); JTM on network-visibility
   toggles (`setTripInputs` :420-425) and appearance changes (:398).
   Appearance: demo `bindModel` sets `labelsDirty` (:207); JTM
   `appearanceChanged` does (:398). Equivalent coverage.
5. **Encode-time re-placement.** Both re-place the held
   `LabelLayoutResult` against the live camera at draw/encode time
   (demo :648-651 with the present camera; JTM :962-965 with
   `encodeCamera`). Labels therefore track pans before new passes
   land — in both. The JTM encodeCamera caveat from §2.1 applies.

### 2.4 Trip scheduling (largest static delta found)

Demo (`TripLayerModel.scheduleUpdate` :196-243, driven from tick
:562-586):

- Cache key (`TripCacheKey` :12-24): `viewId`, `tileZoom`,
  **`quantZoom = round(styleZoom*8)`** (0.125-zoom buckets, ~9% width
  steps), `contentScaleX4`, `dark`, `selected`, `allLines`,
  `included`, `middleStations`, `directionArrows`,
  `separateStations`. Cache hit = key equal **and** padded build rect
  covers the visible rect (:204-212) ⇒ O(1) reuse through pans and
  fine zooms.
- During a rebuild the **previous mesh keeps drawing**, projected by
  GPU uniforms with the live camera (`currentMesh` lock-read :113-119;
  comment :193-195). Rebuild runs on a serial `tripQueue` (:89); epoch
  checked pre-build and on landing (:224-241).
- Tick-side gating: refresh only on `tripSettingsDirty ||
  finishedReframe || (canRefresh && needsMesh)` where
  `canRefresh` throttles to 30 Hz during itinerary reframes and
  `needsMesh = cameraChanged || frameChanged || currentMesh==nil`
  (:562-564). `presentTripChange` forces visibility of trip-only
  changes (§2.1).
- Data: precompiled `TripScene` straight from the region `.trippack`
  (no host-side solver); `canonicalItinerary`, middle-stations and
  arrow switches are mesh-build parameters.

JTM (`scheduleTripMesh` :481+, tick call :924):

- Cache key (`TripMeshKey` :136-144): `packName`, `viewId`,
  `tileZoom`, **`mapPointsPerPoint` (exact `Double`), `contentScale`
  (exact)**, `dark`, `tripRevision`. The comment at :134-135 is
  explicit that fractional zoom changes displaced-lane coordinates.
  Consequences the register should record:
  1. **Any zoom change, however small, changes the key.** There is
     no quantized-zoom reuse analogous to `quantZoom`.
  2. **The held mesh is discarded immediately on key change**:
     `if key != lastTripMeshKey, renderer?.tripMesh != nil {
     renderer?.tripMesh = nil; … }` (:492-498 at latest read).
     Trips therefore **blank during every zoom rebuild** and only
     reappear when the batch lands. The tick comment at :920-921
     ("the held mesh stays bound until the new one lands") describes
     the *same-key* case only — it does not hold across a zoom.
     This contradicts the demo behaviour and is a concrete
     flicker/blanking root cause (flicker owner). It also fires on
     **selection change alone** (selection is folded into
     `tripInputsSignature` → `tripRevision`, :449-461): changing the
     selected train clears all trips until the rebuild lands.
  3. **Continuous zoom starves landing**: each tick's new key ≠
     `inFlightTripKey` ⇒ epoch bump + fresh `Task.detached`
     (:497-501,:571-580); superseded sessions abandon at the next
     per-trip check (:589). A build can only land after zoom settles.
     Demo has the same starvation shape in principle, but its
     0.125-quantized key + covered-rect reuse means most fine-zoom
     ticks are cache hits and the old mesh never blanks meanwhile.
  4. There is no 30 Hz moving-mesh throttle; `scheduleTripMesh` is
     called every tick when a frame exists (:924), relying on the
     key+coverage guard (:503-507) to early-return. Cheap when
     settled, churny (detached-task spawn per tick) while zooming.
- Compile pipeline (no demo counterpart): fingerprint cache seeded
  from the persisted `UserTripTileStore` on the **first schedule,
  on the tick's main thread** (:518-540, synchronous `load()`),
  per-trip solver compile with epoch checks + store appends
  (:588-621), one batched mesh build + single main-thread publish
  (:626-677). A superseded session can still append the outcome it
  just compiled before noticing cancellation (append precedes the
  next epoch check) — idempotent by fingerprint, but Phase 2/flicker
  owner should know detached sessions overlap on the solver lock.
- Mesh parameters are fixed: `middleStations: true,
  directionArrows: false, canonicalItinerary: false, included: nil`
  (:707-708,:775-776) vs the demo's switches. Selection dimming and
  `strokeScale` use whole-set semantics by design (:712-719).
- `dark` comes straight from `traitCollection.userInterfaceStyle`
  (:479-ish) vs demo `model.settings.period` (inspector-overridable).
  Equivalent absent an override; JTM has no override surface.
- Pack switching clears trip state + mesh + epoch (:363-370);
  dataset switch in demo clears cache/epoch too
  (`TripLayerModel.setDataset` :97-110). Equivalent.

### 2.5 Appearance / period plumbing (host side)

- Demo: effective-appearance → `AppModel.setAppearance` (async hop,
  :176-179) with inspector override (`periodOverride`, :201-204);
  `bindModel` reapplies on every settings change (:206-207).
- JTM: trait-change registration (:277) → `appearanceChanged` →
  per-coordinator guard `coordinator.settings.period != period`
  (:407-411 at first read). Both correct in current trees; the
  historical host-wide-scalar bug is already fixed (see §1). No
  Phase 1 delta beyond: JTM applies **only to the active slot's**
  coordinator at trait-change time (:399-401) — an inactive slot's
  coordinator is corrected lazily at creation/`renderCoordinator`
  (:390 `applyAppearance(to:)`) or on becoming active... note
  `renderCoordinator(containing:)` returns the cached coordinator
  at :380 **without** re-applying appearance; correction relies on
  the trait-change having hit it while active, or creation-time
  apply. A pack first activated *after* a trait flip, whose
  coordinator was created before the flip while inactive, is the
  residual edge — the guard makes it one `update` away from correct
  on next trait change, but Phase 2 (dark-only task) should verify
  period per pack if a Taiwan/HK view is ever added. Flagged for
  the dark-style owner; not a Japan-view delta.

### 2.6 Pack/coordinator selection

- Demo: one coordinator per dataset (inspector switch; `generation`
  guard :195-204).
- JTM: per-pack slots built lazily by camera-centre containment,
  japan fallback (:353-392). Crossing a pack boundary mid-pan drops
  frame/camera/labels/trips (:358-378) — a visible pop the demo
  cannot have within one dataset. Japan-only Phase 2 views avoid
  this; record it as a known non-delta for the chosen views.

## 3. Root-cause hypotheses carried into Phase 2 (static, unproven visually)

| # | Hypothesis | Static evidence | Owner |
|---|---|---|---|
| H1 | JTM line colours were raw-linear (now fixed in tree); Phase 2 must confirm sRGB pixels, esp. mid-value channels (JR green, Tozai cyan). | `MetalRailHost.swift:204-205` vs demo `MapContainerView.swift:221`; shader contract (register §1.2). | dark-style |
| H2 | Later-created JTM pack coordinators could stick in light period rows (fixed in tree). Japan-first sessions unaffected. | guard now per-coordinator; §2.5 residual edge for inactive slots. | dark-style |
| H3 | At 1× backing, 1–2 pt lines alias/coverage-drop more in JTM (sampleCount 1, direct-to-drawable) than demo (4× MSAA resolve). Colours can match while edge coverage differs — measure run-lengths, not just centre colour. | `MetalRailHost.swift:215,251`; `MetalRailRenderer.swift:67` (demo default 4). | flicker |
| H4 | Trip blanking/flicker during zoom and on selection change: exact-mpp key + immediate mesh nil (§2.4). | `MetalRailHost.swift:136-144,449-461,492-498` vs demo `TripLayerModel.swift:12-24,113-119,193-195`. | flicker |
| H5 | Line/label trailing vs basemap during fast pans: JTM encodeCamera re-read vs sibling drawable (§2.1). Settle before capture (protocol §4) or this contaminates stills. | `MetalRailHost.swift:935-972` vs demo :447-473. | flicker |
| H6 | Station-dot/shield/label legibility delta is the intentional `stationDotsOnly` profile, not a style bug. | `MetalRailHost.swift:397` (was :385). | logo/dot |
| H7 | Sheet (1×/2×) selection is correct in both hosts; any width delta at matched mpp/backing must come from H3 quantisation/MSAA, not sheet choice. | demo `AppModel.swift:144-162`; JTM `MetalRailHost.swift:383-384` (now ~:395). | dark-style |

## 4. Phase 2 visual protocol (execute only when the stage is lifted)

### 4.1 Fixtures and constraints

- Fresh demo build from current demo source (xcodegen project present:
  `project.yml` + `TransitStyleTestApp.xcodeproj`, scheme
  `TransitStyleTestApp`). Build into a **separate** DerivedData (e.g.
  demo-repo `build/FullCompareDD`) so running instances are never
  clobbered. Serialized builds: wait-loop on exact-name
  `pgrep -x xcodebuild/swiftc` (≤40 min) before building.
- Launch demo via cua-driver CLI, own session (`full-compare-demo`),
  `creates_new_application_instance: true`, `--dataset japan`.
  Never touch other pids (JTM pid and any pre-existing demo pids are
  other agents' — leave them; identify yours by the fresh pid).
- **Do not relaunch JTM.** Reuse the existing evidence shots in
  `/private/var/folders/rv/5lcwz9x15x77g62q_68lw9w40000gn/T/opencode/jtm-mac*.png`
  (provenance caveat §4.3).
- Dark appearance only (system is Dark; verify per app below).
- No simulator. Demo captures by cua `get_window_state` at native
  resolution (`max_image_dimension: 0`); JTM shots are pre-existing
  files (1024×768). Demo automation (`--automation` plan JSON,
  `Automation.swift`) may be used **only** for the JSON dumps
  (probes/markers/lineStyles) at the same cameras — label its
  screenshots as offscreen-rendered supplementary evidence, never as
  the live capture. (Its composite excludes the MapKit scale bar and
  inspector HUD, so it cannot be the scale/HUD evidence.)

### 4.2 Capture rules (both apps)

1. Native pixels only; record per capture: screenshot px size,
   window pt size (AX bounds), `backingScale = px/pt` (expect 1.0 on
   this 1× main display — verify, don't assume), and
   `pt = px / backingScale` normalisation for every measurement.
2. Settle before capture: ≥2 s after last camera move **and** demo
   HUD `holes = 0, standIns = 0` with label fades rested (animator
   idle). This neutralises H5 (encodeCamera trailing) and fade
   transients. Record the HUD values in the capture sidecar.
3. Appearance source per app, recorded explicitly: demo inspector
   popup value (expect "Follow window (dark)") + system Dark; JTM
   trait = system (Catalyst follows system; dark titlebar/scrim in
   shot). If either app is not dark, stop and fix the environment,
   don't shoot.
4. Match views by **scale-bar length** (§4.4), never by window size
   or screenshot pixels. Acceptance: demo mpp within ±3% of the JTM
   reference mpp (one MapKit bar-quantisation step).
5. Demo navigation: scroll-wheel zoom is anchored at the cursor
   (~+0.138 styleZoom per notch measured pre-redirect — re-measure
   per session) and drag pans; iterate: zoom-at-target → measure
   bar → adjust → pan target to map centre → settle → capture.
   Record final HUD `styleZoom / style floor / Z_256 / L_sel→L_tile /
   mpp / viewportPt / @scale` from the screenshot (crop) per view.
6. JTM styleZoom: first try AX static text `railMapRenderStatus`
   (`RailMapView.swift:368` accessibility id; text is diagnostics
   `status`). If it carries no zoom field (likely — it carries
   render stats), compute
   `styleZoom = log2(78271.6 · cos(lat°) / mpp_m)` with
   `mpp_m` from the bar (§4.4), and cross-check `floor(styleZoom)`
   against observed sheet widths. State which source was used.

### 4.3 View list (exact)

mpp targets below are derived from the JTM shots' bar tick-centre
positions (measured on the files; x-centres of tick labels, bar
origin x≈401–403 in all 1024-px shots). `78271.6·cos(lat)` =
m-per-pt at styleZoom 0 for the view latitude. Demo `Z_256 =
styleZoom + 1` (automation plans and `jumpTo` use selectionZoom;
`MapContainerView.swift:235-243`).

| View | JTM reference (existing file) | Bar (labelled) | Bar length | Target mpp | Centre (lon, lat) | Demo styleZoom target | Floor/tile expectation |
|---|---|---|---|---|---|---|---|
| V1 Japan (country) | `jtm-mac4-tokyoA.png` (post-fix series, 00:14) | 0–125 km | ≈79 px (ticks 401→480) | ≈1580 m/pt | 138.8, 37.8 | ≈5.30 (Z_256 ≈6.30) | floor 5 |
| V2 Tokyo Stn street-wide | `jtm-mac2-tokyoF.png` (**pre-sRGB-fix**, 00:02 — geometry valid, colour stale) | 0–50–100–150 m | ≈112 px (401/438/472/513) | ≈1.34 m/pt | 139.767, 35.681 (Tokyo Stn) | ≈15.53 (Z_256 ≈16.53) | floor 15 |
| V3 Tokyo throat close (parallel corridor) | `jtm-mac2-tokyoG.png` (**pre-fix**, 00:03) | 0–50–100 m | ≈139 px (401/467/540) | ≈0.72 m/pt | 139.767, 35.681 | ≈16.42 (Z_256 ≈17.42) | floor 16, tile may draw 15 (L_dl rule — record HUD) |
| V3b Shinjuku throat (supplemental, **demo-only — no JTM match exists**) | — (JTM `jtm-mac3-dbl6.png` is 32.9 m/pt, different scale) | target demo bar 0–100–200 m ≈ JTM V3 mpp | — | 0.72 m/pt | 139.699, 35.689 (Shinjuku) | ≈16.42 | as V3 |
| V4 Dense interchange (Nihombashi/Akihabara) | `jtm-mac3-dbl8.png` (00:08 — **provenance ambiguous**: after the 00:07:51 source fix, before the 00:14:23 binary mtime; treat colour as suspect, geometry valid) | 0–500–1,000 m | ≈137 px (401/467/538) | ≈7.3 m/pt | 139.785, 35.683 (Nihombashi) | ≈13.09 (Z_256 ≈14.09) | floor 13 |

Secondary references (labelled stale/secondary, not measured views):
`jtm-mac4-fit.png` (0–500 km, ≈140 px ⇒ ≈3570 m/pt, East-Asia fit),
`jtm-mac3-dbl6.png` (0–3.75 km, ≈114 px ⇒ ≈32.9 m/pt, metro-wide),
`jtm-mac3-dbl9.png`/`jtm-mac3-tokyoH.png` (0–500 m, ≈128 px ⇒
≈3.9 m/pt, Nihombashi close),
`build/baseline/TransitStyleTestApp.app` demo shots (Dec 3 build —
stale, secondary only).

Per-view content requirements (fail the capture if absent):
V2 must show Keiyo (E–W green, south), Shinkansen (blue diagonal),
Yamanote (green loop, west of station tracks), Marunouchi (red)
crossing inside one frame. V3 must show the Shinkansen multi-track
throat north of Tokyo Stn parallel to Yamanote/Keiyo. V4 must show
≥3 interchange stations with ≥3 lines each (Nihombashi, Akihabara
or Hatchobori cluster). V1 must show all four main islands.

### 4.4 Scale-bar measurement (PIL, on the capture files)

1. Crop the bar ROI (JTM: y≈12–45, x≈380–620 in the 1024-px shots —
   numbers y≈15–28, pill y≈38–41, pill origin x≈402; demo: top-left
   map corner, pill row below the numbers — locate per capture by
   searching for the long horizontal grey/black pill run).
2. Tick positions = x-centres of the numeric tick labels (bright-text
   column groups in the numbers row), cross-checked against pill
   segment transitions in the pill row. Total length = last tick
   centre − first tick centre (±2 px). `mpp = labelled_total /
   total_px` (then ÷ backingScale for m/pt).
3. Report bar length in **pt** (`px/backingScale`) alongside px —
   the table's width column is pt-normalised, so bar pt is the
   matching invariant.

### 4.5 Attribute sampling (PIL on screenshots)

Line probes (per line type: Yamanote green, Keiyo green, Shinkansen
blue, Chuo orange/green, Marunouchi red, Ginza orange, Tozai cyan,
Oedo magenta — whichever the view contains):

- Demo probe points come from the automation dump `probes[]`
  (`viewPt`, `normalView`, `expectedHalfWidthPt`, `fillHalfWidthPt`,
  `color` — `Automation.swift:660-730`): exact geographic segments,
  no eyeballing. Dump `lines[]` gives per-line `fill/stroke/outer`
  (pt), `fillColor/casingColor/accentColor` hex, dash — the expected
  values the pixels must match.
- JTM probe points: transform the same segment's map point into the
  JTM image via centre alignment (JTM map centre = screenshot centre
  (512,384) of the 1024×768 shot; the Upcoming panel overlays the
  left ~360 px but does not move the map centre) and the bar-derived
  mpp. Verify by local search (±6 pt) for the expected hue family.
- Transect: sample perpendicular to the line (demo probe normal;
  JTM: local line direction from the dump geometry) from −8 pt to
  +8 pt in 0.5 px steps. Classify runs against the basemap: outer
  run = casing (record colour = median of run, width pt), inner run
  = fill (colour, width pt), total = outer width. Report
  **casing px/side** (= (total−fill)/2, in pt), fill pt, total pt.
  Centre colour = median of the central 3 px.
- sRGB regression test per probe: count pixels within ±6 of the
  linear-bytes triplet of the expected sRGB fill (e.g. JR green
  #008946 → linear #003F0F). Nonzero ⇒ H1 still live.
- Dash: along-line run lengths of fill-colour vs gap on Shinkansen
  (patterned pass), in pt.

Station dots (per view: ≥5 isolated markers + Tokyo/Nihombashi
multi-line markers):

- Demo truth: dump `markers[]` → `anchor`, `radiusPx`, `dots[]
  (extentPx, color, hidden)`, `icon/kind/mode/sizeGroup/atlasKey`,
  `multiPOIIcons`, `ring` hex (`Automation.swift:636-656`).
- Pixels: blob bounding box of the marker-coloured connected blob at
  the anchor (±15 pt window) → diameter pt (w,h separately);
  centre px = fill colour; px at 0.8·radius on the ring = ring
  colour; shape = `area/(w·h)` (≈0.78 round, ≈1.0 square) + w/h
  aspect (capsule/elongated icons). Classify each JTM blob as
  dot / shield / logo / capsule.
- Counts (not impressions): markers with any shield/logo art in
  demo (`multiPOIIcons` non-empty or logo atlasKey) vs classified
  non-dot blobs at the corresponding JTM anchors. The delta is the
  `stationDotsOnly` profile (H6) — measure its size, don't relitigate
  the decision.

Labels:

- Demo truth: dump `labelTextStyles[]` (`sizePt`, `haloWidthPt`,
  `textColor`, `halo` hex — `Automation.swift:298-322`).
- Pixels: for 3 named stations per view, glyph cap-height px→pt of
  the station-name text nearest the anchor; halo = light/dark fringe
  width around glyphs on the transect through a horizontal stroke.
  Line-name labels: present/absent per line (curved MOD-1 labels in
  demo vs JTM).

Per-capture code-level record: demo HUD (styleZoom, floor, Z_256,
L_sel→L_tile, mpp-mapPoints, viewportPt, contentScale, keys/items/
markers, holes/standIns) + automation dump camera block
(`contentScale`, `selectionZoom`, `tileZoom`) at the same camera;
JTM bar-derived mpp/styleZoom (§4.2.6) + sheet inferred from widths
(1× vs 2× table values differ per register §5.2 — state inference).

### 4.6 Attribute table skeleton (fill in Phase 2; Δ = demo − JTM)

One row per attribute per view; numbers pt-normalised. Columns:
`View | Attribute | line/station | Demo (value, source: live/auto) |
JTM (value, source: file) | Δ | Sheet/floor/tile (demo·JTM) |
Hypothesis (§3) | Owner`.

Skeleton rows (repeat per view V1–V4, V3b demo-only flagged):

- line fill RGB — Yamanote / Keiyo / Shinkansen / Chuo / Marunouchi /
  Ginza / Tozai / Oedo (as visible)
- line casing RGB; casing width pt/side; fill width pt; total pt;
  dash period pt (Shinkansen)
- station dot diameter pt; dot fill RGB; dot ring RGB; shape
  (aspect, fill-ratio); shield/logo present (count)
- station label size pt; label halo pt; line-name label present
- styleZoom; floor; tileZoom; sheet (1×/2×); contentScale/backing
- edge coverage: transect run-length stability vs expected pt width
  (H3 MSAA proxy: fraction of transect samples at full fill colour)

## 5. Fix recommendations (to owning agents; static, pending Phase 2 proof)

**Flicker owner**
1. Quantize the JTM trip key like the demo (`quantZoom =
   round(styleZoom*8)`, `TripLayerModel.swift:170`) instead of exact
   `mapPointsPerPoint`, and **stop nil-ing the held mesh on key
   change** (`MetalRailHost.swift:492-498`) — keep the previous mesh
   bound until the new one lands, as demo does
   (`TripLayerModel.swift:113-119`). Selection-only changes
   (`tripRevision`, :449-461) should likewise not blank the mesh.
   Expected effect if H4 holds: no trip blanking across fine zoom or
   selection toggles. Regressions to watch: displaced-lane offsets
   during continuous zoom (the exact-key comment :134-135) — the demo
   accepts the ≤0.0625-zoom-staleness of its quantized key because
   GPU uniforms reproject per frame; JTM's mesh is MapPoint-space
   (`TripMesh` offsets are recomputed at build), so verify lane
   alignment visually at V2/V3 before adopting.
2. Reconsider `!tripBuildInFlight` in `willPause` (:984): it keeps a
   120 Hz link spinning for the whole compile. The landing callback
   already resumes+dirties (:666-667), so the demo rule (pause
   regardless of builds) is safe to adopt.
3. The unconditional 1 s idle wake (:834-844) makes JTM tick at 1 Hz
   forever at rest. Gate it like the demo (only when a re-check is
   actually needed, e.g. programmatic camera moves via KVO already
   resume) or drop it and rely on KVO/sensors/`onWorkFinished`.
4. Guard the stuck-spin edge: if `currentDrawable` is nil, don't let
   `overlayDirty` keep `willPause` false forever (§2.2).

**Dark-style owner**
5. Verify §2.5's inactive-slot edge: `renderCoordinator(containing:)`
   returns a cached coordinator without re-applying appearance.
   Apply the per-coordinator guard on *activation* as well as at
   creation, or accept and document. No Japan-view impact expected.

**Logo/dot owner**
6. No code change implied by this audit. Phase 2 will quantify the
   `stationDotsOnly` delta (dot diameter/shape, shield/logo counts,
   label presence) per §4.5 so any future profile decision is made
   on measured sizes.

## 6. What Phase 1 does not claim

- No pixel claims. Every hypothesis in §3 is static-only until
  Phase 2 executes §4.
- No statement about the pre-redirect captures (§0) — set aside.
- JTM colour evidence from `jtm-mac2-*` (pre-fix) and the ambiguous
  `jtm-mac3-*` shots is **not** usable for fill/casing colour claims
  in Phase 2; those files are geometry/scale references only.
  Post-fix colour references currently exist only at country zoom
  (`jtm-mac4-*`). If Phase 2 needs post-fix JTM street-level colour,
  that requires lifting the "do not relaunch JTM" constraint —
  flag it, don't work around it silently.

