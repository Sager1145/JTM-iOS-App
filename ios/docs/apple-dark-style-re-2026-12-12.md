# Apple Maps dark-mode line style RE — JTM-iOS (Mac Catalyst) vs demo vs installed Maps

Date: 2026-12-12. Scope: network line fill/casing (border) colours and weights,
period (light/dark) plumbing, sheet/art scale selection. Screenshots:
`/private/var/folders/rv/5lcwz9x15x77g62q_68lw9w40000gn/T/opencode/` —
`applemaps-dark-tokyo-search.png` (Maps 500 m), `applemaps-dark-tokyo-wide.png`
(Maps ~1.5 km), `demo-dark-tokyo.png` (demo, Tokyo, selectionZoom 13.5),
`jtm-mac2-tokyoG.png` / `jtm-mac-tokyo8.png` (JTM). Pixel values below are from
pure-python PNG decoding (zlib unfilter) over those captures; capture scale is
1.0 (cua-driver caps long edge at 1366 px for the two large windows).

## Installed Apple Maps (RE reference)

- `/System/Applications/Maps.app`, `CFBundleShortVersionString` **3.0**
  (`CFBundleVersion` 2972.22.9.10.11), bundle `com.apple.Maps`.
- System appearance Dark throughout (no system switch made). Launched in its
  own cua-driver session (`applemaps-re`, pid 10649, window 3718), searched
  "Tokyo Station", zoomed out twice from street level. JTM window untouched.

## Static inputs: identical, ruled out

- `style.pack` MD5 `70a95b50931b676415131ec68973d2d1` — demo canonical
  `Resources/Style/style.pack` == JTM Catalyst bundle
  `RailMap.app/Contents/Resources/style.pack` (and simulator bundle).
- `StylePack.swift` / `RailStyleTable.swift` / `StationIconStyle.swift`
  byte-identical JTM↔demo; `Types.swift` / `RenderCoordinator.swift` differ
  only by the `stationDotsOnly` profile plumbing (audit §7).
- `Period` light=0/dark=1 both sides. Resolved Browse styles (extracted by
  running the shared `RailStyleTable.resolve` over both sheets):

  | query | z | fill light=dark (pt) | stroke/side | casing light | casing dark |
  |---|---|---|---|---|---|
  | rail rt100 a10=14 (3591/3592) | 13 | 2.0 | 0 | #FFFFFFFF | lin #060607FF |
  | rail rt100 a10=nil (3571/3576) | 13 | 1x sheet 1.75 / 2x 1.5 | 0 | #FFFFFFFF | lin #060607FF |
  | Shinkansen rt101 (3595/3600) | 13 | 2.75 (dash 30/30) | 0 | #FFFFFFFF | lin #060607FF |
  | metro rt400 a10=2 (3623/3624) | 13 | 2.3 (both sheets; z15 3.55, z18 8.5) | 1x 1.0 / 2x 0.5 | #FFFFFFFF | lin #060607FF |

  Dark vs light **fill width and fill colour are identical** for rail/metro/
  HSR Browse (fill = feature RGBA linearised, displayed back as the feature
  sRGB colour). Period changes only the casing colour (white → linear
  #060607FF, displayed #2A2A2E), bus/ferry low-zoom fills, and text/icon
  styles. Therefore wrong *fill* hue/thinness in JTM cannot be a period
  selection error.

## Three-way sampled attributes (dark, Tokyo)

| attribute | Apple Maps 3.0 | demo app | JTM (before fix) |
|---|---|---|---|
| Yamanote/JR green core | #00AB63 (station shot), #038644/#058644 family (wide); near-#008946 px = 1910 | near-#008946 = 823 | **zero** sRGB-green px; linear bytes instead |
| Marunouchi red core | #F3363E | bright red cores present | #E8090A (red ch. ≈1.0: linear≈sRGB, looked right) |
| Yurikamome orange | #F5960F | bright orange cores | #E84D02 |
| Tozai cyan | #17A4D6 | cyan cores present | dark blue cores (#1325A9 family) |
| JR-green linear bytes #003F0F (±6) | **0 px** | **0 px** | **tokyo8: 683 px; tokyoG: 1520 px** |
| casing colour (metro) | displayed #2A2A2E family | displayed #2A2A2E (near #2A2A2E = 762) | raw linear #060607 (near = 218 in tokyo8 strip) — too black |
| casing width | metro stroke per table (0.5 pt/side retina sheet) | same table | same table (pt) — width was never the delta |
| station dots / shields | operator logos + named stations at z13+ | MultiPOI logos, line shields (default profile) | ordinary dots only (`stationDotsOnly`, intentional — see verdicts) |
| line-name labels | curved labels along lines | present | largely absent (same profile + label gating) |

The `#003F0F` test is decisive: #003F0F is the *linear* byte triplet of JR
green #088946 (R-42 §3). Demo and Apple Maps contain **zero** such pixels and
hundreds/thousands of the sRGB values; JTM contains only the linear values.
JTM's Metal output was written to a **non-sRGB drawable** (no linear→sRGB
conversion on write), so every mid-value channel rendered dark/muted; only
near-1.0 channels (reds) looked right.

