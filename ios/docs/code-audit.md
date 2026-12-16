# JTM iOS code audit — interfaces, redundancy, placement, performance

Status: read-only audit (chat review per `ios/VERIFICATION.md`; no builds or
benchmarks were run — performance figures quoted from code comments are
marked as such). Scope: `ios/RailKit` (RailCore + RailPresentation +
RailApplication) and `ios/RailMap` (Map, Persistence, JourneyEditor),
plus the build/resource pipeline (`copy-rail-packages.sh`, `app/` web
code where it duplicates iOS logic).

Audit principles applied (user, 2026-12-10):

- One interface ↔ one implementation. One feature needs one style/path.
- First principles; no redundancy and no fallback ladders (兜底).
- If A+B solves it, do not split into A+B+C+D — that is bad abstraction.
- Question architecture placement: data repeatedly re-transformed between
  layers creates redundant interfaces and poor performance.

Companion: `apple-rail-rendering-plan.md` (the decided target direction:
precompiled rail packs JP/TW/HK/MO only + on-the-fly trip compilation +
public-API Metal rendering). This audit is the evidence base for it.

---

## 1. Headline verdict

Formally the code passes "one interface ↔ one implementation" — there are
almost no protocols (RailCore: 3; RailPresentation/Application: 1, the
justified `AppControlDriver`; persistence/editor: 0). The disease is the
inverse shape:

- **Concrete-type duplication**: station ×12+, line ×14, section/interval
  ×12, trip/pattern ×5, hint-set ×4 representations (RailCore alone).
- **One job, many implementations**: ≥7 pathfinding/resolution
  implementations; 4 timetable matchers; 6 bundled-resource loaders;
  7 hand-rolled LRU/memo caches; 5 solve entry points (one dead parallel
  implementation with zero callers).
- **Fallback ladders everywhere**: per-section solve ladder (5 rungs),
  cache-first ladder (7 rungs), registry-settle ladder (3 reactions + wait
  + replay), geometry-source ladder ×3 layers under 3 names.
- **Data re-transformed at every layer boundary**: a `Train` goes through
  ~13 representations between JSON and pixels; a network vertex through
  ~7; route state is encoded 3 times; temporal fields 3 times; rectangles
  exist in 5 incompatible types.
- **Placement inversions**: display fields inside the data contract,
  presentation types inside Identity, editor mutations inside Routing,
  a 7,094-line coordinator in the app target owning policy state machines
  whose pure counterparts live in RailKit.

Root cause stated in the code itself: the app target has no test target, so
rules were extracted into RailPresentation for host testability — trading
untested inline code for a public type + DTO + test file per 3-line
boolean, and ~40 single-caller types.

## 2. Interface inventory — summary of offenders

Full per-section tables were produced by the audit (RailCore §1A–1E,
RailPresentation §B.1, RailMap §C1, Persistence §D1). The load-bearing
rows:

