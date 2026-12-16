# Cross-platform builds + performance measurements — 2026-12-12

Host: macOS 27.3 (26C60), arm64, Xcode 27.2 (27B52), Swift 6.4.2.
Harness: `ios/tools/perf-cross-platform.sh` (measurements only — builds,
census timing, shader-compile timing, optional RailBench; not a test
runner, no pass/fail gate, no simulator, no app launch).
Raw logs: `$TMPDIR/opencode/perf-crossplatform/results-20261212-*/`
(run IDs cited below). Repo merge note: the three checkouts moved under
`/Users/sager/GitHub/JTM/` mid-task (old paths are symlinks); no stale
`.build` failure occurred — the host build stayed incremental.

## 1. Build matrix (RailKit + RailMap app)

| Platform | Command | Result |
|---|---|---|
| macOS host | `swift build --package-path ios/RailKit` (debug) | PASS, exit 0 (1.5 s incremental; 11 s in final script run) |
| Mac Catalyst | `xcodebuild build -scheme RailMap -destination 'platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO` | PASS 104 s (first run); transient FAIL during final run from another agent's in-progress RailMap edit (`JourneyPresentationBridge.swift:174` no member `pause` — RailMap host code, outside this task); PASS 62 s on retry with final sources |
| iOS generic device (build-only) | `xcodebuild build -scheme RailCore / RailMetal -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO` | PASS (22 s / 12 s). No simulator run, no device install |
| Demo checkout | `swift build --package-path ../transit-style-test-app` | PASS (post-sync incremental) |
| Host release harness | SwiftPM exe depending on RailKit by path (`-c release`) | PASS (34.8 s) |
| RailBench release | `swift build -c release` in `ios/tools/bench` | PASS (139 s) |

Every build was preceded by the heavy-job gate (no real
`xcodebuild`/`swift build`/`swift test` process running; shell wait-loops
mentioning those strings excluded — three other agents' self-matching
wait-loop shells were observed deadlocked on their own cmdline text and
were left alone).

## 2. Platform-conditional audit (RailCore / TransitCore / RailMetal)

Complete `#if`/`canImport`/`os()`/`Bundle` inventory of
`ios/RailKit/Sources/**/*.swift`:

| Location | Conditional | Verdict |
|---|---|---|
| `RailCore/Utilities/ResourceProfile.swift:2,54,59` | `#if os(iOS)` for `os_proc_available_memory`; `targetEnvironment(macCatalyst)\|\|os(macOS)` → desktop tier | Intentional documented tiering. Algorithms identical on all platforms; only cache/node budgets differ by tier. On Catalyst `os(iOS)` is true, so available memory is queried and the desktop branch still wins. OK |
| `RailCore/Routing/RouteGraph.swift:2,1907,1918` | `#if canImport(os)` signposter | `os` exists on macOS/iOS/Catalyst; guard only matters off-Apple. No algorithm fork. OK |
| `RailCore/Routing/PackTripSolver.swift:2` | unguarded `import os` (Logger) | Available on all three target platforms; would not build on Linux (out of scope). Not a break here |
| `RailCore/Search/SearchReadingProvider.swift:19` | CFStringTokenizer under `os(macOS)\|\|os(iOS)\|\|…`, else nil | Nil reading degrades search only; no solver fork. OK |
| `RailCore/Timetable/TrainTimetableDatabase.swift:2,695,711` | `import SQLite3`; `bundled(bundle: .main)` default | Documented split: app build copies `train-service-timetable.sqlite` into the main bundle (verified present at `Contents/Resources/` in the Catalyst product), tests pass `.module`. `linkedLibrary("sqlite3")` in Package.swift; builds pass macOS/iOS/Catalyst. Fragility noted: a bare SwiftPM executable using the default throws `missingResource` — by design per the code comment |
| `RailCore/Identity/{OperatorIdentity:27,106; TrainServiceBranding:109}`, `Regions/RegionConnectivity:28`, `Routing/PairedTracks:65`, `Search/SearchIndexBuilder:191`, `Timetable/TrainServicePatterns:334` | `Bundle.module` JSON loads | OK — verified `RailKit_RailCore.bundle/Contents/Resources/*.json` (+ sqlite) inside the Catalyst app product |
| `RailMetal/MetalRailRenderer.swift:52` | `Bundle.module` shader sources (`Shaders/` subdir, flat fallback) | OK — verified `RailKit_RailMetal.bundle/.../Shaders/{TransitLine,TransitNode,LabelSprite,Composite,TripLine}.metal` in the Catalyst product |
| `RailMetal/LabelSprites.swift:1,477,635` | `canImport(UIKit)` vs AppKit font/color split | Documented UI split. Catalyst takes the UIKit branch: `UIFontDescriptor` approximates `.compact/.condensed` as `.traitCondensed` (documented at lines 482–486), so label metrics differ slightly from the native-macOS demo. Fidelity gap, not a break |
| `TransitCore/StylePack.swift:36-58` | `Bundle.main` candidates + repo `#filePath` fallback | **WAS BROKEN on host — FIXED (see §3).** In-app resolution was already fine on iOS/Catalyst (`style.pack` verified at `Contents/Resources/style.pack`) |
| `RailCore/Identity/RegistryIdentity:913`, `Rendering/ContinuousStroke:694,724`, `Utilities/SignpostRecorder:1`, `RailPresentation/Workspace/AppControlProtocol:1` | `#if DEBUG` | Build-configuration only, no platform fork |

