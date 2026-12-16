# Problem register — conclusions & fix status (2026-12-12)

Consolidated from: handoff-2026-12-11 (§§5–9, Appendix), pack-transfer audit,
style-transfer audit, static-code-compare, rules-compliance, pan-flicker,
apple-dark-style-re, perf-crossplatform, demo-jtm-full-compare (Phase 1).
Status: **Fixed** (code+tests) · **Fixed-unverified-visual** (static stage;
GUI stage deferred by user) · **In progress** (subagent named) · **Deferred**
(reason + owner) · **Decision** (product call needed).

## A. Display correctness (user-visible)

| # | Problem | Status | Evidence / fix |
|---|---|---|---|
| A1 | Dark-mode line colours muted/wrong | Fixed-unverified-visual | Root: non-sRGB drawable (linear bytes raw). Fix `MetalRailHost:220-221` explicit `.bgra8Unorm_srgb`. Pixel proof: JR green raw-linear `#003F0F` JTM 683–1520px vs demo/Apple 0px. A report: apple-dark-style-re-2026-12-12.md |
| A2 | Period stranded in light rows for later pack slots | Fixed | Per-coordinator guard + re-apply on cached return (`MetalRailHost:402-414,440`) |
| A3 | Line logos/shields + station operator/POI logos on all-lines | Fixed | `stationDotsOnly=true` host profile; layout-source suppression (MultiPOI, value-3 overlay, capsule, singleWhite all suppressed for station records); assets retained. B report + 48 demo tests |
| A4 | White squares / missing dots at some stations | Fixed | iconStyle≠6/7 lost dots + sizeGroup-1 missing value-0 art + singleWhite pale rendering. Fix: ordinary dot for all station records all zooms + `ordinaryDotSizeGroup` fallback (both copies identical) |
| A5 | Pure-white stations missing border | Fixed (same fix) | singleWhite suppressed under dotsOnly; mode-0 dots carry colourized ring |
| A6 | Sharp hairpin bend at intersecting lines (Tokyo/Keiyo) | Fixed | JunctionLayout main-slot adoption gate: skip when non-collinear (|cos|<0.85) AND line continues straight through; branch/ending lines still adopt (L16). 45° regression test; JunctionLayoutTests 19/19 + new test |
| A7 | Pan/zoom flicker (markers blink, colours flash) | Fixed-unverified-visual | Primary: pooled-buffer race (beginPass never called on sibling-encode path) — public `beginPass` + host call. Plus trip-key quantization, held trip mesh, pause/animator gating. G report pan-flicker-2026-12-12.md |
| A8 | Lines lagging basemap while moving | Fixed-unverified-visual | Encode-camera re-read before present (`MetalRailHost` tick); live-vs-settled CUA frames aligned. Labels lag 0.12s by demo design |
| A9 | Demo TripScene endpoint intelligence missing in JTM | Fixed | liveMarkerPoint/Candidate, endpointCandidatePreference, smoothAttach, soft-stitch transplanted (N); TripScene fallback datum shift (P) |
| A10 | Line border thickness/colour, hue vs Apple Maps | Fixed (same A1 fix) | Border trace identical tables/shader both sides (E audit §4); MSAA see A11 |
| A11 | MSAA 1× vs demo 4× (thin-line aliasing) | Fixed-unverified-visual | New renderer entry `encodeOverDrawable` does internal 4×MSAA resolve into the single-sample drawable (both copies); host renderer sampleCount 4, view stays 1. A/B offscreen tests unchanged (14 pre-existing failures both sides); device bandwidth cost unmeasured |
| A12 | Retina/non-retina weights | Concluded | Both apps 1× on this display (G272QPF logical 1×); widths pt-invariant; @3× art absent both sides (builder gap, §D) |

## B. Data / datum / transfer

| # | Problem | Status | Evidence |
|---|---|---|---|
| B1 | Pack transfer wrong version/folder? | **Not a problem** | 9 files MD5-identical source↔iOS↔Catalyst; folders correct; guard added for generation pairing (D audit) |
| B2 | GCJ-02 datum seam missing (TW/HK/MO offset ~500m) | Fixed | Reader-side probe-gated shift (TilePack+TripPack, both copies); host passes saved probe verdict; JP bit-identical |
| B3 | TripPack points WGS84 vs shifted network | Fixed | Accessor-level shift incl. TripScene fallbacks/gaps (L+P) |
| B4 | RibbonMesh clamp collapses shifted edge geometry | Fixed (encoding widened [−1,2]tu) | Q: max err 0.19mp/axis z15; z17+ needs re-widen (deferred §D); cross-tile spill culling margin deferred |
| B5 | TW/HK/MO databases weaker than JP (segment=section, endpoint platforms, single-piece chains) | In progress (R) | JP-style staging redo dispatched; JP MD5 gate ca5ff347… |
| B6 | Pack gaps: direction table (trackPreference), station names/ord, current-section validity, era multi-piece chains, ~n regional, Hiroshima loop int | Deferred (builder v2.2) | Solver records trackPreference unapplied; station-name hook nil; era multi-piece gaps |
| B7 | StylePack repo-fallback dead path in RailKit | Fixed | F: ancestor+sibling lookup, both copies; probe OK |

## C. Solver / compile / persistence

