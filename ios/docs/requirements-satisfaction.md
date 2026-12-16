# JTM iOS requirements — satisfaction map vs the Apple-rail migration

## 2026-12-11 resumed session — supersedes the stop-time status below

**35. All-lines station symbols.** Ordinary station dots replace station
operator artwork, including at transfer stations. Line names and station
names stay. Line logos no longer participate in layout or rendering.
This applies to the RailMap overlay, leaving detail cards unchanged.

**36. User-trip alignment.** Both modes use the current RLPK lane and
exact screen scale. Missing live lanes, era-only paths and gap chords
are omitted in this view. Track coverage and centerline alignment are
separate checks. The Tokyo regression samples each visible stroke segment
at both ends and the midpoint against one common drawn lane, within
0.001 screen points after Float conversion. At 10, 10.25 and 100 map
points per point, 302, 306 and 1,270 segments respectively passed. The
test also checks for ordinary dots and text labels without shields.
It does not establish correct lane identity for every trip or coverage
of every station outside the sampled views.

Rows 24–33: Metal compiles editable sample/user trains with PackTripSolver.
The workspace still supplies a filtered ride list from the legacy store, so
old-solver latency remains in end-to-end launch. Editor, stats, tap and
playback dependencies remain. Do not retire their data yet. ADRs 0003,
0006 and 0008 already mark their superseded portions.

Simulator C76BC728-2452-4422-AFF8-2D1923F576B2, Debug, real packs.
The original adapter output was 65/286 before correcting source station
codes. After rebuilding the four packs, cold resolution took 372.88 s.
Both compilers emitted 286/286, with 58 identical ref/gap sequences.
Only 90 old outputs contained refs, failing the original adapter guard
(257 required). New production coverage uses the same 90% guard on pack
results, and all 286 contained refs (10,795 total). The census retains the
adapter as a comparator. This is a display switch only. No stored journeys,
editor paths or reported mileage were migrated.

| Region | Same emission | Identical refs/gaps | Adapter ms after solve | Pack ms with hints | Without hints | Changed legs |
|---|---:|---:|---:|---:|---:|---:|
| JP | 256/256 | 58 | 0.443 | 25.289 | 0.952 | 22 |
| TW | 28/28 | 0 | 0.329 | 2.368 | 0.603 | 0 |
| HK | 1/1 | 0 | 0.218 | 3.104 | 0.602 | 0 |
| MO | 1/1 | 0 | 0.175 | 0.593 | 0.293 | 0 |

These are per-trip timings before moving the unchanged overlap cutoff
ahead of pattern scoring. JP changes comprise 16 user-name restrictions,
4 pattern restrictions and 2 penalized paths. Three TW legs in
`journey_C929D1DB4BBEDD1ED71B9C4885026D78` remain disconnected.
Cross-line transitions inside a search or authored chain require the
same physical slot and cm. Direction preferences, era chain coverage
and validity gaps remain as described in handoff §7.9.

**37. Intersecting lines are not parallel lines (user, 2026-12-11).**
A line crossing another at a junction must not adopt the main link's lane
slot at that node — doing so bent the crossing line into a sharp hairpin
(Tokyo: Keiyo St. against the Tokaido/Yamanote corridor). `JunctionLayout`
now skips main-slot adoption when the piece is not roughly collinear with
main (|cos| < 0.5) **and** its own line continues straight through the
node; branching/ending lines still adopt (L16 preserved), and an own
through-bisector normal is kept for the crossing line's own join.
Regression: `testCrossingPieceDoesNotAdoptMainSlot` (demo
`JunctionLayoutTests`, 19/19 pass incl. L9/L10/L12/L15/L16; both
TransitCore copies identical). Host re-verification 2026-12-11 23:48:
`PackTripSolverTests|CompiledTripAdapterTests|RideRouteResolutionTests|
FlexibleRouteSolverTests` 60/60 pass (host, no simulator).

