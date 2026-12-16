# Rules compliance audit — all local docs vs current JTM implementation (2026-12-12)

Scope: every binding rule in the three merged repos (`JTM-iOS-App/`,
`transit-style-test-app/`, `apple-maps-rail-re/`), audited rule-by-rule against
current code by static reading/grep only (no builds, no simulator; other agents
own builds). Canonical docs only — `.claude/worktrees/**` copies, `.build`
products and generated DerivedSources excluded.

Relation to `requirements-satisfaction.md`: this audit **extends and corrects**
its §1 (permanent constraints) and §8/rows 24–35 where late 2026-12-11/12
decisions changed status (dark-style sRGB + period fixes, batch publish,
PackTripSolver host switch, `stationDotsOnly`). Where this file disagrees with
§1/§8, this file's verdict + the supersession chain in §3 wins; §1/§8 text is
not repeated verbatim.

Verdict tally (counted from §2 rows): **Compliant 47 · Partial 34 · Violated 7 ·
Superseded 5 · Inapplicable 1 = 94 inventoried rows.** (Further superseded
sub-clauses inside D9b/D12/A4/T1 are chained in §3.) Owners for gaps:
`dark-style` · `logo` · `flicker` · `perf` · `legacy-removal` (agents already
running; converter/pack items go to `legacy-removal`).

## 1. Rule inventory (grouped; source = doc file:line)

### P — Permanent product constraints (`ios/AGENTS.md`, root `AGENTS.md`)

| ID | Obligation (one sentence) | Source |
|---|---|---|
| P1 | Every surface incl. Debug clamps Dynamic Type to `.xSmall…xLarge`; UIKit measurements same bounds. | `ios/AGENTS.md:6-10` |
| P2 | iPhone portrait only (keep rotation-lock coverage); iPad keeps own orientations. | `ios/AGENTS.md:11-12` |
| P3 | North America retired: never package/load/migrate/provide compatibility for US/CA data; `backups/north-america/` never an app input. | `ios/AGENTS.md:13-15` |
| P4 | Routing uses physical topology only — proximity/names/transfer groups/coincidence/through-display never create connections; cross-track needs reviewed evidence + surveyed endpoints; through-display independent of solvability. | `ios/AGENTS.md:16-20` |
| P5 | Basemap dimming covers full viewport above basemap, below railway; no per-tile dimming, no extra dimming animation on highlight. | `ios/AGENTS.md:21-23` |
| P6 | Verification: chat review + focused checks only; no umbrella runners/full matrices/synthetic campaigns; one heavy job at a time; unmeasured claims reported as unmeasured. | `AGENTS.md:3-22`; `ios/VERIFICATION.md:14-92` |
| P7 | New evidence only on external `/Volumes/JTM Evidence/...`; never iCloud/internal fallback; pause writes when unmounted; no schedulers/eviction. | `AGENTS.md:26-44` |
| P8 | Straight spans = 2 endpoints where possible; keep station/bend/join vertices; preserve identity/topology/mileage when simplifying. | `AGENTS.md:48-51` |

### A — Architecture decisions (`docs/decisions/0001–0014`)

| ID | Obligation | Source |
|---|---|---|
| A1 | `RailCore` Foundation-only (+ scoped SQLite exception); presentation in `RailPresentation`; SwiftUI/MapKit/persistence in app target. | `0001-*.md:17-26` |
| A2 | Native SwiftUI + `MKMapView` via `UIViewRepresentable`; no MapLibre/WKWebView/SwiftUI-`Map`-only. | `0002-*.md:17-19,33-36` |
| A3 | One unified workspace, region scope filters not unloads, geometry decoded on demand. | `0003-*.md` (inventory superseded, see §3) |
| A4 | WGS84 canonical everywhere; display transform exactly once at MapKit boundary (TW/HK/MO/KR); stats/caches never use display coords. | `0004-*.md:17-27` |
| A5 | Journeys as atomic local JSON, single writer, one validated recovery backup; solved geometry is re-buildable cache, not exported. | `0005-*.md:17-26` |
| A6 | Bounded render work: explicit LOD, padded-viewport culling, shared-tolerance decimation, final vertex budget, rebuild only on bucket/viewport change. (Mechanism superseded 2026-12-10.) | `0006-*.md:17-20,32-35` + header |
| A7 | Fail closed: never invent station-to-station geometry; guard-rejected drawn only as explicitly unproven, excluded from mileage/coverage/stats, offered for repair. | `0007-*.md:16-25`; `0007-amendment-1:59-70` |
| A8 | Chunked display DB: manifest + per-line chunks, load padded-rect + closure only, 16 MB LRU, overview chunk <z7, backbones always loaded. (Superseded 2026-12-10 by RLPK.) | `0008-*.md:28-66` + header |
| A9 | Detail ladder reads viewport-normalised zoom `cameraZoom + clamp(log2(390/shortEdge), −1.5, +0.5)` for line+station min-zoom on both platforms. | `0009-*.md:32-55` |
| A10 | One station-table schema + one code grammar per region (jp/tw/hk/mo); legacy codes readable via alias; one readings row shape. | `0010-*.md:30-50` |
| A11 | Solver network = current + dated history overlay; validity half-open `[valid_from, valid_to)`; undated ⇒ no-`valid_to` edges only; date+revision in cache key; snapping obeys validity. | `0011-*.md:29-46` |
| A12 | Per-ride resolution policy in `RailCore`; typed ambiguity denied, never arbitrary-picked; independent-leg retry never fabricates through-connection. | `0012-*.md:14-26` |
| A13 | Identity registry: opaque stable ids (`st:/lp:/cx:`…), never reused/name-derived; external codes only cross-refs; registry never owns geometry/status. | `0013-*.md:35-44,73-97` |
| A14 | Text-size cap at Extra Large is a feature: never report as defect, never lift/narrow without user's own words + ADR update first. | `0014-*.md:8-21` |

### S — Shipping decisions 2026-12-10/11 (`apple-rail-rendering-plan.md` Decisions 1–12)