## Root causes

1. **Dominant — drawable pixel format (fixed).**
   `MetalRailHost` created the renderer with
   `(metalView.layer as? CAMetalLayer)?.pixelFormat` — the Catalyst MTKView
   layer format, which is non-sRGB here — so pipelines and drawable agreed on
   `.bgra8Unorm` and linear texel bytes shipped raw. Demo hardcodes
   `.bgra8Unorm_srgb` (`MapContainerView.swift:221`; renderer default
   `MetalRailRenderer.swift:67`). Fix: force sRGB for both the MTKView colour
   pixel format and the renderer (`MetalRailHost.swift:220-221`).
2. **Real but secondary — period applied through one host-wide scalar
   (fixed).** `darkPeriodApplied` was shared across per-pack coordinators:
   a coordinator created later (second pack, or any pack switch) hit the
   guard in `applyAppearance` and kept the default `.light` period forever,
   and the existing-coordinator path on pack switch never re-applied.
   Japan-first Tokyo sessions were unaffected (hence the dark casing visible
   in `jtm-mac-tokyo8.png`), so this was not the screenshot symptom. Fix:
   guard on `coordinator.settings.period` itself (`:439-446`), scalar
   removed, and re-apply on the existing-coordinator return path
   (`:406-414`) — closes static-compare P04's inactive-slot gap
   (`static-code-compare-2026-12-12.md` §2/§5.2 item 4, drafted against the
   pre-fix lines; verified closed in-tree 2026-12-12).
   The shared core path (`update` → revision → RestyleEpoch → restyle →
   tile rebuild, `RenderCoordinator.swift:133-139,186-201`,
   `TileScheduler` pass steps 4/1) was already correct.
3. Basemap dimming is **not** a cause: the 15 % wash (`BaseMapDimming`,
   `.aboveRoads` inside MKMapView) sits under the Metal sibling layer and
   cannot mute Metal lines. Untouched (product constraint preserved).

Light-mode note: fix 1 changes light-mode pixels too — from the same wrong
raw-linear output to demo-parity sRGB, in both periods. Light *period
selection* is unchanged.

## Audit §7 suspect verdicts

1. **`stationDotsOnly` (audit suspect 1): intentional, not a bug.** JTM runs
   `HostLabelProfile(stationDotsOnly: true)` (`MetalRailHost.swift:419`):
   ordinary transitPill dots at every zoom, no MultiPOI operator logos, no
   line shields — a deliberate user divergence from demo/Apple. It explains
   the dot/shield/label legibility delta in the screenshots; it does not
   affect line fill/casing. Not changed.
2. **Hardcoded sheet loaders (audit suspect 2): not a bug.** The loaders are
   constants in both hosts by design — demo: `styleSheet(contentScale: 2/1)`
   (`AppModel.swift:160-161`, plus an eager initial-sheet choice at :156-157);
   JTM: `sheet(contentScale: 2/1)` (`MetalRailHost.swift:417-418`). Runtime
   selection is shared code: `restyleRequest` picks the sheet from
   `RailStyleResources.isRetina(camera.contentScale)` (>1.9) every pass and
   bumps revision on a swap (`RenderCoordinator.swift:186-187`). There is no
   `atlas(contentScale:)`; `atlasKey` is shield-variant only
   (`StationIconStyle.swift:101`), art scale is
   `StationArtwork.artScale` (cs>1→2, at cs=3 the 2× art upsamples).
   JTM camera cs comes from `traitCollection.displayScale` (`:901`), demo
   from `window.backingScaleFactor` (`MapContainerView.swift:339`) —
   static-compare P18/P03 rate these equivalent. On this Mac's main display
   (G272QPF, 2560×1440 logical = **1x**) the demo's own HUD is decisive for
   the AppKit side: **both** the Dec-3 baseline build
   (`demo-baseline-launch.png`) and the Dec-10 Debug build read
   `1831×1224 pt @1x`, styleZoom 12.500/floor 12, mpp 98.510 — a 1831 pt
   viewport cannot fit inside a 1146 pt-wide (2292 px @2x) window, so the
   "2x backing" inference from the 2292×1256 window bounds is a units
   misread (bounds are points; captures are capped at 1366 px). Whether
   Catalyst's `displayScale` trait always equals the window screen's
   backing scale is a runtime question — **deferred** (no computer use
   this stage); statically the two sources are the platform equivalents
   (P18). Moving a window between 1x/2x displays re-triggers via
   `layoutSubviews`→`resume`→tick→`restyleRequest` cs check.