Host-side census corroboration (temp package, real packs, debug):
JP 256/256 emitted, 0 trips with gaps, 10,384 refs; TW 28/28 (1 with
gaps); HK/MO 1/1; total refs 10,795 — matches the simulator census above.
Hints changed 19 JP trip choices on host (simulator census: 22 legs).

The 228 trip IDs and before/after path lengths and gap counts are the
`[PackCensus] diff` rows in `rail-SystemTripsMetalCompileTests-230345.log`
under the external local evidence root. Zero cm here can mean a gap-only
adapter result. Preserve this list for review before any mileage switch.
Warm simulator launches of the isolated Tokyo loop store loaded 16/16
with zero recompiles (`jtm-pack-host-2314.log`). This does not establish
physical phone budgets. The cache is per store and keyed by compiler
version, pack content, country and sorted-key Train encoding. Deletion
does not yet append tombstones. Compaction alone cannot identify an
absent train from a filtered viewport.

Status: mapping of all inventoried requirements (JTM repo docs, demo
`docs/jtm-fit/**` + `docs/rebuild-spec/MOD-*`, apple-maps-rail-re
`USER-REQUIREMENTS.md` / `examples/real-data/REQUIREMENTS.md` / handoffs)
against `apple-rail-rendering-plan.md` (public-API Metal sibling,
precompiled JP/TW/HK/MO packs, on-the-fly trip compilation).

Verdicts: **SATISFIED** by the plan as written · **AMEND** = plan needs the
stated addition (already applied to the plan where noted) · **DECIDE** =
open product/licence decision blocking that item · **RETIRED** by the
user's 2026-12-10 decisions (JP/TW/HK/MO only; big DB changes allowed).

## 1. Permanent constraints — SATISFIED (plan preserves each)

| Requirement | How the plan satisfies it |
|---|---|
| Dynamic Type clamp `.xSmall…xLarge` on every surface incl. Debug; UIKit measurements same bounds (`ios/AGENTS.md`) | LabelSprites port: `UIFont` measurements clamped to `AppTypographyPolicy`; plan §Module lift |
| iPhone portrait only; iPad own orientations | Host uses portrait phone viewport as style-zoom reference; no landscape assumptions added |
| NA retired, never packaged/loaded | Bundle = JP/TW/HK/MO only (plan decision 5); NA not migrated |
| Physical-topology routing only; no proximity/name/transfer connections; cross-track needs reviewed evidence + surveyed endpoints; through-service display independent of solvability | Trip compiler consumes pack physical graph + reviewed junctions only; display through-service rendering stays independent (demo pack already encodes this split) |
| Fail-closed solving; guard-rejected drawn only as explicitly unproven, excluded from mileage/coverage/stats, offered for repair (ADR 0007 + amend. B) | Compiler emits unproven refs/gaps, never invents connectors; stats read only proven refs |
| Basemap dimming full-viewport above basemap, below railway; no per-tile dimming, no extra dimming animation | Layer order preserved: `BaseMapDimming` (MK overlay) below Metal layer; Metal pass must not reimplement dimming (plan §layer order) |
| WGS84 canonical; display datum transform exactly once at MapKit boundary (TW/HK/MO; KR dropped) | **AMEND applied:** the single seam becomes the pack reader (transform once per vertex at decode for TW/HK/MO); renderer and stats never see display coords |
| Local JSON journey store, atomic writes, offline-first (ADR 0005) | `train-store.json` stays the editable source of truth, unchanged schema 1.3 export contract |
| Module boundaries (ADR 0001/0002): portable modules Foundation-only (+ scoped SQLite exception), native SwiftUI+MKMapView, no MapLibre/WKWebView | Lifted demo core is Foundation/simd/Compression only; host is `UIViewRepresentable` MKMapView + public-API sibling. ADR 0006/0008 rendering paragraphs need superseding ADR (see §6) |
| Verification policy (chat review + focused tests; no umbrella runners; one heavy job at a time) | Plan steps use focused checks only; spike is one defined heavy job |
| Vector point economy (straight spans = 2 endpoints; keep stations/bends/joins; preserve identity/topology/mileage) | Pack builder audit item (converter conditioning already follows this; add explicit builder check) |
| Times in trip-region zone; overnight rollover; `covers(_:date:)` single rule | Stored-form/editor untouched by migration |
| One feature ↔ one implementation (R183/R210) | Plan deletes dual paths (old MKMultiPolyline network path removed at switch-over) |