| ID | Obligation | Source |
|---|---|---|
| S1 | All-lines network = precompiled packs bundled wholesale; no runtime JSON/SQLite graph builds. | plan `:38-39` |
| S2 | User trips compiled on device from editable stored form; trips stay editable. | plan `:40-41` |
| S3 | Display = demo Apple-derived style via mostly-public-API over Apple basemap, phone-performing. | plan `:42-44` |
| S4 | One interface ↔ one implementation; no fallback ladders; no redundant dual paths. | plan `:45-46`; `code-audit.md` headline |
| S5 | Only JP+TW+HK+MO data packaged/loaded/migrated; CN/KR/NA excluded entirely, no compatibility paths. | plan `:47-49` |
| S6 | Pack format = demo RLPK v7 only; JTRP v2 pipeline retired/deleted once lift lands. | plan `:50-55,376-377` |
| S7 | On-device solving stays, reimplemented pack-natively (`PackTripSolver` over RLPK/TRPK); demo offline Python solver never used for user trips; old solver only where other surfaces still consume it until migrated. | plan `:56-67` (amended) |
| S8 | Compiled-trip store append-only (`UserTripTileStore`): latest-per-train wins, tombstones delete, torn tails dropped, compaction rewrites live set; system trips fold in as ordinary `Train` rows; warm launch zero solves. | plan `:68-80` |
| S9 | Batch publish: compile/append one-by-one internally, mesh published once per session (≤1 GPU upload/frame); per-trip display cancelled. | plan `:81-90` |
| S10 | Pack solver: similarity hints (0.75 hint / 0.85 station + margin) may restrict/penalize, never create topology; authored `sectionCodes`/`lineIDs` hard, no fallback; minimal dataset (interval graph, lazy pattern index); never invent missing pack gaps. | plan `:91-103` |
| S11 | All-lines shows ordinary station dots + names; omit shields/operator artwork incl. collision space; both modes use same displaced lanes; trim along lanes, endpoints on own stroke; never move tracks for icons, bridge missing links, or draw independent MK path during batch load. | plan `:105-112`; req-sat row 35 `:5-8` |
| S12 | Intersecting ≠ parallel: non-collinear (`\|cos\|<0.5`) piece whose own line continues straight must not adopt main's lane slot; branching/ending lines still adopt. | plan `:113-120`; req-sat `:52-64` |

### D — Display RE rules (CONTRACT + Amendments 1–3, MOD-1/2/3, USER-REQUIREMENTS L1–L9a, REQUIREMENTS §G–§L)

| ID | Obligation | Source |
|---|---|---|
| D1 | Units: 1 raw width unit = 1 pt; `×1.54` never applied; px = pt×contentScale. | `CONTRACT.md:32` (§0.3) |
| D2 | Style sampling at integer zoom only; absent key ⇒ `defaultValueForKey`; no carry-forward, no fractional lerp. | `CONTRACT.md:244-251` as amended A-2/A-3 (`CONTRACT-AMENDMENT-1.md:38-39`) |
| D3 | Merge ladder: pass1 same-system+colour-key (linearised), pass2 system-threshold, pass3 group53; representative = first selected else first; hidden members take rep slot, no own row/slot. | `CONTRACT.md:465-471`; A1 B-2/B-3 `:50-51` |
| D4 | One main link per junction (most-slots `m0`, superset candidates, lowest dot with mean direction); others ramp from trunk slot; sign by same-end test; no `lineDegree` gating. | A1 C-2 `:61` (as amended by S12) |
| D5 | Ribbon: bend pieces `max(1,ceil(\|θ\|·0.6437728))`, one-piece miter `1/sqrt(max(0.1,cos²(θ/2)))`, split insertion iff `\|Δ\|>0.2pt`, flat ends, 16-bit sections. | `CONTRACT.md:526-527,566-571` |
| D6 | Station label window `[minZ,maxZ)` via `q(x)=(x·10).rounded()·0.1`; band = fade-out zone, no entry hysteresis; hand-off = data (parent max = child min). | `CONTRACT.md:577-582,621-624`; A1 F-3/D-3 `:72,94` |
| D7 | Dots follow label display incl. collision loss (icon+dots drawn with label alpha; `0xaa==6` required, 7 = MultiPOI no dots). | A1 D-11 `:21`; `CONTRACT.md:622-634` |
| D8 | Label lifecycle exact: 0.4 s QuadOut-in/QuadIn-out, first tick after idle `dt=0`, 0.4-zoom cut, identity carries across tiles/zooms (no flicker), alpha<1/256 not drawn. | A1 F-1/F-2/F-4 `:92-95` |
| D9a | Line labels: spacing 250 pt, name min-zoom rail/HSR 5, urban 11, bus 13, ferry 0; lateral offset = ½(first+last slot offset), no lift. | A1 E-1/E-3/E-5 `:80,82,84` |
| D9b | Shields/logos per attr57 (metro/toei carry from Z11; JR/private never) with gaps 10/2.5 pt. | A1 E-4 `:83` — **superseded in JTM by S11** |
| D10 | MOD-3 smooth corridor joins: default ON, off = exactly Apple; eased ≤6° leans, continuous at nodes/tile edges. | `MOD-3-*.md:3-5,33-50`; `Types.swift:927` |
| D11 | MOD-1 merged names: every merged member named per section, `・` ja / ` · ` latin, canonical (line-index) order, dedup, never truncated; unplaceable ⇒ Apple label fallback; switchable, inspector-marked. | `MOD-1-*.md:15-45` |
| D12 | MOD-2 separate stations: split by line (incl. same-operator/same-line separate platforms) where physically separate; multi-source evidence, never single-source; dot priority on-line > through-spot > platform-centre > move-line (last resort); zoomed-out keep Apple capsules/thresholds. | `MOD-2-*.md:7-74,100-107` |
| D13 | L1/L1a: line labels name only real rail lines (N02 + Apple rail names); service/express/bare-JR records drawn but never named; Shinkansen names stay. | `USER-REQUIREMENTS.md:248-249` |
| D14 | L3/§L smoothing: case-by-case per line type, remove N02 spikes/kinks, keep real curves/inflections/sharp geometry (switchbacks, tram rights, turnouts); never move junction/station/link-end vertices. | `USER-REQUIREMENTS.md:251`; `examples/real-data/REQUIREMENTS.md:250-266` |
| D15 | §K through-station path: choose straightest entry→exit track (bearing continuity), curve along own platform; ambiguous ⇒ judgement packet. | `REQUIREMENTS.md:239-246` |
| D16 | L7 branch removal (display only): one branch per line into station; drop platform fans/sidings/depot leads/stubs/tips past terminal; trips unaffected (full graph). | `USER-REQUIREMENTS.md:255`; converter `branch_prune.py` (README CF3) |
| D17 | L9/L9a: pack carries N02 names/company/type/ids/lengths/direction/validity consistent with drawn links (merged=union, parallel=own, removed=none); build check enforces (exit 1). | `USER-REQUIREMENTS.md:257-258`; req-sat `:156-162` |
| D18 | Evidence rule (RE): findings from code/data only, never screenshots as concrete evidence; re-verify, don't trust cached analysis. | `REQUIREMENTS.md:13`; `USER-REQUIREMENTS.md:242-244` (S1–S3) |
| D19 | L4/L6 JR corridor merge: same Apple z15 link tracks merged ≤60 m at every zoom (accepted ≤15 m geometry / ≤35 m dot drift). | `USER-REQUIREMENTS.md:252,254` (converter-owned) |
| D20 | L5/L8 converter specialisation: per-type/region/corridor converters preferred over one wrong general rule; every diff resolved by checking Apple data unless explicit user override (station dots, L1, V23). | `USER-REQUIREMENTS.md:253,256` |