Pack-path resolution on Catalyst (report-only, database-transfer agent
owns script fixes): `MetalRailHost.loadPacks()` (RailMap host code) uses
`Bundle.main.url(forResource:withExtension:)`; on Catalyst `Bundle.main`
searches `Contents/Resources`, where `japan/taiwan/hk/mo.{railpack,trippack}`
are verified present in the built app. No RailKit runtime break.

**Algorithm/database consistency verdict:** the same pack files
(demo `.railpack`/`.trippack`) and the same solver/graph/search code run
on macOS, iOS, and Catalyst. The only platform forks in RailKit are the
`ResourceProfile` tier budgets, the search-reading fallback, the
LabelSprites font/color UI split, and DEBUG/signpost code. No
`#if`-forked algorithm logic.

## 3. Platform break fixed

`TransitCore/StylePack.swift:36-58` (`StylePack.shared`): the repo
fallback deleted exactly 3 path components from `#filePath` and appended
`Resources/Style/style.pack`. That is correct for the demo layout
(`Sources/RailCore/StylePack.swift` → demo root) but lands at the
nonexistent `ios/RailKit/Resources/Style/style.pack` for RailKit
(`Sources/TransitCore/StylePack.swift`; the pack lives in the sibling
demo checkout). Proven before the fix: host harness touching
`StylePack.shared.sheet(contentScale: 2)` trapped with
`Fatal error: Resources/Style/style.pack not found` (exit 133).
Fix: try `Resources/Style/style.pack` under every ancestor (6 levels)
plus the sibling `transit-style-test-app/Resources/Style/style.pack`,
after the unchanged `Bundle.main` candidates. The file was byte-identical
in the demo pre-fix (SHA-256 `dde4fb2b…` both copies, verified by diff),
so the demo copy was synced and re-verified byte-identical post-fix
(SHA-256 `73e78fac…` both). After the fix the probe prints
`{"mode":"stylepack","ok":true}` and the demo package still builds.

No other proven platform break was found in RailKit sources.

## 4. Performance measurements (host only — never device numbers)

Method: release SwiftPM harness importing RailCore+TransitCore+RailMetal
by path, real demo packs from `../transit-style-test-app/build/japan`,
shipped sample trains from `app/data` (286 trains). Two census runs
(003320, 003423) agree closely; ranges below span both.

### PackTripSolver census (macOS host, release)

| Region | Graph build | Edges | Emitted (hints on/off) | Refs on/off | Gaps | Solve ms/trip hints ON mean/median/p95/max | Solve ms/trip hints OFF mean/median/p95/max |
|---|---|---|---|---|---|---|---|
| jp (256 trains) | 40.8–43.0 ms | 9,573 | 256/256 both | 10,384 / 9,089 | 0 / 0 | 5.70–6.03 / 3.63–3.84 / 16.6–18.3 / 24.4–26.5 | 0.118–0.122 / 0.052–0.054 / 0.39–0.41 / 1.85–1.96 |
| tw (28) | 1.83–1.84 ms | 548 | 28/28 both | 388 / 388 | 3 (1 trip) both | 0.88 / 0.54 / 1.61–1.66 / 9.09–9.13 | 0.086 / 0.039–0.040 / 0.243–0.247 / 0.77–0.78 |
| hk (1) | 1.33 ms | 431 | 1/1 | 12 / 12 | 0 | 0.47–0.53 | 0.077–0.079 |
| mo (1) | 0.041 ms | 14 | 1/1 | 11 / 11 | 0 | 0.153–0.154 | 0.050 |

JP hints-on legs: `similarityRestricted` 1,309 + `penalizedUnrestricted`
149; hints-off: `unrestricted` 1,458. Pattern index (hints on): 11.0 ms,
434 patterns. Total refs hints-on = 10,795, matching the previously
recorded host-debug and simulator census totals; JP emitted/gaps are
identical with hints on or off, but hints change JP choices (+1,295 refs).
Whole census process peak RSS (`/usr/bin/time -l`): 41,418,752–42,631,168
bytes (39.5–40.7 MiB) — solver-only lower bound, both hint passes in one
process. For scale, the earlier debug-mode host census recorded
~25 ms/trip JP hints-on; release is ~4× faster.