## 2. Regions — RETIRED conflicts to record formally

- Five-region shipping (JP/TW/HK/MO/KR) and CN-kept-hidden requirements
  conflict with the user's current decision (JP/TW/HK/MO only). **DECIDE/
  record:** KR/CN requirements are retired by the 2026-12-10 decision;
  JTM docs (README region list, ADR 0003 inventory, datum set, country
  connectivity) need an ADR superseding the inventory. No code action
  beyond not packaging them.

## 3. Display — SATISFIED with two scoping amendments

- **Network style = demo Apple style** (widths by zoom×type, casing,
  corridor slots, MOD-3 smoothing, station dots incl. MOD-2 split dots,
  zoom windows/labels) uses the lifted renderer and `style.pack` with
  the JTM station-dot policy in row 35. MOD-2 parent behaviour (MOD2-APP),
  MOD-1 merged names (needs hidden-member names in pack — pack already
  carries mergeGroups/member lines), L1/L1a rail-only labels (converter
  `labelRole`) all ride along.
- **Trip style = JTM style, NOT Apple (V23)** — **AMEND applied:** plan
  now scopes "Apple-style" to the network only. Trip rendering uses demo
  `TripScene`/`TripStyle`, whose constants were ported *from* JTM
  (selected casing, cross-day dash, unproven dotted, markers, dimming) —
  satisfying V23/N-JTM-TRIP-STYLE by construction, provided the port keeps
  those constants (single trip-colour source `#d9364f`, selection rules in
  §5 below).