3. **Trip-mesh dark invalidation (audit suspect 3): correct, no fix.**
   `TripMeshKey` includes `dark` (trait-direct, `:513-518`), `viewId`,
   tileZoom, quantized styleZoom and contentScale; a flip changes the key,
   discards any in-flight build by epoch (`:534-539`), and rebuilds from
   the cached compiled *outcomes* (cache stores trips, not mesh) with the
   new dark flag — the held mesh keeps projecting until the replacement
   lands (`:520-528`, current in-tree behaviour). Network styles restyle
   through the coordinator revision path above. Nothing reuses a
   stale-period frame beyond the one transient compose the scheduler is
   designed around. (Static-compare P12 tracks the key-shape divergence
   from demo — exact vs quantized zoom — owner F/G, not a dark bug.)

Also noted (audit §7 / D): `StylePack.shared`'s repo-fallback path is dead
in JTM (no `Resources/Style/style.pack` in the repo), but bundle candidate #1
hits in the app (06-packs.sh copies the demo pack to the bundle root; MD5
verified above). Not a runtime bug; only host-side tests calling
`StylePack.shared` outside a bundle would notice, and JTM's don't.

## Retina vs non-retina (added investigation)

- **Sheets:** 1x sheet = `default-58550`, retina = `default-65117@2x`
  (both in the one `style.pack`). Fill widths are mostly pt-invariant
  across sheets (metro400/rail-a10=14/HSR identical z12–18; rail-default
  and metro-default records differ slightly, e.g. rail-default fill
  1.75 pt (1x) vs 1.5 pt (2x) @z13). The systematic sheet difference is
  the metro/bus casing stroke: 1.0 pt/side (1x sheet) vs 0.5 pt/side
  (2x sheet) — on matched displays both render 1.0 px/side.
  Within a sheet, widths are pt and zoom-floor based; the shader
  (`TransitLine.metal:3-4,45`) expands by `halfWidth[pt] × tilePerPoint`
  and the projection cancels `tilePerPoint`, so on-screen px =
  pt × contentScale via `viewportPx`. Dash period is px-based by design
  (`ProceduralTextures.dashDistanceMultiplier`: `tilePerPx =
  tilePerPoint/contentScale`, period in (Σ/e^¼, Σ] px) — shared code.
- **Border px at z13 (derived, pt × cs):** Yamanote (rail a10=14): stroke 0
  → 0 px border at 1x and 2x; fill 2.0 px @1x, 4.0 px @2x. Shinkansen:
  stroke 0 → 0 px; fill 2.75 px @1x, 5.5 px @2x (+ pass-3 accent stripe).
  Metro Marunouchi: casing 1.0 px/side at cs=1 (1x sheet, 1.0 pt) and
  1.0 px/side at cs=2 (2x sheet, 0.5 pt × 2); fill 2.3 px @1x, 4.6 px @2x.
- **Actual backing scales here:** main display 1x (above). Demo proven
  @1x by HUD (both builds). JTM window 1024×768 pt on the same 1x main
  display, captures at 1 px/pt; Maps window capture capped at 1366 px.
  Pt-normalized width check on existing captures: demo-baseline Seibu
  blue core runs 1–2 capture px at 0.596 px/pt = 1.7–3.4 pt incl. AA vs
  predicted rail fill 1.9 pt @floor12 — consistent. JTM `tokyoG`
  Marunouchi core runs 4–6 px at 1 px/pt vs predicted metro fill
  @floor15 of 3.55 pt (identical in both sheets, z16: 4.65) plus AA on
  a rotated scanline — consistent with floor 15–16 in either sheet.
  (Re-extraction 2026-12-12 corrects an earlier misread: metro/rail/
  HSR fills for these records are sheet-identical z12–18; only the
  metro casing stroke differs, 1x sheet 1.0 pt/side vs 2x sheet
  0.5 pt/side — i.e. 1.0 px/side on a matched 1x resp. 2x display.)
  No always-1x Catalyst sheet bug exists in code; on a Retina display
  both hosts select the retina sheet via the shared `restyleRequest`
  check, subject to the deferred Catalyst-trait runtime check above.