### T — Trip requirements (`J-TRIP-REQUIREMENTS.md` S/T/V/H + N-JTM-TRIP-STYLE)

| ID | Obligation | Source |
|---|---|---|
| T1 | S2/T1: separate trip dataset + precompiled tiles; trips drawn on top of each other, no parallel lanes. | `J-TRIP:9,16` — no-lanes clause **superseded by S11** |
| T2 | Trips built at runtime from selected stations, cheap to build+display at 500 trips; stay editable; viewing optimised. | `J-TRIP:17-18` |
| T3 | Editable source of truth unchanged (`train-store.json` stops+sections); derived cache only. | req-sat `:197-202`; A5 |
| T4 | V1 validation: refuse jumps between unconnected rails and impossible turns. | `J-TRIP:24` |
| T5 | V2 per-leg refusals (node/sections/reason) + V7 whole-divergent-section alternatives (3→9, big sections first, shown on map). | `J-TRIP:25,31` |
| T6 | V3/V3a forced gaps: dotted straight line only from failure point to leg end; excluded from mileage. | `J-TRIP:26-27` |
| T7 | V4 picker shows only physically reachable next stations (same line + 1 connection); V5 min input = start+stop+times; V6 templates + pass auto-fill (never overwrite user stops). | `J-TRIP:28-30` |
| T8 | V14 terminal dot = line end (beyond-dot track not drawn/routed/counted; switchback exception stays routable). | `J-TRIP:38` |
| T9 | V15/V16/V9 distances dot-to-dot from physical sections only, never display geometry; drawn line stays within measured pixel bound of N02 route. | `J-TRIP:33,39-40` |
| T10 | V17/V20 merged sections keep every member's N02 attrs; labels/stats read membership, never representative-only. | `J-TRIP:41,44` |
| T11 | V18/V24 reversals resolve at stops/terminals/37 switchbacks incl. station-less reversal track points; out-and-back supported. | `J-TRIP:42,48` |
| T12 | V19 direction (up/down) encoded per line, derived from station order, no user input. | `J-TRIP:43` |
| T13 | V21/V22 times non-decreasing (arrival≤departure, overnight +N day), JTM `HH:MM`+`+N` encoding. | `J-TRIP:45-46` |
| T14 | V23 trip display = JTM style not Apple (single colour source `#d9364f`, casing/dash/marker/dim constants from JTM). | `J-TRIP:47`; `N-JTM-TRIP-STYLE.md:20-31` |
| T15 | H1–H5 history: era network chosen by trip date; deltas only (no full copies); dead-line trips still valid+drawn as-at-date. | `J-TRIP:53-57` (=A11) |
| T16 | Hard cap 500 trips drawn on every device incl. Mac (selected first); lists show all; playback/share respect cap. | `docs/jtm-fit/A-JTM-REQUIREMENTS.md` R053 `:40,229` |
| T17 | Selecting a trip hides all-lines, dims others (α replace, never multiply), keeps zoom; layer toggles per category. | `B-JTM-USER-ASKS.md:112`; `N-JTM-TRIP-STYLE.md:22-26` |
| T18 | Alignment: both modes use current lane + exact screen scale; dots on own tracks at transfers in all-lines/user/switch modes; no breakpoints, lines connect to dots. | req-sat rows 2/36 `:10-19,284` (=S11) |

### ST — Storage/pack/licence rules

| ID | Obligation | Source |
|---|---|---|
| ST1 | Pack carries two graphs: pruned display links + full physical section graph (official lengths, dot offsets cm, direction, validity, reversals); display lengths never feed mileage. | req-sat `:149-154,168-171`; plan `:220-226` |
| ST2 | RLPK v7 + TRPK pair from one generation (ordinal join); copy guard warns on newer trippack. | `pack-transfer-audit:129-175`; `06-packs.sh:59-61` |
| ST3 | Ship apple-derived packs directly; raw captures (tiles/dumps) never published/bundled. | plan `:234-239,308-310` |
| ST4 | Licence supersession recorded; historical requirements (KR/CN/NA shipping, old verification) deleted from current docs. | req-sat `:184-193` |
| ST5 | Pack carries JTM registry ids + aliases resolved at bake; no runtime pending/settle machinery. | req-sat `:179-183` |
| ST6 | Dataset-switch gate: list every trip whose path/distance changes under pack data; user reviews before switch; stats move only after. | plan `:338-343`; R062 |
| ST7 | Timetable SQLite (read-only)Explicitly kept; `train-store.json` schema 1.3 export unchanged. | plan `:296,251-253` |
| ST8 | Converter evidence/fit discipline: params fitted vs captures or marked placeholder; writer/decoder round-trip validation; minZoom fallback rule (HSR1/JR≥100km5/JR7/rail7/metro8-9/tram9-10/cable11). | converter `README.md:5-7`; `MINZOOM-RULE.md` table |

