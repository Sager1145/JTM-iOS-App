# Apple-style rail rendering in JTM iOS — public-API plan

Status: **in progress — see state below** (supersedes the original
"plan (not implemented)" status). Evidence base: demo app
(`/Users/sager/GitHub/transit-style-test-app`), its portability audit
(`docs/jtm-fit/E3-PLATFORM-MISMATCHES.md`), and read-only audits of this repo.
Full session record: `handoff-2026-12-11.md` (read first).

**Resumed 2026-12-11.** The Metal host now compiles through PackTripSolver.
See the resumed-session ledger in `requirements-satisfaction.md` for the
four-pack comparison, remaining gaps, and cache and simulator evidence.
The stop-time snapshot below is historical.

**State at stop (2026-12-11 22:35 -0500, uncommitted tree; verify by
building — several test suites were written but never ran):**

- Step 2 (lift): **done** — TransitCore + RailMetal in RailKit, packs bundled.
- Step 3 (network parity): **done at country zoom** — Metal host live,
  old network overlays suppressed, labels wired; zoomed parity vs demo
  still owed (needs gesture-capable check).
- Step 4 (trips via adapter): **done as interim** — `CompiledTripAdapter` +
  `CompiledTripSource` + host feed live; cache-hit reconstruction landed
  twice (dedup owed).
- Step 5 (on-device compiler): **superseded in design** — batch-publish
  display + append-only `UserTripTileStore` landed; `PackTripSolver`
  (pack-native, similarity hints) written but **census never run and host
  not yet switched** (host still adapter-compiles). See decision 7/10.
- Step 6 (data split): **partial** — legacy Steps 1–3 done (history dir,
  badge fork, Coordinator network amputation); runtime JSON loaders still
  copied for old solver/editor/stats pending Steps 4–9 in handoff §19.
- Step 7 (delete old network renderer): **partial** — network prep/line-swap
  deleted; ride MK overlays/labels/playback/tap remain (see handoff §19).
- CN/KR exclusion enforced end-to-end. **Format: demo RLPK v7** (decision 6);
  JTRP v2 retirement still pending deletion step.

## Decisions (user, 2026-12-10)

1. All-lines rail network = **already-compiled data** (offline-generated
   packs, bundled, replaced wholesale). No runtime JSON/SQLite graph builds.
2. User trips = **compiled on the fly on device** from the editable stored
   form, against the precompiled network data. Trips stay editable.
3. Display = the demo app's Apple-derived style (same style tables → same
   widths, station dots, labels), rendered with **mostly public API** over
   the Apple Maps base map, performing on a phone.
4. Big database/architecture changes are allowed. One interface ↔ one
   implementation; no fallback ladders; no redundant layer transforms.
5. **Only JP + TW + HK + MO rail data in the app.** No other region's rail
   data is packaged, loaded, or migrated (CN/KR excluded for now, NA
   retired). Anything else is not shipped, even as a fallback.
6. **Pack format = demo RLPK v7** (user decision, 2026-12-11). The repo's
   existing JTRP v2 bake pipeline (`RailCore/Pack`, `ios/tools/railbake`)
   is retired/deleted once the RLPK lift lands — one format only. RLPK
   carries the network levels; shared trip tables (section polylines,
   chains, station records, era sections, physical graph) ship with the
   pack as its trip-data section/blobs alongside the RLPK levels.
7. **On-device solving stays** (user decision, 2026-12-11): trips are
   solved on device (physical-topology rules, fail-closed). The demo's
   offline Python solver is never used for JTM user trips. **Superseding
   amendment (2026-12-11, later decision):** the solver *implementation*
   is NOT the existing `RideRouteResolution`/`RouteSolver` over compact
   JSON — it is reimplemented pack-natively (`PackTripSolver`) over the
   RLPK/TRPK tables (interval chains as the station graph, platforms,
   era validity), following the demo `TripCore` solver logic (line-run /
   hinted-line lookup first, then interval Dijkstra with transfer cost,
   fail-closed diagnostics). The old solver remains only where other
   surfaces still consume it (editor planning, statistics) until those
   migrate; the Metal display compile path uses the pack solver.
8. **User-trip compiled tile store is append-only** (user decision,
   2026-12-11): compiled trip outcomes (trip records and diagnostics)
   persist in an appendable framed store (`UserTripTileStore`,
   Application Support) — one record appended per trip as the on-device
   compile solves/compiles trips one by one, latest record per train
   wins, tombstones delete, torn tails are dropped on load, compaction
   rewrites only the live set. System/demo trips enter through exactly
   the same path: they are ordinary `Train` rows folded into the user
   store, solved on device, compiled one by one, and appended. A warm
   launch preloads the store and skips recompiling fingerprint-matching
   trips. Database-structure changes are explicitly authorized; the
   editable `Train` JSON store remains the source of truth and the
   append store is a derived, disposable cache.