| Concept | Implementations found | Verdict |
|---|---|---|
| Pathfinding (Dijkstra over intervals/sections) | `RouteSolver` (production), `solveOfficialInterval`, `LocalJourneySearch` (own heap/graph), `StationIntervalResolver`, `RailTopology` router+solver (0 app callers), `RideResolver` stub (always unresolved), `PhysicalRouteMatcher` geometry guesser, `TripRoutePlanner`/`TripConnectivity` | Keep `RouteSolver` core; delete Topology solver + stub + geometry matcher; merge interval search to one |
| Registry/identity lookup | `RegistryBundle` → `RegistryIdentity` → `RegistryIdentityCache` → `RegistryIdentityLookup` (global provider/phase/waiters) → `SolverRegistryInput` (3 code resolvers) → `RegistryIdentityUpgrade` (parallel facade); 6 upgrade call sites, 3 settle subscribers | Merge to one lookup; under precompiled pack, delete settle machinery entirely (ids are pack fields) |
| Operator naming | `OperatorIdentity` (JSON) + `OperatorBranding` (hard-coded tables) + bundle `operatorRecords`; two identical display-label chains | One table (bundle records), one label chain |
| Timetable query | SQLite `Trip`, JSON `Pattern` ×2, `TimetableTrip`, 4 matchers + SQL query | One query + one matcher with a mode |
| Route state | `RouteOutcome` → `RideRouteStatus` → `JourneyRouteState` (+ `SectionGap` vs `RouteRepair.Gap`) | One enum incl. gaps; delete other two encodings |
| Map rebuild planning | `MapRebuildPolicy`, `MapUpdatePlan` (14-flag reshuffle), `RideArrivalPlan`, `SelectionApplyPlan`, `MapRebuildOwedPolicy`, `GeometryPreparationGate` | One planner in the coordinator; Presentation keeps geometry predicates only |
| Rectangles | 5 incompatible types (`MapBuildArea.Rect`, `SpatialGrid.Rect`, `DisplayRectValue`, `FocusFramePolicy.Rect/Span`, `RideTapResolver.Bounds`, + `LongitudeArc.Edges`) | One `Rect` |
| Style tokens | `RailStyle` (app) + `RailStrokeTokens` (RailCore) + `MapOverlayStyles` registry (applied 3×) + per-dot style fields + duplicated casing hex | One token home; style written once at creation |
| Spatial indexes | `RideTapIndex`, `SpatialGrid`, `MarkerSetupCache.stationGrid`, `MapLabelCollisionGrid`, unindexed linear scans | One index in map coordinates |
| Caches/memos | 7+ hand-rolled LRU/memo impls (RailCore) + `SolverInputCache` (4 sub-caches) + 5 lock memos + digest index + per-journey cache files | One pack loader + one memo keyed by (pack version, trip hash) — or none |
| Storage queues | `RideLibrary` batch coalescing → `RidePersistenceQueue` tail-chain → `RideStorage` actor: 3 ordering mechanisms for one file | One queue (actor suffices) |
| Export | `MergedStore.export` ×2 implementations (cached/uncached) | Delete uncached |
| Geometry loaders | 3 `CompactPackage` decoders (same 14 fields ×3), GeoJSON loaders ×3 spellings, `RailPackReader` + `RailTopology` binary readers (dead) | One decoder; pack reader only |

Healthy exceptions worth keeping: `BinaryMinHeap`/`HeapOrdered`
(one generic, five conformers), `AppControlDriver` (the one justified
protocol), `BaseMapDimming` (single clean overlay), `RideStorage` as sole
file owner, `ItineraryStore` single commit door, RailApplication's five
closure-based use cases (cleanest layer; only flaw is the preflight→staging
double run).

## 3. Data-flow traces (where representations multiply)

### 3.1 Network: package → pixels (9 hops, 7 geometry representations)

`*-2025.json` → Xcode-phase Python display bake (4,636 lines mirroring the
JS lane rules by hand) → `.display.bin` JSON-in-binary chunks → mmap +
JSON decode per line → `DrawnLine` (popup rows built+sorted at load, used
only on tap) → stroke bake (Coordinate→CLLocation copies) → 4 buckets →
`LineBuild.intersecting()` fresh copy per rebuild → 64k-vertex budget shed
→ `MKMultiPolyline` batches → per-renderer style application (3×).
A second, independent `DrawnLine` construction (canonical decode for
editor/solver) feeds the same bake. The bundle ships jp geometry ≥3×
(package + sections + display.bin). Full rebuild: 150–460 ms main-thread
[code comments], paid speculatively via neighbour-level prebuild.

### 3.2 Trip edit → redraw (~13 representations of one Train)

Draft fields (mirrored Train) → commit via 1 of 4 builders →
`BundledRegistry.upgrade` copy → store → full regroup sort+bucket →
whole-`[Train]` load key → `solverInput` copy (tripNotes stripped) →
canonical train (timetable enrichment mutating sections) → digest
(JSON-encoded request as dedup key) → solver `Segment{source,drawn}` →
`DrawnRide` → `CachedSegment [[Double]]` files → re-decoded →
`DrawnSegment` (with GCJ display copy) → `TripMapContent.Piece`
CLLocations. Plus a parallel `rebuildRoute` trigger racing the load
trigger, arbitrated by landing counters. Digest recomputed ≥3× per
solve; validation ×3 layers; full-store rewrite per edit (incl. toggles).

### 3.3 Tap → selection (3 deciders for one touch)

Gesture recognisers → `measureTap` (5 measurement sub-paths: hit-test walk,
overlay-dot convert loop, `RideTapIndex` chunk cull, annotation scan,
unindexed network-line scan with per-polyline point copies) → tap policy →
immediate/banked/deferred delivery, plus MapKit's own `didSelect` ~0.5 s
late, suppressed by a 1 s latch that exists only because two systems answer
the same touch. Station card data is then copied again (4th station
representation), readings looked up twice.

## 4. Ranked redundancy / fallback findings (consolidated A+B)