### Shader-compile cost (F3, in-process, macOS host)

`MetalRailRenderer` init ×3 in one process (4 × `makeLibrary(source:)`
+ 6 pipeline states): **666.9 ms first init**, then 1.28 ms / 0.79 ms
(warm). First-init is the per-launch cost on this host; device cost
unmeasured. Metallib (build-time) compilation is a larger change —
deferred, not attempted (see §5).

### RailBench (macOS host, release, `routes` + `search` suites)

Whole-query search median 4.726 ms; per-keystroke pass 20.161 ms; ICU
scan alone 86.726 ms. Routes: legacy identity scan median 20.565 ms vs
manifest identity index 0.195 ms; `normalizeExportTrain ×201` 4.252 ms;
cache digest ×201 10.128 ms.

## 5. Rules-compliance additions (F1 / F2 / F3 / F6)

- **F2 ProMotion — already fixed upstream in this checkout; no edit made.**
  `MetalRailHost.swift:320-327` creates the Metal display link with
  `CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)`, and
  `INFOPLIST_KEY_CADisableMinimumFrameDurationOnPhone = YES` is present in
  both app-target configs (`project.pbxproj:380,414`). The remaining
  60 Hz caps are non-Metal clocks and were not touched (ownership):
  `RideStationOverlay.swift:244` (30–60), `MapOverlayStyles.swift:194`
  opacity clock (30–60), `PlaybackController.swift:848` playback clock
  (30–60); `PlaybackVideoExporter` is exact-fps by design.
- **F1 TileCache budgets — quantified here; fix deferred to perf owner.**
  `TileCacheBudget` (`TransitCore/TileCache.swift:164-171`) is fixed on
  every tier: decoded 48 MB + build 64 MB + GPU 96 MB = **208 MB**
  worst-case tile residency, independent of `ResourceProfile` (whose
  tiered `displayResidentByteBudget` 16/48/128 MB is a separate RailCore
  budget). No safe fix exists in-scope: TransitCore is dependency-free by
  design (Package.swift) and cannot read RailCore's `ResourceProfile`;
  tiering from `ProcessInfo.physicalMemory` would duplicate the profile
  logic and invent multipliers with no device measurement behind them.
  No tests pin these constants (grep: zero test references). Follow-up:
  inject budgets from RailMap (`ResourceProfile.current`) into
  `PackTileStore`/`RibbonBuffers`/`TileScheduler` — the decoded-cache
  budget is already a parameter — with multipliers chosen from device
  traces. Host census RSS (39.5–40.7 MiB, solver only) does not exercise
  tile caches, so F1 residency remains unmeasured on every platform.
- **F3 shader compile — measured** (§4): 666.9 ms first `MetalRailRenderer`
  init on host vs ~1 ms warm. Build-time metallib packaging deferred.
- **F6 thermal — partial.** The only thermal gating in the app is
  `RiddenRouteStore.yieldForDevice()` (`RiddenRouteStore.swift:1668-1675`:
  serious → 250 ms sleep, critical → 1 s, between journeys of a long
  solve). No thermal gating exists in the Metal host, tile scheduler, or
  pack solver. Report-only; gating policy is a product decision.

## 6. Budgets vs evidence

| Budget | macOS host | Mac Catalyst | iOS device |
|---|---|---|---|
| ≤300 MB peak @500 trips | Solver-only RSS 39.5–40.7 MiB measured (not app peak; tile budgets alone allow 208 MB) — app peak **UNMEASURED** | **UNMEASURED** (no app launch this stage) | **UNMEASURED** — physical iPhone required |
| Cold launch <5 s | Components only: shader first-init 0.667 s + JP graph 0.041–0.043 s | **UNMEASURED** (deferred) | **UNMEASURED** |
| Warm: 0 solves | **UNMEASURED** (host census always solves; app cache path not exercised) | **UNMEASURED** | **UNMEASURED** |
| Edit <1 s | Component only: max single JP solve 26.5 ms (hints on, release) | **UNMEASURED** | **UNMEASURED** |

Deferred to a later explicit stage: GUI launch-to-first-frame and
process footprint on Catalyst (no computer control this stage), and all
phone budgets on a physical iPhone. Nothing in §4 should be read as a
device number.

## 7. Files

- Fixed: `ios/RailKit/Sources/TransitCore/StylePack.swift:36-58`
  (+ byte-identical demo sync at
  `../transit-style-test-app/Sources/RailCore/StylePack.swift`).
- New: `ios/tools/perf-cross-platform.sh` (this report's harness;
  `--skip-builds/--skip-catalyst/--skip-ios/--skip-bench/--skip-shader/--skip-stylepack`).
- New: this report, `ios/docs/perf-crossplatform-2026-12-12.md`.
- No RailMap/Map host code, build scripts, or other docs edited.