9. **Phone display performance budget** (user decision, 2026-12-11):
   trip display must stay cheap on iPhone at 500-trip scale — each trip
   is converted, tessellated and uploaded once per view; publishes
   coalesce to at most one GPU upload per display frame; compile-loop
   main-thread work per landed trip is O(1) (no whole-snapshot cache
   rewrites); view changes rebuild only trips intersecting the padded
   rect. Per-trip display was cancelled by the user (2026-12-11) in
   favour of batch publish: trips still compile (and append to the
   user-trip store) one by one internally, but the mesh is built and
   published once per compile session, not per trip.
10. **Pack-native solving with similarity hints + minimal dataset**
    (user decisions, 2026-12-11): the pack solver derives leg hints from
    user-entered company/line names and limited-express pattern data
    （特急 number/type → `TrainServicePatterns`) matched by normalized
    similarity (thresholds 0.75 hint / 0.85 station identity + unique-best
    margin). Similarity may restrict/penalize search but **never creates
    topology**; manual authored `sectionCodes`/`lineIDs` remain hard with
    no fallback. Each solve touches minimal data: the interval-chain graph
    (~9.6k JP edges, built once per pack) instead of the ~377k-node
    section graph; pattern index built lazily once, only when a trip
    carries matching metadata. Pack gaps (direction table for
    `trackPreference`, station names per ord, current-section validity,
    era chains) are v2.2 builder proposals — solver must not invent them.

11. **Station dots and track alignment (user, 2026-12-11).** The all-lines
    overlay shows ordinary station dots, station names and line names.
    Omit line shields and operator artwork, including their collision space.
    The same displaced, visible network lanes define trip centerlines in
    both display modes. Trim lines along those lanes and place each transfer
    endpoint on its own stroke. Do not move tracks to meet icons, bridge
    missing links, or draw an independent MK ride path during batch loading.
    Cards and the underlying Apple map retain their own styling.
12. **Intersecting lines are not parallel lines** (user, 2026-12-11):
    at a junction, a piece that crosses the main link (not roughly
    collinear with it, |cos| < 0.5) while its own line continues straight
    through must not adopt main's lane slot — adoption bent crossing
    lines into sharp hairpins (Tokyo). Branching/ending lines still adopt
    (they join the corridor); collinear continuations unchanged.
    Implemented in `JunctionLayout.compute` (both TransitCore copies),
    regression `testCrossingPieceDoesNotAdoptMainSlot`.

## Chosen architecture: public-API hybrid (demo audit "Option C")

Rejected:

- **Option A — port the demo's MapFrameHook** (isa-swizzle MapKit's private
  layer + process-wide `commit` swizzle, draw into MapKit's drawable).
  Best sync on macOS, but unproven on UIKit, fails silently, App Store risk
  (demo's own audit E3-01). Not used.
- **Option B — reimplement as `MKOverlayRenderer` with CG drawing.**
  Public API and pitch-safe, trips stay editable MK objects — but CPU
  raster per tile on phone (thermal), fractional-zoom blur, and the demo's
  GPU-vector advantage is discarded. Not used.

Chosen — **Option C**: a separate, non-interactive `MTKView` sibling above
`MKMapView`, own `CADisplayLink`, demo's two-probe camera read, drawn with
the demo's `MetalRailRenderer.encode(encoder:)` into our own drawable.
Everything is public API. Cost accepted: camera is up to one tick stale;
measured 6–8% of moving frames landed one refresh late on macOS. Mitigation
inherent to the design: read the camera inside the same runloop turn as the
draw call, and never interpolate (no fake smoothing).

Layer order (must hold):

```
MKMapView basemap
  └─ BaseMapDimming (MKOverlayRenderer, .aboveRoads)   ← full-viewport wash, unchanged
MTKView (clear, non-interactive)                        ← network ribbons, station icons, trips, labels
SwiftUI overlay chrome                                  ← selection card, pick pin (existing precedent:
                                                          TripNotePickOverlay, RailMapView.swift:213-224)
```

- Pitch locked off on the main map (demo camera is a 2D similarity;
  `Geometry.swift:110-114`). This is a product decision to confirm — the
  current JTM main map allows pitch and has pitched hit-test fallbacks.
- iPhone portrait only (existing constraint); style-zoom is
  viewport-width-defined in the demo (`Geometry.swift:63-71`) — phone
  portrait width must be the reference, not 1024pt.
- Dynamic Type clamp (`AppTypographyPolicy`) applies to every label/font
  measurement the port touches, including `LabelSprites`' CoreText measurer.

## Module lift (what moves, what changes)

| Piece | Move | Change |
|---|---|---|
| Demo `RailCore` (13.2k lines, Foundation/simd/Compression only) | As-is, **renamed** (JTM already has a `RailCore` product) | `Package.swift` platform line only |
| `RailMetal` pipelines/shaders | As-is | `.managed → .shared` (2 sites; iOS has unified memory) |
| `LabelSprites.swift` | Split AppKit parts | `NSFont→UIFont` (clamped to typography policy), `NSColor→UIColor`; CoreText/CG parts carry over |
| `MetalRailRenderer` target texture | Own MTKView drawable | Set the MTKView layer to `.bgra8Unorm_srgb` explicitly (demo parity): the Catalyst layer default is non-sRGB, which shipped line colours as raw linear bytes (muted/dark). Fixed in tree 2026-12-12; see style-transfer audit |
| Style data | Bundle `style.pack` (797 KB) unchanged | Same tables ⇒ same style by construction. @3x art: generate 3× variants in the offline style builder (demo caps at 2× today) |
| Demo host (`MapContainerView`, `MapFrameHook`) | **Not moved** | Replaced by a small UIKit host (below); the hook is deleted from the port |

Host (new, the only substantial new code): a `UIViewRepresentable` container
holding `MKMapView` (existing JTM configuration: dimming overlay installed,
POI filtered) + `MTKView` sibling (`isUserInteractionEnabled=false`,
`colorAttachment` clear). Own `CADisplayLink` with
`preferredFrameRateRange` (ProMotion where available; JTM precedent exists
in `MapNetworkRendering.swift:801`). Per tick: two-probe camera read via
`MKMapView.convert` (demo `MapContainerView.swift:326-341`, with
`traitCollection.displayScale` for `backingScaleFactor`) →
`RenderCoordinator.frame(camera:now:)` → `renderer.prepare` → async trip
mesh/labels (existing demo queues) → encode into our drawable. MapKit
delegate only wakes the link. Overlay-only changes never re-set MapKit's
camera (no forced MapKit frames, no region-change rebuild side effects).

Hit-testing/editing: touches land on the container; station/line selection
uses `RenderCoordinator.hitTest` (demo) + JTM's existing tap indices.
Station *names* and trip-note chrome remain SwiftUI overlay content above
the Metal layer. The editor map (`TripMapView`) stays MK-based in step 1 —
it is a separate surface already; unifying it is a later, optional step.

## Performance budget on phone (targets, to be measured in the spike)

Demo numbers are M4-Mac only; no phone numbers exist yet. Budgets for the
port, derived from JTM's compact tier:

- Tile caches: decoded + builds + GPU ≪ demo's 208 MB constants. Start at
  JTM compact tier scale (16 MB display / 12 MB geometry class budgets),
  tuned by measurement; purge on memory warning (demo has no such handling).
- `sampleCount == 1` direct path by default (no 4×MSAA resolve texture);
  MSAA only if the spike shows aliasing complaints at readable zooms.
- Shaders precompiled to `.metallib` at build time (demo compiles .metal
  source per launch — launch cost on phone is not acceptable unbounded).
- Thermal: drop link rate / pause label pass under `.serious` thermal
  state; no `.userInitiated`-everywhere queues (demo has four).
- Frame pacing target: overlay encode off MapKit's critical path is the
  structural win of Option C; measure pan/zoom frame intervals on device
  against the demo's macOS numbers (tick p95 ≤0.4 ms, draw p95 ≤2 ms).

## Data: precompiled network pack + on-the-fly trips

Bundle (offline-generated, versioned, wholesale-replaceable):

- `.railpack` (RLPK v7): japan 11.7 MB / all 12.6 MB / tw 0.65 MB / hk
  0.15 MB / mo 0.01 MB. Lazy tile decode (mmap + index), ~0.8–1.5 ms open.
- Shared trip tables extracted from today's trippack into the network pack:
  section polylines (z15-aligned, platform-pinned), per-(tileZoom, section)
  chains, station records/anchors, era sections. **Chains are per-section,
  trip-independent — they are precompiled once, never derived on device.**
- **Two graphs in the pack (not one):** display links (pruned, §K/L7/L3
  applied) **and** the full physical section graph (unpruned pedges,
  official lengths, station-platform dot offsets in cm, direction where
  known, validity intervals, reversal nodes). Distances/mileage read only
  the physical graph (dot-to-dot, V15/V16); display geometry never feeds
  mileage. This resolves the L7×L9a interaction: pruning display branches
  must not destroy pedges the trip solver needs.
- **Datum seam:** WGS84 canonical in the pack; the GCJ-02 display transform
  for TW/HK/MO is applied exactly once, in the pack reader at decode
  (ADR 0004 single-seam rule) — never in the renderer, stats, or caches.
- **Identity fields in the pack:** JTM registry ids (`st:`/`lp:`/`cx:`) +
  aliases ride in the pack (resolved at bake time), so runtime registry
  settle machinery is deletable; per-link L9a fields audited per region
  at pack build (TW/HK/MO equivalents defined explicitly).
- **Licence decision (user, 2026-12-10): ship the apple-derived database
  directly.** The derived packs (converted from captures by our converter)
  are the shipping data. **Raw Apple capture data (captured VMP4 tiles,
  decoded tile dumps) is never published/bundled** — captures stay in the
  RE workspace only. (This supersedes the earlier APL-1 "not shippable"
  note for derived data; record the supersession in the licence doc.)
- ID mapping inside the pack: JTM ids (`st:`, `lp:`, section codes) ↔ pack
  ordinals, produced at pack-build time from the converter's
  `x.n02.jtmSections` mapping. Runtime never does string→ordinal mapping
  per trip; the pack version keys all derived caches (existing JTM
  resource-revision keying precedent).
- Region selection (user decision): **JP + TW + HK + MO only** for now.
  CN/KR are out of scope for this migration; NA data is retired and never
  packaged (existing constraint). Bundle japan.railpack (11.7 MB) +
  taiwan/hk/mo packs (~0.8 MB) instead of today's ~140 MB of runtime JSON
  (which includes CN 24 MB + 45 MB section graph that this migration drops).

Stored editable form (unchanged source of truth): `train-store.json`
(`Train.stops[]` + `routeSections[]` constraints). Everything solved/drawn
is a disposable derived cache keyed by (pack version, trip revision).

On-device trip compiler (new Swift, in the lifted core):

- Input: one edited `Train` (stops + section hints) + pack tables.
- Work per edit: assemble refs/stops/passes/gaps for that trip only
  (section ids, cm ranges from pack section cum-lengths, station refs) —
  the assembly half of `build_trip_alignment.py`. No chain DP on device:
  chains come from the pack. Routing/solving stays JTM's existing solver
  (physical-topology only; proximity/names never create connections —
  existing permanent constraint) producing section sequences; the compiler
  only aligns them to pack levels.
  **Superseded (2026-12-11, decision 7 amendment):** solving is
  reimplemented pack-natively (`PackTripSolver`): the interval-chain
  station graph replaces the JSON section graph, leg order is
  authored → manual lineIDs → similarity-restricted → unrestricted
  penalized Dijkstra (demo `TripCore` logic), output is `CompiledTrip`
  directly. The adapter path above remains only until the pack-solver
  census passes and the host switches (handoff §7.2). Similarity hints
  (decision 10) live in the solver, never in topology construction.
- Output: in-memory compiled-trip records (the §"Compiled in-memory form"
  shape: `CompiledTrip{refs, stops, passes, gaps, revision}` mirroring
  `TripPack` records minus the file). Trip *style* is JTM's, not Apple's
  (V23): the demo's trip constants were ported from JTM, keep them.
- Persisted derived cache: compiled trips are cached on disk keyed by
  (pack version, trip digest) so warm launch performs **zero solves**
  (solve-once rule); edits recompile only the edited trip (<1 s budget).
- Renderer seam: `TripScene` today holds a concrete `TripPack`. One
  in-memory representation serves both loaders — the file reader
  deserializes a bundled trippack into the same records, the compiler
  builds them directly. One renderer, one trip representation, two loaders
  (loader ≠ second implementation).
- Edit flow: edit → compile affected trip → bump `revision` (add to mesh
  cache key — the demo key has no content term today) → existing async
  epoch rebuild → atomic mesh swap → GPU upload on identity change. Old
  mesh keeps GPU-projecting during rebuild (zero-CPU pan preserved).

## Database changes (the "big change", scoped)

- Runtime JSON packages (`*-2025.json`, `rail-sections*.json`,
  `stations*.json`, registry/name/history JSONs as runtime inputs) are
  **replaced** by the precompiled packs. `app/data/rail.db` is already
  offline-only derived data and stays out of the app.
- Timetable SQLite (13 MB, read-only) stays as-is (independent subsystem).
- Solver graph input changes from GeoJSON sections (12 MB JP, ~377k-node
  graph built at load, seconds cold) to pack section tables (memory-mapped,
  no graph build). Cold-load cost becomes pack open (~ms).
- Route cache: keyed by (pack version, trip digest) as today by resource
  revision; entries are derived only — deletion loses nothing editable.

## Migration steps (small, each independently verifiable)

Per `ios/VERIFICATION.md`: chat review + focused existing tests only; no
umbrella runners. One heavy job at a time.

0. **Provenance rule:** ship apple-derived packs; never bundle raw capture
   data (tiles/dumps stay in the RE workspace). No compatibility paths for
   unsupported regions (CN/KR/NA): not packaged, not loaded, not migrated.
1. **Spike (go/no-go):** standalone iOS target with MTKView-above-MKMapView,
   two-probe camera, static demo tiles. Measure: sync skew (frames where
   overlay camera ≠ map camera by >0.5pt), frame pacing on pan/zoom,
   `buildMesh` wall time vs trip count. Criteria to proceed: skew
   imperceptible at gesture speeds; pan p95 within one frame of base map.
   → **Status: superseded by direct host build** (step 3 host); formal
   skew/pacing measurements still owed (open items below).
2. **Lift:** rename demo RailCore→(new module name), RailMetal fixes
   (`.shared`, UIFont split, metallib), iOS platform line. Fixture tests
   from the demo repo must pass unmodified.
   → **Status: done** (TransitCore/RailMetal; metallib item open).
3. **Network parity:** host in JTM behind a debug flag; screenshot parity
   vs demo at matched camera (same style.pack ⇒ pixel-comparable ribbons,
   dots, labels). Old MKMultiPolyline network path still present but off.
   → **Status: done at country zoom** (host live, not flag-gated in final
   state; zoomed parity owed).
4. **Trips via adapter:** feed `TripScene` compiled records assembled from
   JTM's existing solver output (`DrawnRide` segments). Verify dots-on-own-
   track at transfer stations on the named audit cases (諫早/西4丁目/児島/小田原).
   → **Status: done as interim** (adapter + retained/reconstructed Results;
   transfer-station visual verification in JTM still owed — demo-side fixed).
5. **On-device compiler:** replace adapter with the Swift assembler;
   revision-keyed cache; edit-latency measurement on device.
   → **Status: replaced by PackTripSolver design** (decision 7/10);
   append-store cache landed; census + host switch + edit-latency pending.
6. **Data split:** bundle packs, delete runtime JSON loading paths
   (one path remains), solver reads pack tables. North-America inputs
   excluded by construction. **Gate before switching users:** list every
   trip whose path/distance changes under pack data; user reviews the
   list before the switch (existing R062 rule); stats move to pack
   lengths only after that review.
   → **Status: partial** (packs bundled; JSON loaders still present for
   old solver/editor/stats; switch gate not yet run).
7. **Delete the old network renderer** (MKMultiPolyline network path,
   per-type style registries it fed) — one implementation remains.
   → **Status: partial** (network path deleted Steps 1–3; ride/label/
   playback/tap MK stack remains — handoff §19).
8. **Tuning:** cache budgets, thermal/memory-warning handling, @3x art,
   label-pass throttling on portrait phones.
   → **Status: partial** (memory-warning purge + batch publish done;
   thermal/@3x/phone measurements open).

## Open items to close during the spike

- `buildMesh` cost on a phone vs trip count (no numbers exist anywhere).
- Chain/section shared-table size inside the network pack (budget: keep
  japan bundle ≪ today's runtime JSON footprint).
- Whether JTM stored segments already carry section+cm sufficient for
  assembly, or the compiler must re-derive cm from pack section lengths.
- Pitch-off confirmation from product (main map currently allows pitch).
- MTKView sibling vs MKMapView internal stacking on iOS 17+ (labels are
  drawn by our Metal pass; MapKit attribution must remain visible —
  verify legal/UX placement: attribution currently inside MKMapView would
  sit under the Metal layer; move/restyle as needed).

## Explicitly not doing

- No MapFrameHook / private-API compositing (Option A).
- No CG `MKOverlayRenderer` rewrite of the network (Option B).
- No dual rendering paths kept "just in case" (one style, one path).
- No runtime fallback ladders in trip resolution beyond the demo's
  measured gates (serving-marker / lane / reference-projection competition
  is the single rule).
- No NA data packaging, loading, or migration. No CN/KR data in the
  precompiled bundle for now (JP/TW/HK/MO only).
- No second pack format: JTRP v2 reader/writer/bake is deleted when the
  RLPK v7 lift lands (one format, one reader).