- **Selection/switch behaviour** (selecting a trip hides all-lines, dims
  others, keeps zoom; layer toggles per category; ≤500 trips drawn;
  direction arrows): SATISFIED by demo `TripLayerModel` semantics
  (allLines/trips switches, selected-trip casing) — port must keep the
  JTM-side behaviours (hide network stations when a trip is selected is
  already both apps' behaviour).
- **Sharpness during zoom / frame behaviour** (no blur, scale-then-fade,
  ProMotion on gesture, no orientation lock): SATISFIED structurally by
  Option C (own display link + GPU vector redraw + @3x art decision in
  plan). Pitch lock remains **DECIDE** (see §7).

## 4. Data pack contents — the load-bearing amendments

The pack must carry **two graphs**, not one (resolves L7×L9a and V15/V16):

| Table | Contents | Satisfies |
|---|---|---|
| Display links (per level) | Pruned §K-through-path, L7 branch-removed, L3-smoothed, L4/L6-merged geometry + per-link member records (union on merge, own on parallel, none on removed) | Display, L1/MOD-1 labels, L9 consistency + build check |
| Physical section graph | Full N02-derived sections (unpruned pedges), per-section official lengths, station-platform dot offsets (cm), direction (起点/上下 where known), validity intervals, reversal nodes (37 switchbacks + justified track points) | V9/V14/V15/V16 distances dot-to-dot, V18/V24 reversals, V19 direction, L9a shared pedge ids for ridden-track/coverage |

- **L9/L9a**: SATISFIED for JP by construction (NA1 records in pack +
  build check exits 1 on violation). **AMEND:** pack-build audit must
  enumerate every L9a field per region (name, company, railway/operator
  type, section/pedge ids, station group codes, JTM station ids, official
  lengths, direction, validity/history ids) and define TW/HK/MO equivalents
  (official lengths/ids from TDX/official sources — no N02). Scoped files
  prove the JP check, not field completeness everywhere.
- **V14 terminal dot**: pack display ends trimmed at terminal dots;
  physical graph keeps trimmed ends for routing; switchback exception via
  reversal table. Distance interpretation (**DECIDE**): mileage = physical
  length between dots (trimmed) — consistent with V15; raw official section
  length is kept as a separate field for stats views that cite it.
- **V15/V16 distances**: SATISFIED only with the physical graph above;
  display-link lengths must never feed mileage. Demo trip distances already
  come from `n02_cm` (physical), and the on-device compiler must read
  distances from pack physical tables, not from sliced display geometry.
- **History (H1–H5, ADR 0011)**: **AMEND:** pack carries era sections +
  half-open validity `[valid_from, valid_to)` per section/station and
  era station names; compiler applies trip-date validity (undated ⇒
  no-`valid_to` edges only). Current-only pack would conflict — plan now
  states era tables are part of the bundle (JP era data exists in demo
  `hist.db`/`eraSecs`; TW/HK/MO validity from JTM `rail-history.json` at
  bake time).
- **Identity**: pack carries JTM registry ids (`st:`/`lp:`/`cx:`) + aliases
  as fields (Option A). **AMEND:** with ids in the pack, the registry-settle
  machinery (6 upgrade sites, 3 subscribers, wait+replay) is deletable —
  ids are resolved at compile against the pack, never pending at runtime.
  Export contract (schema 1.3) unchanged.
- **Licence (RESOLVED by user, 2026-12-10):** ship the apple-derived
  database (packs converted from captures) directly in the app. **Raw
  Apple capture data (captured tiles/dumps) is never published/bundled** —
  it stays in the RE workspace. This supersedes the earlier APL-1
  "not shippable" note for derived data; the licence doc must record the
  supersession. Historical requirements are removed (user decision):
  retired/superseded requirement text (KR/CN shipping, NA, old
  verification stages, superseded rendering decisions) is deleted from
  current-facing docs, and unsupported regions (CN/KR/NA) are removed
  completely — not packaged, not loaded, no compatibility paths.

## 5. Trips: storage, compilation, editing — SATISFIED with amendments

- **Editable source of truth unchanged** (`train-store.json` stops +
  routeSections + policy). **AMEND:** persisted *compiled-trip cache*
  (derived only, keyed by pack version + trip digest) is kept so warm
  launch does zero solves (solve-once rule) — compile-on-edit only,
  <1 s budget per edit (assembly against precompiled chains; JTM solver
  only for section sequencing on edited trips).
- **Compiler must return per-leg refusals** (V2: node/sections/reason) and
  whole-divergent-section alternatives (V7) — JTM's existing solver already
  produces these; the assembler must not flatten them away.
- **V3 forced gaps**: assembly emits gap refs from failure point; excluded
  from mileage (V3a). Supported by demo `Gap` records.
- **V4 picker / V6 templates / editor flows** (live route, conflict list,
  pass-fill, autofill honesty, pending routes, ticket OCR, ChatGPT assist):
  editor-side, untouched by the render/data migration except that picker
  reachability and autofill read the pack physical graph. **AMEND:** pack
  must expose adjacency for picker bounds (same line + 1 connection).
- **V21/V22 times**: stored-form untouched.
- **V1 validation** (refuse unconnected jumps/impossible turns; fitted
  turn limits): JTM solver guards retained in the sequencer.
- **500-trip cap, budgets** (≤300 MB peak at 500 drawn, cold <5 s, warm
  0 solves, ≤30 MB packs total, JP ≤22 MB): bundle JP+TW+HK+MO packs
  measure 14.96 MB total — inside ceilings. Demo JP pack alone (11.7 MB)
  fits JP ≤22 MB. Runtime budgets are spike measurables (plan step 1),
  not yet evidenced on phone.
- **Dataset-switch gate (R062/#92)**: **AMEND:** before switching users to
  pack data, list every trip whose path/distance changes; user reviews.
  Stats then move to pack lengths with differences listed first (#74).
- **Offline/local-first**: packs bundled; rail layer must render even if
  MapKit tiles fail (Option C own drawable satisfies this; the demo hook
  path would not).

## 6. Conflicts requiring ADR/doc updates in JTM repo (not code)

1. Region inventory (KR/CN retired) — supersede ADR 0003 inventory, README,
   datum set (drop KR), country-connectivity fields.
2. ADR 0006/0008 rendering paragraphs (MKMultiPolyline shipping path) —
   superseded by the Metal-sibling plan (recorded user decision
   2026-11-12 had paused the canvas pending a spike; this plan is the
   new decision, spike criteria in plan step 1).
3. Runtime JSON network inputs (ADR 0008/0010/0011/0013 runtime readings) —
   replaced by packs; `train-store.json` and timetable SQLite explicitly
   carved out as keepers.
4. JS parity contract: frozen fixtures retire when the old solver is
   removed (already user-decided 2026-11-13); display parity tax ends when
   both apps read the same pack format.
5. README stale "Add empty dates" (feature removed R147) — fix opportunistically.

## 7. Open decisions for the user

1. ~~**Licence path (§4)**: clearances vs rules-mode-only shipping packs.~~
   **Resolved 2026-12-10:** ship apple-derived packs directly; never bundle
   raw capture data.
2. **Pitch lock on main map**: plan locks pitch off (2D camera); current
   JTM allows pitch. Research doc marked it "Decision?" — still open.
3. **Simulator/device ban**: spike measurements need a defined device run;
   current ban (2026-11-12/13) blocks evidence until lifted for that run.
4. **V14 distance interpretation**: dot-trimmed physical length (plan
   assumption) vs raw official section length for mileage.
5. **KR retirement formalities**: confirm KR is dropped entirely (not just
   unpackaged) so registry/datum/docs can be cleaned up.
6. **同名站 decision list** (JP 40 pairs etc.) — still awaiting user answer;
   pack MOD-2 decisions must match whatever is decided (current default:
   separate).

## 8. Bottom line

The migration direction satisfies the large majority of inventoried
requirements **structurally** — precompiled packs are exactly what
S1/S2/#94 prebuilt-pack decisions asked for, and on-the-fly assembly is
what T2 always required. The real gaps are pack *contents* (physical
graph + dot offsets + validity + reversals + identity fields, per region),
the licence gate on apple-derived data, and three product decisions
(pitch, device-run permission, KR retirement formalities). None of these
require changing the direction; all are now recorded in the plan as
explicit steps or gates.

---

## Chat requirements audit (2026-12-11)

Every user requirement stated in the 2026-12-10/11 chat, grouped (duplicates
collapsed), with current status. Evidence: audits, build/test logs and
screenshots from this session.

| # | Requirement (grouped) | Status |
|---|---|---|
| 1 | Re-check alignment vs Apple captured data incl. override rules; forced-station bend without line translation | **Fixed** — audit + measurement; bend mechanisms localized (align_group taper, move_station_node lateral discard, z≤10 endpoint-only merge, region fallback) and fixed (F4 guarded reconversion, pinning, tapers) |
| 2 | All trips re-checked, esp. transfer stations; zoom-out and all-lines/user-only switch keep dots on own tracks, no breakpoints, lines connect to dots | **Fixed (demo)** — F1/F2/F6/F7/F8; mesh harness all high-zoom ≤15 m, mode switch provably invariant; 24 automation screenshots inspected. **Pending in JTM iOS:** TripScene wiring of compiled trips (seam done, host feed pending) |
| 3 | Fix one-by-one, per-section subagents in parallel, consolidate/merge, small steps; local example trips + screenshots + launched-app visual check; CUA driver | **Mostly fixed** — fixes F1–F8 + integration steps landed and merged in tree; automation screenshots + CUA launch screenshots done; CUA interactive input blocked by screen lock (simulator used instead) |
| 4 | Analyze JTM iOS; make its rail data use demo Apple-derived style+data like demo app; non-overlapping subagents | **Done (analysis)** — 5-section inventory + plan doc |
| 5 | Big DB changes; all rail data precompiled; user trips compile on the fly; editable; phone-fast; short compile times | **Partial** — precompiled packs bundled (06-packs verified in .app); CompiledTrip adapter implemented+tested; on-device compile not yet wired into JTM runtime; compile budgets: display bake cached (0.13 s hit), packager ~40 s JP |
| 6 | Residuals: F4 full reconversion count; F5 region rebuild measure; low-zoom along-track; national z10 D11 | **Done** — F4: 1545 stations ≤15 m after guard; F5: measured zero-effect (drift 0 on 77 edges); low-zoom: root cause = candidate selection, ≤1.6 pt on screen; D11 national: z≤10 pass (z10 worst 4.75/5.0), z11/13/14 + D2 failures pre-existing (HEAD-identical) |
| 7 | Full JTM code audit → document; one interface↔one impl; one style per feature; first principles, no redundancy/fallbacks, A+B not ABCD; placement & layer-transfer perf | **Done (analysis)** — ios/docs/code-audit.md (A–E sections consolidated) |
| 8 | Fix everything from the audit | **Partial** — batch 1 done: validateSupportedRegions+tests deleted, dead code deleted (solveMissingConcurrently, RideResolver, GeometryLevelCacheKey, DraftMapPins, DisplayLocatable moved to tests), MergedStore single export, awaitScopeRegistry Void, menu optimizations, KR/CN removal. Deferred with reasons: solver merges (PhysicalRouteMatcher, LocalJourneySearch vs StationIntervalResolver), RidePersistenceQueue/SharedRouteWork (load-bearing), label stack/tap-index sprawl, JTRP deletion |
| 9 | Plan with mostly public API, same performance+style, Apple Maps base | **Done** — apple-rail-rendering-plan.md Option C (MTKView sibling) |
| 10 | Uploaded-constraint: static testing first, fix code, then merge + full test; use subagents in parallel | **Followed** — static sweeps (160 files parse-clean, symbol greps) preceded fixes; simulator full build after fixes |
| 11 | Read all previous JTM iOS requirements from repo docs; satisfy them | **Done** — this file (mapping) + plan amendments (dual-graph pack, licence decision, datum seam, diff gate) |
| 12 | Only JP/TW/HK/MO data in app; completely remove CN/KR/NA + historical requirements; no compatibility | **Done** — code/docs/data/scripts: regions, loaders, badges (68 files), data files (~297 MB), builder enumerations all removed; grep-clean except retirement lines, zh-CN language, China-map-service datum comments, Kintetsu kr-railway URLs, Kaohsiung KRTC |
| 13 | Completely remove old JTM iOS data; fully adopt demo data style; throw away old rail display, fully adopt demo systems | **Partial — in progress** — new display path live (Metal host, network overlays/annotations suppressed, packs+style.pack bundled, screenshot-verified at country zoom); old display code still present-but-unreachable (deletion after trip wiring); old data loaders/files still copied for solver until compiler wiring lands (next step) |
| 14 | Pack format = demo RLPK v7 | **Decided + recorded** — JTRP v2 retirement pending deletion step (code still present, unused by host path) |
| 15 | Apple-derived database ships directly; raw capture data never published | **Recorded + satisfied by construction** — bundle contains derived packs only; no capture dirs copied (grep-verified) |
| 16 | Use iOS simulators to test after build | **Done** — simulator builds/tests throughout (17e + 18 Pro Max); TripPerformanceUI rerun in progress at audit time |
| 17 | Break long scripts into subsections + merge at end | **Done** — copy-rail-packages.sh → 41-line orchestrator + 01–05 (+06 packs); build-display-network.py 4,636 lines → 13-module package + thin launcher, byte-identical outputs verified |
| 18 | Find reason for script problems, fix scripts | **Partial** — display-builder slowness root-caused (CN data volume + no cache) and fixed (input-hash cache, 0.13 s hit; cold jp ~9 s); port-fixtures generator: partial regen consistent + parity tests pass, full regeneration still slow/pending (no hang reproduced in final state) |
| 19 | Full check of integration (new data/new style/new compilation) | **Done at check time** (nothing landed yet); since then lift+host+seam landed — recheck = this audit |
| 20 | Use JTM system trips, adapt to new format, test | **Done (demo-side + adapter)** — system trips compile byte-identical via demo pipeline (255/256 JP, sole draft Sunrise Izumo; TW defect noted); CompiledTripAdapter implemented in RailKit with 12 tests + census; runtime wiring pending (#13) |
| 21 | Automatically plan and implement | **In progress** — plan doc + steps 2–4 largely executed; steps 5 (host trip feed) and 6 (old-data deletion) remain |
| 22 | Remove validateSupportedRegions tests + related region code; do not block regions | **Done** — function, call sites, refusal case, and tests deleted; unsupported regions fail closed at solve/display only |
| 23 | Menu code analysis + optimize; fully adopt demo display style | **Done (menu)** — shared builders, 8-site Copy/Share collapse, filter-menu collapse, More-menu merge, dead param removed; demo style adopted for network display |

## Chat requirements audit — late session 2026-12-11 (addendum)

Appended after the stop; full record in `handoff-2026-12-11.md` (§2, §12, §17).

| # | Requirement (grouped) | Status |
|---|---|---|
| 24 | Demo/system trips rendered on device in exactly the same format as user-added trips; compile trips one by one into user trip database/tiles with optimized compiling | **Partial** — samples already fold into user store as ordinary `Train` rows; host incremental compile + append store landed; PackTripSolver written but census/host-switch pending (handoff §7.2) |
| 25 | Keep on-device solving when updating JTM | **Satisfied by design** — decision 7; implementation repivoted pack-native (row 31), device solving unchanged |
| 26 | Highly flexible solver: freely add/remove/transform solved sections | **Done (additive)** — `FlexibleRouteSolver` + `SectionProblem` with transforms/incremental resolve, 13 tests reported; authored-fallback deviation flagged (production no-fallback semantics must win) |
| 27 | Per-trip display （逐个显示） | **Superseded by user** — explicitly cancelled for performance; batch publish landed (`publishes=1`) |
| 28 | User-trip tile + database as appendable type; big DB restructuring allowed | **Done (code) / unverified (tests)** — `UserTripTileStore` framed append-only format, host preload/append wired; its 9 tests never ran (build blocked at attempt) |
| 29 | Perform well on a phone displaying trips | **Partial** — batch publish, incremental source, fingerprint memo landed; physical-phone budgets (≤300 MB, cold <5 s) still unmeasured; simulator baseline 1066 s wall / 802 MB peak |
| 30 | Every trip solves quickly; preserve up/down judgement, auto/manual parallel-route selection, through-connection reading, unconnectable exclusion | **Specified + implemented in PackTripSolver; unverified** — capabilities mapped to pack mechanisms (handoff §14); synthetic tests never completed a run; census never run |
| 31 | Each solve uses as little dataset as possible | **By construction in new solver** — interval-chain graph (~9.6k edges) + lazy pattern index vs ~377k-node section graph; old path audited, optimization abandoned at pivot |
| 32 | Do not reuse existing implementation; optimize from new data/style + demo implementation | **Done as pivot** — decision 7 amended; `PackTripSolver` follows demo `TripCore` logic over TRPK tables; old solver retained only for editor/stats interim |
| 33 | Use user company/line input + limited-express data with automatic similarity matching for line selection and speed | **Implemented, unverified** — `PackTextSimilarity` (0.75/0.85 + margin), company/operator token + pattern hints, soft penalties + 3× detour guard; census delta never measured |
| 34 | Stop everything; document everything incl. requirements and unfinished jobs; give handoff prompt | **Done** — this addendum + `handoff-2026-12-11.md` (§11 prompt; §§12–19 full record) |
