# Pan flicker — root cause and fix (2026-12-12)

Scope: `MetalRailHost.swift` tick/pause/resume/labels sections, one access
change in `MetalRailRenderer.swift`, ProMotion plist keys in
`project.pbxproj`. Static analysis + unit tests only (visual pan-sequence
verification deferred to a later explicit stage per user redirect; the
brief CUA exploration before that redirect is not used as evidence here).

## Root cause (primary, deterministic): pooled-buffer reuse race in the sibling-encode path

The demo draws through `MetalRailRenderer.drawOver`, which calls
`beginPass(cb)` (MetalRailRenderer.swift:275): `passIndex += 1` and a
completion handler that advances `completedPass` when the GPU finishes.
Every pooled buffer is only reused once `usedInPass <= completedPass`
(renderer pool :220, `StationIconRenderer.instanceSet`,
`TripLayer.acquireBuffer`) — i.e. never while a command buffer that
bound it may still be in flight.

JTM's host builds its own `MTLCommandBuffer` for the sibling MTKView and
called `renderer.encode(...)` directly. `beginPass` was `private` and
grep-verified to have exactly two call sites (`drawOver`,
`renderOffscreen`) — **neither reachable from MetalRailHost**. So in JTM
`passIndex` and `completedPass` stayed 0 forever, every pool slot
satisfied `usedInPass (0) <= completedPass (0)`, and the first-fit slot
was overwritten (`copyMemory` on shared storage) on the very next tick
regardless of GPU progress:

- station icon **instance** buffer (`StationIconRenderer.swift:285-296`)
- icon **alpha** buffer and label-sprite instance buffer
  (`MetalRailRenderer.pooledBuffer`, used at :389-ish encodeIcons and
  sprites.encode)
- trip vertex buffer (`TripLayer.swift:44-72`)