### F — Performance/platform rules (`E3-PLATFORM-MISMATCHES.md`, plan budgets)

| ID | Obligation | Source |
|---|---|---|
| F1 | Memory tiered by device (`ResourceProfile`), not fixed 208 MB host constants; purge on warning/background; sprite byte cap. | E3-03 `:29,148-156`; plan `:197-199` |
| F2 | ProMotion on drag/zoom (fades may be lower rate); no 60 Hz cap; overlay-only changes never re-set MapKit camera. | E3-04 `:30,180-187`; plan `:183-184` |
| F3 | Thermal/Low-Power gating; no `.userInitiated`-everywhere; GPU time measured. | E3-07 `:33,270-275` |
| F4 | @3× station art not magnified 2× art; style sheet selected by idiom+scale explicitly. | E3-06 `:32,236-241` |
| F5 | MSAA/resolve/composite inside budget (demo 4× MSAA parity or measured `sampleCount==1` justification). | E3-13 `:39,362`; plan `:200-201` |
| F6 | Shaders precompiled `.metallib` at build (no per-launch source compile). | E3-14 `:40,372`; plan `:202-203` |
| F7 | Pitch decision resolved (lock off for 2D camera or full projection); heading rotation supported, map orientation not locked. | E3-10 `:36,324`; req-sat §7.2 |
| F8 | Rail layer renders even if MapKit tiles fail/offline (own drawable, not MapKit-frame-dependent). | E3-11 `:37,337-339`; req-sat `:224-226` |
| F9 | MapKit attribution remains visible above/beside Metal sibling. | plan `:361-364` |
| F10 | Phone budgets: ≤300 MB peak @500, cold <5 s, warm 0 solves, ≤30 MB packs (JP ≤22 MB); per-trip compile <1 s. | req-sat `:216-220`; plan `:81-90,277-279` |

### PR — Process rules

| ID | Obligation | Source |
|---|---|---|
| PR1 | One feature ↔ one implementation; delete dual label/tap/geometry engines (code-audit A+B targets). | `code-audit.md:121-177`; req-sat row 7/8 |
| PR2 | Every production file assigned exactly once in `source-ownership.json`; new files must join owner group. | `source-structure.md:41`; `VERIFICATION.md:158` |
| PR3 | Licence/data boundary: shippable = N02 CC-BY + small OSM ODbL + JTM ids; never Apple captures or timetable-DB content. | `J-TRIP:82-84` (raw-data clause; derived-pack supersession in ST3) |

## 2. Compliance matrix (current code → verdict)

Paths relative to `JTM-iOS-App/ios/` unless noted. `TransitCore` = `RailKit/Sources/TransitCore/`.