| # | Finding | A+B |
|---|---|---|
| 1 | Per-section solve ladder (identity-certify → solver → retry-without-anchor → unproven-drawn → canonicalize+reprove); attempt ladder implemented twice verbatim (RouteSolver + dead Topology copy); corridor widening 30→90→full km (3 solves/section) | Pack bakes certified intervals (rungs 1,3,4,5 gone); one on-demand solve; one attempt table |
| 2 | Cache-first ladder + digest-index store + `CurrentRouteDigests` + sweep set; two-pass inference→legacy vs one-pass single resolve (same trip solves differently by entry) | No route cache: compile is the only path, keyed by (pack version, trip hash) |
| 3 | Registry-settle ladder: upgrade at decode/write/settle-memory/solve/editor-save (6 sites), 3 subscribers, wait+replay with always-empty return | Delete entirely — ids resolved against pack at compile |
| 4 | Dual network decode (canonical vs display `DrawnLine` ×2 constructions); canonical JSON + sections + display.bin all shipped | Precompiled pack: one resident view, one decode |
| 5 | Map rebuild planner ×3 + tap deferral ×2 + neighbour/travel prebuild state machine (~800 lines in coordinator) | One planner; under Metal+pack the prebuild apparatus is deleted wholesale |
| 6 | Ride dots: 2 renderers (canvas vs annotation) toggled by selection/VoiceOver + hidden view kept mounted; endpoint dots built a 3rd way; cross-day "diamond" drawn as ellipse by both | One canvas path (instanced circles in Metal); annotations only as hit/a11y proxies |
| 7 | Geometry-source ladder ×3 names (`resolve` slice-else-own, `drawnCoordinates`, `builtStrokeCoordinates` lane-0 fallback) | One `SegmentGeometry` enum produced once per frame |
| 8 | Family-window ink derived twice (worker + main-actor re-slice); withheld spans: 2 overlays per run (core+casing dup arrays); selected ride: 3 cores + 3 casing copies | Worker/pack path only; casing becomes a shader/width parameter |
| 9 | Editor proof-by-solve: planner corridors → dated+undated double probe → scaffold-Train historical solve; editor engine ≠ main solver engine (solve twice) | Pack validity intervals; proof = lookup |
| 10 | Import executed twice (preflight scratch session → staging re-run), error recovery by string-parsing engine messages | Stage once; report from staged snapshot diff |
| 11 | Dual-spelling GeoJSON (`N02_001‖railway_class_code`…) forcing `‖` chains at every read, in 3 loaders | Normalise at builder: one spelling per field, one decode |
| 12 | Dead-but-shipped: `RailTopology` solver/router (1,833 lines, 0 app callers), `RideResolver` stub, `solveMissingConcurrently` (unreachable, limit=1), `DatasetManifestIndex` (bench-only), `GeometryLevelCacheKey`, `DraftMapPins.diff`; `topology.bin` shipped while a comment claims nothing reads it (but `RailNetworkStore.topology(for:)` does, on demand) | Delete from app target; bake tool may keep its own copy |
| 13 | Test-only production surface: `JourneySearchMatcher.fields/filter/completions`, `prominentActions` helpers, `Keys.existing`, `UITestLaunchConfiguration` (no DEBUG gate, reads env unconditionally), 752-line AppControl harness in presentation target | Public API = production-consumed API; harness to test-support layer |
| 14 | Legacy migrations still live: per-region fold body, legacy backup pair, sample-legacy IDs, RuntimeCache optional defaults, caption migration | Marker check only (3 lines) for fold; rest dies with data audit / cache deletion |
| 15 | Placement inversions: display fields in `CompactPackage.Line`; presentation in `RegistryIdentity`; editor projections in SQLite `Trip`; mutations in Routing; memory engine + execution in Presentation; policy in RailKit with state machine in app glued by string frame-keys | Move per §5 target layers; tokens to one home |

## 5. Target layering (first principles, A+B)

```
A  Precompiled rail pack (offline bake, once per data release, hash-cached)
   regions JP/TW/HK/MO only: level ink · topology/sections · stations +
   popup rows · names · identity mapping · validity · history
   bundled packs (~15 MB total) — replaces ~140 MB runtime JSON and the
   per-Xcode-build Python display bake inside copy-rail-packages.sh

B  On-device trip compiler
   editable Train (train-store.json, unchanged source of truth)
   → compile (refs assembly against pack chains; JTM solver only for
     section sequencing) → CompiledTrip records → TripScene/Metal

App: MKMapView (basemap + dimming) + MTKView sibling (network+stations+
trips+labels, public API) + SwiftUI chrome above.
One pack loader (mmap), one trip representation, one rebuild path,
one hit-test index in map coordinates.
```