During motion (new frame/markers/alphas almost every tick, GPU
backlog growing), frame N's command buffer executes *after* the CPU
has overwritten its buffers with frame N+1's contents, under frame N's
camera/uniforms. That is exactly the reported triad: markers blink
(next frame's alphas, often 0 for fading-in keys), colours flash wrong
(next frame's instances under this frame's atlas/uniform binding), and
square artefacts (instance quads drawn with mismatched origin/atlas
slice). At rest no new encodes overwrite anything, so the picture is
stable — matching "flickers heavily while panning/moving".

Fix: `beginPass` is now `public` (MetalRailRenderer.swift:244, doc
added), and the host calls `renderer.beginPass(commandBuffer)`
(MetalRailHost.swift:991) before encoding into its own command buffer.
Demo behaviour is unchanged (`drawOver`/`renderOffscreen` still begin
internally); the demo copy of the renderer differs only by the
`RailCore`→`TransitCore` import, so no demo edit was needed.

Coordination note for the white-square owner (`StationIconRenderer` /
`StationLayout`, not edited here): intermittent squares *during motion*
are explained by the instance-buffer overwrite above. If squares
persist in a settled frame (same markers storage, cache-hit path at
StationIconRenderer.swift:275-278), that residue belongs to the
icon-art/layout root cause, not this race.

## Secondary causes found and fixed in the same tick path

1. **Trip mesh cleared on every key change** (pre-fix
   MetalRailHost.swift:486-490): `renderer.tripMesh = nil` whenever the
   key changed, contradicting the call-site comment ("held mesh stays
   bound until the new one lands") and the demo's
   `TripLayerModel.scheduleUpdate` (previous mesh keeps projecting).
   With trips visible this blanked trips per rebuild. Fix: keep the
   held mesh; landing already swaps it (MetalRailHost.swift:689-701).
2. **Pause churn mid-gesture** (hypothesis 1): `willPause` could fire on
   a tick whose probed camera equalled the previous one while a
   pan/pinch was still in progress (MapKit transform not yet updated,
   finger momentarily still). With a sibling MTKView a paused link
   *freezes the overlay over the still-panning basemap* until KVO/a
   sensor wakes it — lag-then-jump churn the demo cannot exhibit
   because it draws inside MapKit's own frames regardless of link
   state. Fix: pan/pinch recognizers now maintain
   `activeGestureCount` (:123, :838-848) and `willPause` requires it to
   be 0 (:1033). Sensors still never consume touches
   (`cancelsTouchesInView = false`, simultaneous recognition).
3. **Labels-landing resume missing** (hypothesis 4, latent): demo
   resumes the link in the label completion
   (MapContainerView.swift:600); JTM relied solely on the in-flight
   term in `willPause`. Added `self.resume()` on landing
   (MetalRailHost.swift:944) for parity.
4. **Unconditional 1 s heartbeat after every pause**: permanent ~1 Hz
   idle ticking. Demo wakes only for LD-5 idle prefetch, once per
   settled camera. Gated identically (MetalRailHost.swift:870): wake
   only if the active coordinator's `debug.idlePrefetch` is on (default
   false in both trees, Types.swift:947; this host never enables it).
   Justification by code evidence, not assumption: every other wake is
   covered (sensors, `region` KVO, layout, `onWorkFinished`, label/trip
   landings, sprite readiness), and the only camera DOF `region` KVO
   cannot observe — heading — is pinned (pitch locked in `init` at
   :242; `RailMapController` forces `heading = 0` on programmatic
   moves; no code path enables rotation on the main map). Pan/zoom/fit
   all change `region`.

## Hypotheses checked, no change (evidence)

- **(2) Marker/label alpha resets in RenderCoordinator**: the files are
  *not* identical (md5 demo `2b9fc859…` vs JTM `027a419d…`), but the
  diff is solely the intentional `stationDotsOnly` profile plumbing
  (stored profile → `buildView` → `StationLayout.Inputs`); `alpha`,
  `tick`, `LabelAnimator` and marker-event emission are byte-identical
  to the demo. `stationDotsOnly` does not suppress marker events
  (LabelLayout.swift:74-90 emits `st:` placed/band/outside regardless;
   profile only gates shields at :212). A station entering the view
  *does* sit at alpha 0 until the next label pass applies its event
  (≤0.12 s cadence while moving, then 0.4 s fade-in) — but the demo
  behaves identically, so this is **known-parity**, left as-is. The
  JTM-only amplifier was the pooled alpha-buffer race above.
- **(3) `prepare` frame swap for ribbons**: safe. `RibbonBuffers.makeTile`
  allocates fresh `MTLBuffer`s per meshKey and creates new style
  textures only when bytes change; in-flight buffers/textures are
  retained by their command buffers. Only the passIndex-pooled buffers
  were unsafe.
- **(4) Label wholesale replacement**: demo-identical semantics
  (`labelResult = result` on landing, re-placed per encode against the
  live camera in both hosts). Pop-in on landing is **known-parity**.
- **(5) Trip epoch rebuilds**: beyond the clear-on-key-change fix,
  see Phase-1 item 1 below. With no trips loaded, `scheduleTripMesh`
  returns at the empty-inputs guard (minus clearing a stale mesh).
- **(6) Drawable clear / skipped encode**: every encode clears to
  transparent and draws in the same pass; a skipped encode (guard at
  MetalRailHost.swift:973, e.g. `currentDrawable == nil` under backlog)
  keeps `overlayDirty` set, blocks pause, and leaves the last presented
  drawable on screen — stale, never blank. Layout changes resize the
  drawable but `layoutSubviews` resumes and the viewport change makes
  `cameraChanged` true. No blank-frame path found. The pre-existing
  `encodeCamera` re-read before encode is preserved untouched.

## Phase-1 full-compare inputs — verdicts

1. **Trip key quantization: applied.** `TripMeshKey.mapPointsPerPoint`
   (exact Double, changed every zoom tick, cancelling in-flight builds)
   replaced by `quantizedStyleZoom = Int((styleZoom * 8).rounded())`
   (MetalRailHost.swift:156, :513), matching demo `TripCacheKey.quantZoom`.
   Coverage logic unaffected: the padded-rect check (:525) still
   governs rebuilds within a quantum and on pans across the padded
   edge (same-key rebuilds proceed once the in-flight build lands).
2. **Pause heartbeat: applied** (see secondary cause 4). Demo-parity
   gate on `idlePrefetch`, once per settled camera via `prefetchWake`.
3. **`!tripBuildInFlight` in willPause: removed.** Verified by code
   path: landing sets `tripMesh`, `overlayDirty = true` and calls
   `resume()` (MetalRailHost.swift:689-701), and the waking tick's
   encode guard passes on `overlayDirty` (:973) — no blank-trip frame.
   Schedule work happens off-main regardless, so the term only spun
   the link at up to 120 Hz during compiles.
4. **Animator gating: applied.** `showsNetwork && coordinator.tick(...)`
   (MetalRailHost.swift:959), demo-identical. On re-show,
   `setTripInputs` dirties labels/overlay and the next pass re-applies
   animator events before completing.
5. **Period residual: applied.** Cached-coordinator return path now
   re-applies appearance (MetalRailHost.swift:408-413);
   `applyAppearance` early-returns when the period already matches
   (:440), so the hot path costs one compare.

## Static-code-compare item 4: RibbonCenterlines strict empty runs — applied (JTM), demo already correct

Diff first: the copies differ structurally in exactly three fallback
sites (plus module names and JTM's intentional exact-tpp cache key,
kept). JTM had (a) no `if runs.isEmpty { runs = [unshifted] }` in the
displaced path, (b) `buildSpine`'s no-valid-pieces guard returning
`runs: []`, and (c) the zero-offset path returning raw `polys` with
`isFullLink: isFull && polys.count == 1`. The demo copy already
implements all three fallbacks — no demo source change was needed;
the restoration is JTM-only, with the demo test below guarding the
baseline semantics.

Fix in `ios/RailKit/Sources/TransitCore/RibbonCenterlines.swift`
(post-fix diff vs demo = module names + exact-tpp `PolyKey`/offset
scale only; demo's separate empty-`pieceIndices` guard is subsumed by
JTM's valid-pieces guard, same return):

- displaced path: `if runs.isEmpty { runs = [unshifted] }` before
  `LinkRibbon(...)` (:188-192 region);
- no-valid-pieces guard: `runs: []` → `runs: [unshiftedPoly]`,
  `isFullLink: false` kept (:207-214 region);
- zero-offset path: demo `finalRuns` form restored
  (`polys.isEmpty ? [unshiftedPoly] : polys`, `isFullLink: isFull`).

Impact path: `TripScene.laneProjection` iterates `lr.runs`
(TripScene.swift:283); empty runs meant no lane point, falling back to
ref/marker projection — trip geometry dropout at tile edges during
pans. The rep-nil path (:246) already had the fallback in both copies.

Test: new `transit-style-test-app/Tests/RailCoreTests/RibbonCenterlineFallbackTests.swift`
— degenerate link (graph link present, tile network pieces removed)
resolves to `runs == [unshifted]`, `primary == unshifted == link
mapPoints`, `isFullLink == false` (guard-site semantics documented in
the test header for all three sites). Verified by construction
against the pre-fix JTM guard (`runs: []` fails the count assertion).
Demo: `swift test --filter RibbonCenterlineFallbackTests` — **1 test
passed**. Demo RailCore sources untouched by this change (Lane suites
unaffected; only the new test file is added there). JTM:
`swift build --target TransitCore` — **Build complete**. The demo
test exercises the demo copy; the JTM copy is verified by build +
diff-equivalence (no JTM-side test added this stage).

Confirmed already-fixed, no action (per compare register):
`beginPass` race (public at MetalRailRenderer.swift:244, host call at
MetalRailHost.swift:991) and period re-apply on cached-coordinator
return (MetalRailHost.swift:408-413) — both landed in this change-set
and verified in-tree above.

## ProMotion (F2)

Evidence over the addition's premise: the 60–120 range at
MetalRailHost.swift:327 is **pre-existing, not this change's edit**
(git diff shows it as unchanged context; this change adds only the
comment above it). So the link already *requests* 120 Hz. What was
missing is the iPhone opt-out: without
`CADisableMinimumFrameDurationOnPhone` in the generated plist, iPhone
display links cap at 60 Hz regardless of the range (repo's own
research docs, `docs/maintenance/2026-11-20-phone-optimisation-research.md`).
Added `INFOPLIST_KEY_CADisableMinimumFrameDurationOnPhone = YES` to
both app-target configs (project.pbxproj:380 Debug, :414 Release) —
the project's existing `INFOPLIST_KEY_*` pattern for its
generated Info.plist. The demo sets neither range nor key and does not
need them: it is a macOS app whose `NSView.displayLink` runs at display
refresh (MapContainerView.swift:165). Note the several other JTM links
capped at 60 (fade links in `MapOverlayStyles`/`RideStationOverlay`,
guarded by `RegressionGuardFadeTickThrottleTests`) are deliberate and
untouched; the plist key lifts the OS cap, per-link ranges still govern.

## Verification (static stage)

- `swiftc -parse` on MetalRailHost.swift and MetalRailRenderer.swift: OK.
- `swift build --package-path ios/RailKit --target TransitCore --target RailMetal`
  (comm-exact wait-loop for other agents' heavy jobs): **Build complete**,
  run after each edit batch.
- Focused existing tests:
  `swift test --filter "RegressionGuardFadeTickThrottle|RegressionGuardLabelMeasureCache"`
  — **6 tests passed** (run twice, before and after the Phase-1 batch).
- Demo regression test (new): `swift test --package-path transit-style-test-app --filter RibbonCenterlineFallbackTests`
  — **1 test passed**; JTM `swift build --target TransitCore` after the
  RibbonCenterlines restoration — **Build complete**.
  No existing tests cover the buffer pools or `beginPass` (grep: no hits
  in Tests) — that gap is how the sibling path lost the invariant.
- Not done this stage: app-target typecheck of MetalRailHost.swift
  (only `-parse`; RailKit package doesn't include it), Catalyst rebuild,
  and any visual pan sequence. The `beginPass` contract now documented
  at MetalRailRenderer.swift:237-243 is the guard against regression;
  a pool/passIndex unit test and the deferred visual sequence are the
  recommended follow-ups.

## Files changed

- `ios/RailMap/Map/MetalRailHost.swift` — beginPass call (:991),
  gesture-tracked sensors + pause guard (:123, :838-848, :1031-1033),
  labels-landing resume (:944), held trip mesh + quantized key
  (:146-156, :498-525), heartbeat gate (:863-880), animator gate
  (:959), appearance re-apply (:408-413), ProMotion comment (:320-327).
- `ios/RailKit/Sources/RailMetal/MetalRailRenderer.swift` — `beginPass`
  made public with the own-command-buffer contract (:237-244).
- `ios/RailMap.xcodeproj/project.pbxproj` — ProMotion plist key, both
  app configurations (:380, :414).
- `ios/RailKit/Sources/TransitCore/RibbonCenterlines.swift` — demo
  empty-run fallbacks restored at all three sites (exact-tpp cache key
  kept). Demo copy needed no source change (already correct).
- `transit-style-test-app/Tests/RailCoreTests/RibbonCenterlineFallbackTests.swift`
  — new regression test for the degenerate-link fallback.

Residual known-parity items (demo-identical, deliberately unchanged):
entering-station alpha-0 until next label pass + 0.4 s fade; label
result wholesale replacement on landing; momentum-tail single-tick
pause possible after gesture end (KVO/sensors recover next vsync;
the demo's frame-hook draw has no equivalent hazard — structural
sibling-MTKView cost, mitigated but not eliminated).

## Station dots during zoom (December 12 follow-up)

The iOS dots-only profile now publishes a complete display snapshot and station
window events together. Metal reprojects the previous snapshot while the next
view lacks home tiles. Graph consumers retain the current frame's indices.
Caption collisions and late label results cannot change ordinary dot opacity.

The Ginza replay at selection zoom 15.96 → 16.03 → 15.96 → 16.03 previously
produced zero markers on every crossing. With the change, Marunouchi Ginza
(st:2180765779891788663) stayed at alpha 1 after its initial fade, including
when the incoming graph had zero markers. The focused ginzaZoomContinuity
Swift test passed on iPhone 17e Simulator. The invocation excluded
TripNoteGeometryTests.swift due to an unrelated compile error at line 271.
The test checks the marker array supplied to Metal and animator state. Pixel
output during a physical pinch remains unmeasured.