| ID | Implementing file:line | Verdict | Evidence |
|---|---|---|---|
| P1 | `RailMap/Design/AppTypographyPolicy.swift:25-29`; `RailMap/App/RailMapApp.swift:37,48`; UIKit cap `:83` | **Compliant** | Range `.xSmall...xLarge` at scene root + per-window; `preferredFont` clamps trait category. |
| P2 | `RailMap.xcodeproj/project.pbxproj:379-380,412-413` | **Compliant** | iPhone `Portrait` only; iPad four orientations. |
| P3 | grep `us-2025/ca-2025/north-america` in `RailMap`+`RailKit/Sources` = 0 hits | **Compliant** | No NA loader/packaging remains. |
| P4 | `RailKit/Sources/RailCore/Routing/PackTripSolver.swift:31,247,254` | **Compliant** | Fail-closed, similarity never creates topology; through-display separate (`TripScene` kinds). |
| P5 | `RailMap/Map/BaseMapDimming.swift:18`; `RailMap/Map/RailMapView.swift:404,522` | **Compliant** | Full-viewport `.aboveRoads` wash under Metal sibling; no per-tile/animation path. |
| P6 | `verify.sh` (help-only default, modules `swift/build/diagnostic/area`) | **Compliant** | No umbrella/full-matrix runner exists. |
| P7 | `ios/tools/verification/diagnostic-run.py:20,42`; `RailInspection/RailwayEvidenceRoot.swift:6,17` | **Compliant** | External volume required; loud failure when unmounted. |
| P8 | Converter `conditioning.py:38` (J7 per-type); no JTM-side builder check found | **Partial** | Geometry economy baked offline; explicit pack-build audit item (req-sat:107) still owed. Owner: legacy-removal. |
| A1 | `TransitCore` Foundation/simd (style audit §2 md5-identical); SQLite confined to timetable (`VERIFICATION.md:121-123`) | **Compliant** | Lift kept demo core platform-neutral. |
| A2 | `RailMap/Map/MetalRailHost.swift` MTKView sibling over `MKMapView` (plan Option C `:135-141`) | **Compliant** | Public API only; MapFrameHook deleted (E3-01 resolved by design choice). |
| A3 | `docs/decisions/0003-*.md` header “Superseded (region inventory) 2026-12-10” | **Superseded** | Inventory replaced by S5; single-workspace sentence carries over. |
| A4 | Legacy: `RailCore/Pack/RailPackReader.swift:403-408` (single shift site). Metal: `TransitCore/TilePack.swift` (no GCJ code); builder `transit-style-test-app/tools/tile_levels.py:49` `merc()` no shift | **Violated** | RLPK path has no datum seam: TW/HK/MO packs projected from WGS84 lon/lat straight to mp, so Metal network sits GCJ-offset from MapKit basemap. Legacy JTRP reader compliant but retired format. Owner: legacy-removal (+converter). |
| A5 | `RailMap/Infrastructure/Persistence/RideStorage.swift:35,319,331` | **Compliant** | Atomic writes, single owner, backup+meta files. |
| A6 | Mechanism superseded (`0006` header); carryover LOD/culling via `TileScheduler` | **Superseded** | MKMultiPolyline path replaced by Metal sibling 2026-12-10; bounded-work intent lives in F/A9 rows. |
| A7 | `PackTripSolver.swift:247,254`; `TransitCore/TripScene.swift:706` (`gapLines` unproven kind); `TripStyle.swift:47` unproven dash | **Compliant** | Gaps emitted, never chords; unproven styled distinct. Stats exclusion enforced on legacy stats path (see T9). |
| A8 | `0008` header “Superseded (runtime JSON) 2026-12-10” | **Superseded** | Replaced by RLPK bundles (ST1/ST2). |
| A9 | Metal `styleZoom = centerZoomLevel` (A1 C-1); no 390 pt adjustment in `TransitCore/Geometry.swift` path; E3-12 explicitly open | **Partial** | iPad shows phone-density detail over larger area on Metal path. Owner: perf. |
| A10 | Legacy tables still copied for old solver/editor/stats (`RailNetworkStore` etc.); pack ids Option A (req-sat:179-183) | **Partial** | Grammar compliant; runtime-table deletion pending legacy removal. Owner: legacy-removal. |
| A11 | Pack era/validity tables (req-sat:172-178); JP demo `hist.db`/`eraSecs` exist | **Partial** | JP era path built; TW/HK/MO validity-from-`rail-history.json` bake + device proof owed. Owner: legacy-removal. |
| A12 | `RailCore/Routing/` (legacy) + `PackTripSolver.swift:247` fail-closed | **Compliant** | Ambiguity denied in both paths; legacy retained deliberately (S7 interim). |
| A13 | Pack carries `st:/lp:/cx:` (req-sat:179-183) | **Partial** | Ids in pack; runtime settle machinery still present for editor/stats. Owner: legacy-removal. |
| A14 | `AppTypographyPolicy.swift:27` max `.xLarge` | **Compliant** | See P1; cap-change rule respected (no audit proposal to lift). |
| S1 | `ios/build-scripts/06-packs.sh:29,38` copies JP/TW/HK/MO packs | **Partial** | Packs bundled; runtime JSON loaders still present (see S4). Owner: legacy-removal. |
| S2 | `RailMap/Map/MetalRailHost.swift:592` `PackTripSolver(tables:region:)` | **Compliant** | On-device compile live on Metal path. |
| S3 | `MetalRailHost.swift:204-205` sRGB + `:410` per-coordinator period | **Compliant** | Dark RE root causes fixed; style audit §3/§6 verified. |
| S4 | Dual paths persist: `RailCore/Pack/RailPack*.swift`, `RailNetworkStore/EdgeIndexCache`, `CompiledTripAdapter` (`MetalRailHost:166,704` cache) beside `PackTripSolver` | **Violated** | One-impl rule breached until legacy deletion (plan steps 6–7 partial). Owner: legacy-removal. |
| S5 | `06-packs.sh:29,38`; `MetalRailHost.loadPacks` names `[japan,taiwan,hk,mo]` (pack audit §3) | **Compliant** | No CN/KR/NA pack copied or loaded; `all.*` correctly not copied. |
| S6 | `RailKit/Sources/RailCore/Pack/` (`RailPackFormat/Reader/Writer/Ladder`) still present | **Violated** | JTRP v2 code remains after RLPK lift; plan decision 6 deletion owed. Owner: legacy-removal. |
| S7 | Metal: `MetalRailHost:592` pack-native. Editor: `JourneyEditor/TripDraftModel.swift:137` `TripRoutePlanner.Outcome` (old solver) | **Partial** | Amendment allows old solver interim “until those migrate” — migration incomplete, not a breach of S7 letter. Owner: legacy-removal. |
| S8 | `Infrastructure/Persistence/UserTripTileStore.swift:216` tombstone API; `MetalRailHost:529` handles `.tombstone` | **Partial** | Store+host handling landed; handoff §21 host wiring deferred (no safe signal at stop). Warm-zero-solve unproven on device. Owner: legacy-removal. |
| S9 | `MetalRailHost.swift:668` `publishes=1`; `PartialPublicationThrottle.swift:11` | **Compliant** | Batch publish landed; per-trip display cancelled per decision. |
| S10 | `PackTripSolver.swift:45` 0.75 / `:47` 0.85 thresholds; `:266` mirrors adapter rules | **Partial** | Code compliant; census delta unmeasured (req-sat row 33). Evidence gap, not code gap. Owner: perf (measure). |
| S11 | `MetalRailHost.swift:385` `stationDotsOnly:true`; `TransitCore/StationLayout.swift:88-102,134`; `TripScene.swift:8,62` lane centerlines | **Compliant** | Ordinary dots at every zoom, no shields/logos/collision space; trips on displaced lanes. Detail cards unchanged. |
| S12 | `TransitCore/JunctionLayout.swift` (md5-identical JTM↔demo, style audit §2) + regression per req-sat:55-64 | **Compliant** | Crossing adoption skip implemented in both copies. |
| D1 | `TransitCore/RailStyleTable.swift` (md5-identical) | **Compliant** | 1 unit = 1 pt; no ×1.54 anywhere. |
| D2 | `RailStyleTable.sample` (style audit §4 trace) | **Compliant** | Integer-zoom sampling, defaults per A-3. RULES.md fractional-lerp text superseded (see §3). |
| D3 | `TransitCore/RailMerge.swift` (md5-identical) | **Compliant** | Three-pass ladder + linearised colour key in shared code. |
| D4 | `TransitCore/JunctionLayout.swift` main-link rule | **Compliant** | As amended by S12 (later user decision overrides pure adoption). |
| D5 | `TransitCore/RibbonMesh.swift` (md5-identical) | **Compliant** | Bend/miter/split/flat-cap rules shared verbatim. |
| D6 | `TransitCore/StationLayout.swift:85` `LabelWindow.zone(zL:)` | **Compliant** | Three-zone window; band fades out. |
| D7 | `StationLayout.swift:83-86` guards + label-alpha plumbing (`RenderCoordinator`) | **Compliant** | Dots gated with label zone/display incl. collision loss (Amendment D-11). |
| D8 | `TransitCore/LabelAnimator.swift:24-25,98-108` | **Compliant** | 0.4 s fades, dt semantics, 0.4-zoom cut in shared code. |
| D9a | `TransitCore/LabelLayout.swift` + `LineLabelStyle` (A1 E-1/E-5) | **Compliant** | Spacing/min-zooms shared; lateral offset rides bundle centre. |
| D9b | `LabelLayout.swift:212` shields gated by `!profile.stationDotsOnly` | **Superseded** | JTM profile disables shields in all-lines (S11). Demo default unchanged. Do not “fix”. |
| D10 | `TransitCore/Types.swift:927` default `true`; `LanePaths.swift:40` `smoothPaths` | **Compliant** | MOD-3 on by default both apps; off = Apple. |
| D11 | `LabelLayout.swift:321-325,397`; `LabelLine.swift:60` canonical order | **Compliant** | Combined names + Apple fallback; MOD-1 doc “not implemented” line is stale. |
| D12 | Junctions: `StationLayout.swift:105-107,278-345` MOD-2 parent rule. Capsules/modes: `:134` forces `separateDots` under profile | **Partial** | Separate-children data + on-line priority compliant; zoomed-out capsule/white-dot shapes superseded by S11 ordinary-dots rule. Owner: logo (protect S11, do not restore capsules). |
| D13 | `LabelText.swift:49` service exclusion; `LabelLine.swift:53` rail name line | **Compliant** | L1/L1a in shared label code. |
| D14 | Converter `conditioning.py:38` J7 per-type (config `types`) | **Compliant** | Converter-owned; JTM inherits baked geometry. Not re-fit in this audit. |
| D15 | Converter J6 `through_path.py` (§K scoring) | **Compliant** | Converter-owned; runtime inherits chosen paths. |
| D16 | Converter `branch_prune.py` J6c + S8b level prune (README CF3) | **Compliant** | Display-only prune; trips read full graph (two-graph ST1). |
| D17 | Pack `x.memberLines/x.mergeGroups/names` (converter README) | **Partial** | JP consistency built; TW/HK/MO L9a field audit owed (req-sat:157-162). Owner: legacy-removal. |
| D18 | RE-process rule; JTM verification is chat-review + simulator screenshots (req-sat row 3/16) | **Inapplicable** | Screenshot-as-evidence ban was for RE disassembly; JTM process supersedes it for runtime checks. RE workspace still bound by it. |
| D19 | Converter CF1 pair-merge (60 m) | **Partial** | Converter-owned; constant not spot-checked in this audit. Owner: legacy-removal (verify in converter). |
| D20 | Converter stage design (per-type J7, judge packets) | **Compliant** | Specialisation is the implemented architecture (README stage list). |
| T1 | No-lanes clause vs `TripScene.swift:8` lane cuts | **Superseded** | S11 (same displaced lanes both modes) overrides T1 for JTM display. |
| T2 | Pack census timings (req-sat:39-42: JP pack ms/trip) | **Partial** | Simulator/host numbers only; phone budgets unmeasured (F10). Owner: perf. |
| T3 | `RideStorage.swift:319` + `UserTripTileStore` derived cache | **Compliant** | Editable JSON remains source of truth. |
| T4 | `PackTripSolver.swift:247,254` | **Compliant** | Refuses unconnected/impossible; fail-closed. |
| T5 | Solver outcomes in `PackTripSolver` (leg methods per handoff §13) | **Partial** | Per-leg refusals emitted; whole-section V7 choice UI still on legacy `TripDraftModel.swift:137` planner. Owner: legacy-removal. |
| T6 | `TripScene.swift:706` gap lines + `TripStyle.swift:47` unproven dash | **Compliant** | Dotted-from-failure gaps, excluded from mileage on proven path. |
| T7 | Editor legacy (`TripDraftModel`) untouched by Metal migration | **Partial** | Picker-bounds pack adjacency AMEND (req-sat:211-212) owed. Owner: legacy-removal. |
| T8 | `PackTripSolver` terminal trim (req-sat:163-167) | **Partial** | Display trim built; V14 mileage interpretation still DECIDE (req-sat §7.4). |
| T9 | Metal trips: pack physical cm. Stats: `Statistics/MileageStatisticsStore.swift:60,727` still `rail-sections*.json` via `EdgeIndexCache` | **Partial** | V16 holds for Metal compile; stats mileage not yet switched (correctly gated by ST6). Owner: legacy-removal. |
| T10 | Pack membership (`section_line`/`x.memberLines`) | **Partial** | Data present; stats/labels on legacy path not yet membership-read. Owner: legacy-removal. |
| T11 | `PackTripSolver` reversal handling (handoff §14) | **Partial** | Mechanism present; 3 TW legs still disconnected (req-sat:46-47). Owner: legacy-removal. |
| T12 | Direction judgement mapped to pack (handoff §14) | **Partial** | Implemented-unverified_at_scale; TW gaps above. Owner: legacy-removal. |
| T13 | Stored-form untouched (req-sat:213) | **Compliant** | JTM time encoding preserved. |
| T14 | `TransitCore/TripStyle.swift:9,33` (`#d9364f` fallback); `TripScene.swift:583-588` | **Compliant** | JTM trip constants ported from JTM; casing by period only. |
| T15 | See A11 | **Partial** | Same era-table gap. Owner: legacy-removal. |
| T16 | `RailCore/Utilities/ResourceProfile.swift:130` `mapTripLimit=500`; `Workspace/TripHideFilter.swift:14` | **Partial** | Map feed capped; playback/share-cap application not spot-verified in this audit. Owner: legacy-removal (verify feed points). |
| T17 | `TripScene.swift:604,788` batchAlpha/selectDim (replace-not-multiply) | **Compliant** | Selection semantics in shared trip code + host `showsNetwork` gating. |
| T18 | `RibbonCenterlines.swift:4,88` exact displaced centerlines; Tokyo sample req-sat:13-17 | **Partial** | Mechanism compliant + sampled ≤0.001 pt; “every trip” coverage explicitly unproven (req-sat:18-19). Owner: flicker (visual sweep) — evidence only. |
| ST1 | JP pack two-graph built; TW/HK/MO field equivalents defined? (req-sat:160-162) | **Partial** | JP construction proven; per-region completeness audit owed. Owner: legacy-removal. |
| ST2 | `06-packs.sh:59-61` pairing warning; pack audit §4 ordinal probe in-range 40/40 cells | **Compliant** | Warning-only guard (jp newer-trippack legitimate today). |
| ST3 | `06-packs.sh` copies only derives packs; pack audit §1 (9/9 MD5) | **Compliant** | No capture dirs in bundle. |
| ST4 | Supersession recorded plan:234-239, req-sat:184-193; `M-DATA-LICENCES.md` predates JP-only decision | **Partial** | Doc debt only: licence doc still frames pre-decision restrictions. Owner: legacy-removal (docs). |
| ST5 | Pack ids at bake (req-sat:179-183) | **Partial** | Settle machinery deletable but still present for legacy surfaces. Owner: legacy-removal. |
| ST6 | Plan `:342-343` “switch gate not yet run”; stats still legacy (T9) | **Partial** | Gate pending and correctly blocking stats switch — do not switch stats before diff list. Owner: legacy-removal. |
| ST7 | `RailMap/Timetable/` untouched; `RideStorage` schema preserved | **Compliant** | Keepers intact. |
| ST8 | Converter README fit discipline + round-trip; `MINZOOM-RULE.md` fallback table | **Compliant** | Converter-owned; JTM consumes fitted packs. |
| F1 | `TransitCore/TileCache.swift:164-172` fixed 48+64+96 MB; purge `MetalRailHost.swift:270` memory-warning only | **Violated** | No `ResourceProfile` tiering, no background/thermal shrink. Owner: perf. |
| F2 | No `CADisableMinimumFrameDuration` (grep 0 hits); `MetalRailHost:209,245` `sampleCount=1` direct | **Violated** | iPhone ProMotion capped at 60 Hz by OS default; drag/zoom 120 Hz impossible. Owner: perf. |
| F3 | No `thermalState`/`isLowPowerModeEnabled` reads (grep 0); `TileScheduler.swift:114` processor-count only | **Violated** | E3-07 unimplemented. Owner: perf. |
| F4 | `StationIconStyle.swift:105` `artScale` caps at 2 (both apps; style audit §5.3) | **Partial** | Shared-code limitation, not transfer bug; @3× phones upscale 2× art. Owner: logo. |
| F5 | `MetalRailHost.swift:209,245` sampleCount 1 vs demo default 4 (`MetalRailRenderer.swift:67`) | **Partial** | Documented perf tradeoff (plan:200-201); aliasing risk at 1–2 px lines (dark RE:169-176). Needs device evidence to settle. Owner: perf. |
| F6 | `RailMetal/MetalRailRenderer.swift:60-61` `makeLibrary(source:)` per launch | **Violated** | No `.metallib`. Owner: perf. |
| F7 | `MetalRailHost.swift:236` `isPitchEnabled=false` | **Partial** | Locked in code; product decision still open (req-sat §7.2). Confirm or extend camera — do not silently keep. Owner: dark-style (host decision record). |
| F8 | Own-drawable Option C (plan:135-141) | **Partial** | Structural compliance; offline-device behaviour unmeasured (E3-11). Owner: perf (device check). |
| F9 | No `isAttributionEnabled` handling found in `RailMapView/MetalRailHost` greps | **Partial** | Attribution-under-Metal-sibling still open (plan:361-364). Owner: dark-style. |
| F10 | Pack sizes 14.96 MB total (req-sat:217-218) compliant; runtime budgets unmeasured on phone | **Partial** | Size ✓; ≤300 MB / cold<5 s / warm-0 on physical iPhone unproven. Owner: perf. |
| PR1 | Dual engines persist (S4 evidence; code-audit §3 representations) | **Partial** | Network/trip Metal path unified; editor/stats/tap legacy remains. Owner: legacy-removal. |
| PR2 | `ios/source-ownership.json` present | **Compliant** | Registry mechanism intact (completeness spot-check out of scope). |
| PR3 | Bundle contains derived packs only (ST3); timetable content not in packs | **Compliant** | Raw-data clause satisfied; derived-pack licence per ST3 supersession. |