- **Station dot art texels** (probe table, `StationArtwork.size`):
  ordinary dot `0x10016` v0 g4: 1x **8×9**, 2x **14×15**; v1 g4: 1x 9×10,
  2x 16×16; MultiPOI fallback groups 2/3/4: 1x 16/18/22 px, 2x 30/34/42 px.
  At cs=3, `artScale` still returns 2 (14×15 texels drawn at 3× pt size —
  upsampled, same pt footprint). JTM's `stationDotsOnly` further restricts
  JTM to the ordinary-dot rows at every zoom.
- **Label sprites:** `quads(contentScale:)` scales centre/size pt→px by cs
  (`LabelSprites.swift:151-163`); glyphs rasterise at the camera's cs with
  SDF halo texels ∝ cs. Measurer is zoom-invariant 18 pt CoreText
  (`LabelSprites.swift:444+`), scaled by font-size ratio only — identical
  in both hosts (RailMetal differs only by platform font shims).
- **Remaining scale delta (not fixed):** demo renders with 4× MSAA
  (`MetalRailRenderer` default `sampleCount: 4`, Apple R-42 §8) resolving
  into MapKit's drawable; JTM encodes direct-to-drawable at
  `sampleCount: 1` (`MetalRailHost.swift:225,261`; static-compare P01,
  intentional-product/perf). After the sRGB fix JTM colours match demo,
  but 1–2 px lines at 1x will alias/coverage-drop more than demo/Apple.
  Setting 4× on the MTKView without a resolve pass is unsafe
  (multisample drawable presented unresolved); the proper fix is a
  resolve-style encode in the host tick, outside this change's ownership.

## Visual confirmation

**Deferred** (per 2026-12-12 redirect: no computer control this stage).
All screenshot evidence above is from captures made before the redirect;
post-fix visual verification (JTM dark Tokyo at matched zoom vs demo)
is owed to the later visual stage. Static conclusions here do not depend
on it: the linear-bytes pixel signature and the code diff are decisive.

## Fix diff summary

`ios/RailMap/Map/MetalRailHost.swift` only (no demo counterpart to sync;
core TransitCore files unchanged — period plumbing there was correct;
`style.pack` untouched):

1. `:220-221` — `metalView.colorPixelFormat = .bgra8Unorm_srgb`;
   `pixelFormat = .bgra8Unorm_srgb` (was the layer's non-sRGB format).
2. Removed `darkPeriodApplied` (stored property, `appearanceChanged` nil
   assignment, `applyAppearance` guard/assignment);
   `applyAppearance` now guards on `coordinator.settings.period != period`
   (`:439-446`) and the existing-coordinator return path re-applies
   (`:406-414`, P04 closure) so every pack coordinator gets the current
   period. (Line numbers current as of 2026-12-12 after the concurrent
   tick-section work shifted the file.)

## Verification

Host-only (no simulator/emulator, no computer control this stage), swift
slot coordinated with other agents; repo merge to
`/Users/sager/GitHub/JTM/{JTM-iOS-App,transit-style-test-app}` (symlinked
old paths) did not break the builds:

- `swift build --package-path …/JTM-iOS-App/ios/RailKit` →
  `Build complete!` (TransitCore/RailMetal host targets; the RailMap app
  target is Xcode-only, so `MetalRailHost.swift` itself was verified by
  `swiftc -parse` → OK plus the P04/P02 register review — a Catalyst
  compile is owed to the next scheduled app build, not run here because
  the main thread's JTM instance is built from that DerivedData).
- `swift test --package-path …/transit-style-test-app --filter
  'PeriodChange|TilesDecodedOnce|StyleSheetScale|testS8Colours|
  testArtSizesAreTheProbeTable|testSheetRule'` → **7 tests, 0 failures**
  (`testPeriodChangeKeepsLabelState`, `testTilesDecodedOnce`,
  `testArtSizesAreTheProbeTable`, `testCoordinatorSwapsTablesAtTheThreshold`,
  `testSheetRule`, `testSheetsShareRecordIdsAndSortKeys`,
  `testS8Colours` — verbatim suite lines in the session log). These cover
  the shared period-restyle and sheet-swap paths the host fix relies on.
- Post-fix visual confirmation: **deferred** (see above).