| # | Problem | Status | Evidence |
|---|---|---|---|
| C1 | Old solver slow (cold load 1066s sim baseline) | Mitigated | Pack-native solver: host census JP solve ~5.7ms/trip mean (release), graph 41ms; warm cache 0 solves. Phone numbers unmeasured |
| C2 | Demo validation layer missing (suspect/ambiguity/validate) | Fixed | M transplant: validate codes, suspect_detour (0.10/3.0/500km), candidates+viaHit, ambiguity flag; census JP 256/0 gaps (Sunrise leg3 improved 43.1M→36.2Mcm) |
| C3 | Similarity hints (company/line/特急) missing | Fixed | PackTextSimilarity + pattern index (434 patterns, 11ms); census: hints changed 19-22 JP legs |
| C4 | Appended compiled-trip store missing | Fixed (API+host append; tombstone caller deferred) | UserTripTileStore framed append, stable SHA fingerprints, compaction; appendTombstone API landed (C) |
| C5 | Tombstone-on-delete not wired (no safe signal) | In progress (S) | Signal design in C report: thread `ItineraryStore.trainIDs` → host, diff when !loading |
| C6 | Duplicate cache-reconstruction paths | Fixed | Host path removed by PackInput switch; store retention deleted; retained API kept only for env-gated census (retire together later) |
| C7 | Rusty duplicate awaitScopeRegistry per trip (old solver) | Moot | Old-path optimization abandoned at pivot; old solver only editor/stats interim |
| C8 | Hints-off candidate re-runs slow (0.88s→8.5s debug batch) | Fixed | Alternative-hunt pop budget 5000 (demo MAX_POPS=200 calibrated to pack Dijkstra units): same-pack A/B hints-on census identical to unbounded (256/0 gaps/8967 refs/34 ambiguous, per-leg diff 0); hints-off 36.1s→15.5s. FlexibleRouteSolver authored semantics aligned to production (uncertified authored ⇒ gap, no fallback) |

## D. Performance / platform

| # | Problem | Status | Evidence |
|---|---|---|---|
| D1 | TileCache fixed 208MB all tiers | Fixed | `TileCacheBudgets` injected: standard 208MB (demo default unchanged) / compact 80MB total incl. GPU component now consumed via `RibbonBuffers(gpuBytes:)` ← renderer ← host tier selection; 53 demo tests pass |
| D2 | ProMotion capped 60Hz | Fixed | preferredFrameRateRange 60–120 + CADisableMinimumFrameDurationOnPhone (G/F2) |
| D3 | Shader compile per launch 667ms | Deferred | Metallib build-time packaging is build-system work; measured cost recorded |
| D4 | No thermal gating in Metal/tile/solver paths | In progress (S, host tick skip label/trip schedule when serious+) | Only old solver yieldForDevice exists today |
| D5 | @3× art absent (both apps) | Deferred | Builder generates 1×/2× only; 3× displays upscale 2× (Apple/demo same) |
| D6 | Phone budgets (≤300MB, cold<5s, edit<1s) | Unmeasured | Host/Catalyst component numbers only; physical iPhone required |

## E. Legacy removal / docs / tests

| # | Problem | Status |
|---|---|---|
| E1 | Legacy Steps 4–9 (MK ride overlays/labels/tap/playback*, store split, JSON loaders, bundle audit) | Deferred — gated on visual verification stage + product decision (trip-less regions). *Playback already removed entirely by O (2026-12-12) |
| E2 | JTRP v2 pipeline still in tree | Fixed — retired 2026-12-12 (plan decision 6): `RailCore/Pack`, its tests, the railbake pack commands/tests and the bake/budget/freshness scripts deleted; RLPK/TRPK is the only shipping format. RegionBake/DisplayInput kept. |
| E3 | Port fixtures 9 stale + generator slow | Deferred (diagnosis cancelled at stop; regenerate+re-verify per fixture) |
| E4 | 14 pre-existing JS test failures | Deferred (verified non-causal to this session; 1 evidence file on external drive) |
| E5 | ADR supersessions (region inventory, rendering paragraphs) | Partial (plan/requirements updated; formal ADRs owed) |
| E6 | Dataset-switch gate (list trips whose path/distance changes; stats migration) | Deferred — must run before stats move to pack lengths (228-trip diff list exists in evidence log) |
| E7 | Rules-compliance violated rows | A4→B2 fixed; S4/S6→E1/E2; F1→D1; F2→D2; F3/F6→D3/D4 |

Step 4a note (2026-12-12, E1 partial): the interim MK ride OVERLAY path is
removed — coordinator ride-overlay clusters deleted (ridePolylines assembly,
selected/batch/casing overlays, rides-only incremental installs, retiring
casings, station-circle overlay), and `RideStrokeBuilder`,
`RideOverlayBatching`, `RideIncrementalUpdate`, `RideStationOverlay` plus
`RideStrokeBuilderTests`/`RideOverlayBatchingTests`/`RideDeckStateTests`
moved to `legacy/rail-display-history/` (not built). `MarkerSetupCache` and
`RideDeckState` were relocated into `MapRideMarkers.swift` because the
surviving marker/label pass still reads them. Metal trips (PackTripSolver +
batch publish) are now the only ride display, unconditionally — no MK
fallback. Deferred within E1: ride annotations/labels and the tap index
stay until the Metal tap port; store split, JSON loaders and bundle audit
unchanged.

## F. Product decisions needed

1. Solver suspect semantics: JTM partial-emission (gap) vs demo draft-never-drawn — implemented as JTM adaptation; confirm or request demo semantics.
2. Similarity-tier official distance is self-referential (suspect guard cannot fire there; Sunrise leg 4 pathology remains) — accept or redefine official as unrestricted pure shortest.
3. MSAA 4× cost on phone (S implements demo parity; revert if perf stage shows cost).
4. Legacy Step 4 product call: trip-less regions show no trips (removes MK fallback).