## 3. Supersession chains (do not report as violations)

1. **Regions:** five/seven-region shipping (ADR 0003 inventory, ADR 0004 KR datum, `A-JTM-REQUIREMENTS` §4 “JP/TW/HK/MO/KR”, RE `REQUIREMENTS.md` US scope) → **JP/TW/HK/MO only** (user 2026-12-10, plan decision 5, ADR 0003 header). KR/CN docs text is retired, not violated.
2. **Rendering mechanism:** ADR 0006 `MKMultiPolyline` + ADR 0008 runtime JSON chunks → **Metal sibling + RLPK v7** (ADR headers superseded 2026-12-10; plan Option C). Bounded-work/LOD intent carries over (A6/A9/F rows), mechanism does not.
3. **Solver path:** `RideRouteResolution`/`CompiledTripAdapter` as Metal compile path → **`PackTripSolver` pack-native** (plan decision 7 amendment 2026-12-11). Old solver/editor use is interim-allowed; reporting editor use as “must use PackTripSolver now” contradicts the amendment text.
4. **Publish granularity:** per-trip display （逐个显示 req-sat row 27) → **batch publish** (user cancelled for performance, plan decision 9; `publishes=1`).
5. **Station artwork:** Apple/demo MultiPOI logos, shields, MOD-2 capsules (D9b/D12 shapes, E3/demo defaults) → **`stationDotsOnly` ordinary dots** in all-lines (req-sat row 35, plan S11). Detail cards keep own styling. Dark-RE §7 suspect-1 verdict: intentional, not a bug.
6. **Licence:** APL-1 / `J-TRIP` §6 “must not contain Apple-captured data” → **ship derived packs, never raw captures** (user 2026-12-10, plan:234-239). Raw-capture ban (PR3/ST3) still binds.
7. **Style sampling:** `RULES.md` fractional lerp + CONTRACT `×1.54`/carry-forward/`WidthUnitMode` → **Amendment 1 wins** (no interpolation, absent⇒default, 1 unit = 1 pt; CONTRACT §0.1 precedence).
8. **Label lifecycle:** CONTRACT `PENDING-R70`/`LabelLifecycle` provisional → **exact FADE constants** (Amendment 1 D-17/F-1/F-2). `LabelLifecycle` type deleted.
9. **MOD status lines:** MOD-1/MOD-2 docs say “not implemented yet” (2026-11-27) → **implemented** (MOD-1-REPORT, MOD2-APP-REPORT; code D11/D12 above). Status lines are stale, code is truth.
10. **Verification:** retired umbrella/full-matrix duties (historical `VERIFICATION.md` stages) → **chat review + focused checks** (P6). Do not flag missing umbrella runs.
11. **Trip lanes:** J-TRIP T1 “no parallel lanes” → **S11 same-lane trips** (both modes on displaced lanes, req-sat row 36). T1 superseded for JTM display.
12. **Dark-style suspects closed:** `stationDotsOnly`, hardcoded sheet loaders, trip-mesh dark key — all ruled intentional/correct (dark RE §7). Re-fixing any of them breaks a user decision.