Per-layer verdicts: `RailPresentation` merges into renderer/app (pure
policies that remain move beside their only caller); `RailApplication`
(5 files) merges into its owners; the 3 caches/3 limiters collapse into
one pack store; `RailCore/Pack` (currently dead in-app) becomes the core
reader; the dead Topology solver and JSON decoders are deleted; web
(`app/`) keeps its JS solver until retired — the pack becomes the shared
display contract, ending the display-parity tax (solver parity fixtures
remain only while two solvers exist).

Collapses under Metal+pack (Map layer alone): `MapNetworkRendering`
(858 lines), style registry + opacity clock, 64k shedding, materialize
twins + `LineBuild.intersecting()` copy, neighbour/travel prebuild
apparatus (~1,000 lines of the 7,094-line coordinator), CG dot canvas —
≈2,900 lines deletable, coordinator shrinks ~⅓. Not fixed by Metal:
label stack measurement multiplicity, tap-index sprawl, four ride-draw
entry points (control-flow duplication, independent of rasteriser).

## 6. Performance smells (evidence; timings are code comments, unmeasured here)

- Full JP graph retained for store lifetime ("a few hundred MB", two
  construction points); triple geometry retention per line
  (`compactLine`+`parts`+`intervals`) and per segment (source+drawn).
- Rebuild economy: 150–460 ms main-thread full rebuilds, neighbour
  prebuilds paid speculatively (possibly twice); ride segments scanned
  3× per rebuild; labels measured 2–3× (collision pass, view, endpoint
  view despite spec width).
- Serialization: global solve limit=1 + separate limit-1 decode limiter
  (don't compose); bundled caches decode under lock; SQLite serialised
  on one connection lock.
- Memo pile-up: 7+ independent LRU/memo implementations; cost accounting
  walks every string/coordinate to enforce an *estimated* byte budget;
  same proof held in up to 3 layers simultaneously.
- O(n²)/linear scans: geometry matcher shortest-chain (linear-scan
  pending list despite `BinaryMinHeap` existing), source-part slicing
  `min{}` per part, needle folds per call, per-train registry lookups in
  search, unindexed network-line hit test with point copies.
- Cold costs: per-region GeoJSON decode (JP sections 12 MB + stations
  3.6 MB) + history fold + 9.8 MB junction registry to solve one edited
  trip; warm-cache ~20 ms/201 journeys is a code comment, not a measurement
  reproduced here. No phone numbers exist in either repo.

## 7. Build pipeline findings

- Every Xcode build re-runs a 4,636-line Python mirror of the JS lane
  builder (no input-hash cache; timings stripped inline for descriptor
  stability). Lane logic lives in 3 places (JS builder, JS runtime,
  Python builder) with a format-mismatch fallback ladder in the web runtime.
- A precompiled-pack prototype already exists and is **unwired**:
  `ios/tools/railbake` + `RailPackReader/Writer/Ladder`, with the bake
  script itself noting "Nothing calls this yet" — while the live path
  pays per-build Python. `ios/tools/bake-rail-packs.sh` still lists `kr`.
- Tree hygiene: `_site/` is a stale third copy of the web app (~23 files
  differ from `app/public`); Finder duplicate JSONs (`cn-2025 2.json`
  24 MB etc.) sit beside sources (the revisions script guards against
  them); 284 one-line `repair-*.mjs` + 358 one-shot `normalize-*.py`
  builders across 4 homes (`app/scripts/railway`, `app/scripts/build`,
  `ios/tools`, `tools/`); generated Apple-Maps harvest output (118 MB)
  in-tree under `outputs/`; root `tests/` has a single orphaned test.
- Two build systems (Xcode project + SwiftPM package, test-support target
  inside the package graph); timetable DB has two builder entry points.

## 8. Explicit unknowns

- Any phone performance numbers (frame pacing, compile latency, memory)
  for either the current app or a Metal port — harnesses exist
  (`RouteSolveBenchmarkTests`, `ios/tools/bench`) with no recorded results.
- Whether JTM stored segments already carry section+cm sufficient for
  assembly-only on-device compilation (else cm derives from pack lengths).
- Shipped bundle size of the build-time-generated display network
  (timings/sizes stripped at build).
- `rail_intervals.section_code` namespace vs `lineID@a:b` codes.
- Consumers of `app/data/rail.db` outside iOS sources (web/scripts).
- Whether interchange platform beads coincide geometrically in current data.
- README vs code disagreement on iCloud backup of the rides directory.