## 4. Gaps ranked (violated/partial only; fix pointer + owner)

| # | Gap | Fix pointer | Owner |
|---|---|---|---|
| G1 | **Datum seam missing on RLPK path (A4 violated)** — TW/HK/MO Metal network GCJ-offset from basemap | Add single decode-time shift in `TransitCore/TilePack.swift` reader (mirror `RailPackReader.swift:403-408`) *or* bake shift in builder `tile_levels.py:49` `merc()` — pick one seam only; verify HK (small shift) + TW (large) on device | legacy-removal (+converter) |
| G2 | **Dual paths remain (S4/PR1 violated, S1/S6 partial)** — JTRP code, JSON loaders, adapter cache beside PackTripSolver | Delete `RailKit/Sources/RailCore/Pack/` after confirming zero `RailMap` callers; delete `RailNetworkStore`/`RailDisplayNetworkFormats` once editor/stats read packs; collapse adapter cache (`MetalRailHost:166,704`) into `TripDataSource` single path | legacy-removal |
| G3 | **Phone perf platform gaps (F1/F2/F3/F6 violated)** — fixed 208 MB, 60 Hz cap, no thermal, source shaders | Tier `TileCacheBudget` (`TileCache.swift:164`) from `ResourceProfile`; add `CADisableMinimumFrameDuration`; thermal/LowPower reads in `TileScheduler`/`MetalRailHost`; precompile `.metallib` in `MetalRailRenderer:60` | perf |
| G4 | **Editor/stats migration incomplete (S7/T5/T7/T9/T10 partial)** — editor on `TripRoutePlanner`, stats on `rail-sections*.json` | Repoint editor planning to `PackTripSolver` outcomes; switch stats to pack physical lengths **only after ST6 diff list**; then delete legacy loaders | legacy-removal |
| G5 | **Pack completeness (ST1/D17/A11/T15 partial)** — TW/HK/MO L9a fields, era validity bake | Per-region pack-build audit vs L9a field list (req-sat:157-162); bake validity from `rail-history.json`; keep build-check exit-1 | legacy-removal |
| G6 | **Tombstone host wiring + warm-zero (S8 partial)** | Wire delete path to `UserTripTileStore:216` tombstone at every delete site; prove warm launch zero-solve on device | legacy-removal |
| G7 | **Flicker/alignment evidence (T18 partial, D8 compliant code)** — per-trip lane coverage unproven | Visual sweep both modes × transfers (Tokyo sample exists req-sat:13-17); LabelAnimator already exact — sweep is evidence, not code change | flicker |
| G8 | **@3× art + MSAA (F4/F5 partial)** — 2× art upscaled; sampleCount 1 aliasing | Generate scale-3 keys in style builder (+`artScale` bucket) *or* procedural dots; device-test sampleCount 4 resolve cost before switching both sites together (`MetalRailHost:209,245`) | logo (@3×) / perf (MSAA) |
| G9 | **Host decisions open (F7 pitch, F9 attribution partial)** | Record pitch-lock decision or extend camera to full projection; ensure attribution visible above sibling (test on device) | dark-style |
| G10 | **Viewport LOD on Metal (A9 partial)** | Add ADR-0009 adjustment as visibility-only gate (not width zoom) per E3-12 smallest change | perf |
| G11 | **Small partials:** P8 builder check; ST4 licence-doc debt; T16 playback/share cap verification; T8 V14 DECIDE; S10/F10 phone measurements; D19 60 m spot-check | Pack-build audit hook; update `M-DATA-LICENCES.md`; grep+test playback/share feed points; user DECIDE on V14; device measurement run (one heavy job, P6) | legacy-removal / perf |

## Appendix — method

Read in full: `AGENTS.md` (root+ios), `ios/VERIFICATION.md` (policy head), `ios/docs/{requirements-satisfaction,apple-rail-rendering-plan,apple-dark-style-re-2026-12-12,style-transfer-audit-2026-12-12,pack-transfer-audit-2026-12-12}.md`, `docs/decisions/0001–0014` (heads), `transit-style-test-app/docs/{RULES,CONTRACT,CONTRACT-AMENDMENT-1,MOD-1,MOD-2,MOD-3,jtm-fit/A,B,E3,G,I,J,N}.md`, `apple-maps-rail-re/{USER-REQUIREMENTS,examples/real-data/REQUIREMENTS,TRANSIT-DATA-STORAGE,FINDINGS,IMPLEMENTATION-STATUS}.md`, converter `README.md` + `MINZOOM-RULE.md`, `ios/docs/{features,porting,code-audit,handoff-2026-12-11}` headings + keyword sweeps. Grep sweeps for `must/never/only/always/forbidden/禁止/必须` across the above plus code greps for every implementing symbol cited in §2. Handbook ch.00–19, CONTRACT Amendments 2–3 and `docs/maintenance/**` R001–R243 corpus were used as rule sources via A/B/E3 inventories and CONTRACT precedence (§0.1: Amendment-1 > CONTRACT > traces > HB22–33 > audits > HB01–21) rather than re-deriving all 264 handbook rules — HB rules binding on JTM code arrive through CONTRACT/D-rows above.
