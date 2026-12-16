# Junction kink audit — Phase A verdict (Tokyo reference node)

Date: 2026-12-12. Scope per reordering instruction: Phase A only — prove the
mechanism at the Tokyo reference node (35.68173, 139.76538,
Yamanote e10192 → e10196#div) with numbers before any fix or full-region audit.

**Verdict: none of the three suspected mechanisms produces a kink at this
node.** Every candidate quantity is exactly zero / unique / shared there, and
the rendered lane bend equals the raw bend (8.3°) at every swept production
parameter. Phases B/C (fix + confirm at this node) therefore have nothing to
fix at this node; proceeding to a mechanism fix on this evidence would be
guessing. Competing hypotheses for the screenshot are ranked in §4, with the
exact inputs needed from the parent to re-scope.

## 1. Node dump (production replication, z15 tiles, canonical camera)

Harness: temp SwiftPM package `kinkharness` (in the opencode temp dir, not in
repo), depending on JTM `TransitCore`. Layout replication follows
`RenderCoordinator.tileLayout` exactly (present = gate ∧ match ∧ visible;
styles resolved at floor(styleZoom), period/state as swept; mergeInputs from
styles[0]; disable mask 0 = `DebugSettings` default; collapseScale and
`SmoothJoins(tilePerPoint:)` from the camera; `pieceOrdinal` from the slice).
Drawn centreline replicates `RibbonCenterlines.buildSpine`'s inner loop
(splitDistances → insertSplits → endDirections → endNormal → crossSections →
mixFactor offset), cross-checked against `RibbonMesh.plan/build`.

Node: slice tile `TileKey(x: 29105, y: 12903, z: 15)`, node 28,
id `6196433141064432332`, graph incoming = [e10192], outgoing = [e10196#div].
Main piece = p22 (e10192).

| piece | link | end at node | slot (rep) | members | slotOffset (mid) | start / mid / end offsets | junctionStart/End | profile | end normal at node |
|---|---|---|---|---|---|---|---|---|---|
| p22 | e10192 | end = junction(28) | slot0 slotOffset 0.0, totalW 2.5 | 3133, 1112, 6548 (merged) | 0.0 | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 | nil | junction (0.89251107, 0.45102546) |
| p46 | e10196#div | start = junction(28) | slot0 rep 6548 | 6548, 4961 (merged) | 0.0 | 0.0 / 0.0 / 0.0 | 0.0 / 0.0 | nil | junction (0.89251107, 0.45102546) — identical vector |

Drawn points (pt, node-relative, node-first) are point-for-point identical to
the raw piece points on both pieces, e.g. p22: `(0,0) (5.83,-9.72)
(11.76,-19.36) (18.03,-28.82) …`; p46: `(0,0) (-4.24,10.16) (-8.22,20.50)
(-14.05,30.49) …`.

MOD-3 continuation per lane:

- p22 slot0 (members 3133/1112/6548): fwd lanes at node =
  `[p46s0:e10196#div/6548]` count **1**; back lanes from p46s0 = `[p22s0]`
  count 1, unique. `continuation()` **succeeds**; delta = 0 − 0 = 0 → no
  event, no boundary anchor, profile nil.
- p46 slot0 (members 6548/4961): fwd = `[p22s0]` count 1, back unique.
  Same conclusion.

Main-slot adoption for p46: main = p22; junctionSlotAssignment gives slot 0;
candidate = main slot0 offset = **0.0**; own mid = **0.0**; candidate − mid =
**0.0 pt**. Adoption (it does occur — collinear, |dot| of toward-vectors =
0.990 ≥ 0.85) is a numeric no-op.

## 2. Raw vs rendered bend at this node

| window | raw bend | rendered bend | amplification |
|---|---|---|---|
| W = 3 pt chord | 8.3° | 8.3° | 0.0° |
| W = 10 pt chord | 8.3° | 8.3° | 0.0° |
| W = 25 pt chord | 8.7° | 8.7° | 0.0° |
| adjacent-segment tangents | 8.3° (first segs (5.83,−9.72) vs (−4.24,10.16)) | identical points | 0.0° |

Swept with identical result (amp 0.0°): tile zooms z15 and z14; selection
zooms 16.5 / 17.5 / 18.5 / 19.5 (styleZoom 15.5–18.5); periods light and dark.
Offset step at node: |start−mid| = |end−mid| = 0.00 pt on both pieces;
path-frame node step = 0.00 pt.

(Mesh path check: with all offsets 0 and no splits, `RibbonMesh` cross-section
centres are the raw piece points and the vertex stage displacement
`side·offset` is 0, so the mesh centreline bend is likewise 8.3°.)

## 3. Mechanism verdicts

1. **Main-slot adoption offset step — refuted at this node.**
   candidate (0.0) − mid (0.0) = 0.00 pt. No step exists to amplify.
2. **MOD-3 `continuation()` failure — refuted at this node.**
   fwd.count = 1 and back-unique on both lanes; continuation succeeds;
   delta = 0; no boundary anchor is taken; profile = nil on both pieces.
3. **Bisector endNormal displacement — refuted at this node.**
   The junction normal is shared identical `(0.8925, 0.4510)` on both pieces,
   and both offsets at the node are 0.0, so displacement
   `−normal·offset·tpp` = (0, 0) on both sides.

No other named mechanism in JunctionLayout/LanePaths/RibbonMesh/RibbonCenterlines
acts on this lane pair with non-zero magnitude: collapse does not trigger
(|start−end| = 0), split insertion inserts nothing, tileEdge normals do not
apply at the junction ends.

## 4. Competing hypotheses for the screenshot V (ranked)

The screenshot kink is real per the parent report, so the discrepancy must
come from an input this replication does not reproduce. In ranked order:

1. **Node misidentification (approx. coordinates).** The task gives the node
   as "~35.68173, 139.76538". At the exact node above nothing can kink. A
   neighbouring fork/throat node within a few hundred metres may be the
   actual apex. Needed: exact node id or lat/lon from the screenshot state.
2. **Screenshot state not swept:** selected-line / feature-selection state
   (styles resolve with `selected` non-nil, which can change mergeType and
   slot assignment) and the non-retina style sheet (`sheet(retina: false)`
   when contentScale < 1.9). Neither was swept here (browse/light/dark and
   retina were). Needed: app settings at screenshot time.
3. **Pack version:** the audit pack is the demo build pack
   (`transit-style-test-app/build/japan/*.railpack`, RLPK). JTM's cached
   packs found on disk are legacy JTRP (Nov 15, unreadable by current
   `TilePack`), so the currently shipped RLPK pack JTM actually rendered
   could not be audited. Needed: the exact `.railpack` file/digest JTM used.

## 5. Appendix — pre-reorder exploration (not yet authorised as Phase D)

Before the reordering instruction arrived, a full-region audit was run with
the same harness (after fixing two harness measurement bugs: spill-stub arc
parameterisation and sibling-extension arc padding — both harness-only, in
the temp package). Results, for parent re-scoping only:

- Canonical camera (styleZoom = tileZoom + 0.5), W = 10 pt chord:
  **zero** sites with amplification > 25° in jp/tw/hk/mo at z15 and z14
  (max amplification 8.0° jp z15, 9.8° jp z14).
- Canonical camera, local W = 3 pt chord, jp z15: **5 sites > 25°**, all with
  a MOD-3 profile on one side. The cleanest (raw bend small) is
  34.96598,136.61843 (e1923↔e1926: raw 8.0°, rendered 37.4°, node step
  4.00 pt): a 3-piece fork where `continuation()` fails (fwd.count = 2 —
  parallel-overlap piece plus straight-through piece) **and** the lane
  adopted main's slot (candidate +2.0 ≠ own mid 0.0) although it continues
  straight to the non-main piece. This is mechanisms (1)+(2) combined, at a
  fork node — a candidate algorithmic fix class (straightest-continuation
  and/or extended adoption gate), to be confirmed under Phase D after the
  parent re-scopes Phase A.
- Street zoom (selection 18.5), W = 3 pt: additional sites from tile-edge
  sliver pieces (length < lane offset, differing end normals) — a distinct
  class whose obvious fixes trade a sub-3pt hook for a tile-edge step;
  flagged honestly as residual/deferred pending parent direction.

No production code was changed in this stage. Repo files touched: this report
only. Harness lives in the temp dir (`kinkharness/`, logs `kink-*.log/csv`).

---

# Phase A-2 — Marunouchi re-scope (supersedes the Phase A-1 node)

Date: 2026-12-12. Scope: the RED line in screenshot 50
(`50-middrag.png`, session `jtm-visual-2026-12-12`) is labelled
"Marunouchi Line" on its north segment. All graph junction nodes on the
Marunouchi Line within ~800 m of the parent's station centre
(35.6812, 139.7671) were dumped and bend-measured in every production
state the coordinator can resolve (browse / selected / non-retina,
tile z14/z15, selection zooms to 21.5). Pack identity is as closed by
the parent (audited pack MD5 re-verified here:
`a54d750f9b08238b3345c56ee2fddddd`, demo `build/japan/japan.railpack`).

**Verdict: NOT reproduced.** At every Marunouchi node, in every swept
state, at W = 3 pt and W = 10 pt, rendered bend = raw bend with
amplification **0.0°** — Marunouchi lane offsets are identically zero
(start = middle = end = junctionStart = junctionEnd = 0.0 pt),
`profile = nil`, `continuation()` succeeds, and the main-slot adoption
candidate equals the own middle (0.0 pt) on both pieces at every node.
208 segment dumps and a complete all-slices scan (56 Marunouchi piece
instances within 1200 m, own + context stubs, z14/z15) contain **zero**
non-zero offsets and **zero** profiles. No adoption step, continuation
failure, profile anchor, or selected-state merge/slot change exists on
this line near Tokyo station, so there is no layout-algorithm fix
target for screenshot 50 at these nodes. One raw-geometry feature does
match the screenshot's segment sequence exactly (node B, §6.1) — with
an explicit ~430 m ground-position caveat against the parent's apex
estimate that only the parent's capture camera can resolve.

## A2.1 Marunouchi inventory (by name, from the shipped pack)

Exactly one pack line matches by name (`pack.lines`, 706 lines):

| idx | id | name / nameEn | badge | routeType | system | rgba | group53 | attr10 / attr57 | minZoom |
|---|---|---|---|---|---|---|---|---|---|
| 588 | `apple:2514905963252404880` | 丸ノ内線 / Marunouchi Line | M | 400 | 131 | (245,55,62) | −1 | 2 / 4 | 8.0 |

Attributes: `[5:1, 50:6, 57:4, 1000:1, 10:2, 54:3, 37:400, 49:1, 58:1]`.
Every Marunouchi link near the station carries **only** this line in
`relations` (single-record links ⇒ one slot, own middle identically
0.0 pt in every state — the structural reason nothing below can move):

| link | from → to (graph node ids) | polyline points (z15) |
|---|---|---|
| e8321 | 7153036423970418311 → 8218967490381930446 | (35.68660,139.76613) … (35.69500,139.76746), 5 pts |
| e14963 | 3092918774323997342 → 7153036423970418311 | 12 pts via (35.68407,139.76550) |
| e8319 | 4255371134532831546 → 3092918774323997342 | 24 pts via (35.67969,139.76558), (35.68076,139.76488) |
| e8283 | 4255371134532831546 → 8002399623962962159 | 8 pts via (35.67515,139.76537) to Ginza node |

All Marunouchi graph junction nodes within 800 m of (35.6812,139.7671) —
**three**, identical at z15 and z14:

| node | id | lat, lon | dist to parent centre / apex est. | Marunouchi links | identity |
|---|---|---|---|---|---|
| A | 3092918774323997342 | 35.68224, 139.76488 | 232 m / 257 m | in e8319, out e14963 | Tokyo (Marunouchi) station node — station record `3121728948970023993` "東京/Tokyo" at exactly this point, `node = A` |
| B | 4255371134532831546 | 35.67711, 139.76523 | 485 m / 430 m | out e8283, out e8319 (slice graph: in = ∅) | throat fan-out node; 4 outgoing links in its home slice (e8283, e8319, e8325, e8327) |
| C | 7153036423970418311 | 35.68660, 139.76613 | 607 m / 661 m | in e14963, out e8321 | Otemachi station node — station record `1704612043287353041`, `node = C` |

No other Marunouchi node lies within 800 m; the next nodes on the line
are Ginza (8002399623962962159, 963 m) and the node north of C
(8218967490381930446). The parent's apex estimate (35.6807,139.7670)
is not any of these nodes; the nearest Marunouchi polyline vertex to
it is e8319's (35.68076,139.76488), 192 m west (latitude coincident).

## A2.2 Production state replication (read from the code, not invented)

`RenderCoordinator` semantics replicated exactly in the harness
(`makeCtx2`/`tileLayout2`, temp `MarunouchiA2Tests.swift`):

- State: `selectedLine == nil ? .browse : .featureSelection`
  (`RenderCoordinator.swift:357-359`); query `selected` is `nil` in
  browse, else `line.id == settings.selectedLine` — true only for the
  selected line, **false** (not nil) for every other line in
  featureSelection (`:365`).
- Present: `(gateZoom ≥ minZoom ∨ l == selected) ∧ match ≠ nil ∧
  visible`, gate = styleZoom, drawable resolved at `floor(styleZoom)`
  (`:195-214, 371-378`); styles `[mergeType 0…3]` resolved at the same
  floor (`:429-435`).
- Merge inputs: `selected: l == selectedIdx` (`:454`), which only
  changes `MergeGrouping`'s representative choice — "first selected
  member in `order`, else first member" (`RailMerge.swift:51`) — plus
  style-derived `visible/sameSysColor/sysThresh/group/groupThresh`
  from `styles[0]` (`RenderCoordinator.swift:451-456`). A selected
  line therefore cannot create a slot on a link whose relations do not
  contain it, and on Marunouchi's single-record links there is no
  group to re-represent.
- Sheet: retina iff `Float(contentScale) > 1.9`
  (`RailStyleSheet.swift:20-22`); browse-nonret uses
  `sheet(retina: false)` with camera contentScale 1 (collapseScale ×2,
  `Geometry.swift:101-105`), browse otherwise contentScale 2.
- Zoom admission: tile level = `resourceZoom(clamp(ceil(selZ−0.995)−1,
  1, 15), offered)` (`TileNetwork.swift:330-339, 138-140`); offered
  max = 15, so selZ 21.5 ⇒ tile z15 admitted (styleZoom 20.5, floor
  20), and z14 slices are admitted only at selZ ≈ 15.5. Swept:
  z15 × selZ {16.5, 17.5, 18.5, 19.5, 20.5, 21.5}; z14 × selZ {15.5}.
- Period: screenshot basemap is dark, so baseline/sweeps are
  `.dark`, with `.light` at canonical as a check (Marunouchi style
  rows are period-identical at every swept floor: fill 3.550 pt at
  floor 15 in both).

Measured selected-state style effect on Marunouchi itself (the only
effect that exists): featureSelection-selected row differs from
browse — fill 4.000 vs 3.550 pt and sortKey 61 vs 59 at floor 15
(fill 5.000/6.000 vs 6.800/8.500 at floors 17–20); non-retina changes
spacing 2.000 vs 1.500 pt. With a single slot per Marunouchi link,
none of this moves any lane centre (middle = 0.0 pt always).

## A2.3 Node dumps (baseline browse/retina/dark, canonical; identical in all states)

Drawn centreline = raw piece points point-for-point at every node in
every state (offset displacement `−normal·offset·tpp` = (0,0)).

**Node A** (z15 slice `29105,12903`, tileNode 17; main = p13:e8319):

| piece | link | slots/members | s/m/e offsets | junctionStart/End | profile | end normal at A | continuation | adoption |
|---|---|---|---|---|---|---|---|---|
| p13 | e8319 (in) | slot0 [588], totalW 3.550 | 0/0/0 | 0/0 | nil | junction (−0.9679,−0.2514) | fwd=[p29s0] 1, back unique ⇒ succeeds | MAIN=self |
| p29 | e14963 (out) | slot0 [588], totalW 3.550 | 0/0/0 | 0/0 | nil | junction (−0.9679,−0.2514) identical | fwd=[p13s0] 1, back unique ⇒ succeeds | main p13, dot −0.979 collinear=Y, continuesStraight=Y, kk=0, **cand 0.0000 − mid 0.0000 = 0.0000 pt** |

**Node B** (z15 slice `29105,12903`, tileNode 11; 4 pieces, all outgoing
in the slice graph — p8:e8283 [588], p13:e8319 [588], p14:e8325
16 records merged to 1 slot, p15:e8327 12 records merged to 1 slot;
main = p8:e8283, §A2.5):

| piece | link | slots/members | s/m/e | junctionStart/End | profile | end normal at B | continuation | adoption |
|---|---|---|---|---|---|---|---|---|
| p8 | e8283 | slot0 [588] | 0/0/0 | 0/0 | nil | junction (0.99991,0.01338) | fwd=[p13s0] 1, back unique ⇒ succeeds | MAIN=self |
| p13 | e8319 | slot0 [588] | −0.0/0/0 | −0.0/0 | nil | junction (−0.99991,−0.01338) (opposite p8) | fwd=[p8s0] 1, back unique ⇒ succeeds | main p8, dot +0.186 collinear=n, continuesStraight=n, kk=0, **cand −0.0000 − mid = 0.0000 pt** |

**Node C** (z15 slice `29105,12902`, tileNode 7; main = p10:e8321):
p28:e14963 (in) and p10:e8321 (out), both slot0 [588], offsets
0/0/0, junction 0/0, profile nil, shared junction normal
(−0.9632,−0.2688); continuation succeeds both ways (fwd/back count 1,
unique); p28 adoption: main p10, dot −0.977, collinear=Y,
continuesStraight=Y, kk=0, cand−mid = 0.0000 pt. z14 dumps are
analogous (mains p30:e8319 at A, p25:e8283 at B, p31:e8321 at C;
all candidates 0.0000 pt).

In **every** other swept state (selected = Marunouchi, selected =
each other line at the node, non-retina, selZ to 21.5, light/dark)
the Marunouchi segment dumps are byte-identical in offsets/profile/
continuation/adoption (208 dumps total; the only varying quantities
are totalW/fill/spacing/sortKey of §A2.2 and collapseScale under
non-retina). At B, `continuation()` succeeds for the Marunouchi lane
even though both Marunouchi pieces are outgoing at B: the lane's only
other carrier is the other Marunouchi piece (count 1, back-unique),
because no other link at B carries line 588 (`JunctionLayout`
adoption at B: the gate passes via `!continuesStraight` — toward-dot
+0.186 is not < −0.85 — but the candidate is main slot0's 0.0 pt).

## A2.4 State × node bend table (Marunouchi lane through each node)

Amp = rendered − raw at both chords. **Amp is 0.0° in every cell**;
raw values below are the rendered values. `stepA/stepB/nodeStep =
0.000 pt`, `prof = 0/0` in every cell (not repeated per row).

| node | tile z | states (all amp 0.0°) | raw = rendered, W=3 pt | raw = rendered, W=10 pt |
|---|---|---|---|---|
| A Tokyo/Maru | 15 | browse-ret (dark+light), browse-nonret, selMaru-ret, selMaru-nonret, at selZ 16.5; browse-ret + selMaru-ret at selZ 17.5/18.5/19.5/20.5/21.5; browse-nonret at 18.5/21.5 | 11.8° | 11.8° |
| A | 14 | browse-ret (dark+light), browse-nonret, selMaru-ret, selMaru-nonret at selZ 15.5 | 11.8° | 11.7° |
| B throat | 15 | same 18 state rows as A-z15 | **100.7°** | **100.7°** |
| B | 14 | same 6 state rows as A-z14 | **101.3°** | **80.7°** |
| C Otemachi | 15 | same 18 state rows | 12.3° | 16.7° at selZ 16.5 → 14.6° at 17.5 → 12.3° at ≥18.5 (metres-per-point chord effect on raw geometry only) |
| C | 14 | same 6 state rows | 14.5° | 18.9° |

Selected = each other line present at the node (state c), canonical
selZ, retina, dark: at A and C there are **no** other lines (single-
line links) — vacuous. At B, 16 other lines are present on
e8325/e8327 (incl. Yamanote `apple:17347638023531874572`, Chuo,
Joban, Takasaki, Utsunomiya + 11 unnamed service records); for each
of the 16 × {z15, z14} selections the Marunouchi bend is unchanged
(z15: raw = rendered = 100.7° at W3/W10; z14: 101.3°/80.7°;
nodeStep 0.000, prof 0/0, Marunouchi present = Y in all 32 runs).
All-slices scan (§verdict) extends this to context stubs: no slice
gives the Marunouchi lane any offset near the station.

## A2.5 Mechanism verdicts (this line, these nodes)

1. **Main-slot adoption step — refuted everywhere.** Candidate − own
   mid = 0.0000 pt at A, B, C in all states (main is itself a
   Marunouchi piece at B — all four B pieces carry exactly one merged
   slot, m0 = first strict maximum in P(N) order = p8, superset
   candidates {p8, p13}, lowest Σoutward dot picks p8 — and at A/C
   the main is the other Marunouchi piece; in all cases main slot0
   offset = 0.0 pt).
2. **MOD-3 `continuation()` failure — refuted everywhere.**
   fwd.count = 1 and back-unique on both Marunouchi lanes at every
   node in every state; delta = 0 − 0 = 0; no boundary anchor;
   profile nil on all 208 segment dumps (events walk to other
   Marunouchi nodes with delta 0 throughout).
3. **Bisector endNormal displacement — refuted.** Junction normals
   are shared at A/C and opposite at B ((0.99991,0.01338) vs
   (−0.99991,−0.01338)), but every offset they would scale is 0.0 pt.
4. **Selected-state merge/slot change — refuted twice.** (i) Swept:
   selMaru and all 32 selOther runs at B change no Marunouchi offset
   (single-record links; §A2.2). (ii) Unreachable in the shipped app:
   the only `RenderCoordinator.update` call in the JTM app target
   sets `settings.period` (`MetalRailHost.swift:481`); no app code
   ever assigns `RenderSettings.selectedLine` (grep: only the
   `Types.swift` default + coordinator reads). CUA double-clicks
   deliver app-level ride/station/line selection
   (`RailMapCoordinator.deliver`, `:3732-3738`) which never touches
   coordinator settings — the screenshot's RenderCoordinator was in
   `.browse` regardless of clicks.
5. **Non-retina sheet — refuted.** Swept browse + selMaru at
   canonical and selZ 18.5/21.5: only spacing (2.000 vs 1.500 pt)
   and collapseScale (×2) change; single-slot middle stays 0.0 pt.
   (For reference, camera contentScale is the trait displayScale,
   `MetalRailHost.swift:989-995`.)

## A2.6 Ranked alternatives for the screenshot V

1. **Raw Apple geometry at node B (shape match; position caveat).**
   Southbound through B the *raw* z15 polyline is, segment by
   segment: bearing 196° for 115 m (SSW, e8319 mid-segment) → 180°
   (S) → **129° (SE) for 24 m** from vertex (35.67725,139.76502) to B
   (turn −51°) → **232° (SW) for 20 m** from B to
   (35.67700,139.76506) (turn +103° at B; interior apex angle 77.5°;
   B sits 16.8 m east of the pre/post chord) → **171° (S) for 64 m**
   (turn −61°) → SSE/S onward. That is the parent's screenshot
   sequence (SSW → SE diagonal → SW → S) with the apex *at* B, and
   the rendered lane reproduces it exactly (amp 0.0°, §A2.4:
   100.7° at both chords, z15). Screenshot 51-afterdrag shows the
   identical spike settled, and screenshot 40 (wider) shows the
   corresponding small wiggle in the red line just south of its
   Tokyo label — consistent with fixed raw geometry, not a drag
   transient. **Caveat (load-bearing):** B is 430 m from the parent's
   apex estimate (35.6807,139.7670) and 485 m from the parent's
   station centre — outside the stated ±150 m. If the parent's
   pixel→ground anchor (big-station centre (35.6812,139.7671)) is
   correct, B cannot be the apex and this hypothesis fails on
   position despite the shape match; if the anchor instead followed
   the Marunouchi Tokyo label/dot (node A, 139.76488 — 232 m west of
   the assumed centre) or a different rotation/scale, the ground
   conversion shifts by hundreds of metres and B becomes the only
   Marunouchi feature in scope with this shape. Resolving this needs
   the capture camera centre/rotation/scale from the parent session
   (not in the evidence dir), or a re-capture at a known camera.
2. **Trip-mesh overlay — ruled out in this state.** Screenshot 50's
   sheet reads Upcoming / "0 journeys" / "No upcoming journeys",
   i.e. `upcomingTrains.count == 0` (`RailWorkspaceView.swift:
   1814-1817`), so `scopedMapTrains` (.upcoming →
   `upcomingScope.trains`, `:3609-3612`) and hence `metalTripTrains`
   (`:3642-3662`) and the host's `tripInputs` are empty; the next
   unthrottled tick clears any held mesh (`MetalRailHost.swift:
   578-585`, scheduled at `:1065-1067`; empty-input epoch bump at
   `:559-564`). The 286-journey user store is irrelevant — scope,
   not store contents, feeds the mesh. Sole caveat: during thermal
   throttling (`:1014-1015`) scheduling is skipped and a held mesh
   could persist — and even then a trip ribbon is cut from the same
   displaced network lane (`TripScene.swift:8`), whose Marunouchi
   offsets are identically zero here, so it could not spike east
   mid-route either. Not the cause.
3. **Mid-drag stale/stand-in frame — ruled out.** 51-afterdrag
   (settled) is pixel-identical in the spike; stand-in ancestors
   would be z14 builds (swept, amp 0.0°).
4. **Mid-link raw vertex near the parent apex — insufficient.**
   e8319's vertex at (35.68076,139.76488) (192 m from the apex
   estimate) has a raw turn of only ~4–21° (adjacent vertices ≤21°),
   and rendered = raw there (zero offsets in every slice). It cannot
   produce a 50–70° V under any state swept.
5. **Selected / non-retina states — refuted** (§A2.5.4–5; also
   unreachable for selected in this app).

## A2.7 Phase B implication

**No Phase B fix target exists for screenshot 50 in
JunctionLayout/LanePaths/RibbonMesh.** Do not implement an
adoption-gate or continuation fix on this evidence: at every
Marunouchi node near Tokyo the candidate step is 0.0000 pt,
continuation succeeds, and no profile is ever created, in browse,
selected, and non-retina states alike. The precise next inputs, in
order: (1) parent re-derivation of screenshot 50's ground apex from
the actual capture camera (centre/rotation/scale), to test the
node-B raw-geometry hypothesis (§A2.6.1) — if apex = B within
~50 m, the correct Phase B outcome is *no code change* (faithful
rendering of Apple's throat geometry; any smoothing would be a
separate product decision against raw fidelity, and needs the
Apple Maps comparison at B that does not yet exist — 44 frames
Ginza/Nihonbashi, not the throat); (2) if apex instead confirms
near (35.6807,139.7670), the producing layer is outside the network
ribbon lane (trip mesh excluded in §A2.6.2; remaining candidates
would be station-marker/label geometry or basemap-adjacent drawing,
none of which is a junction lane step). The Phase A-1 appendix
candidate class (fork node 34.96598,136.61843, adoption +
continuation failure combined) remains a real, separately-evidenced
algorithmic issue elsewhere in the pack; it is not implicated by
screenshot 50 and should be confirmed under its own site evidence
before any fix.

Harness (temp only, no production code changed):
`kinkharness/Tests/KinkHarnessTests/MarunouchiA2Tests.swift`
(`testInventory`, `testLinkGeom`, `testSweep`, `testAllSlicesMaru`);
logs `kink-a2-inventory.log`, `kink-a2-linkgeom.log`,
`kink-a2-sweep.log`, `kink-a2-allslices.log` in the opencode temp
dir. Repo files touched this round: this report only.

---

# Phase A-3 — Provenance trace: the B spike is a converter artifact

Date: 2026-12-12. Scope: point-aligned provenance of the pack geometry
at node B (35.67711, 139.76523) against every raw Apple z15 (and z14)
Marunouchi/JR section near B, and the builder code path that produced
the shipped points. New evidence inputs: Apple Maps at B
(`103-maps-B-zoom.png` / `104-maps-B-zoom2.png`, session
`jtm-visual-2026-12-12` — viewed directly: red line is a smooth
SSW→S curve west of the green JR line, pin at B's exact coords, no
eastward apex at the pin) vs JTM `83-nodeB.png` (sharp SE diagonal to
an east apex touching the green line, then SW, then S), and RE
`G-SMOOTHING-CURVES.md` §0–2.1 (VectorKit draws transit polylines
as-is; no engine smoothing; curve flag never set in transit tiles;
all LOD is offline decimation of z15 by Apple's tile builder).
Pack identity unchanged (MD5 `a54d750f9b08238b3345c56ee2fddddd`,
re-verified; harness dump below).

**Verdict: builder artifact — specifically (b)-origin with an (a)-mechanism,
neither as originally framed.** The pack's SE→SW spike at B is *not*
either raw jog (idx8→9 NE, idx18→19 NW — both are in the pack
verbatim at their raw latitudes, §A3.3), *not* a `trace_apple_corridor`
mis-trace (that function never builds the Japan pack — §A3.4), and
*not* faithful-raw under any live-tile hypothesis (§A3.5). It is the
segment pair created by pinning both Marunouchi edges to shared
junction node B — an N02 junction that sits on the *JR* raw track
(4.6 m from the JR polyline) and 16.8 m east of the *Marunouchi* raw
polyline — after `network.align_group`'s bow-tie guard reverted B's
move onto an Apple link while `align_to_apple` spliced Apple's exact
Marunouchi vertices into the interiors. The renderer is faithful
(A-2: amplification 0.0°); the fix target is the converter
(`network.py` align/node handling) plus a Japan package + railpack
rebuild (§A3.6). No production/pack changes were made this round.

Correction to parent pixel math: B is **16.8 m** east of the raw
Marunouchi polyline (foot at 35.67709, 139.76505 on segment
idx3→idx4, u = 0.85), 21.4 m from the nearest raw Marunouchi vertex
(idx4, 35.67721, 139.76502) — not 25–44 m. The spike's ground
amplitude is nevertheless exactly the screenshot's: two segments of
19 m (NE 51°) and 25 m (NW 310°) meeting at B with a 100.7° bend
(A-2 §A2.4) where raw bends ≤10°.

## A3.1 Pack chain dump (shipped `japan.railpack`, via harness TilePack)

Harness: temp `PhaseA3Tests.swift` (`testPackChainDump`), log
`kink-a3-packdump.log`. Graph links at z15 (z14 identical near B):

| link | from → to | npts (home slice) | notes |
|---|---|---|---|
| e8283 | B 4255371134532831546 → Ginza 8002399623962962159 | 8 (slice-clipped; full link 15 in source level, §A3.3) | Marunouchi only (rel 588) |
| e8319 | B → A 3092918774323997342 | 24 (full) | Marunouchi only |
| e8325 | B → 845030648581668517 | 10 | 16 JR relations (Yamanote etc.) |
| e8327 | B → 3103173547173574530 | 12 | 12 JR relations |
| e8326 | — | absent from pack | exists in converter stages (2-pt JR spur B→(35.67790,139.76586)); merged/pruned before packaging |

B's four pack touches, first points after B: e8283 →
(35.67700,139.76506); e8319 → (35.67725,139.76502); e8325 →
(35.67728,139.76525); e8327 → (35.67701,139.76513). Full-link point
lists (source level `converted/japan/package/levels/z15/network.json`,
copied verbatim into the pack by `japan_to_native.py:53-56` and
confirmed point-for-point against the TilePack dump in B's home
slice) are aligned against raw in §A3.3.

## A3.2 Raw Apple sections near B (z15, plus z14 check)

Stitched Marunouchi chain Ginza→TokyoMaru (tiles 12904 link0 +
12903 link1, seam-duplicate removed, 30 pts; `apple.py:120-145`
stitches same-link pieces across seams at <3 m — this is the only
"stitch" in the JP path, and it is exact here):

- South→north: (35.67291,139.76370) Ginza … (35.67515,139.76537) →
  idx3 (35.67643,139.76517) → **idx4 (35.67721,139.76502)** →
  idx5 (35.67732,139.76502) → idx6/7/8 (…139.76507) →
  **idx8→9 NE jog** (35.67761,139.76507)→(35.67861,139.76543),
  116 m @16° → idx18 (35.67969,139.76558) → **idx18→19 NW jog**
  →(35.68076,139.76488), 134 m @332° → idx23 (35.68225,139.76483)
  = Apple node 16267827347162184241 (Tokyo/Marunouchi), continuing
  via link4 + tile-12902 link4 to Otemachi (3913828763762105753).
- No raw Marunouchi vertex or segment passes through B: nearest
  vertex idx4 at 21.4 m, nearest polyline point 16.8 m (§A3.3).
  The raw z14 Marunouchi link in tile 14552,6451 is point-identical
  near B (min vertex distance 21.3 m) — no Apple z14 section
  contains the spike either.
- JR trunk (tile 12903 link17, Yamanote/Chuo/Shinkansen-free
  relations incl. 山手線): idx12 (35.67710,139.76517) → idx13
  (35.67725,139.76524) passes 4.6 m from B (foot on that segment).
  Keiyo link5's end node (13019772457451851560, 東京) is 55 m east
  of B; Shinkansen link9 passes 64 m west/south. B lies on the JR
  track, not the Marunouchi track — the two raw tracks run ~17–22 m
  apart (parallel, both NNE) through this latitude.
- Adjacent tiles 29104/29106 (12903) and 12902 contain no other
  Marunouchi section within 300 m of B beyond the chain above.

**Curve-flag check (task 4) — RE claim holds for this exact tile,
verified at the origin, not just the JSON.** The JSON decoder
(`runtime/vmp4_json.mm:329,503`) calls GeoServices'
`initWithVMP4:` + `_tilePointsForSection:`, i.e. Apple's own
`_createLOD` flattening *would* already have run had the flag been
set. Direct parse of the origin payload
(`runtime/tokyo-expanded/native-payloads/ae1c6b6c…vmp4`, chapter
0x81 section pool, reader at `runtime/validate_vmp4_writer.py:73-107`):
**curve bit = 0**, precision 13, and the raw integer sections are
*identical* to the JSON points for links 1 and 4 (max diff 0 grid
units). Same result (curve = 0) for the 12904 and 12902 origin
tiles. All Marunouchi points sit on the k/8191 grid (max error
2×10⁻⁴ grid units, float32 noise). The converter side
(`converter/apple.py:213-214`) passes JSON points through
`tile_lonlat` with no curve handling — correctly, because there is
nothing to flatten. Nothing in the JSON→pack path invents or moves
the idx8→9 / idx18→19 jogs.

## A3.3 Point-aligned comparison (pack vs raw, Ginza→A through B)

Pack chain = e8283 reversed + e8319 (38 pts). "RAW[n]" = coincides
with stitched raw vertex n (<2 m; in fact 0.0 m at 5-dp grid
rounding). Bearings/lengths are pack segments south→north.
Full table (only non-RAW rows are the spike and the two end tapers):

| pack idx | lat, lon | identity | seg bearing / len |
|---|---|---|---|
| 0–3 | 35.67293,139.76373 … 35.67321,139.76411 | Ginza-end taper (interp, ≤31 m from raw pts) | 45–50° / 15 m |
| 4–12 | 35.67330,139.76423 … 35.67643,139.76517 | RAW[1]…RAW[9] exact (raw tile12904 idx1–6 = stitched 1–6, tile12903 idx0–3 = stitched 7–10) | 46°→350° |
| 13 | 35.67700,139.76506 | taper: lies *on* raw segment idx3→4 (stitched 9→10), u≈0.73 | 351° / 64 m |
| **14** | **35.67711,139.76523 = B** | **junction node; 21.4 m from nearest raw vertex, 16.8 m east of raw polyline, 4.6 m from JR raw polyline** | **51° / 19 m (NE)** |
| 15 | 35.67725,139.76502 | taper: lies *on* raw segment idx4→5, u≈0.36 | 310° / 25 m (NW) |
| 16–19 | 35.67732,139.76502 … 35.67761,139.76507 | RAW[idx5…8] exact | 358°→12° / 7–11 m |
| 20–29 | 35.67861,139.76543 … 35.67969,139.76558 | RAW[idx9…18] exact — **raw NE jog idx8→9 is pack seg 19→20 (116 m @16°), verbatim, at its raw latitude** | 16°→338° |
| 30–32 | 35.68076,139.76488 … 35.68147,139.76474 | RAW[idx19…21] exact — **raw NW jog idx18→19 is pack seg 29→30 (134 m @332°), verbatim** | 332°→357° |
| 33–37 | 35.68162,139.76474 … 35.68224,139.76488 (=A) | A-end taper (interp between RAW[27]/[28] and node A; RAW[22] (35.68187,139.76473) ≈ pack 35 within 1 m) | 358°→20° |

Reading: **the pack is Apple's raw z15 Marunouchi polyline verbatim
everywhere except the two endpoint tapers — and at B the "taper" is
the spike.** Pack points 13 and 15 lie on the raw polyline; only
the inserted node B (16.8 m east) does not. The SE segment near B
corresponds to *no* raw section: it is the chord from B to the
projection of its neighbour point on raw segment idx3→4. Neither
raw jog was compressed or misplaced by any builder step; both
survive at their true latitudes (55–165 m and 300–420 m north of B
respectively), which is also why Apple Maps' smooth curve at B
(`103`) and JTM's spike *at the pin* cannot both be raw (§A3.5).

## A3.4 Builder path (exact code locations)

Correcting the brief's premise: `scripts/build.sh japan` builds
`japan.railpack` from `converted/japan/package` via
`tools/japan_to_native.py` (verbatim copy). That package is built by
the RE converter (`converter/japan.py` → `convert.py` stages), *not*
by `transit-style-test-app/tools/build_region_packages.py`, whose
`trace_apple_corridor` (:273, called :1043) and dist<15 stitch
(:545, HK Peak Tram synthesis) serve only TW/HK/MO
(`assert cc in ALLOWED_REGIONS`, :53). Neither function can have
produced e8283/e8319. The actual path, stage by stage:

1. **Origin — N02 source topology** (`converter/source_jp.py:73ff`,
   built per `n02/graph.json`): pnode 1942 at (139.76523,35.67711)
   is a shared pedge endpoint for Marunouchi pedges 1743/1748
   (N02 line 279, 丸ノ内線) *and* JR pedges 1749/1750/1751 (line
   337). In N02 geometry B lies *on* the Marunouchi line (stage
   01-parse e8283/e8319 second/last points bracket B at
   lon .76525/.76515 — smooth, no spike; the N02 Marunouchi track
   here runs ~17–22 m east of Apple's, on the JR alignment).
   `source_jp.build` (`:111-114`) makes B one junction node
   (`uid64('n02-pnode',1942)` = 4255371134532831546) for all five
   pedges. This planar sharing is the root cause: one node, two
   distinct Apple tracks 17–22 m apart.
2. **Stages 01→04c keep B smooth.** 04-graph and 04c-conditioning
   e8319 near B: B → (35.67756,139.76517) → (35.67765,139.76517) →
   (35.67778,139.76518) → (35.67791,139.76521) → (35.67926,139.76562)
   (N02 points, `CD.condition` on top). No spike yet: the geometry
   is still N02-coherent.
3. **Level build aligns interiors to Apple but cannot move B.**
   `network.level_source` (`converter/network.py:549`) calls
   `align_group` (:402) over `net.apple_align` (built in
   `pipeline.py:4739-4790`; e8283/e8319 → Marunouchi Apple link,
   e8325/e8327 → JR Apple link). Junction-node moves
   (`network.py:429-444`) are capped at 35 m
   (`ALIGN_NODE_MOVE_M`, :157; adjacent-station cap not binding —
   both neighbouring stations sit ≤5 m off the Maru link), so the
   candidate move exists (Maru foot 16.7 m west; JR foot 4.6 m
   west — first aligned edge wins, `nid in moved` skip, :430).
   **The F7b bow-tie guard (`network.py:504-532`) then reverts it:**
   with B moved to *either* foot, aligned e8283 properly crosses
   e8327 within 250 m (`_polylines_cross_near`, :209) where the
   unmoved geometry does not cross → `del moved[nid]` (:529).
   Verified by isolated re-run of the real `align_group` on the
   stage-04c edges + stitched Apple links (temp harness): final
   `moved` excludes B in both processing orders, and the produced
   near-B points reproduce the pack *exactly* —
   e8283 …(35.67643,139.76517), (35.67700,139.76506), B;
   e8319 B, (35.67725,139.76502), (35.67732,139.76502)…
4. **Interior splice with pinned endpoint** (`align_to_apple`,
   `network.py:275`; splice :342-374): locked interior runs splice
   Apple's exact vertices (hence pack = raw verbatim per §A3.3),
   while endpoints are replaced by `mv.get(a, xy[0])` (:494) —
   B unmoved, so B stays the endpoint and the first locked/mapped
   samples (on raw segments idx3→4 and idx4→5) become pack points
   13/15. The spike segments are those two chords to B. The
   bow-tie guard tests only proper crossings, not kink creation,
   so the revert trades a (prevented) crossing for a 100.7° kink +
   a false Maru↔JR graph adjacency at B, silently.

So: hypothesis (b) at origin (wrong shared node from N02 planar
sharing — not a wrong-link trace), mechanism (a) at build time
(node-move revert + pinned-endpoint splice). Hypothesis (a)'s
named suspects (`trace_apple_corridor`, dist<15 stitch) are refuted
for this pack: wrong builder, and the JP stitch (`apple.py:131`)
joins only <3 m same-link tile pieces (verified exact, §A3.2).

## A3.5 Live-z16 hypothesis (c) — unnecessary, and unsupported

(c) would require live Maps at B's zoom to draw a z16+ Marunouchi
section that differs from z15 at B (no apex). Evidence against:
the RE store contains only z02–z15 (`_store/` dirs; levels tuple
ends at 15, `common.py:35-38`); GeoServices captures were fetched
at every zoom 2–15 for encyclopaedic samples with no z16 recorded;
Maps.app-streamed tiles request z7/10/11/14 (G §2.1), and z15 at
style ≥15 is itself only inference (`G-SMOOTHING-CURVES.md:82,362`).
No TileSetRegion maxZ = 16 evidence exists in RE docs/data searched.
More decisively, (c) is *not needed*: the pack spike exists in no
captured Apple section at any zoom (z15: 16.8 m off-polyline; z14:
identical) while the live screenshot at B shows no apex — pack ≠
raw at B is proven from pack data alone, whatever live tiles draw.
Evidence that would distinguish, if ever needed: a GeoServices
z16 fetch (style 37) for tile containing B succeeding with
different Marunouchi geometry, or live geod traffic at that camera
showing a z16 tile request. Absent that, capture-z16 is not a fix
target.

## A3.6 Fix target and scope (no changes made this round)

- **Target: converter, `converter/network.py` `align_group`
  (:402-533)** — specifically the interaction of the junction-move
  bow-tie revert (:504-532) with pinned endpoints in
  `_build_aligned` (:490-501) / `align_to_apple` (:275). The
  principled fix class is per-link-group node handling at shared
  junctions whose incident Apple tracks diverge (clone the node
  per Apple-link group on revert — the same pattern as
  `source_jp.py:328-351` F1a Shinkansen cloning — or slide the
  endpoint along its own link with a kink check, not only a
  crossing check). Which variant is a converter-owner decision;
  any variant must also decide the graph consequence: B currently
  joins Maru↔JR as one routing adjacency (§A3.4.1), which node
  cloning would remove.
- **Scope: Japan package rebuild + railpack rebuild**
  (`converter/japan.py` package → `scripts/build.sh japan`);
  z14/z13/… levels derive from the same z15 source geometry
  (`tile_levels`), so the spike must be re-checked at every level
  after rebuild (A-2 found it at z14/z15 in the current pack).
  No renderer change (A-2 closed: rendered = raw pack geometry,
  amp 0.0°). No z16 capture needed (§A3.5).
- **Follow-up audit warranted (not done here):** count junction
  nodes where the bow-tie revert fired (or the first-edge-wins
  move served one link) while another aligned incident edge's
  Apple foot is >10 m from the node — each is a candidate spike of
  this class elsewhere in the pack. B is the evidenced instance;
  the class size is unknown.

Harness/artifacts (temp only): `PhaseA3Tests.swift`
(`kink-a3-packdump.log`); python alignment + isolated
`align_group` re-run (inline, `gtimeout 900`); origin-.vmp4 curve
parse (`validate_vmp4_writer` readers on tile payloads
`ae1c6b6c…`, `fe998f83…`, `c44ee771…`). No production code, pack,
or converter files were modified; repo files touched this round:
this report only (`ios/docs/junction-kink-audit-2026-12-12.md`).

---

# Phase B — Fix: F7c per-group junction cloning in `align_group` (gated)

Date: 2026-12-12. Implemented in the RE converter only
(`apple-maps-rail-re/examples/real-data/converter/network.py`); no renderer
change, no smoothing anywhere (`align_to_apple` still splices Apple's exact
vertices verbatim; endpoints now sit on the same Apple polylines), no
per-site special-casing (the rule is general for any reverted shared
junction; B is its evidenced instance).

## B.1 Code changes (`network.py`)

- `CLONE_SEP_M = 2.5`, `CLONE_CROSS_M = 250.0` (:161-162) and `_MovedNodes`
  (:165): `moved` gains `.clone_ends` {(edge, end): clone node id} and
  `.clone_pts` {clone id: xy}. The return stays a 2-tuple
  `({edge: xy}, moved)`, so existing callers (TW/HK/MO partial alignment in
  `build_region_packages.py:1070`, which passes every node as a station and
  therefore can never clone) are unaffected.
- `_junction_candidate` (:437): the F7 shared-move gates/caps extracted
  verbatim from the old inline loop (shared-loop behaviour unchanged;
  verified by the pre-existing station tests), now also returning the foot's
  clamped flag.
- `_align_one` (:514): per-edge alignment with optional per-end point
  overrides (`end_pts`), used by `_build_aligned` and by clone verification.
- F7c block (:560-727): after the F7b bow-tie guard reverts a node, a
  **junction** (never a station) whose incident aligned edges form ≥2
  Apple-link groups (union-find over shared Apple links) is cloned per
  group, each clone at its group's gated foot — the `source_jp.py:328-351`
  F1a pattern. Acceptance gates, in order (each censused, §D):
  1. ≥2 merged groups (feet within `CLONE_SEP_M` = one junction point);
  2. **every** group has a gated candidate foot — severing a junction needs
     positive evidence per track, not absence of evidence for one track;
  3. no candidate foot is clamped (a foot at a link end is link-termination
     evidence at this junction);
  4. no cross-group Apple link-endpoint coincidence ≤2.5 m (Apple sections
     meeting at an endpoint is a real fork/station junction);
  5. verification against the **pinned aligned** geometry: no proper
     crossing within 250 m of a clone that the pinned geometry does not
     already have, and no introduced end hairpin (>140°). The pinned
     baseline (not F7b's unaligned-source baseline) is the correct
     comparator: at B the Apple Maru/JR tracks legitimately cross in plan
     south of the node (JR elevated over the subway), so the aligned
     geometry crosses `e8283×e8327` with or without the move — verified by
     isolated re-run (crossing segments Maru seg10 × JR seg1 in all three
     variants: Maru foot, JR foot, pinned).
- `level_source` (:773-825): clones become distinct level nodes, their
  group's link ends rewire to them, unaligned incident edges keep the
  original node, and an original node left with no links drops out of the
  level graph. Clone ids are `uid64('align-clone', nid, links, pt)` ints,
  shaped like ordinary node ids downstream (`node_ids`, `japan_to_native`
  stringify them; station records resolve only against station nodes,
  which are never cloned).

Why the gates: the loose rule (clone whenever ≥2 groups diverge) fired at
**41** of the 81 reverted junctions in the real graph — but 33 of those had
no gated foot for one group (separation was one group's ≤11 m slide, the
other group pinned; severing real junctions on that evidence is unsafe),
and 6 of the 8 all-candidate sites had cross-group Apple endpoint
coincidence at 0.00 m (real Apple junctions). The gated rule clones
exactly **2** sites (§B.3). The other 79 stay pinned exactly as before
this fix and are censused in §D — no regression anywhere, fix only where
the B mechanism is positively evidenced on every incident track.

## B.2 Graph consequence (decided)

Cloned nodes are distinct graph nodes: the false Maru↔JR adjacency at B is
removed, per the physical-topology rule (proximity/planar sharing in N02
does not establish a physical connection; the two Apple tracks are
grade-separated). B-as-shared was verified not load-bearing elsewhere:
B (`4255371134532831546`, pnode 1942) is a throat junction, **not** a
station — no record in `stations.json` has `node == B` (the nearest Tokyo
record, Keiyo 東京 `2832154678460748972` at (35.67769,139.76524), is a
different node 65 m north); no station record, service, or
`japan_to_native` resolution references B. Downstream levels inherit the
split from `level_source`; at z≤10 the J3 pair (e8319,e8325) still
conflates Maru/JR cartographically as already decided.

## B.3 Rebuild and counts

Japan package rebuilt through the pipeline's own code path
(`convert.convert` nationwide → `japan.package`, skipping only the
blocks/packets bookkeeping of `japan.py run`), then railpack + trippack
together via `scripts/build.sh japan` (same generation, demo
`build/japan/`). TW/HK/MO packs untouched (railpack mtimes Dec 10;
MD5s taiwan `ac712102d36e1384d5a52fd05516a18a`, hk
`37c2483d7a6305c45307d5b7f27f34ac`, mo `1f6f375b031b01a435c336379e58e0ed`).

| artifact | old MD5 | new MD5 |
|---|---|---|
| `japan.railpack` | `a54d750f9b08238b3345c56ee2fddddd` | `83e571841e21d742126ecd4b81dd8548` |
| `japan.trippack` | `2b3bb76f084cd2fd1ca8fc241856e806` | `9f3da51170fa9a43b5456c06fb357d4f` |

Package level counts (nodes/links), Dec-10 package → new: z15
10721/10868 → **10722/10867**; z14 10721/10868 → 10722/10867; z13
10718/10865 → 10719/10864; z11 10716/10862 → 10717/10861; z10
11162/11735 → 11165/11737; z9 10867/11436 → 10870/11438; z7
9814/10304 → 9817/10307; z5 3305/3439 → 3307/3441; z3/z2 nodes unchanged
(links z2 207→207, z3 212→212). Vertices z15 416691→416677. The two
cloned junctions are B and nid `397908592918057408`
(34.66944,135.47913; 阪神なんば線 e1975/e3643 group vs 長堀鶴見緑地線
e7105/e7125 group, clone separation 37.8 m, both feet interior, no Apple
endpoint coincidence within 108 m) — the Osaka site is Apple-evidenced
the same way B is, but parent may still want its physical check (§D).
Solver-relevant topology change: two false adjacencies removed
(Marunouchi↔JR at B; Hanshin-Namba↔Nagahori-Tsurumi at Osaka). Routes in
the host census that traversed either now change — expected; host census
not run here per instructions.

Disclosure: stage graph edge count moved 10407→10411 (final links
10442→10446) versus the Dec-10 snapshot. No pre-S8 stage imports
`network` (checked), and two consecutive rebuilds here produced identical
counts (10446), so this is pre-existing run drift since Dec 10, not F7c.
Level-count deltas above therefore include that drift at the unit level;
the clone effect itself is +1 z15 node net of level merges.

Tests (converter, `test_align_station.py`, 11 tests incl. new
`AlignCloneTest` locking the clone rule and both evidence gates): PASS.
Demo python taper/pin/pack tests: PASS. Demo targeted Swift pack tests
on the new packs: `JapanPackTests.testTokyoViewHasMarkers` PASS;
`TripPackTests` built-pack tests (ordinals inside railpack, joins view by
ordinal, v2 compiler tables, interval coverage) PASS.

---

# Phase C — Confirm at B (rebuilt pack, harness)

Harness `PhaseCTests` (temp `kinkharness`, TilePack dump of the new
`build/japan/japan.railpack`), z15 and z14. Old-pack values from A-2/A-3
for comparison.

| quantity | old pack | new pack z15 | new pack z14 |
|---|---|---|---|
| Maru node at B | shared B (35.67711,139.76523) | Maru clone `5516568050762312234` (35.67709,139.76505) | same node |
| Maru node dist to raw Maru polyline | 16.8 m | **0.20 m** | 0.20 m |
| JR node at B | shared B | JR clone `8404968650050004936` (35.67712,139.76518) | same node |
| JR node dist to raw JR polyline | 4.6 m | **0.02 m** | 0.13 m |
| Maru bend at node | **100.7°** | **0.3°** | 0.3° |
| JR bend at node | (shared-node geometry) | 1.3° | 2.3° |
| worst chain point→raw dist within 400 m | spike chords 16.8 m off | Maru 0.41 m, JR 0.52 m | Maru 0.51 m, JR 0.53 m |
| Maru↔JR shared graph node | yes (false) | **none** (disjoint node sets asserted) | none |

Raw jogs verbatim at z15: nearest chain point to raw idx15
(35.67861,139.76543) = 0.37 m, to raw idx25 (35.68076,139.76488) = 0.44 m;
the chain follows raw Apple points everywhere near B (≤0.52 m, grid
quantisation only), so node-step at every Maru node near B is 0 as before
(A-2: lane offsets identically zero; geometry was the whole problem).
At z14 the idx15 *vertex* is absent (nearest vertex 25.4 m) but the
retained segment passes 0.15 m from the apex — pre-existing z14 level
decimation, identical in the old pack (`kink-a2-linkgeom.log` z14 e8319
goes 35.67761,139.76507 → 35.67883,139.76551 directly). Not an F7c
regression. **Phase C: PASS** (`Executed 1 test, with 0 failures`;
converter tests `Ran 11 tests … OK`).

---

# Phase D — Census of remaining reverted junctions (report only, not fixed)

Method: env-gated census in `align_group` (`NW_ALIGN_CENSUS`, default off)
recorded during the gated rebuild above — every F7b-reverted node with its
incident aligned edges, per-edge Apple foot distances, group candidates
and outcome. 81 reverted junctions nationwide: cloned **2** (§B.3),
`no-candidate-group` 33, `feet-coincide` 33, `clamped-foot` 7,
`station-keep` 5, `link-continuity` 1. Of the 79 still pinned, **55 have
endpoint offset >10 m** on some aligned edge (33 no-candidate-group, 13
feet-coincide, 6 clamped-foot, 2 station-keep, 1 link-continuity); 24 are
pinned with offset ≤10 m (20 feet-coincide, 3 station-keep, 1
clamped-foot; ll list in the census artefact). The 55 are listed below,
sorted by measured through-route bend amplification where measurable
(final z15 geometry vs pre-alignment 04c geometry at the same node,
unmerged z15 links only; `n/a` = edge folded into a merged level link, bend
needs piece-level measurement). Seven sites exceed 25° amplification —
worst (34.87664,135.21972) 三田線/公園都市線 at 159° and
(34.84642,137.80791) 天浜線 at 155° are B-class spiked folds awaiting
per-site physical evidence before any clone/serv​er decision. None of
these sites was changed by this fix (geometry and topology identical to
the Dec-10 pack except the §B.3 drift disclosure).

| lat,lon | outcome (why still pinned) | max foot offset | bend amp° | lines (first per edge) |
|---|---|---|---|---|
| 34.87664,135.21972 | no-candidate-group | 77.6 | 159.3 | 公園都市線、三田線 |
| 34.84642,137.80791 | feet-coincide | 37.5 | 154.6 | 天浜線、e16658 |
| 35.60344,136.09402 | link-continuity | 21.5 | 106.0 | サンダーバード |
| 36.70031,137.21227 | feet-coincide | 20.3 | 51.2 | 3系統 環状線、5系統 |
| 35.65660,139.75021 | no-candidate-group | 28.4 | 49.9 | 大江戸線、e15072 |
| 34.76413,137.42208 | no-candidate-group | 31.0 | 26.4 | 豊鉄市内線、e16850 |
| 36.69710,137.23053 | clamped-foot | 18.2 | 25.9 | 立山線、本線、e13786 |
| 35.58341,140.13012 | no-candidate-group | 21.1 | 22.7 | 内房線、特急さざなみ |
| 35.58892,139.66889 | clamped-foot | 17.3 | 15.2 | S-トレイン、東急多摩川線 |
| 35.73228,139.70509 | no-candidate-group | 47.3 | 12.9 | S-トレイン、副都心線、e14700 |
| 35.19415,136.86901 | no-candidate-group | 61.7 | 12.5 | 犬山線、特急 |
| 35.00479,137.04072 | no-candidate-group | 28.2 | 11.9 | 三河線、e16329 |
| 35.30382,136.79614 | no-candidate-group | 21.4 | 7.6 | 特急、e15790 |
| 34.39258,132.47137 | no-candidate-group | 93.5 | 7.4 | 循環線、2号線、e17677 |
| 35.62049,139.73762 | feet-coincide | 72.3 | 5.7 | 山手線、e15247 |
| 34.66411,135.56463 | feet-coincide | 40.5 | 5.5 | 特急 |
| 34.37373,132.46462 | clamped-foot | 17.6 | 4.4 | 5号線、7号線 |
| 35.46411,132.88280 | no-candidate-group | 27.6 | 3.3 | 北松江線、e15528 |
| 35.18055,136.73078 | clamped-foot | 17.2 | 3.1 | 津島線、尾西線 |
| 34.63681,136.47683 | feet-coincide | 22.4 | 2.1 | 名古屋線、特急 |
| 33.83943,132.76160 | no-candidate-group | 56.0 | 1.8 | 6 本町線、5 JR松山市駅前線 |
| 35.70266,139.74392 | no-candidate-group | 23.8 | 1.6 | 東西線、大江戸線 |
| 34.80689,135.53529 | no-candidate-group | 24.3 | 1.2 | 大阪モノレール |
| 37.16604,138.23436 | no-candidate-group | 44.5 | 0.9 | 妙高はねうまライン |
| 35.36720,136.60904 | no-candidate-group | 42.6 | 0.5 | 養老線 |
| 34.63140,135.49515 | no-candidate-group | 34.3 | 0.4 | 特急、e17327 |
| 38.37676,141.06202 | feet-coincide | 26.8 | 0.2 | 仙石線、仙石東北ライン |
| 35.01955,136.89215 | no-candidate-group | 80.3 | 0.1 | 河和線、常滑線 |
| 35.14057,136.89954 | no-candidate-group | 73.9 | 0.1 | 名城線、名港線 |
| 35.51197,139.67710 | no-candidate-group | 3235.4 | n/a | 臨時特急、湘南新宿ライン、e15422 |
| 35.67752,139.73704 | no-candidate-group | 170.9 | n/a | 銀座線、丸ノ内線、e14980 |
| 35.49607,139.66723 | no-candidate-group | 117.9 | n/a | 特急湘南、相鉄・JR直通線、湘南新宿ライン |
| 37.90355,139.08657 | no-candidate-group | 89.2 | n/a | 信越本線、特急いなほ |
| 38.16895,140.88302 | feet-coincide | 79.0 | n/a | 仙台空港アクセス線、e13326、e13331 |
| 35.98110,139.75038 | feet-coincide | 78.4 | n/a | 東武アーバンパークライン、りょうもう・リバティりょうもう、e14321 |
| 35.71184,139.81437 | no-candidate-group | 53.0 | n/a | 東武スカイツリーライン、りょうもう・リバティりょうもう |
| 36.80090,138.98572 | no-candidate-group | 43.9 | n/a | 臨時特急、e13690、e13691 |
| 34.76404,137.38141 | no-candidate-group | 42.5 | n/a | 特急、e16766、e16860 |
| 37.90449,139.08592 | no-candidate-group | 40.2 | n/a | 白新線、特急いなほ |
| 35.57335,139.66375 | no-candidate-group | 39.3 | n/a | 横須賀線、湘南新宿ライン、相鉄・JR直通線 |
| 35.31815,136.29153 | no-candidate-group | 30.7 | n/a | 東海道本線、しらさぎ |
| 35.55017,136.14784 | feet-coincide | 25.9 | n/a | サンダーバード |
| 35.68309,139.70239 | no-candidate-group | 24.1 | n/a | 山手線、臨時特急 |
| 35.84989,139.32214 | no-candidate-group | 22.6 | n/a | 西武秩父線 |
| 35.69400,139.74545 | feet-coincide | 20.3 | n/a | 新宿線、e14897、e14944 |
| 34.64615,135.51782 | clamped-foot | 14.7 | n/a | 大阪環状線、くろしお |
| 34.37266,132.52804 | feet-coincide | 13.4 | n/a | 呉線、山陽線 |
| 35.77762,139.72125 | station-keep | 12.3 | n/a | 日光・スペーシア日光・きぬがわ、埼京線、高崎線、e14588 |
| 34.37189,132.53062 | station-keep | 11.8 | n/a | 呉線、山陽線 |
| 35.66638,139.47698 | feet-coincide | 10.0 | n/a | 南武線、武蔵野線、e15035 |
| 39.28854,141.12295 | feet-coincide | 41.8 | -0.1 | 北上線、東北本線 |
| 39.70667,141.13071 | no-candidate-group | 235.8 | -1.0 | 田沢湖線、東北新幹線 |
| 34.74064,135.51809 | clamped-foot | 17.6 | -1.2 | 阪急、e16889 |
| 34.68139,135.17792 | no-candidate-group | 24.5 | -2.0 | 神戸高速線 |
| 35.69767,139.67591 | no-candidate-group | 94.9 | -3.9 | 丸ノ内線 |

Pinned with offset ≤10 m (24, outcome in brackets): 33.63188,130.79967
(feet-coincide), 34.72886,135.44812 (feet-coincide), 35.71334,139.77618
(station-keep), 36.89637,138.84231 (feet-coincide), 36.70038,137.21271
(feet-coincide), 35.35397,139.53122 (station-keep), 35.00688,136.96298
(clamped-foot), 34.69757,135.48736 (feet-coincide), 34.68072,135.46476
(feet-coincide), 35.63833,139.75787 (feet-coincide), 34.69276,135.69539
(feet-coincide), 36.05327,138.03884 (feet-coincide), 34.51090,135.79086
(feet-coincide), 34.69040,135.51552 (feet-coincide), 35.71726,139.81658
(feet-coincide), 35.87296,140.01360 (feet-coincide), 38.37491,141.05874
(feet-coincide), 35.35196,137.15102 (feet-coincide), 34.51409,135.78957
(feet-coincide), 33.88853,130.87420 (station-keep), 32.78444,129.86131
(feet-coincide), 33.42013,130.53237 (feet-coincide), 34.96598,136.61843
(feet-coincide — the A-1 appendix fork candidate; feet coincide (1.1 m),
so F7c does not apply: its kink class is the renderer adoption/
continuation one, untouched here), 35.95700,139.39663 (feet-coincide).

## D.2 Scope flags (not audited, per instructions)

- **TW/HK/MO builder analogue:** `build_region_packages.py`
  `trace_apple_corridor` + partial-edge `align_group` with pinned station
  endpoints reset afterwards (`:1117-1118` endpoint preservation) is a
  different builder path with an analogous pinned-endpoint risk. The F7c
  change cannot fire there (all nodes passed as stations; demo taper
  tests pass), but the analogue itself was not audited.
- **`all.railpack` is stale:** the combined JP+TW+HK+MO pack in demo
  `build/japan/` (Dec 11) predates this Japan rebuild; it needs a
  `regions` rebuild by the parent bundle propagation step.
- **JTM bundle propagation + app visual confirm** at B (and at the Osaka
  clone): parent-owned, not done here. Host census impact from the two
  removed adjacencies: parent-owned (not run here).

## D.3 Artefacts

Converter: `network.py` (F7c block, `level_source` rewiring, census hook),
`test_align_station.py` (`AlignCloneTest`, 4 new tests). Generated:
`converted/japan/package/` (full rebuild), demo
`build/japan/japan.railpack` + `.trippack` (MD5s §B.3). Harness (temp):
`PhaseCTests.swift` (log `kink-phasec.log`), census JSONL + bend analysis
(temp). Rebuild driver (temp): `japan-rebuild-driver.py` calling
`convert.convert` + `japan.package` (the pipeline's own package step).
No JTM app code changed; repo hand-edits this round are the two converter
files plus this report.

---

# Phase E — Fix the remaining pinned junctions (F7d joint moves + slide clones)

Date: 2026-12-12. Converter only
(`apple-maps-rail-re/examples/real-data/converter/network.py` F7d block +
`_align_one` endpoint peeling; `test_align_station.py` `AlignCloneTest`
extended 11→15 tests). No renderer change, no smoothing, no per-site casing:
the rules below are general (common-point / coincident-feet / interior-slide /
local-coincidence), stations never move or clone in this block, and every
candidate is verified against the **pinned aligned** geometry before it fires.
Japan package + railpack/trippack rebuilt (§E.6); TW/HK/MO untouched (§E.7
deferred — see also Phase G for their separate audit).

**Verdict: 60 of the 79 Phase-D pinned junctions changed geometry**
(58 joint-moved + サンダーバード cloned + 1 shared-move-kept), Tokyo B and
Osaka Namba clones unchanged (Phase C harness values identical, §E.3).
19 sites stay pinned with per-site reasons (§E.5). The headline diagnosis
overturns the F7c framing for most sites: they are not divergent-track
clones at all — the N02 node sits on one Apple section while **every**
incident Apple section meets at a common point P (distinct links ending at
P, P on every incident track), up to 117.9 m away. Moving the shared node
to P repairs the spike chords with **zero severance**; cloning there would
have severed a real Apple junction. F7c's candidate-based grouping masked
P in three ways, all confirmed with uncapped feet (§E.1): (i) a footless
group's fallback point was the node itself, so it "merged" with a near-node
group within `CLONE_SEP_M` (`feet-coincide` artefacts at Tenhama/Toyama);
(ii) a clamped foot at P 20.26 m away missed the gated candidate by 0.26 m
(Toyama); (iii) clamped reps blocked cloning outright (Toyama clamped),
with no joint-move concept in F7c.

## E.1 Severe sites — diagnosis before code (per-group true feet)

Method: assembled net dumped before any code change (uncapped `_foot` per
edge/link: distance, arc s/total, clamped, endpoint distances; cross-group
Apple endpoint coincidences; per-edge distance to candidate common points),
plus isolated `align_group` trial simulation on the dumped geometry.
Phase D amps are first-segment bends vs 04c (same through-pair definitions
below); "after" amps are §E.3 chained-package measurements.

**1. (34.87664,135.21972) 三田線/公園都市線 — no-candidate, 77.6 m, amp 159.3° → joint to P.**
Groups: e4853/link1159 foot = P clamped 77.58 m (s=0); e4856/link1160 foot
= P clamped 77.58 m (s=end); e4854/link1161 interior 3.09 m (link1161 end0
= P). Common endpoint P=(34.87608,135.21920) shared 1159/1160/1161 at
0.00 m, 77.6 m from node, on every edge (0.0 m). F7c blocked: 77.6 > 35 m
full-coverage gate (and clamped >20) → no candidate. Pinned: both arm
traces fold from the node back along the branch stem to P (4853×4856 pinned
bend 171.1°; Phase D pair 4854×4856 final 160.8°) — arms overlap the
77 m stem. Clone would sever the branch at P (real junction) — rejected.
Joint to P: ampSeg 159.3°→**18.3°** (pair 4854×4856: 1.5° orig → 19.8°
final), ampC300 21.8°, node-to-raw ≤0.05 m, one shared node at P. Note
1159/1160 leave P as parallel SW prongs (~20 m offset, diverging after
~200 m) — first-segment bend for the NW×SE pair at P stays high in Apple's
own geometry; the Phase D through pair (branch×SE) is straight at P.

**2. (34.84642,137.80791) 天浜線 — feet-coincide, 37.5 m, amp 154.6° → joint to P.**
Groups: e746/link2593 interior 0.42 m (end0=P 37.5 m); e748/link2594 clamped
@P 37.52 m; e16658/link2592 clamped @P 37.52 m. Common P shared
2592/2593/2594. F7c blocked: clamped groups had no candidate (37.5>35),
their fallback point was the node, merging with e746's 0.42 m candidate
(≤2.5 m) → singleton → `feet-coincide`. Pinned: 748×16658 bend 169.9°.
Joint to P: ampSeg →**12.1°** (746×748), ampC300 6.9°, raw ≤0.05 m.

**3. (35.60344,136.09402) サンダーバード — link-continuity, 21.5 m, amp 106° → clone (only new severance).**
Groups: e6636/link1775 interior 16.67 m; e6637+e6638/link1778 interior
21.52 m; feet separation 7.7 m, both gated/interior. No common point
(nearest shared endpoint 606.4 m away: 1775end0 = 1778end0 upstream — a
different junction). F7c blocked: any-distance endpoint-coincidence gate.
Pinned: parallel tracks on one node 16–21 m off both; 6637×6638 fold 106.5°.
Clone per group (bend improvement huge, §E.2 gates): ampSeg →**−0.2°**,
ampC300 0.6°, raw ≤0.06 m, disjoint clone nodes (§E.4).

**4. (36.70031,137.21227) 3/5系統 (Toyama) — feet-coincide, 20.3 m, amp 51.2° → joint to P.**
Groups: e11082/link2396 interior 2.23 m (end1=P 20.26 m); e11087/link2398
clamped @P 20.26 m; e11088/link2399 clamped @P 20.26 m. Common P
2396/2398/2399. F7c blocked: clamped>20 gate missed by 0.26 m → fallback
merge artefact as in (2). Joint to P: ampSeg 51.2°→38.4° (pair
11082×11088; Apple fork first-segment angle at P), ampC100 20.5°,
ampC300 **16.0°**, raw ≤0.02 m. Chord fixed; first-segment residual is
Apple's fork angle, reported honestly.

**5. (35.65660,139.75021) 大江戸線 — no-candidate, 28.4 m, amp 49.9° → joint to P.**
Groups: e8545/link4113 clamped @P 28.43 m; e8550/link4109 interior 7.41 m
(end1=P); e15072/link4105 clamped @P 28.43 m. Common P 4105/4109/4113.
F7c blocked: clamped>20 → no candidate. Joint to P: ampSeg →**−31.5°**
(chained full-edge final 11.7° vs orig 43.2°; Phase D's 49.9° was measured
on sole far piece e8545, a 2-point piece the level merge split off — see
§E.3 method note), ampC300 7.2°, raw ≤0.05 m.

**6. (34.76413,137.42208) 豊鉄市内線 — no-candidate, 31.0 m, amp 26.4° → residual (evidence says faithful to keep).**
Groups: e11296/link2511 clamped end @24.5 m; e11297/link2509 clamped end
@6.15 m (gated, tiny 16 m link); e16850/link2507 clamped end @31.0 m.
No common point: feet pairwise 29–30 m apart, each foot 29–30 m from the
other edges' links, no cross-group endpoint coincidence. Joint impossible;
clone/slide would place three endpoints ~30 m apart and sever the tram
junction (e16850 is 35.8 m long vs a 31 m slide). Slide rule correctly
refuses clamped section ends >20 m (§E.2). Stays pinned, ampSeg 26.4°
unchanged, ampC300 1.1°.

**7. (36.69710,137.23053) 立山線/本線 (Toyama) — clamped-foot, 18.2 m, amp 25.9° → joint to P.**
Groups: e11132/link2389 interior 6.55 m (end0=P 18.16 m); e11134/link2430
clamped @P 18.16 m; e13786/link2429 clamped @P 18.16 m. Common P
2389/2429/2430. F7c blocked: clamped-rep gate (no joint concept). Joint to
P: ampSeg →**−9.8°**, ampC300 −0.3°, raw ≤0.06 m.

Trial-simulation finding behind §E.2 peeling: at (1)(2)(4) the first
assembled interior vertex on some arms lies *between* the node and P along
xy (Sanda e4853: vertex 15 m toward P; Tenhama e16658: 34.6 m toward P;
Toyama e11087: 40% toward P). Replacing the endpoint with P without
dropping it folds the trace back (hairpin 179.7° Tenhama, new crossing
Toyama) — the peeled trial is clean at all three (no hairpin/crossing).

## E.2 Rules implemented (`network.py`)

- Constants (:163–169): `JOINT_MAX_M = 120.0` (=2·`ALIGN_M`),
  `SLIDE_MAX_M = 120.0`, `CLONE_LOCAL_END_M = 250.0` (=`CLONE_CROSS_M`).
- `_align_one` peeling (:520–560, `_peel` :532): drop interior vertices
  that lie between old and new endpoint along xy (new endpoint beyond the
  vertex on old→next segment, u≥1, vertex ≤10 m from old→new segment).
  Perpendicular/gated moves (u<1) and off-line vertices are untouched.
  Applies to every endpoint move in `align_group`; tight guards only.
- F7d block (:608–990, before census write :991), per reverted junction
  (stations excluded → `station-keep`, unchanged):
  1. Per-edge uncapped feet; per-group representative = gated candidate
     (F7c semantics preserved verbatim) else interior slide foot
     (not clamped, ≤`SLIDE_MAX_M`) else none. Clamped section ends are
     never slide points (the section does not reach this junction).
  2. **Joint candidates first** (sever nothing): (a) *common-endpoint* —
     point ≤120 m from node, endpoint of ≥2 distinct incident links, on
     ≥1 link of *every* aligned edge (≤2.5 m); (b) *coincident-feet* —
     every edge's nearest foot within 2.5 m of the min-distance foot,
     interior. Nearest candidate first. Verification vs pinned-aligned:
     no new proper crossing ≤250 m, no introduced end hairpin (aligned +
     unaligned incident), and for coincident-feet only the through-pair
     bend gate (trial ≤ pinned+5° and restored/improved). Common-endpoint
     joints deliberately have **no bend gate**: Apple prongs legitimately
     leave P parallel (Sanda, §E.1.1) and the assembled min-bend pair is a
     false branch×arm straight (1.5°) — bending is audited externally on
     chord bends (§E.3) instead. Peel (above) is what makes the trial
     geometry itself clean at (1)(2)(4).
  3. **Clone/slide only with no common point**: every group needs a rep;
     gated clamped rep blocks (`clamped-foot`, F7c preserved); cross-group
     endpoint coincidence blocks only if **local** (≤250 m of node —
     remote coincidences are censused `continuity_remote`, e.g.
     サンダーバード's 606 m); divergence requires separation >11 m or
     offset >10 m, and for separation ≤11 m a demonstrated within-group
     bend improvement ≥5° in trial (サンダーバード: 7.7 m separation,
     offsets 16.7/21.5 m, fold 106°→~0°); trial vs pinned (crossing,
     hairpin, bend) as F7c. Slide reps use the same clone rewiring in
     `level_source` (unchanged): outcome `slide-cloned`.
  4. Outcomes censused: `joint-moved` (with kind/dist/pt),
     `joint-rejected-{new-crossing,end-hairpin,bend}`, `cloned`,
     `slide-cloned`, plus F7c outcomes unchanged. **No real-data site
     fired `slide-cloned`** (every footless real group was a clamped end
     or >120 m — the rule is locked by synthetic test_o, §E.3).

Census v2 (81 reverted in v1; 80 in v2 — (34.37373,132.46462) left the
reverted set because peeling removed the crossing in its shared-move
trial, so F7b now keeps the shared move to P: ampSeg 4.3°, raw ≤0.05 m,
single node — effectively joint via the shared path):
`joint-moved` **58** (39 common-endpoint + 19 coincident-feet),
`cloned` **3** (Tokyo B + Osaka unchanged + サンダーバード new),
`shared-move-kept` 1, residual 19 (§E.5), `clamped-foot` /
`link-continuity` / `no-divergence` / `rejected-*` 0 this round
(clamped sites became joints; the one continuity site was remote-cloned).

## E.3 Verification (all changed sites, new pack)

Package analysis (temp `phaseE-analysis2.py`): final z15 geometry
reconstructed by chaining **all** level pieces whose `members` contain
the edge (sole-link-only reading picks far pieces — e8545 `e8545#div` +
`e8545`, the Phase D Oedo artefact in §E.1.5), site end selected by
level-node id containment of the original/clone node. Through pair =
04c min-bend pair (Phase D definition); bends first-segment and at
100 m/300 m chord vs 04c. 75/81 sites chained (2 missing: 35.55017
e6651 level-pruned into merged chains — pack node5586 sits exactly at
the joint foot (35.55005,136.14759), incident links e6623#2/e6652#1
touch it; 37.90355 residual fork complex, e9901 absent at z15), 4 with
no 04c pair (assembled-only edges: 36.80090, 35.69400, 34.76404,
38.16895 — covered by harness below with assembled-xy pairs).

- Chord300 amplification: **max 24.3°, zero sites >25°** (75 chained).
  First-segment amp >25° at 5 sites only: Toyama 36.70031 joint-moved
  38.4° (chord300 16.0°, Apple fork angle), and 4 pinned residuals
  (35.71726 seg 170.1°/chord 1.5°, 36.89637 40.9°/7.3°, 35.49607 28.0°/
  2.1°, 豊鉄 26.4°/1.1°) — first-segment folds at pinned nodes whose
  chord bends are clean.
- Node-to-raw (final endpoint → nearest Apple link of its edge):
  ≤**0.92 m** at all 57 chained changed sites (≤0.06 m except the
  37.90449 fork-div start node, §E.4); harness `rawMax` ≤0.67 m at
  pair-found sites. Before: endpoint offsets were the Phase D feet
  (up to 117.9 m at changed sites).
- Adjacency: joint sites share exactly one level node at the site end
  (57/58; exception §E.4). Clones disjoint per group (3 sites listed in
  §E.4). Tokyo B clone nodes/values byte-identical to Phase C
  (5516568050762312234 @35.67709,139.76505 dist 0.20 m, bend 0.3°;
  8404968650050004936 @35.67712,139.76518 dist 0.02 m, bend 1.3°).

Kinkharness (temp `PhaseETests`, generated for all 62 clone/joint sites
incl. Tokyo/Osaka, z15 `TilePack` dump): `Executed 2 tests, with
0 failures` together with Phase C (`kink-phasec` values reproduced
verbatim above). Per-site lines: found links, site nodes ≤170 m,
expected-point-to-raw (0.0–0.67 m; サンダーバード's printed 5.40 m is
the generator's first-group-only expected point across both tracks —
per-group raw is 0.06 m in package analysis), pair bendSeg/bendC300
vs orig (assertions: chord300 amp ≤25° and raw <6 m at the expected
point where the pair touches a common node). 11 sites print
`NO-COMMON-NODE` and 7 have a wanted edge-id absent because merged
level pieces carry a chain-representative link id in tile slices
(e.g. 35.55017's edges live in e6623#2/e6652#1, 37.90449's e9901 has
no z15 piece) — package chained analysis covers those; harness spot
values agree with it where both measure (e.g. Sanda bendSeg 19.8°).

Tests (verbatim tails):
converter `Ran 15 tests in 0.010s … OK` — new `AlignCloneTest`:
test_k rewritten to *local* continuity (never clones; joint may fire),
test_l remote coincidence clones (491 m), test_m joint-to-common-endpoint,
test_n joint-to-coincident-feet, test_o interior slide clone; test_j
(200 m footless) still never clones under the 120 m slide bound.
Demo targeted: `Executed 5 tests, with 0 failures`
(`JapanPackTests.testTokyoViewHasMarkers`,
`TripPackTests` built-pack ordinals/joins/v2-tables/interval-coverage).

## E.4 Graph consequences (severance list)

New severance — **one site**:
(35.60344,136.09402) サンダーバード/しらさぎ/北陸本線:
e6636 (link1775 track) clone node `7432567628095871028`
@(35.60329,136.09399) separated from e6637+e6638 (link1778 track)
clone node `3385326234912481350` @(35.60327,136.09391), separation
7.7 m. The two tracks run parallel through the node area (feet
16.7/21.5 m, both interior, both gated); their shared Apple endpoint
is 606 m upstream (a different junction, untouched). No station
involved. Joint moves (58) sever nothing: the shared source node
moves to P/q and remains one graph node — verified single site-end
level node at 57/58, the exception being (37.90449,139.08592) where
fork-anchor level pieces (fork-div nodes) represent e9902/e9903 at
z15: source node 8174 (ids contain the original nid) sits at P
(37.90413,139.08586) for e9898, while e9902/e9903 pieces hang off
fork-div node 10662 — level-piece representation, not a source-graph
split (e9901 has no z15 piece in that complex). Tokyo B and Osaka
serial severances from Phase B are unchanged (clone points verified
identical above). No site severed a *local* Apple junction: local
coincidence blocks cloning, and common-endpoint sites joint-move.

## E.5 Residual list (19 pinned, per-site reason)

Offsets = Phase D max foot; amps = new pinned first-segment/chord300
vs 04c (package chained). `joint-rejected-*` = joint candidate existed
but pinned-aligned trial verification failed (simulated crossing/hairpin
pair named where known).

| ll | class (Phase D → Phase E) | maxfoot | amp seg/chord300 | why still pinned |
|---|---|---|---|---|
| 35.51197,139.67710 | no-candidate → no-candidate | 3235.4 | 6.6 / −0.1 | e10424's link3711 nearest point 3235 m away (section never reaches node); no common point; slide >120 bound |
| 35.57335,139.66375 | no-candidate → joint-rejected-new-crossing | 39.3 | 14.0 / −0.6 | joint trial to P@39.3 crosses e10425×e12440 ~230 m from P where pinned does not |
| 35.71334,139.77618 | station-keep | 0.0 | 6.9 / −7.9 | station node never moves/clones here; already on tracks (0.0 m) |
| 36.89637,138.84231 | feet-coincide → joint-rejected-new-crossing | 2.1 | 40.9 / 7.3 | coincident-feet trial (2.1 m) crosses e9761×e9762 and e9761×e12590 vs pinned; first-seg fold pre-existing, chord clean |
| 35.35397,139.53122 | station-keep | 0.1 | 3.6 / 3.1 | station; offset 0.1 m |
| 35.49607,139.66723 | no-candidate → joint-rejected-new-crossing | 117.9 | 28.0 / 2.1 | joint trial to P@117.9 crosses e10415×e10422 at P where pinned does not |
| 35.63833,139.75787 | feet-coincide → joint-rejected-new-crossing | 7.1 | 7.7 / 0.8 | coincident-feet trial crosses e12356×e12357 / e12357×e12591 near q vs pinned |
| 34.37189,132.53062 | station-keep | 11.8 | 8.8 / 4.0 | station node (common endpoint 11.8 m exists but stations never joint-move here) |
| 34.39258,132.47137 | no-candidate → no-candidate | 93.5 | 7.4 / 1.1 | footless foot is a clamped section end 93.5 m away, 43–74 m from other tracks (not on them); slide-to-end would disconnect the branch; amp small |
| 35.67752,139.73704 | no-candidate → no-candidate | 170.9 | −18.9 / −0.7 | clamped end 170.9 m (>120 bound), 121 m from other tracks; no common point |
| 34.51090,135.79086 | feet-coincide → joint-rejected-bend | 1.6 | 5.6 / 0.6 | 1.58 m coincident-feet move fails bend gate marginally (trial 7.5° vs orig 1.2°+5°); harmless residual |
| 39.70667,141.13071 | no-candidate → no-candidate | 235.8 | −1.1 / 0.9 | clamped end 235.8 m (>120), 81 m from nearest other track; no common point |
| 35.71726,139.81658 | feet-coincide → joint-rejected-bend | 1.7 | 170.1 / 1.5 | 1.67 m move: assembled through-pair trial bend 180° = pinned 180° (no improvement) → bend gate; first-seg fold pre-existing at pinned node, chord clean |
| 35.73228,139.70509 | no-candidate → joint-rejected-end-hairpin | 47.3 | 12.8 / −8.6 | joint trial e14700 folds at second-last point (177.8° vs orig 8.0°) arising in align mapping near P; kept pinned by hairpin gate |
| 37.90355,139.08657 | no-candidate → joint-rejected-end-hairpin | 89.2 | n/a (e9901 absent z15) | joint trial hairpin (incident unaligned e8746 in real trial); same fork complex as 37.90449 (fork-div pieces, e9901 no z15 piece) |
| 34.76413,137.42208 | no-candidate → no-candidate | 31.0 | 26.4 / 1.1 | §E.1.6: no common point, all feet clamped ends 29–30 m apart; clone would sever tram junction into 3 ends |
| 35.77762,139.72125 | station-keep | 12.3 | 14.1 / 0.2 | station node |
| 33.83943,132.76160 | no-candidate → no-candidate | 56.0 | 1.8 / 15.6 | three clamped section ends in ~50 m triangle, none on other tracks; clone would sever tram junction; seg amp 1.8° |
| 33.88853,130.87420 | station-keep | 7.3 | 13.6 / −3.0 | station node |

Station-keep note (task §2c): non-station edges at a station node were
considered for per-edge slide (endpoint override away from the station
node). At all 5 sites the evidence is a common endpoint at the station
itself (joint-move territory, §E.5 rows 35.71334/34.37189/35.77762) or
≤0.1 m offsets — severing one track from its station on that evidence
would break station adjacency for no measured spike (amps ≤14.1° seg,
≤4° chord300). Kept pinned and reported, per instructions.

## E.6 Artefacts, counts, MD5s

Japan package rebuilt (`convert.convert` + `japan.package`, census
env on) then `scripts/build.sh japan` (railpack+trippack pair).
Level counts Phase B → Phase E: z15/z14 nodes 10722→**10714**,
links 10867→**10858**, z15 vertices 416677→**416526**; z13
10719/10864→10711/10855; z11 10717/10861→10709/10852; z10
11165/11737→11156/11723; z9 10870/11438→10862/11425; z7
9817/10307→9810/10298; z5 3307/3441→3307/3439 (vertices 9807);
z3/z2 unchanged (217/212, 212/207). Stage graph counts unchanged
(links 10446) — all delta is S8 geometry/node-placement driven
level-merge decisions (joint nodes move up to 117.9 m). Peel firings
outside the reverted set were not censused (tight guards §E.2;
converter/demo/harness tests green — stated limitation).

| artifact | Phase B MD5 | Phase E MD5 |
|---|---|---|
| `japan.railpack` | `83e571841e21d742126ecd4b81dd8548` | `a7883577428a5fd765f1fa93bf7be695` |
| `japan.trippack` | `9f3da51170fa9a43b5456c06fb357d4f` | `6011213f1fc580e8f963039a71e282e1` |

Tests: converter `Ran 15 tests … OK`; demo targeted `Executed 5
tests, with 0 failures (0 unexpected)`; harness Phase C+E
`Executed 2 tests, with 0 failures (0 unexpected)`.

## E.7 Deferred / parent-owned

- **TW/HK/MO analogue**: separate dispatch (their builder path is
  different — see Phase G audit in this document). TW/HK/MO packs
  untouched here: taiwan `ac712102d36e1384d5a52fd05516a18a`, hk
  `37c2483d7a6305c45307d5b7f27f34ac`, mo
  `1f6f375b031b01a435c336379e58e0ed` (mtimes Dec 10).
- `all.railpack` in demo `build/japan/` remains stale (Dec 11) —
  parent bundle propagation (`regions` rebuild) owns it, as in §D.2.
- JTM bundle propagation + app visual confirm at the 60 changed
  sites, and host census impact of the one new severance
  (サンダーバード track split, §E.4): parent-owned, not run here.
- Residual fork-complex level pieces at (37.90449,139.08592) /
  (37.90355,139.08657): source-graph joint/pinned as censused;
  z15 fork-div piece representation is downstream level behaviour,
  flagged for parent visual check if touched.

Artefacts (temp): census `phaseE-census.jsonl`, dump
`phaseE-sites.json`, analyses `phaseE-analysis.json`,
`phaseE-classify*.log`, `phaseE-sim.py`, harness
`PhaseETests.swift` + `phaseE-harness.log`, rebuild logs
`phaseE-rebuild2.log`, `phaseE-buildjapan.log`,
`phaseE-demo-tests.log`. Repo hand-edits this round: `network.py`,
`test_align_station.py`, this report (§E inserted before Phase F;
Phases F/G untouched).

---

# Phase F — Renderer fork-node kink class (mechanisms (1)+(2), fix (b))

Date: 2026-12-12. Scope: the class the Phase D census explicitly left
untouched (§D.2 / pinned ≤10 m list note on (34.96598,136.61843)): the
A-1 appendix fork candidate. Fix in `JunctionLayout.swift` only (both
copies byte-identical; `LanePaths.swift` unchanged — see §F.3 for the
candidate-(a) experiment and why it was rejected). No converter/pack
edits. Pack identity pinned throughout: `japan.railpack` MD5
`83e571841e21d742126ecd4b81dd8548` at start and end of this round (the
Phase E parallel-dispatch rebuild had **not** landed during this work;
measurements are pinned to node geometry — pieces/slots/offsets below —
not pack MD5, and must be re-run if the pack is rebuilt).

Harness: temp `kinkharness` (JTM `TransitCore`), canonical camera
(styleZoom = tileZoom + 0.5), jp z15. Logs in the opencode temp dir:
`kink-phaseF-site-before.log`, `kink-phaseF-s{1..4}.log` (+`s{1..4}prof`),
`kink-phaseF-jp15w3-{before,b,ab}.{log,csv}`,
`kink-phaseF-jp15w10-{before,b}.{log,csv}`,
`kink-phaseF-demo-tests.log`, `kink-phaseF-jtm-build.log`.

## F.1 Reproduction at the proven site (34.96598,136.61843) — before

Slice `TileKey(28819,12983,15)`, node 2 (`947678349475026658`),
graphIn `[e1923]`, graphOut `[e1924, e1926]`, **main = p3:e1924**.
Three pieces at the node:

| piece | link | slots (rep → slotOffset) | own mid (line 4316…) | junction offset at node | slot taken | profile | toward-node |
|---|---|---|---|---|---|---|---|
| p2 | e1923 (in) | [4316] → 0.0 (records 4316, 5490 merged) | **0.0** | end **+2.0** (candidate) | **1** (main's) | **yes** | (−0.200, 0.980) |
| p3 | e1924 (out, MAIN) | [6321→−2.0, 5490→+2.0] (4316 merged into slot1) | +2.0 (slot1) | start +2.0 | 1 | no | (−0.171, 0.985) |
| p6 | e1926 (out) | [4316→−2.0, 6321→+2.0] | −2.0 (slot0) | start −2.0 (= own mid) | 1 | no | (+0.062, −0.998) |

MOD-3 for p2's lane at the node: fwd lanes =
`[p3s1:e1924/5490 dot=+1.000, p6s0:e1926/4316 dot=−0.990]` — **count 2**
(parallel-overlap main piece + straight-through piece), so
`continuation()` fails → boundary anchor on p2's own junction offset
(+2.0, the adopted candidate) while its path value is its mid 0.0 →
boundary correction +2.0 eased over `appleRamp(p2, end)` = whole piece
(0.04264 tu; breakpoints p2=0/p3=L) but concentrated in effect at the
node against p6's flat −2.0: **path-frame node step 4.0 pt**
(p2 end +2.0 vs p6 start −2.0). Mechanisms (1) and (2) both confirmed
with numbers:

1. `continuation()` fails (fwd.count = 2) → boundary anchor. ✓
2. p2 adopted main's slot 1 (candidate +2.0 ≠ own mid 0.0, collinear
   with main, dot +1.000) although it continues straight to the
   NON-main piece p6 (dot −0.990). ✓

Bend at W = 3 pt: raw **8.0°**, rendered **37.4°** (amp +29.4°);
W = 25 pt: raw 6.9°, rendered 8.7°.

## F.2 W3 site list, jp z15 canonical — before and after

Before (re-derived this round, identical to the A-1 canon run):
`amp>25 = 5 (prof 5)`, maxAmp 48.5°, hist
`[<=0:10657 0-5:657 5-10:10 10-15:5 15-20:4 20-25:2 25-35:4 35-50:1]`,
11340 lane pairs. After fix (b) (§F.3):
`amp>25 = 4 (prof 4)`, maxAmp 48.5°, hist
`[<=0:10657 0-5:658 5-10:10 10-15:5 15-20:4 20-25:2 25-35:3 35-50:1]`.
**Target zero >25° is NOT met** — the proven site is fixed; the other
four are different sub-mechanisms (below), not reachable by candidates
(a)/(b) without breaking preserved feeder adoption.

| site | line / pair | raw | before | after | sub-mechanism |
|---|---|---|---|---|---|
| 34.96598,136.61843 | 4316… e1923↔e1926 | 8.0° | 37.4° | **8.0° (amp 0.0°)** | **Phase F class (1)+(2) — FIXED** |
| 35.70607,139.67321 | 9196… e8392↔e8405 | 127.8° | 176.2° | 176.2° (unchanged) | sharp-bend feeder adoption (see below) |
| 34.48728,136.83472 | 4749… e1724#div↔e1724 | 27.6° | 62.6° | 62.6° (unchanged) | tile-edge sliver main (see below) |
| 35.34560,139.14065 | 1674… e4589↔e4604 | 119.2° | 149.3° | 149.3° (unchanged) | sharp-bend feeder adoption |
| 35.72107,139.34421 | 1421… e9418↔e9417 | 121.2° | 146.9° | 146.9° (unchanged) | sharp-bend branch-branch adoption |

Residual mechanisms (measured, harness dumps `kink-phaseF-s{1..4}prof.log`):

- **35.70607 / 35.34560 / 35.72107** — the flagged lane's *only*
  continuation is the main piece (or, at 35.72107, the other branch,
  both adopted): feeder adoption in the L10 sense, which this phase
  must preserve. MOD-3 ramps are already long (profile spans
  0.0394–0.0498 tu ≈ **28–36 pt** for 2.0–2.525 pt steps, i.e. at
  `need(Δ)` length, not appleRamp-concentrated); the W3 amplification
  is the bisector→perpendicular displacement rotation over the first
  raw segment(s) inside a 3 pt chord at raw bends of 119–128°
  (offset ≈ full step at 3 pt from the node in every case). At
  W = 10 pt their amps are ≤ 7.9° (35.70607: 7.86°; 35.34560: 6.85°;
  35.72107 pair: −0.15°). Candidate (a) does not move them either
  (35.70607: candidates are two slots of the *same* piece at dot
  +0.613 — no straight-through candidate; 35.34560: fwd.count = 1;
  35.72107: mutual-straightest gives the same ramp length as the
  boundary anchor it replaces, §F.3).
- **34.48728** — main piece p0:e1724 is a tile-edge sliver
  (len 0.00017 tu ≈ 0.1 pt); the W3 chord on the main side extends
  into the sibling piece in the adjacent tile whose start section
  carries a tile-edge normal, swinging the chord inside the window.
  This is the tile-edge sliver class the A-1 appendix deferred
  (street-zoom slivers), here present at canonical z15 because the
  fork-div sliver is genuine geometry. Out of Phase F's
  adoption/continuation scope.

Fix (b) touches **6 of 11340** W3 pairs nationwide (Δamp > 0.05°):
the proven pair (29.42° → 0.0°) and its reverse pair at the same node
(−42.0° → +0.02°), plus small profile removals at 35.32090,136.29179
and 34.41035,132.45380 (amps → ≤1°). No other pair moves.

Canonical W10 audit: before `amp>25=0, maxAmp=8.0°`; after
`amp>25=0, maxAmp=8.0°` (hist identical except ≤0/0–5 bins by 1);
7 pairs change, all improvements (proven pair −3.72° → 0.00°;
reverse pair −8.86° → +0.02°). **W10 still zero**, as required.

## F.3 Fix: candidate (b) adopted; candidate (a) tried and rejected

**Chosen fix (b)** — extend the main-slot adoption gate in
`JunctionLayout.swift` (both copies, byte-identical):

- `:54-60` (approx. by copy): `straightContinuationMargin = 0.05`
  (≈ dot gap between a ≤10°-from-straight continuation, dot ≤ −0.985,
  and an ≥18° bend, dot ≥ −0.95).
- `:137-152`: `straightThroughNonMainBlocked` — best toward-dot over
  non-main pieces carrying the line; blocked when that dot is
  `< −parallelJunctionDot` (straight through, −0.85) **and** main is
  no through-continuation (main doesn't carry the line, or its dot
  `> −0.85`), or the non-main dot beats main's by more than the margin.
- `:166-167`: adoption now requires
  `candidate == mid || (!blocked && (collinear || !continuesStraight))`
  (previously `collinear || !continuesStraight || candidate == mid`).

At the proven site: p2 keeps own mid (junctionEnd +2.0 → **0.0**,
slot 1 → **0**), boundary anchor now equals the path value (0.0), the
profile disappears, node step 4.0 → 2.0 pt (the remaining difference
is the lanes' own mids, 0.0 vs −2.0, across a fork — no jog), and
rendered bend = raw bend at W3/W10/W25 (amp 0.0°).

**L15 reconciliation (no semantics change, no test edit needed).**
L15's reversed-order lane change (main = most-opposite candidate;
the non-main piece takes main's slot at the node and ramps to its own
reversed mid inside the piece) is untouched because in both L15
variants the lane's only other carrier *is* main: there is no
non-main straight-through piece, so `bestNonMain` is nil and the gate
never blocks. The same nil case preserves L16 (spur line carried
nowhere else → positional feeder adoption) and L10 (small piece's
lines carried only by main). `testL15MainIsTheMostOppositeCandidate`,
`testL10SmallPieceTakesMainOffsets`,
`testL16LineNotOnMainTakesSlotByPosition`, both `testL9*` and both
`testL12*` pass **unmodified** (see test tail below). The user
directive implemented is narrower than "never adopt": a through lane
keeps its own middle at the node only when a *non-main* piece is its
clearly-straighter continuation (by the 0.05 margin) or main is not a
through-continuation at all. Where main is (near-)straightest, Apple
lane-change semantics (adopt at node, ramp inside piece) are
preserved exactly.

**Candidate (a) — implemented, measured, rejected (reverted).**
`continuation()` generalised to mutual-straightest: unique lane, or
best toward-dot beating the runner-up by the same 0.05 margin at
dot < −0.85, with the candidate's straightest lane back required to
be this lane. Evidence: (i) at the proven site it *abstains* — from
p6 the back-dots are −0.994 (p3) vs −0.990 (p2), a 0.004 tie under
margin, so continuation still fails there (fix (b) is what removes
the jog); (ii) nationwide on top of (b) it moves **no** >25° site and
*worsens* 6 pairs (e.g. 33.15732,133.09557: 4.59° → 7.05°,
0.0° → 2.26°). An asymmetric variant (forward-only selection) was not
adopted: it would break the both-sides-agree invariant MOD-3's path
formula relies on (at the proven site p2→p6 selects p6 while
p6→p3 selects the parallel-overlap main). `LanePaths.swift` is
therefore **unchanged** in both copies (diff-verified byte-identical
to pre-phase).

Regression fixture (demo `JunctionLayoutTests.swift:287`,
`testForkThroughLaneKeepsOwnMiddleAtNode`): synthetic fork with
multi-lane main (2 slots, X merged into slot 1 at +2.0),
parallel-overlap geometry (toward-dot ≈ +1.0 with the incoming
piece) and a straight-through non-main piece (dot ≈ −1.0), so the
incoming lane has fwd = 2 exactly as at the proven site. Asserts own
mid/slot kept on the incoming piece, candidate==mid adoption still
taken on the through piece, and `profile == nil` under MOD-3.
Verified to **fail pre-fix** (junctionEnd 2.0 vs 0.0, slot 1 vs 0,
profile ramp 0→2 present) by neutralising the gate, then restored.

## F.4 Verification tails (verbatim)

Demo targeted suites (`swift test --filter
"JunctionLayoutTests|LaneTransitionTests|RibbonMeshTests"`, gtimeout 900):

```
Test Suite 'JunctionLayoutTests' passed at 2026-12-12 10:53:48.308.
Test Suite 'LaneTransitionTests' started at 2026-12-12 10:53:48.308.
Test Suite 'LaneTransitionTests' passed at 2026-12-12 10:53:50.194.
Test Suite 'RibbonMeshTests' started at 2026-12-12 10:53:50.194.
Test Suite 'RibbonMeshTests' passed at 2026-12-12 10:53:50.278.
	 Executed 21 tests, with 0 failures (0 unexpected) in 0.083 (0.084) seconds
Test Suite 'Selected tests' passed at 2026-12-12 10:53:50.278.
	 Executed 47 tests, with 0 failures (0 unexpected) in 2.042 (2.045) seconds
```

(incl. `testForkThroughLaneKeepsOwnMiddleAtNode passed`, and
testL9×2 / testL10 / testL12×2 / testL15 / testL16 all passed.)

JTM TransitCore build (`swift build --target TransitCore` in
`ios/RailKit`): `Build complete! (2.25 sec)`, exit 0.

Site after fix (harness `testSiteDump`, W=3): p2
`off=s=0.0 m=0.0 e=0.0 js=0.0 je=0.0 … prof=false`,
`JunctionSlot(slot: 0, offset: 0.0 …)`; pair
`e1923<->e1926 raw=8.0 ren=8.0 amp=0.0 nodeStep=2.00 prof=0/0`.

## F.5 Files and residuals

Changed (byte-identical copies, `diff` clean):
`Sources/RailCore/JunctionLayout.swift` (demo;
`/Users/sager/GitHub/transit-style-test-app/Sources/RailCore/…`,
on disk `/Users/sager/GitHub/JTM/transit-style-test-app/Sources/RailCore/…`)
= `ios/RailKit/Sources/TransitCore/JunctionLayout.swift` (JTM);
margin const :60, blocked computation :137-152, gate :166-167
(line numbers identical in both copies).
`LanePaths.swift` unchanged in both copies (diff clean).
Demo `Tests/RailCoreTests/JunctionLayoutTests.swift` (+1 fixture,
:279-331 approx.; test func :287). Harness changes temp-only
(profile printing in `testSiteDump`). This report appended.

Residuals, honestly: **4 W3 >25° sites remain** (§F.2) — three
sharp-raw-bend feeder-adoption sites and one tile-edge sliver site.
None is the Phase F fork class; reaching zero would require either
abandoning L10 feeder adoption (explicitly preserved) or a
tile-edge-normal continuity change (separate deferred class) —
parent decisions, not taken here. Apple-parity statement: outside
the 6 touched W3 / 7 touched W10 pairs, every measured pair in
jp z15 is numerically unchanged; no pair's amp worsened by more than
0.2° under fix (b) (the one +0.16° is 34.41035's reverse pair,
0.56° → 0.72°, profile side swapped). If the Phase E pack rebuild
lands, re-run `kink-phaseF-jp15w3-b` / `w10-b` censuses on the new
pack before relying on these counts.

---

# Phase G — TW/HK/MO pinned-endpoint spike analogue (audit only, no fixes)

Date: 2026-12-12. Scope: §D.2 follow-up — does the JP B mechanism
(pinned endpoint + spliced Apple interior = spike chords, §A3) exist in
the TW/HK/MO builder (`transit-style-test-app/tools/build_region_packages.py`,
shipped packs `build/japan/{taiwan,hk,mo}.railpack`, MD5s unchanged from
§B.3: `ac712102…`, `37c2483d…`, `1f6f375b…`)? No repo code or pack was
modified; only this report was appended.

**Verdict: the JP pinned-endpoint spike class is absent in TW/HK/MO —
one latent site shape remains, and one HK alignment-divergence
candidate needs a physical check (not a JP spike).** Traced-endpoint
foot to the true pre-taper corridor never exceeds 8.66 m anywhere
(TW/MO: 0.00 m); `align_group` moved **zero** stations in all three
regions, so the `:1117-1118` bare reset — the only bare-chord-shaped
code left in this builder — is a no-op on current data (reset distance
0.00 m at all 22 partial-edge ends). No shipped-pack junction shows a
JP-B-like raw bend (max <175° through-pair raw bend: TW 44.0° z14,
HK 69.6° z14 tram curve, MO 17.4°; JP B was 100.7°). The one
builder-side candidate, HK LRT e62 (§G.2), has the opposite interior
structure to JP B (tapered JTM interior adjacent to the node, Apple
splice faded in only after an ~85 m taper), so it is not this class.

## G.1 Mechanism (exact code path)

Three structural differences from JP §A3.4 prevent the B mechanism
from firing as-is; a fourth is a currently-dormant latent shape.

1. **No non-station junction nodes exist in this builder.** Physical
   edges run only between station nodes (`st_nodes`, built §2
   :752-916). Interchange lines are kept as separate per-corridor
   child nodes unless they share the exact Apple node (≤8 m / same
   tid) or a parallel corridor (≤26 m, ≤31°, :852-870). The
   `align_group` call (:1070-1076) passes `set(st_nodes.keys())` as
   `stations`, so every node takes the station path: the junction-move
   loop skips stations (`network.py:464`), and F7c returns
   `station-keep` for any reverted station (`network.py:594-596`) —
   stations are never cloned, correctly.
2. **Stations are pre-snapped onto Apple track before trace/align.**
   `target_xy` is a matched Apple station node (:838-839), else the
   orthogonal projection onto a compatible Apple link within 42 m
   (:841-850), else the raw JTM point. The pinned endpoint therefore
   usually sits *on* an Apple segment before any taper/splice logic.
3. **Both Apple paths taper the endpoint transition.** Traced edges
   (`trace_apple_corridor` :273-434, called :1043) attach only within
   20 m (:325), walk exact Apple vertices, then taper ends with
   `PL._taper_edge_end_plane` (`pipeline.py:3843-3881`: window
   `min(0.55·len, max(50 m, 5·move))`, segments >25 m subdivided to
   ≤22 m, half-cosine). Partial edges go through `align_to_apple`
   (`network.py:286-410`) with `taper_start/end=True` for stations
   (`network.py:520`): taper `min(0.45·len, max(45 m, 5·min(d,60 m)))`
   (:308-311), fade over `ALIGN_M=60`/`ALIGN_FADE_M=60` (:342), and
   Apple's exact vertices are spliced only on locked runs
   (`w≥0.999`, :345, :353-385) — i.e. never adjacent to an unmoved
   off-track endpoint. JP B had neither taper (junction endpoint,
   `taper_start=False`) nor pre-snap.
4. **Latent shape (dormant today): the partial-edge bare reset.**
   After `align_group`, partial edges are conditioned
   (`CD.condition`, endpoints locked :1100-1104) and then
   `cond_xy[0] = station; cond_xy[-1] = station` (:1117-1118),
   explicitly *not* re-tapered, unlike fallback edges which use
   `_retaper_conditioned_fallback_edge` (:437-466, called :1123-1127).
   If `align_group` ever moves a station (foot in (10,15] m,
   non-clamped, isolated >100 m, guard-passing, `network.py:476-512`),
   that move sets `taper0≈0` in `align_to_apple` (moved endpoint is on
   Apple), splices from the endpoint, and the `:1117` reset then
   re-pins the station ≤15 m off the spliced interior — a bare JP-B
   chord. Today this fires **zero** times (§G.2), and the moved map
   that would reveal it is discarded (`aligned_xy, _ =` :1070).

## G.2 Builder-side census (instrumented replication, temp only)

Method: temp driver monkeypatching `trace_apple_corridor`,
`NW.align_group`, `PL._taper_edge_end_plane` (captures the true
pre-taper corridor polyline — foot = station distance to that path,
not to a union of nearby links) and `TL.build_level` (aborts at the
first call, capturing final conditioned `phys_edges` as `src_net`),
calling the real `convert_region` per region into temp dirs.
`NW_ALIGN_CENSUS` was armed (reverted-node census). Replication uses
current builder/`network.py` (post-F7c); §B already established the
station path is verbatim-unaffected by F7c, and §G.3 cross-checks the
replication against shipped packs (builder-vs-pack W10 bends:
p50 |Δ| 0.01°, p95 ≤0.28° over matched pairs).

| region | phys edges | traced | partial | fallback | traced ends foot_path>10 m | max | partial ends foot>10 m |
|---|---|---|---|---|---|---|---|
| TW | 547 | 476 | 8 | 63 | **0 / 952** | 0.00 m | 8 / 16 (clamped, 123–627 m) |
| HK | 300 | 284 | 3 | 13 | **0 / 568** | 8.66 m | 3 / 6 (see below) |
| MO | 14 | 13 | 0 | 1 | **0 / 26** | 0.00 m | — (no partial edges) |

- Traced taper fired on 0/476 TW and 0/13 MO edges (every station
  within 0.25 m of its corridor start — pre-snap made `qa = pa`);
  HK: 14/284 edges (12 once, 2 both ends), moves ≤8.66 m over ≥50 m
  tapers. HK foot_path>5 m ends (5): e244/e243 @22.27879,114.22639
  (8.66 m, tram), e275/e276 @22.27711,114.17018 (8.64/6.11 m, tram),
  e256 @22.29108,114.19671 (6.04 m, tram) — all <10 m, node bends
  ≤18.9°.
- Partial detail (all ends; `moved`/`reset` are align_group move and
  :1117 reset distances): TW e2 (Alishan), e184 (Neiwan), e241
  (South Link), e274 (Taitung), e324 (Western North), e344/e356
  (Western South), e384 (Yilan) — one end foot 0.0 m clamped at the
  Apple link endpoint, the other 123.1–627.0 m **clamped beyond the
  link end**; HK e18 (East Rail) 235.5 m clamped, e21 (East Rail)
  138.1 m non-clamped, e62 (LRT 505) 59.7 m non-clamped.
  **`moved = 0.00` and `reset = 0.00` at every partial end** — the
  station-candidate gates (non-clamped, 0<d≤15 m) are met by none of
  them (d=0 clamped, or d>15, or clamped-far). Align census: **zero
  bow-tie reverts** in all regions (no census records written), so
  F7b/F7c never fired in this builder.
- Final-geometry node bends at partial/far-foot nodes (15 m chord,
  builder capture): TW ≤10.5°; HK e17/e18 node 0.61° and e20/e21 node
  0.24° (pack-identical, §G.3). Partial-edge interior splice
  transitions are smooth: max interior vertex turn TW ≤5.3° (all 8
  edges), HK e18 ≤2.3°, e21 ≤19.9°, e62 ≤15.2° — the fade/taper
  works; no mid-edge splice-boundary kink.
- **The one candidate — HK e62 @22.39860,113.96665 (LRT 505):**
  e61 (traced, foot 0) ↔ e62 (partial, foot 59.7 m non-clamped to
  Apple link 22, foot due east of the station). Bend 37.4° at 15 m
  (pack: 37.64° W10 z15, 43.47° z14, 34.81° W3; rendered = raw).
  JP-B refuted at this site: e62 is 188 m long, its taper caps at
  85 m (0.45·len), points near the node stay on the JTM curve
  (first segment 11.7 m SE, interior turns ≤15.2°) — there is no
  spliced Apple neighbour for a bare chord to jump to; the bend is
  the station curve plus a 59.7 m JTM-vs-Apple alignment divergence
  over the span. Whether Apple link 22 or the JTM station alignment
  is physically correct needs an Apple Maps check at this LRT stop;
  it is sized **1 pair / 1 node**, not a spike-class instance.

## G.3 Pack-side census (harness, shipped packs)

`kinkharness testAudit` (canonical camera), REGIONS=tw,hk,mo,
ZOOMS=15,14, WPT=10 then WPT=3. Amp = rendered − raw bend.

| region | z | pairs | W10 amp>25° (max) | W3 amp>25° (max) |
|---|---|---|---|---|
| TW | 15 | 512 | 0 (0.0°) | 0 (<0.1°) |
| TW | 14 | 512 | 0 (0.0°) | 0 (<0.1°) |
| HK | 15 | 457 | 0 (5.7°) | **1 (79.5°)** |
| HK | 14 | 457 | 0 (4.1°) | 0 (2.9°) |
| MO | 15 | 11 | 0 (0.0°) | 0 (0.0°) |
| MO | 14 | 11 | 0 (0.0°) | 0 (0.0°) |

The single W3 site — HK LRT 615 @22.37508,113.96118, e80↔e81,
raw 27.1° → rendered 106.6°, offsets constant ±2.8 pt, step 0,
profile nil — is a tile-edge sliver piece (e80 piece = 2 points,
0.12 pt) displaced by the shared junction normal at a 3 pt chord
(W10 amp 5.7°, W25 amp 0.7° in site dump); builder feet are 0.0/0.0
(traced). This is the JP A-1 appendix sliver class, **not** the
builder pinned-endpoint class, and is left for the renderer phases.

Raw-bend supplement (same CSVs; the JP spike is a *raw-geometry*
feature, rendered = raw, so high raw bend at amp 0 is the correct
pack-side signature to exclude): through-pair raw bends in
(25°,175°) — W10 z15: TW 1/512 (29.8° Pingtung e219/e220
@22.43133,120.51530, builder traced foot 0/0), HK 8/457 (max 55.8°
tram e256/e257 @22.29108,114.19671, traced Apple curve), MO 0/11;
W10 z14: TW 3 (max 44.0°, same Pingtung node; Alishan small-radius
37.7°/33.0°), HK 8 (max 69.6° tram e198/e199 @22.28717,114.13502,
foot 0/0), MO 0. W3 counts are equal or smaller. **No raw bend in
90–175° exists at any through pair in any region/zoom/W** — the
100.7° JP-B signature is absent. Raw ≥175° pairs (TW 2, HK 41,
MO 0) are reversals/same-direction carrier pairings (Alishan
switchback e15/e16, TRTC-Orange branch node @25.06303,121.51289
whose through pairs bend 2.3°, HK tram two-direction nodes, East
Rail terminus e14/e21) — builder feet 0.0 at these nodes; the
harness enumerates all same-line carrier pairs, not only the
through pair.

## G.4 Verdicts and fix shape (not implemented)

- **TW: spike class absent.** Traced foot>10 m: 0/952 ends; partial
  far ends are clamped-beyond-link-end (no spliced adjacency), node
  bends ≤10.5°; pack amp>25°: 0 at W10/W3, z15/z14.
- **HK: spike class absent; one alignment candidate.** Traced
  foot>10 m: 0/568 (max 8.66 m, tapered); partial candidate sized
  1 node (e62, §G.2) with JP mechanism refuted at the site;
  pack amp>25° only the W3 LRT-615 sliver (renderer class).
- **MO: spike class absent.** 13/14 traced (foot 0), 0 partial,
  max through-pair bend 9.0° (builder) / 17.4° raw z14 (pack).
- **Fix shape if the latent site is to be closed (recommended,
  not done):** (i) `build_region_packages.py:1114-1118` — re-taper
  partial edges to stations via the existing
  `_retaper_conditioned_fallback_edge` (:437, already used for
  fallback at :1123), so a future station move is spread over
  ≥50 m instead of bare-reset; and/or (ii) `network.py`
  `align_group` — opt-out for this caller so stations are never
  moved (JP `level_source` keeps the default), since the level
  build forces endpoints to node coords anyway (`:1326-1327`), a
  moved endpoint cannot survive packaging — moving it in
  `align_group` only serves to zero the taper. Cheap guard either
  way: stop discarding the moved map at `:1070` (`aligned_xy, _ =`)
  and warn/count any `moved_dist>0` station in the BRP build.
  (iii) Report-only census gate worth keeping from this audit:
  traced attach foot>10 m (gate today 20 m at :325; max observed
  8.66 m) and partial non-clamped foot in (15,60] m (today: e62
  59.7 m only) → per-site physical review list.
- **Explicitly not recommended:** porting F7c cloning here. There
  are no non-station junctions to clone; stations must stay single
  nodes (`network.py:594-596` station-keep is correct), and cloning
  a station would break station identity and the `:1326-1327`
  endpoint forcing.

## G.5 Artefacts and caveats

Temp only (opencode temp dir): `kink-g-builder2.py` (+ v1 matcher),
`kink-g-analyze{,2,3,4}.py`, outputs `kink-g2-{tw,hk,mo}-builder.json`,
`kink-g-analyze3.txt`, `kink-g-w10.csv/log`, `kink-g-w3.csv/log`,
`kink-g-site-e62.log`, `kink-g-site-lrt615.log`. Caveats: (1)
replication runs current code vs Dec-10 shipped packs — mitigated by
the builder↔pack bend join (§G.2) and by pack-side census being
independent ground truth; (2) traced foot_path assigns 0 where no
taper fired, i.e. true foot ≤0.25 m by the `:426` construction;
(3) builder capture is pre-level geometry — level merge/simplification
effects are covered only by the pack-side harness (z15/z14).
No production code, pack, or converter files were modified; repo
files touched this round: this report only.

---

# Phase H — Remaining visible bend sites (screenshots 120–127 adjudication)

Date: 2026-12-12. Reference standard (user directive, operationalised):
"有错误的时候根据apple数据的走向进行修复" — the reference at every site is the
raw Apple z15 polyline headings (tile JSON converted to lat/lon, per-link,
stitched across seams). Where pack/rendered headings deviate from raw Apple →
fix toward the Apple trend. Where pack already follows raw Apple — including
sharp raw bends and raw jogs — leave it and document with the heading table.
No smoothing, no N02/pre-alignment reference, no compromise angles.

Pack identity: start `a7883577428a5fd765f1fa93bf7be695` (Phase E) → end
`b521955a83b7050ede9a61e1c26c5de6` (Phase H, Toyohashi joint only; census diff
vs Phase E: exactly 1 of 80 reverted sites changed outcome/point, §H.2).
Trippack MD5 unchanged `6011213f1fc580e8f963039a71e282e1` (byte-identical
rebuild). TW/HK/MO railpacks untouched (`ac712102…`, `37c2483d…`,
`1f6f375b…`). Renderer: `JunctionLayout.swift` sliver rule (§H.5), both copies
byte-identical MD5 `58868121b5577f56f7ecd764c3cedd17`;
`RibbonCenterlines.swift` unchanged (end normals originate in JunctionLayout).

## H.1 Toyama (36.70031,137.21227) — FAITHFUL, closed

Raw common point P = Apple node 13585361538380455510 (36.70046,137.21242),
endpoint of all three raw links; pack node#8976 sits exactly at P. Pack vs raw
outward headings from P (arc-point headings):

| arm | first seg raw → pack | arc10 Δ | arc30 Δ | arc100 Δ | arc300 Δ |
|---|---|---|---|---|---|
| SW | 241.8°/5.0 m → 230.1°/15.9 m | −5.4° | −0.1° | 0.0° | −1.6° (sole-edge clamp) |
| N | 1.1°/38.2 m → 1.1°/32.2 m | 0.0° | 0.0° | 0.0° | 0.0° |
| E | 75.7°/8.6 m → 82.9°/13.4 m | +4.4° | +0.2° | 0.0° | 0.0° |

Max raw-vertex deviation from the pack polyline within 120 m of P: SW 1.02 m,
N 0.00 m, E 1.08 m. Bends vs raw: SW×N arc30 raw 39.1° pack 39.0°, arc100
15.6° = 15.6°; SW×E arc30 58.5° vs 58.9°. The Phase E first-segment residual
(ampSeg 38.4° vs 04c) is the pack chord through Apple's own micro-segments
(5–9 m segs at 49.1°/61.8° SW-side, 75.7°/96.3°/112.6° E-side) merged by
level simplification/clean-collapse — pack points lie on raw segments
(≤1.08 m), the _peel at e11087 dropped the assembled vertex toward P onto
the raw segment, no wrong vertex dropped. At 10 m chord the pack SW×N bend
(49.0°) is actually *less* sharp than raw (54.4°). Harness (current pack):
rendered = raw, amp 0.0° at W3 (pairs 48.8°/32.9°). Screenshot 123's sharp
fork is Apple's fork angle at P. **Faithful — no change.**

## H.2 Toyohashi tram (34.76413,137.42208) 豊鉄市内線 — BUILDER-FIX (F7d 1-hop joint)

Raw geometry (Phase E missed this): three Apple links end at the shared
junction node 8091189461936174138 (34.76411,137.42202) — east link
1168348604115313201→8091… (seg 285.3°/29.6 m), south link 7127506514534873760→
8091… (curving 359.6°→310.6°), west link 8091…→3714027932441394808
(285.4°/16.5 m). The E–W through track is straight in raw Apple (bend 0.1°).
Pinned pack node#9165 sat 6.16 m east at (34.76413,137.42208); pack vs raw
arc headings before fix: E arc10 Δ+10.5°, W arc10 Δ−16.0°, ExW bend arc10
raw 0.1° pack 26.3°, arc30 12.7°, arc100 3.8° (Phase E ampSeg 26.4°).

Why Phase E missed it: each edge's *aligned* link stops at an intermediate
Apple node one short hop before 8091… — e11296/link2511 ends at 1168…
(24.5 m from node, foot clamped), e16850/link2507 ends at 7127… (31.0 m);
only e11297's link2509 ends at 8091… among aligned links, so the
common-endpoint candidate failed both "≥2 distinct aligned links at P" and
"on every aligned edge" (feet to 2511/2507 at 8091… are 29.6/32 m clamped).
Clone/slide re-examined and rejected with evidence: per-group clone/slide
ends would land on those intermediate Apple link ends (1168…/7127…/3714…,
16–30 m apart *along* the tracks) — severing a junction Apple explicitly
joins at 8091…; slide reps are clamped section ends, which the slide rule
correctly refuses. Joint to the true common point is the faithful remedy.

Fix (`network.py`, F7d `common-endpoint-1hop`): candidate P = endpoint of
≥2 links in the full Apple link set within JOINT_MAX_M, covered per aligned
edge directly (foot ≤2.5 m) or via exactly one continuation link
(≤ JOINT_HOP_MAX_M = 35 m, :165) from a matched link's endpoint; hop links
are aligned onto the edge in trial/commit (`extra_links`, :523/:563,
candidate gen :862–902, endpoint index :737); bend gate applies (unlike
plain common-endpoint). Offline trial on Phase E dumped assembled geometry
before coding: pinned ExW bend 26.6° → trial 0.2°; departs E 105.1° /
W 285.1° / S 130.6° vs raw 105.3° / 285.4° / 130.6°; no new crossing;
south tail splices hop link2508's exact vertices (ends 310.6°/7.1 m = raw).
Naive joint without hop alignment crosses e11296×e16850 (south taper tail
east of the east arm) — hop alignment is load-bearing, back-peel not needed.

Result: census vs Phase E — exactly one site changed nationwide
(nid 7067963771194682142: no-candidate-group → joint-moved/
common-endpoint-1hop, dist 6.15 m, hops {11296:[2512], 16850:[2508]});
all other 79 outcomes/points identical. Pack after: node#9165 exactly at
8091… (0.00 m); first segs E 285.3° (raw 285.3°), W 285.3° (285.4°),
S outward 130.6° (130.6°); ExW bend arc10/30/100 = 0.0°/0.1°/0.0° (raw
0.1°/0.1°/0.0°); harness rendered = raw amp 0.0° (W3 pairs 0.0°/25.5°/
154.5°). South arm arc30 Δ−12.4° (arc-pt sep 6.2 m) is the 井原 station
connector seg0 (station node#9163 sits 9 m east of raw 7127… point) —
station-taper class, junction end now exact. Levels: z15 vertices
416526→416525, z13 −2, z14 −3 (all other levels identical). Tests:
`test_p_joint_move_to_common_endpoint_via_hop_links`,
`test_q_hop_link_too_long_stays_pinned` added.

## H.3 Tateyama (36.69710,137.23053) — fork at P FAITHFUL; SE2 station taper residual-tradeoff

Pack node#9019 = raw common point 3021430783906576543 exact. Headings:
W arm Δ0.0° at every arc (raw-vertex deviation 0.00 m); SE1 (e13786)
first-seg Δ−0.1°, arc30 Δ+0.7°, deviation ≤1.93 m; SE2 (e11134) first-seg
Δ+4.5° (129.1° vs 124.6°), arc30 Δ−0.7°, arc100 Δ−1.2° — but max raw-vertex
deviation from pack polyline 12.86 m and pack-from-raw 13.90 m inside the
station taper zone. Bends at P vs raw: W×SE2 arc30 raw 2.6° pack 3.2°;
W×SE1 arc30 11.9° vs 12.6°. Harness rendered = raw amp 0.0° at W3.

The screenshot-127 S-bend is not at P: it is e11134's taper to 稲荷町
station node 2467322667528498538 (stations.json lonlat
[137.2312074, 36.6969952]), which sits 14.7 m from the Apple track-end
node 5555470762210347185 (36.69687,137.23118). Station-end taper
(`align_to_apple`, taper over 0.45·61 m) bends the track to the station
point: pack headings 129.1°→114.0°→80.1°→61.2° into the station, then
103.5° out (e11135), vs raw 124.6°→117.8°→109.3°→108.7°. Station align
cannot move it (foot to link2430 clamped at its end; sibling 稲荷町 child
node#9018 ~15 m away trips the near-station guard) — station placement is
its own model with a nationwide census requirement, not a peel/joint fix.
**Verdict: P fork faithful (closed); SE2 taper deviation =
residual-tradeoff (station endpoint authoritative in the current source
model; remedy deferred to a station-placement audit).**

## H.4 Phase F residuals re-measured on the current pack

JP z15 canonical, current pack, pre-H5-renderer-fix: W3 amp>25 = 3,
W10 amp>25 = 0 (maxAmp 8.0°). Per site (pack-vs-raw + rendered-vs-raw):

- **(35.70607,139.67321) — CLOSED by Phase E pack geometry.** Phase F
  (pre-E pack): raw 127.8° ren 176.2° amp 48.4°. Current pack: W3 raw
  52.37° ren 56.17° amp +3.8°; W10 amp −0.19°. Pack node#7000 lies on the
  東西線 raw segment; e8405 seg1+ is raw-exact (88.2°), seg0 is the
  21.4 m shared-node chord (123.5°). Rendered follows pack; no renderer
  amplification remains. **Faithful — closed.**
- **(35.34560,139.14065) — residual-tradeoff.** W3 raw 119.2° ren 149.3°
  amp 30.0°; W10 amp 6.85°. Pack node#3938 on the ロマンスカー raw
  segment; 御殿場線 pack points from seg1 are raw-exact (e4604 seg1
  121.0° vs raw outward 121.1°), seg0 chords (237.5°/176.6°) connect the
  shared node ~20 m off the 御殿場線 raw line. Rendered amp is the
  Phase F bisector-displacement rotation at a raw 119° bend with MOD-3
  ramps already at need(Δ) length; candidate (a) did not move it
  (Phase F §F.3). Fixing requires abandoning L10 feeder adoption —
  explicitly preserved. **Residual-tradeoff, named.**
- **(35.72107,139.34421) — residual-tradeoff.** W3 raw 121.2° ren 146.9°
  amp 25.7° (0.7° over threshold, W3 only; W10 clean). Pack e9418 seg0
  is a 56.5 m chord (269.1°) from source node#5639, 42 m east of the
  Apple 拝島 junction node 184956194021396018 (35.72117,139.34375), then
  raw-parallel. Same feeder-adoption tradeoff as above.
  **Residual-tradeoff, named.**

## H.5 Sliver class — RENDERER-FIX (gated sibling tangent) + street residuals

Mechanism (JP 34.48728 fork-div sliver p0:e1724 and HK LRT 615 p1:e80,
both lenTu 0.0001726 ≈ √2 grid steps): the sliver's tile-edge end normal
is computed from its own 1-step segment tangent (quantisation noise), so
the two tiles displace the shared seam point differently — a step segment
(~5 pt at HK slot2) inside the sliver's drawn ribbon, plus junction-vs-
tile-edge normal swing across the 0.12 pt piece. Canonical pre-fix amps:
JP W3 35.0° (raw 27.6 ren 62.6), HK W3 79.5° (raw 27.1 ren 106.6);
W10 amps 5.8°/5.7° (clean).

Ungated sibling-tangent experiment (harness site dumps, reverted):
JP 35.0°→15.9° (both lanes improve), HK slot2 (+2.8 pt) 79.5°→7.2° but
slot0 (−2.8 pt) −8.8°→+89.2° — at HK's shallow seam crossing
(sibling |dot| = 0.31, tile-edge scale 3.23) the along-seam displacement
dominates the sliver segment for the outer lane. Ungated rule rejected.

Adopted rule (`JunctionLayout.swift` both copies, consts :69/:75,
ordinal map :99, tileEdge branch :121–135): for a piece with
length ≤ 0.0005 tu (≈4 grid steps at 8191), if the sibling piece across
the seam is non-sliver, ends in .tileEdge, and its crossing is
well-conditioned (|dot(perp(sibling tangent), seam axis)| ≥ 0.5), use
the sibling tangent for tileEdgeNormal — both tiles then displace the
seam point identically (no step). Shallow crossings keep their own
tangent (HK unchanged by construction).

Evidence (harness, current packs):
- JP z15 canonical W3: amp>25 3→**2** (sliver pair 35.0°→15.9°, reverse
  lane −12.0°→−4.7°); W10 amp>25 = 0, maxAmp 8.0° (unchanged). Pair diff
  pre/post: W3 5 pairs changed, all |amp| improve (worst |Δamp| +0.1 on a
  0.2°→−0.3° pair); W10 4 pairs, all improve. HK: 0 pairs changed at
  W3/W10 (gate blocks d=0.31) — LRT 615 slot2 amp 79.5° remains.
- Street zoom (SELZ 18.5, z15 tiles, W3): amp>25 5→**4**. Fixed:
  36.29742,139.79503 amp 159.1°→−2.9°. Improved but still >25:
  JP sliver 34.48728 amp 80.4°→52.5° at street (15.9° canonical).
  Worsened within the residual set: 39.70655,141.13037 e20↔e28
  45.2°→97.0° at street (canonical −22.0°→−1.2° improved; >25° at street
  either way). Unchanged residuals: 34.96874,138.38378 amp 160.5°
  (piece lenTu 0.00078 — above the sliver-length gate; mechanism is a
  3.5 pt MOD-3 profile step across a ~1 pt piece at street styles, not
  tile-edge tangent), 35.18368,136.87290 amp 43.0° (unchanged pre/post).

New demo regression `testTileEdgeSliverUsesSiblingTangent` (quantum-grid
fixture; red pre-fix −1.310 vs sibling −1.279, green post-fix).
`RibbonCenterlines.swift` needed no change (endNormals originate in
JunctionLayout; both copies' pre-existing divergences untouched).

## H.6 Marunouchi jogs north of Tokyo B — FAITHFUL, verified verbatim

Raw stitched chain (tiles 12904+12903, link 9006870541566410192→
16267827347162184241) vs current pack e8319 (rebuilt pack, unchanged
values): NE jog (35.67761,139.76507)→(35.67861,139.76543) brg 16.4°
len 115.5 m — pack seg5 identical endpoints/bearing/length. NW jog
(35.67969,139.76558)→(35.68076,139.76488) brg 332.0° len 133.3 m —
pack seg15 identical. (Doc §A3 idx8→9/idx18→19 numbering differs by
stitch start; same physical segments.) **Faithful — no change.**
User may perceive these raw jogs as bends; they are Apple's trend.

## H.7 Files, MD5s, test tails (verbatim)

Changed files: `converter/network.py` (JOINT_HOP_MAX_M :165, _align_one
extra_links :523/:563, F7d comment :626, endpoint index :737, 1hop
candidate gen :862–902, trial/commit :925, bend-gate comment :928);
`converter/test_align_station.py` (+test_p/test_q, 15→17 tests);
`Sources/RailCore/JunctionLayout.swift` =
`ios/RailKit/Sources/TransitCore/JunctionLayout.swift` (byte-identical);
demo `Tests/RailCoreTests/JunctionLayoutTests.swift` (+1 test);
this report (§H appended). Packs: JP rebuilt via census-on package +
`scripts/build.sh japan`.

| artifact | Phase E MD5 | Phase H MD5 |
|---|---|---|
| `japan.railpack` | `a7883577428a5fd765f1fa93bf7be695` | `b521955a83b7050ede9a61e1c26c5de6` |
| `japan.trippack` | `6011213f1fc580e8f963039a71e282e1` | `6011213f1fc580e8f963039a71e282e1` (identical) |
| `taiwan/hk/mo.railpack` | `ac712102… / 37c2483d… / 1f6f375b…` | unchanged |

Converter tests:
```
Ran 17 tests in 0.010s

OK
```
Demo targeted (`swift test --filter "JunctionLayoutTests|LaneTransitionTests|RibbonMeshTests"`, post-refinement):
```
	 Executed 48 tests, with 0 failures (0 unexpected) in 1.672 (1.674) seconds
```
(incl. testL9×2 / testL10 / testL12×2 / testL13 / testL15 / testL16 /
testForkThroughLaneKeepsOwnMiddleAtNode / testTileEdgeSliverUsesSiblingTangent,
all passed.)

Harness censuses (kinkharness, current pack unless noted):
```
AUDIT jp z15 tiles=30318 nodesSeen=32360 lanePairs=11323 skippedPairs=38 amp>25=3 (prof 3) step>2&>10=0 maxAmp=35.0   (W3, pre-sliver-fix)
AUDIT jp z15 tiles=30318 nodesSeen=32360 lanePairs=11301 skippedPairs=264 amp>25=0 (prof 0) step>2&>10=0 maxAmp=8.0   (W10, pre/post)
AUDIT jp z15 ... amp>25=2 (prof 2) step>2&>10=0 maxAmp=30.0 hist[<=0:10643 0-5:659 5-10:9 10-15:5 15-20:4 20-25:1 25-35:2 ...]   (W3 post-fix)
AUDIT hk z15 tiles=190 nodesSeen=670 lanePairs=457 skippedPairs=0 amp>25=1 (prof 0) ... maxAmp=79.5   (W3, pre/post identical)
AUDIT hk z15 ... amp>25=0 ... maxAmp=5.7   (W10)
AUDIT jp z15 SELZ18.5 W3: amp>25=5 maxAmp=160.5 (pre-fix) → amp>25=4 maxAmp=160.5 (post-fix)
```

Residuals carried forward (exact): JP canonical W3 >25°: 35.34560
(30.0°) and 35.72107 (25.7°) — feeder-adoption tradeoffs (§H.4);
HK canonical W3: LRT 615 slot2 79.5° (shallow-crossing sliver, §H.5);
JP street (SELZ18.5) W3: 34.96874 (160.5°), 39.70655 e20↔e28 (97.0°),
34.48728 (52.5°), 35.18368 (43.0°); Tateyama SE2 station taper (§H.3).
Artefacts (temp): `phaseH-packraw{,2}.txt`, `phaseH2-arcs{,2}.txt`,
`phaseHsim{,2,3}-toyohashi.py`, `phaseH-census.jsonl`,
`phaseH-rebuild.log`, `phaseH-buildjapan.log`, `phaseH-jp15w{3,10}{,-fix}.csv/log`,
`phaseH-hk15w{3,10}{,-fix}.csv/log`, `phaseH-jp15sel185w3-{pre,fix}.csv/log`,
`phaseH-site-{toyohashi,toyama,tateyama,jpsliver,hksliver,street1,street2}.log`,
`phaseH-demo-tests2.log`, `phaseH-sliver-test-red2.log`.

---

# Phase I-1 — Renderer residual classes round 2 (HK sliver, JP street, feeders)

Date: 2026-12-12. Scope per parent dispatch + mid-round user directive
change: per-attribute scoped rules are wanted/allowed; universality is
not required. Evidence below is therefore scoped: every site a rule
touches is listed (full census CSV diffs), with before/after amps at
canonical and street zooms. Standard unchanged otherwise: fix only
deviations from the raw Apple trend (headings); faithful Apple bends
stay. Packs re-measured at start and end, unchanged throughout:
JP `b521955a83b7050ede9a61e1c26c5de6`, HK `37c2483d7a6305c45307d5b7f27f34ac`
(no pack/converter changes). Renderer: `JunctionLayout.swift` only,
both copies byte-identical MD5 `3d8bda1f58325b4df1afea211c730c2c`
(from Phase H `58868121…`); `RibbonCenterlines.swift`, `LanePaths.swift`,
`RibbonMesh.swift` unchanged. Harness: temp `kinkharness` (JTM
TransitCore), plus temp `PhaseI1AppleTests.swift` for Apple-model
quantification. Logs/CSVs (temp): `phaseI1-{jp,hk}15w{3,10}-{before,after3,afterC2}.{log,csv}`,
`phaseI1-jp15sel185w3-{before,after3,afterC2}.{log,csv}`,
`phaseI1-site-{hk,street1..4,feeder1,feeder2,bad1,bad2}-*.log`,
`phaseI1-apple-{feeder1,feeder2,street4}.log`,
`phaseI1-demo-tests{,-final}.log`, `phaseI1-demo-tests-red2.log`,
`phaseI1-jtm-build.log`.

Baseline re-measured (current packs, Phase H code):

```
AUDIT jp z15 W3:        amp>25=2 (prof 2) maxAmp=30.0   (35.34560 +30.0, 35.72107 +25.7)
AUDIT jp z15 W10:       amp>25=0 maxAmp=8.0
AUDIT hk z15 W3:        amp>25=1 maxAmp=79.5             (LRT 615 slot2)
AUDIT hk z15 W10:       amp>25=0 maxAmp=5.7
AUDIT jp z15 SELZ18.5 W3: amp>25=4 maxAmp=160.5          (34.96874 160.5, 39.70655 97.0,
                                                         34.48728 52.5, 35.18368 43.0)
```

Final (after both fixes below):

```
AUDIT jp z15 W3:        amp>25=0 maxAmp=21.8
AUDIT jp z15 W10:       amp>25=0 maxAmp=8.0
AUDIT hk z15 W3:        amp>25=0 maxAmp=1.8
AUDIT hk z15 W10:       amp>25=0 maxAmp=4.0
AUDIT jp z15 SELZ18.5 W3: amp>25=1 maxAmp=43.0          (35.18368 only — faithful, §I-1B.4)
```

Coordinate corrections vs the dispatch text (census-verified):
street1 is (34.96874,**138.38378**) (§H.5; 136.61843 is the Phase F
fork site, amp 0 since Phase F), street4 is (35.18368,**136.87290**)
(not 139.55).

## I-1A HK LRT 615 sliver — FIXED (junction-normal seam, shallow/tail-stub scope)

Site (22.37508,113.96118), e80↔e81, raw 27.1°, slots ±2.8/0, profile
nil, offsets constant. Diagnosis of why Phase H changed 0 HK pairs —
**the `|dot| ≥ 0.5` gate, and only it**:

- Sliver piece p1:e80 `lenTu = 0.00017263349` (passes ≤0.0005);
  own tile-edge vector `(0, 1.4142)` (own `d = 0.707`, scale 1.41).
- Sibling across the seam in this slice is p0, a **tail-only stub**
  (2 stored points near the far node (343.4,160.4)/(339.8,171.5) pt;
  no seam point). Its end tangent (far-end segment) gives
  `|dot(perp(ts), eAxis)| = 0.31 < 0.5` → gate blocks. Note the stub
  tangent is unrelated to the seam-crossing segment, which is why the
  rejected Phase H ungated experiment (sibling vector `(0,-3.2318)`,
  scale 3.23) traded slot2 79.5°→7.2° for slot0 −8.8°→+89.2°:
  along-seam displacement ±9.0 pt dominates the 0.12 pt sliver for
  the −2.8 lane. (That experiment was a different lane, not this
  pair's fix.)
- Junction normal (both slots) `(-0.7543, 0.6565)`; junction-drawn
  points (∓2.11,±1.84) pt already lie east of the seam (x≈0.09 pt),
  so any seam-line point folds the segment back — the fold is the
  mechanism for both lanes (slot2 worst by sign).

Fix (`JunctionLayout.swift` both copies; consts :81/:93/:96, capture
:139/:300, call-order :301–309, branch :149–202): a junction-adjacent
sliver piece (lenTu ≤0.0005, or rendered ≤3.0 pt) whose other end has
a `.junction` normal uses that vector at its tile-edge end
(`.tileEdge(jv)`), **gated** to: sibling in this slice is a tail-only
stub (tile-edge-end stored point >0.05 tu from the edge, :152–176)
**and** (sibling `|dot| < 0.5` or rendered length >0.4 pt). Canonical
well-conditioned sibling cases and complete-sibling seams keep
Phase H/own exactly (see B.2 for why the tail-stub condition is
load-bearing — v1/v2 without it broke two complete-sibling sites:
38.27742 canonical 1.8°→178.2°, 36.29742 street −2.9°→163.7°;
both restored under the final gate). Scope attribute: geometry
(junction-adjacent sliver + tail stub), any region/line type; in the
censuses it fires only at the sites listed in §I-1D.

After (canonical): slot2 (615) amp **79.51 → −1.53**, slot0 (610)
**−8.80 → +1.56**, slot1 0.0; W10 slot2 5.71→−1.58, slot0 −3.17→+1.60.
HK census touches exactly these 2 pairs (W3 and W10).

## I-1B JP street-zoom residuals (SELZ 18.5, W3)

### B.1 (34.96874,138.38378) e7873#r2#2↔e7837#div2 — FIXED (same seam rule)

p2 lenTu 0.00078163 (> Phase H TU gate; 2.26 pt at street, 0.57 pt
canonical), own tile-edge `(0,-1.2806)`, sibling stub dot 0.707,
slot offset +3.5 pt street. Mechanism: seam displacement
`(0,+4.48) pt` along the seam vs raw segment 2.27 pt NE — the drawn
junction→seam segment reverses (canonical: displacement 3.6 pt vs
0.57 pt segment, masked by stub interpolation, amp only 4.31°).
This corrects §H.5's attribution ("profile step, not tile-edge"):
the partner p4 profile (step 3.5 pt) is untouched by the fix
(prof 0/1 before and after) yet amp falls **160.50 → −0.45** at
street (canonical 4.31 → −1.02; reverse lane −0.12 → +0.11).
Gate path: tail-only sibling + rendered 2.26 pt > 0.4 pt.

### B.2 (39.70655,141.13037) e20↔e28 — FIXED (zoom gate refinement)

p0 lenTu 0.00027296 (0.79 pt street, 0.20 pt canonical), sibling
stub tangent scale 1.4346 (dot 0.697, passes Phase H gate at both
zooms — the TU gate is zoom-blind). Phase H interplay confirmed:
canonical −22.0°→−1.2° (improved), street 45.2°→97.0° (worsened:
offset ±3.5 pt street vs ±2.0 canonical, seam displacement 5.0 pt,
stub far-point distance ×4 in pt so the interpolation rescue that
saved canonical shrinks ÷4). Final gate keeps Phase H at canonical
(rendered 0.20 pt ≤0.4, dot ≥0.5: canonical amp stays **−1.2°**
byte-identical) and takes the junction normal at street
(0.79 pt > 0.4, tail-only sibling): **97.0 → +1.33**; other lane
e20↔e23 −1.38 → −0.04.

### B.3 (34.48728,136.83472) e1724#div↔e1724 — FIXED at street, Phase H kept at canonical

p0 lenTu 0.00017263 (0.50 pt street, 0.125 pt canonical), sibling
dot 0.917 (vector `(0,1.0911)`). Canonical Phase H sibling retained
by the final gate (15.9°, as Phase H accepted it); at street the
rendered-length branch fires: **52.53 → −0.36**, reverse lane
−5.40 → +0.16. (The rejected v1 always-junction variant gave
canonical −0.8° but broke the complete-sibling sites in B.2/I-1A;
canonical 15.9° < 25° is carried, §I-1E.)

### B.4 (35.18368,136.87290) e7504#2↔e15964#2 — FAITHFUL, closed (no change)

Not a sliver (p5 lenTu 0.1268) and turn 41.5° < 115°, so neither
rule fires (amp unchanged 43.0° before/after — verified). Mechanism:
p5's first interior vertex is 3.04 pt from the node at street
(raw (1.78,2.47) pt), slot offset 6.75 pt; junction normal
(−0.967,0.255) vs interior miter normal at that vertex
(−0.80,0.60) (digitised) — displacement difference comparable to
the raw segment, so the drawn segment runs east vs raw southeast.
Apple-model quantification (temp harness, §I-1C method):
MOD-3 W3 43.0 / **Apple (unit junction, Apple breakpoints) 42.4** /
AppleMiter 0.0; W10 5.2 / 4.7 / 0.7; W25 0.8 / 2.1 / 0.3. Ours ≈
Apple unit model ⇒ faithful Apple bend at a 3 pt chord (W10/W25
clean). The miter variant's 0.0 is tiny-chord sensitivity
(node point shifts 0.44 pt on a 0.65 pt drawn segment), not a
basis for general miter scaling (RD bevels >89° with unit
normals; see C). **Closed faithful; residual carried as Apple.**

## I-1C Feeder residuals — Apple-model quantification + scoped revert FIX

Apple model (RD G §1 / GEOM-006/014/015): layout offsets with
`smoothJoins=nil` (Apple start/mid/end + breakpoints, inserted only
if |start−mid|>0.2 etc.), `RibbonMesh` interior miter
`m̂/√(1−(m̂·d1)²)` (bevel >89°), junction end normal = unit bisector
(as ours; GEOM-010 storage unresolved in RD). Variant AppleMiter =
same with junction normals replaced by the miter-scaled pair
bisector across the junction. Temp harness `PhaseI1AppleTests`
(`phaseI1-apple-{feeder1,feeder2,street4}.log`):

| site / pair | raw | MOD-3 W3/W10 | Apple unit W3/W10 | AppleMiter W3/W10 |
|---|---|---|---|---|
| 35.34560 e4589↔e4604 | 119.2° | **+30.0 / +6.8** | **+0.8 / +0.8** | −7.8 / −7.8 |
| 35.72107 e9418↔e9417 | 121.2° | **+25.7 / −0.1** | **−3.4 / −3.4** | −3.3 / −3.3 |
| 35.72107 e6708↔e9417 (straight pair) | 1.4° | +1.4 / +3.3 | +6.2 / +6.2 | +8.5 / +8.5 |
| 35.18368 street4 (B.4) | 41.5° | +43.0 / +5.2 | +42.4 / +4.7 | 0.0 / +0.7 |

Verdict: ours **exceeds** the Apple model at both feeders, but the
driver is not the endNormal. Feeder1 pair normals are the correct
shared unit bisector (p6 (−0.453,0.891) / p7 (0.453,−0.891),
identical displaced node point (−0.91,1.78) pt; Apple unit amp
+0.8° uses the same vectors). The deviation is MOD-3's dense
profile sampling on p7's first straight segment (ramp 0.0394 tu =
28.5 pt, samples every 3.57 pt with perp(segment) normals, offset
still ≈1.9 pt) vs Apple's sparse breakpoint centreline
(bp p1 = 0.0251 tu = 18.2 pt; next sample is the first raw vertex
at 16.3 pt with offset ramped to 0.21 pt; straight interpolation
between displaced points). Feeder2: same profile mechanism on
both pieces; the p3 `.perpendicular` asymmetry (partner() keys on
slot rep 3131, carried only by p3; member 1421 is carried by p2)
is *not* the W3 driver — the Apple-unit model with that same
perpendicular still gives −3.4°. It is a merged-slot tradeoff:
p3's single node point meets the straight partner (p0, lane 1315)
exactly and the sharp partner (p2, lane 1421) ~2 pt away (MOD-3
offsets) — one rep segment cannot meet both; Apple per-line
segments could, our merged-slot drawing cannot without breaking
the straight pair. Source-node offset at feeder2 (pack node 42 m
east of the Apple junction, §H.4) is pack geometry, unchanged here.

Fix (scoped, JunctionLayout.swift :104–105 consts, :318–356):
profiled segments at a junction whose through-turn to another
piece carrying a slot member is **115–165°** revert to their
pre-MOD-3 Apple offsets (profile nil). Scope attribute: hairpin
feeder junction geometry (JP z15 evidenced turns 119.2°/121.2°;
next profiled sharp through-pair 103° keeps MOD-3; >165°
same-direction carrier pairings excluded). L9/L10/L12/L15/L16
fixtures (no MOD-3 or ≤90° turns) untouched — tests below.
Miter-scaling junction normals rejected (above table: no better
than unit at feeders; contradicts RD bevel rule >89°).

After (canonical): feeder1 W3 **30.05 → +0.83**, W10 6.85 → +0.83;
feeder2 W3 **25.69 → −3.44**, W10 −0.15 → −3.44; straight pair
1.38 → 6.24 (W3/W10, the Apple-model value — small tradeoff of
the shared p3 segment, listed in §I-1D). Street: feeder1
16.24 → +0.40, feeder2 14.05 → −1.45.

## I-1D Scoped touched census (complete CSV diffs vs baseline)

All pairs with |Δamp| > 0.05° (full lists in temp CSVs
`phaseI1-*-before.csv` vs `phaseI1-*-afterC2.csv`):

- **JP canonical W3 (19 pairs):** feeders −29.2/−29.1 (above);
  sliver-site canonical pairs 34.96874 −5.3 (4.31→−1.02), −1.1;
  36.483115 −1.2; sharp-revert collateral (all |amp| ≤ 6.24 after):
  35.72107 straight +4.9, 33.157439 −3.7, 35.750780 +3.4/−1.6/−1.8,
  35.777330 ±3.1, 35.615067 +1.4, 36.946065 ±1.4,
  33.157320 +0.4/−0.4/+0.4, 35.618086 +0.1.
- **JP canonical W10 (19 pairs):** same sites; worst collateral
  +3.0 (35.72107 straight 3.26→6.24); feeder1 −6.0, feeder2 −3.3.
  Census still amp>25=0, maxAmp 8.0.
- **JP street W3 (22 pairs):** targets −160.9/−95.6/−52.9;
  feeders −15.8/−15.5; reverse lanes +5.6 (34.48728 other lane
  −5.40→+0.16, |amp| improves), +1.3, +0.2; collateral ≤1.8.
  Street4 unchanged (0.0 Δ — not in list).
- **HK W3/W10 (2 pairs each):** LRT 615 only (I-1A numbers).

No pair anywhere exceeds amp 25° after except street4 (43.0°,
unchanged, faithful per B.4). Worst post-fix |amp| among
collateral (non-target) touched pairs: 6.24° (canonical W3/W10,
feeder2 straight pair — the Apple-model value for that segment).

## I-1E Files, tests, residuals

Changed: `JunctionLayout.swift` = demo copy (byte-identical,
MD5 `3d8bda1f58325b4df1afea211c730c2c`): sliver consts :81/:93/:96,
junction-normal capture :139/:300, tile-edge branch :149–202,
call order :301–309, sharp consts :104–105, revert block :318–356.
Demo `Tests/RailCoreTests/JunctionLayoutTests.swift` (+2 tests:
`testJunctionAdjacentSliverUsesJunctionNormalAtSeam` — hand-built
slice with tail stub, shallow + street sub-cases and a canonical
Phase-H-retained sub-case; `testSharpFeederJunctionRevertsToAppleRamp`
— 120° sharp vs 60° control). Red-verified by neutralising both
gates (sliver: own `(0,1.4143)` vs junction `(0.2140,0.9768)`;
sharp: profile present), then restored byte-identical.
`RibbonCenterlines.swift` unchanged (end normals originate in
JunctionLayout; the sharp revert is offset-level in
`JunctionLayout.compute`, consumed identically by mesh and
centerlines). Temp harness test `PhaseI1AppleTests.swift` (temp only).

Demo targeted (`swift test --filter "JunctionLayoutTests|LaneTransitionTests|RibbonMeshTests"`, post-restore final run):

```
	 Executed 50 tests, with 0 failures (0 unexpected) in 1.686 (1.688) seconds
```

(incl. testL9×2 / testL10 / testL12×2 / testL15 / testL16 /
testForkThroughLaneKeepsOwnMiddleAtNode /
testTileEdgeSliverUsesSiblingTangent / both new Phase I-1 tests,
all passed, unmodified except additions.)
JTM TransitCore build: `Build complete! (1.56 sec)`, exit 0.

Residuals carried forward (exact):
- JP street W3 35.18368,136.87290 amp **43.0°** — faithful Apple
  unit model 42.4° at W3 (W10 5.2°); closed, no change (B.4).
- JP canonical W3 34.48728 sliver amp **15.9°** (<25°) — Phase H
  sibling retained at canonical by the final gate (B.3).
- Feeder2 straight pair 35.72107 e6708↔e9417 amp **6.24°** —
  Apple-model value for the shared p3 segment (I-1C tradeoff).
- Cross-tile seam tradeoff at junction-rule sites (HK LRT 615,
  JP 34.96874/39.70655/34.48728-street): the sliver tile now
  displaces its seam point by the junction normal while the
  sibling tile's home piece (complete, in its own slice) uses its
  own tile-edge vector — seam points differ by up to ~lane-offset
  magnitude at the tile boundary (ribbons overlap there; the
  west-tile segment itself now follows the raw trend, which is
  the user standard). Production pixel rendering of the seam
  step was not separately photographed this round; centreline
  stitching is the harness measurement used throughout.
- Tateyama SE2 station taper (§H.3) unchanged — converter/station
  placement class, out of renderer scope.
Artefacts (temp): logs/CSVs listed at §I-1 head;
`phaseI1-apple-*.log`, `phaseI1-site-bad{1,2}-after3.log` (gate
refinement evidence), `phaseI1-demo-tests-red2.log`.

---

# Phase I-2 — Station-placement taper class (Tateyama SE2 residual from H.3)

Date: 2026-12-12. Scope: converter station placement only
(`apple-maps-rail-re/examples/real-data/converter/network.py` +
`test_align_station.py`); no renderer change; TW/HK/MO packs untouched
(census-only, §I-2.4). Per the amended directive, rules here are
**per-attribute**: the snap mechanism is general code, but it fires only for
station node ids in an explicit per-site scope table with per-site census
evidence — a rule proven at one site is not claimed for other lines, types,
or companies.

**Verdict: Tateyama SE2 fixed; class sized at 361 stations >10 m off their
own line's raw Apple polyline (measurable subset), 71 sites snapped onto raw
Apple with node-to-raw ≤0.06 m and zero measured regressions.** Pack MD5s in
§I-2.6 (JP railpack `b521955a…` → `312f1468…`).

## I-2.1 Census (JP first)

Method (temp `phaseI2-census3.py`): every station record with a node
(9,563 records; parents have `node=None`) against the converted z15 package,
raw Apple z15 stitched chains (stage `02-candidates.json` `appleLinks`, the
same chains `align_group` lays tracks on), and `lines.json` line→fid mapping.
**Tier B (headline):** distance from the pack station node to the nearest
raw polyline point of its own line fid(s). Measurable only if such a segment
lies within 150 m — beyond that the z15 store has no own-line coverage near
the station and the site is *unmeasured*, not off-track. Taper deviation per
site: pack vertices/segments within 80 m arc of the station along incident
z15 links vs nearest raw segment (undirected axis heading deviation, max °;
max vertex-to-raw distance, m). A second reconstruction (Tier A: matched
links per incident edge from stage-02 candidates + corridor-pair links,
pipeline criteria approximated) supplied eligibility/blocker fields; it is
approximate (actual `apple_align` is authoritative in the rebuild, §I-2.5).

Results (before fix): measurable **2,903**, unmeasured 6,660,
**>10 m: 361** — (10,15] m: 93, (15,25]: 106, (25,40]: 49, (40,60]: 24,
(60,100]: 39, (100,150]: 50. By station type attr37: 100 (conventional):
262, 400 (metro): 43, 900 (tram): 33, 101 (Shinkansen): 16, 405: 6, 1302: 1.
By first-listed operator of the station's lines (approximate attribution):
JR九州 33, 東京地下鉄 21, JR東日本 19, 名古屋鉄道 17, JR西日本 14, 近畿日本鉄道 10,
JR東海 10, 京成電鉄 10. Current-gate blockers (overlapping, census approx):
foot >15 m: 190, clamped foot: 163, no matched link: 95,
near-station ≤100 m: 82, target >15 m from another incident matched link: 23,
short incident edge: 17. Taper heading deviation over the 361: p50 16.4°,
>20°: 64 sites.

Worst 20 (Tier B distance; all clamped at a chain end — see §I-2.3):

| dB m | station / lines | clamp | hd° | vdev m | nearSt m |
|---|---|---|---|---|---|
| 149.12 | 上前津 / 名城線 | True | 0.8 | 197.57 | 16.4 |
| 147.88 | 前浜 / 西九州線 | True | 8.8 | 221.13 | — |
| 144.52 | 南魚崎 / 六甲ライナー | True | 25.0 | 204.19 | — |
| 144.43 | 蛍池 / 阪急 | True | 0.0 | 144.43 | 59.8 |
| 144.17 | 阿蘇下田城 / 南阿蘇鉄道 | True | 25.9 | 213.50 | — |
| 143.20 | 風祭 / 箱根登山電車 | True | 10.3 | 192.49 | — |
| 142.06 | 川原町 / 名古屋線 | True | 4.4 | 149.28 | — |
| 141.74 | 河内永和 / 奈良線 | True | 1.5 | 141.74 | 49.7 |
| 141.31 | 下馬 / 仙石線 | True | 25.8 | 149.19 | — |
| 141.24 | 有壁 / 東北本線 | True | 11.6 | 205.90 | — |
| 139.08 | 六甲山上 / 六甲ケーブル | True | 10.1 | 139.08 | — |
| 138.02 | 蒲原 / 東海道本線 | True | 3.8 | 208.58 | — |
| 137.79 | 取手 / 常総線 | True | 0.9 | 199.70 | — |
| 135.64 | 和戸 / 東武伊勢崎線 | True | 2.2 | 186.65 | — |
| 133.67 | 西有田 / 西九州線 | True | 23.6 | 203.86 | — |
| 132.57 | 西富士宮 / 身延線 | True | 17.2 | 207.17 | — |
| 131.56 | 東名古屋港 / 築港線 | True | 0.0 | 131.56 | — |
| 131.07 | 吉富 / 嵯峨野線 | True | 0.0 | 131.07 | — |
| 130.67 | 水無瀬 / 阪急 | True | 0.6 | 165.60 | — |
| 130.53 | 西立川 / 青梅線 | True | 2.1 | 139.76 | — |

## I-2.2 Tateyama (稲荷町, 36.6969952,137.2312074) — FIXED (scoped)

Diagnosis (correcting two H.3 approximations): our child node
`2467322667528498538` (lines 立山線/本線, fids 2912025433932024253 /
4548210585135075725) sits **13.56 m** from its nearest raw point — an
*interior* foot on link2430 seg0, 1.95 m from the chain end — and **13.68 m**
from Apple node `5555470762210347185` (36.6968738,137.2311784), the Apple
*child* station node whose stops are exactly those two fids (parent
`8171676958138542845` shares the point). Links 2430 (5555→P) and 2428
(5555→east) both end/start at 5555, so 5555 is a common endpoint of both
incident matched links (foot 0.0 m). Blockers under current gates: the
nearest non-clamped foot (13.56 m) passes the ≤15 m gate, the every-link
gate (target is 1.97 m from link2428), and the short-edge gate (pack e11134
48.5 m > 13.56+30); the **sole blocker is the near-station guard** — the
sibling 稲荷町 child (不二越・上滝線 fid 2524467869954483218, node
`6929705795808782166`) sits 27.3 m away in the pack (Apple's two children
6692576038053474698 / 5555… are 11.9 m apart; the sibling pack node is
~2 m from its own Apple node, i.e. correctly placed). Why the node is
off-track at all: `source_jp.py` places it at the longest platform
midpoint's projection onto the *N02* piece (on N02 track by construction;
N02 ≠ Apple here by ~14 m), and the pipeline D4 move
(`move_station_node`, max_lat 15/24 m) only slides the node *along the N02
edge* to the projection of the Apple station point — never onto Apple.
H.3's "foot clamped at link end / sibling ~15 m" is thus refined: foot is
interior on 2430 seg0 (the 2428 foot is the clamped one), sibling is 27.3 m.

Anchor decision: snap to the common endpoint **5555…**, not the interior
foot q2430 — both incident Apple links meet there and Apple encodes it as
this child's station node; along-track shift vs the node's projection is
≈1.9 m (mileage impact on the two adjacent sections ≤2 m, identity and
topology unchanged, no clone).

After (new pack, z15 package geometry): node exactly at
[137.2311784, 36.6968738] (dB 13.56 → **0.00 m**), sibling distance
27.3 → 14.0 m (distinct nodes), station record lonlat propagated to the
same point. Arc headings from the station (pack vs raw):

| arm | arc10 Δ | arc30 Δ | arc100 Δ |
|---|---|---|---|
| W (e11134, raw 2430 outward 289.3°) | −1.0° | −3.2° | −0.1° |
| E (e11135, raw 2428 outward 108.7°) | −3.4° | −0.1° | −0.0° |

Max-over-80 m axis deviation 48.1° → **3.4°** (the arc10 east value is a
16.5 m merged chord over raw micro-segments 108.7°/96.3° with pack points
≤1.71 m from raw); taper vertex deviation 13.9 m → 1.71 m.

## I-2.3 Worst-site and blocker diagnosis (samples)

- **>25 m class (162 sites, unchanged by this fix):** dominated by clamped
  chain-end foots (163 of 361 overall). Spot checks: 前浜's chain end
  147.9 m away is a tile-seam chain end with no Apple node at it
  (coverage gap, not a station anchor); 上前津 has no matched link at all;
  中野新橋 is asymmetric (west foot 20.7 m interior, east matched link
  clamped 148.4 m away, target >15 m from the other track). These need
  per-site coverage/track-end evidence beyond a ≤25 m bound — deferred,
  not snapped.
- **Census-approx "no blocker" sites** (立町, 若葉, 三瀬, 原爆ドーム前,
  柳川 — common Apple endpoint ~11–13 m away, name-matched): scoped in the
  table, but the actual `align_group` gates did not fire them (none appears
  in the reverted-junction census, so the veto is in the scoped
  candidate/every-link/short-edge/min-other gates under the *actual*
  `apple_align`, which the census only approximates). Geometry unchanged;
  residual.
- **桜川 coincident pair** (two records, distinct nodes at the same point):
  both scoped to the same Apple endpoint; neither fired; unchanged.
- **久留米-A** (`1813813456942420258`, JR九州, dB 14.54 m): fired in the
  first I-2 rebuild and united its z15 level node with the sibling 久留米
  node's (29 m → 14 m apart; ids `[1813…, 6087…]` on one node) — an invented
  level adjacency, exactly the F4 near-guard hazard. **Scope removed and
  rebuilt** (§I-2.5): site back to dB 14.54 m pinned, sibling 久留米-B at
  its pre-existing 13.99 m. This site is the evidence that the near-guard
  waiver must stay per-site, not a line/company-wide relaxation.

## I-2.4 Rule implemented (scoped mechanism + per-site table)

`network.py`: `align_group(..., station_scopes=None)` — a scoped station
snaps **first to a common Apple endpoint** lying on a matched link of every
incident aligned edge (≤2.5 m), else to its nearest non-clamped foot,
within `max_m=25 m`; target within `common_foot_m=15 m` of every incident
aligned edge's matched links; near-station guard waived only in bounded
form (target ≥ `min_other_m=10 m` from every other station node);
short-edge gate (incident edge > dist+30 m) and the F7b bow-tie revert
unchanged; stations move, **never clone** (F7c/F7d station-keep intact).
`level_source` (JP path only) builds scopes from `STATION_SNAP_SITES`
(station node id → census evidence string; 96 entries after 久留米-A
removal: node >10 m off own-line raw, taper heading deviation >10°, common
endpoint/interior foot ≤25 m on all incident matched links, taper-vertex
deviation ≤ dB+15 m, endpoint snaps verified against a name/stop-matched
Apple node) and propagates surviving scoped moves into the station records
(children at the node + a parent sharing the child's old point) so
`stations.json` stays on the node. Unscoped calls (all existing tests, the
TW/HK/MO builder) take the previous code path verbatim.

TW/HK/MO (census-only, no rebuild): by construction unaffected — the TW
builder calls `align_group` directly with no scopes, and TW stations are
pre-snapped onto Apple in that builder (matched Apple node or ≤42 m
projection) before alignment. Phase G's builder census already found the
taper class absent there (traced-end foot >10 m: TW 0/952, HK 0/568,
MO 0/26; max 8.66 m tapered). Phase G was not re-run this round.

## I-2.5 Changed sites: 71 cleaned, 25 scoped-not-fired, 0 regressions

After-census (same method on the rebuilt package): Tier B >10 m
**361 → 290**, entirely in the ≤25 m band ((10,15]: 93→60, (15,25]:
106→68; >25 m bins identical). Of 96 scoped sites, **71 cleaned** to
node-to-raw ≤0.06 m, **25 did not fire** under the actual gates (geometry
unchanged; listed below), and 久留米-A was withdrawn (§I-2.3).
Non-scoped stations: **zero** with dB worsened >2 m, zero newly >10 m.
The F7b/F7c/F7d reverted-junction census is byte-identical in outcomes to
Phase H (80 records, diff []), and the z15 numeric node partition is
identical (10,316 groups, no merges/splits, no station merges at z15 in
v2) — the only level-count delta is one fork-anchor piece merge
(§I-2.6). Station-record propagation verified: `stations.json` lonlat
equals the z15 node point at 71/71 cleaned sites.

Heading after (max over 80 m taper zone, axis): ≤3° at 66/71 sites. The
five above are interior/chord effects, not endpoint taper — first-segment
deviation ≤1.8° at 知立 (20.1° is at arc 36 m+, interior divergence),
紙屋町東 (8.6° at arc 55 m, first segment 0.1°), 赤坂見附 (6.5° merged
chord, points ≤0.32 m from raw), 魚市場通 (3.6° tram-curve chord), and
稲荷町 (3.4°, §I-2.2). Before → after per cleaned site (dB = node-to-raw m,
hd = taper heading dev °, vd = after taper-vertex dev m):

| station | dB m | hd ° | vd m |
|---|---|---|---|
| Jヴィレッジ | 11.2→0.04 | 16.8→0.1 | 0.05 |
| ドーム前 | 23.3→0.04 | 35.7→0.0 | 0.04 |
| ドーム前千代崎 | 14.7→0.03 | 17.0→0.0 | 0.05 |
| 三井野原 | 15.2→0.02 | 16.6→0.0 | 0.03 |
| 三宮 | 11.3→0.05 | 17.0→2.0 | 0.05 |
| 下島 | 16.1→0.01 | 17.8→1.2 | 0.03 |
| 中津川 | 19.8→0.03 | 16.8→0.0 | 0.03 |
| 元町 | 10.4→0.0 | 16.6→0.1 | 0.05 |
| 八栗新道 | 19.9→0.02 | 18.3→0.5 | 0.16 |
| 出水 | 20.3→0.03 | 17.9→0.0 | 0.04 |
| 加茂宮 | 17.2→0.05 | 16.4→0.4 | 0.14 |
| 十字街 | 10.4→0.03 | 28.4→0.1 | 0.04 |
| 南与野 | 13.8→0.06 | 16.0→0.0 | 0.06 |
| 南田辺 | 19.8→0.06 | 16.4→0.0 | 0.06 |
| 南船橋 | 21.0→0.02 | 17.1→0.0 | 0.05 |
| 南鹿児島 | 10.5→0.06 | 17.9→0.5 | 0.09 |
| 名古屋城 | 18.0→0.02 | 16.4→0.0 | 0.03 |
| 国会議事堂前 | 20.2→0.01 | 18.4→0.4 | 0.10 |
| 大手町 | 10.0→0.05 | 17.4→0.0 | 0.05 |
| 大手町駅前 | 17.3→0.0 | 16.8→0.0 | 0.05 |
| 大畠 | 14.2→0.05 | 17.1→0.0 | 0.05 |
| 大阪上本町 | 10.7→0.04 | 16.8→0.0 | 0.04 |
| 天王洲アイル | 17.7→0.03 | 17.0→0.0 | 0.04 |
| 富海 | 10.2→0.0 | 16.5→0.0 | 0.01 |
| 市ヶ谷 | 15.8→0.03 | 18.8→1.8 | 0.06 |
| 市役所前 | 22.9→0.01 | 26.9→0.3 | 0.06 |
| 新函館北斗 | 10.5→0.02 | 18.2→0.3 | 0.06 |
| 新御徒町 | 19.0→0.04 | 15.0→0.0 | 0.05 |
| 新旭川 | 24.2→0.04 | 17.3→0.0 | 0.05 |
| 新桜台 | 11.1→0.05 | 17.2→0.0 | 0.05 |
| 日暮里 | 18.8→0.02 | 18.4→2.8 | 0.89 |
| 本郷三丁目 | 10.1→0.05 | 18.8→0.1 | 0.06 |
| 東成田 | 20.7→0.02 | 17.4→0.0 | 0.05 |
| 東栄 | 20.9→0.01 | 22.0→1.0 | 0.30 |
| 東長崎 | 13.1→0.01 | 17.6→0.1 | 0.06 |
| 松山市 | 13.1→0.01 | 34.0→1.9 | 0.05 |
| 松島海岸 | 13.0→0.01 | 18.3→0.0 | 0.03 |
| 松戸 | 11.4→0.03 | 16.5→0.1 | 0.05 |
| 松戸 | 10.6→0.02 | 18.1→0.1 | 0.05 |
| 松風町 | 15.5→0.03 | 44.5→0.7 | 0.06 |
| 柏 | 15.0→0.05 | 17.8→0.0 | 0.05 |
| 横川 | 14.2→0.03 | 18.7→1.6 | 0.47 |
| 江波 | 11.8→0.02 | 19.6→0.3 | 0.05 |
| 浜町 | 23.7→0.03 | 19.6→0.0 | 0.05 |
| 浦和 | 22.2→0.03 | 17.6→0.0 | 0.03 |
| 湯浅 | 15.3→0.01 | 17.4→0.0 | 0.02 |
| 熊本 | 21.6→0.05 | 20.8→0.0 | 0.06 |
| 熊本駅前 | 22.0→0.03 | 26.6→0.3 | 0.05 |
| 熊谷 | 13.8→0.01 | 17.6→0.1 | 0.04 |
| 熊野前 | 10.1→0.03 | 18.1→0.8 | 0.36 |
| 熱田神宮伝馬町 | 16.4→0.05 | 17.8→0.1 | 0.06 |
| 狐ヶ崎 | 12.9→0.05 | 17.9→0.1 | 0.05 |
| 盛岡 | 21.6→0.05 | 17.2→0.1 | 0.05 |
| 真鶴 | 12.9→0.03 | 16.5→0.0 | 0.03 |
| 知立 | 15.9→0.01 | 41.4→20.1 | 6.71 |
| 祇園 | 17.1→0.02 | 16.9→2.7 | 0.83 |
| 稲荷町 | 13.6→0.0 | 48.1→3.4 | 1.71 |
| 立川北 | 14.4→0.02 | 16.8→0.4 | 0.04 |
| 竹下 | 13.4→0.02 | 16.5→0.1 | 0.05 |
| 紙屋町東 | 15.6→0.04 | 35.5→8.6 | 7.47 |
| 紙屋町西 | 15.0→0.0 | 28.9→1.2 | 0.04 |
| 花隈 | 19.6→0.0 | 16.5→0.0 | 0.01 |
| 荻窪 | 16.2→0.05 | 20.4→0.0 | 0.05 |
| 西高蔵 | 16.1→0.03 | 17.5→0.0 | 0.03 |
| 調川 | 15.1→0.04 | 16.2→0.1 | 0.04 |
| 赤坂見附 | 15.2→0.02 | 33.4→6.5 | 1.17 |
| 鉄道博物館 | 23.3→0.0 | 19.7→0.0 | 0.03 |
| 青森 | 11.5→0.05 | 17.9→0.2 | 0.05 |
| 飯田橋 | 14.8→0.06 | 17.5→0.8 | 0.20 |
| 魚市場通 | 11.1→0.02 | 17.5→3.6 | 1.63 |
| 鹿児島中央 | 13.6→0.01 | 16.1→0.0 | 0.04 |

Scoped but not fired (25, geometry unchanged): 富山, 桜川 ×2, 永田町,
西堀端, 美袋, 宮内, 長津田, 高蔵寺, 博多, 我孫子, 今池, 立町, 若葉, 熱海,
新大阪, 三瀬, 京成成田, 原爆ドーム前, 名古屋, 相模湖, 房前, 鶴橋, 柳川,
溜池山王. (桜川's taper heading deviation improved 50.0° → 17.9° through
neighbouring level geometry with its node unmoved — indirect, noted not
claimed.)

## I-2.6 Rebuild, counts, MD5s, tests

Two rebuild cycles: v1 (97 sites) exposed the 久留米 merge (§I-2.3);
久留米-A scope removed, v2 rebuilt (96 sites). Package via the pipeline's
own driver (`convert.convert` + `japan.package`, align census on), then
`scripts/build.sh japan` after bracket-trick swift quiescence
(`[s]wift|[x]codebuild`).

Level counts Phase H → I-2 v2: z15 nodes 10714→**10713**, links
10858→**10857**, vertices 416525→**416072**; z14 10714/10858→10713/10857
(vertices 346936→346565); z13 10711/10855→10710/10854; z11
10709/10852→10708/10851; z10 11156/11723→11148/11714; z9
10862/11425→10854/11416; z7 9810/10298→9805/10292; z5 3307/3439→3305/3437;
z3/z2 unchanged. The residual −1 node/link at z13–z15 is one fork-anchor
piece merge (numeric source-node partition identical, §I-2.5); the rest is
taper vertices removed at snapped stations. Stage graph counts unchanged
(links 10446, stations 9959).

| artifact | Phase H MD5 | Phase I-2 MD5 |
|---|---|---|
| `japan.railpack` | `b521955a83b7050ede9a61e1c26c5de6` | `312f146831d601a1b95783f58a9d7449` |
| `japan.trippack` | `6011213f1fc580e8f963039a71e282e1` | `aecf2ab0a33caf04de50c7b221a8321b` |
| `taiwan/hk/mo.railpack` | `ac712102… / 37c2483d… / 1f6f375b…` | unchanged |

Tests (verbatim tails): converter
`test_align_station.py` (17 → 23 tests, +6 `AlignStationSnapTest`:
common-endpoint snap, unscoped pinned, min-other veto, >max_m veto,
interior-foot near-guard waiver, branch no-clone):
```
Ran 23 tests in 0.011s

OK
```
Demo targeted (`swift test --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'JapanPackTests' passed at 2026-12-12 13:24:11.910.
	 Executed 1 test, with 0 failures (0 unexpected) in 0.723 (0.723) seconds
Test Suite 'TripPackTests' passed at 2026-12-12 13:24:13.296.
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.386 (1.387) seconds
 	 Executed 12 tests, with 0 failures (0 unexpected) in 2.109 (2.111) seconds
```

## I-2.7 Residuals (exact)

- **290 Tier B >10 m remain:** 162 at >25 m (§I-2.3 coverage/clamped-end
  class, per-site deferred), 128 at ≤25 m not cleaned — including the 25
  scoped-not-fired (§I-2.5), 久留米-A/B (§I-2.3), and 17 census candidates
  deferred for taper-vertex deviation > dB+15 m (大津市役所前, 鵜沼宿,
  近鉄日本橋, 二本木口, 国会議事堂前(小田急), 長堀橋, 鳴海, 七条,
  船橋競馬場, 足立小台, 玉淀, 宇治山田, 豊川, 西船橋, 天空橋, 二条, 宮村 —
  matched-link reconstruction suspect at these sites; needs per-site
  diagnosis before any scope entry).
- **6,660 unmeasured:** no own-line z15 segment within 150 m in the store
  (coverage bound of the captured tiles, incl. the 12 official-only lines
  with no Apple fid). Not a placement verdict in either direction.
- Census Tier A (matched-link reconstruction from stage records) is
  approximate and was used only for eligibility screening; the rebuild's
  actual `align_group` gates are authoritative (25 scoped sites vetoed
  there, §I-2.5). Per-site blocker attribution for those 25 was not
  individually instrumented this round.
- TW/HK/MO: untouched by construction and by Phase G evidence (§I-2.4);
  a per-region scoped snap there would be that builder's own attribute
  table (parent decision, not taken here).
- `all.railpack` in demo `build/japan/` remains stale — parent bundle
  propagation owns it, as before. JTM bundle propagation + app visual
  confirm at Tateyama and the other 70 cleaned sites: parent-owned.

Artefacts (temp): `phaseI2-census{,2,3}.py` + logs,
`phaseI2-census3{,-before,-v1}.json`, `phaseI2-census3-cands.json`,
`phaseI2-scope-{nodes.json,snippet.py}`, `phaseI2-before/` (Phase H z15
package snapshot), `phaseI2-{rebuild,rebuild2}.log`,
`phaseI2-census-align.jsonl`, `phaseI2-beforeafter-scoped.json`,
`phaseI2-cleaned-after.json`, `phaseI2-buildjapan.log`,
`phaseI2-demo-tests.log`. Repo hand-edits: `converter/network.py`
(`STATION_SNAP_SITES`, scoped snap in `align_group`, scope wiring +
record propagation in `level_source`), `converter/test_align_station.py`
(+6 tests), regenerated `converted/japan/package/` + stages, demo
`build/japan/japan.{railpack,trippack}`, this report (§I-2 appended after
§I-1).

## S Station dot size freeze at the logo threshold (stationDotsOnly only)

User directive (verbatim intent): with line-logo display removed, when
zooming into the level that would show logos, the station circles must
keep the SAME style as the previous zoom level — no new size. Scope
(per-attribute standing directive): `stationDotsOnly` all-lines display
only; the faithful (non-dotsOnly) Apple path is untouched. No pack
regeneration, no JunctionLayout change.

### S.1 Data first — shipped style.pack stops (Browse, light unless noted)

Dumped via `StylePack`/`StationIconStyleTable` from
`transit-style-test-app/Resources/Style/style.pack`, cross-checked
against the pack's source JSON (all 3888 rows are JP, attr 6 = 225;
648 attribute sets × 6 queries). Runs over z0…23:

| row (record) | iconStyle (0xaa) | sizeModifier (0xbd) → sizeGroup | shieldVariant (0x113) |
|---|---|---|---|
| r13 (3727), 85:13 rank13 | 6×15, 7×9 | 1×11→0×2→8×2 (grp 3,4,5), then 3→1→0 (grp 2,3,4) | 0 light / 2 dark, all z |
| r10/m10 (3727/3769) | 6×15, 7×9 | 1×10→0→8×4, then 3→1→0 | 0 / 2, all z |
| m12 (3769) | 6×15, 7×9 | 1×12→8×3 (grp 3→5), then 3→1→0 | 0 / 2, all z |
| Tokyo major (3731), 10:16/85:0 | 0×8, 6×7, 7×9 | 1×4→0×4→1×3→0×4 (grp 3,4,3,4), then 3→1→0 | 0 / 2, all z |
| water (3795) | 6×16, 7×8 | 3×10→1→8×4→255 (grp 2,3,5,4), then 1→0 | 0 / 2, all z |
| bus (3825, never 6) | 1×9, 0×5, 7×10 | 5×4→1×5→3×2→1×3 (grp 1,3,2,3), then 3 | 0 / 2, all z |
| group1 (3785) | 6×7, 4×4, 6×4, 7×9 | 5×4→1×8→8×3 (grp 1,3,5), then 3→1→0 | 0 / 2, all z |

Census over all 3888 JP rows (11 icon patterns): first iconStyle-7 zoom
at z14 (12 rows), z15 (2554), z16 (30); preceding style is 6 in 2574
rows, 0 in 16, 1 in 6. The other 1292 rows are iconStyle 6 at every
zoom (Feature-Selection-selected). shieldVariant NEVER steps in any
row; ring/fillOverride/fillMode/brightness never step at/after the
first 7 (ring 11 rows and fillOverride 20 rows step only below it).
imageScale (0x1db, retina sheet) steps AT the first 7 in 2590 rows
(0.8984375@z14 → 1.0@z15 → 1.359375@z20) and is the drawn quad scale
for modes 0/1 (StationIconRenderer:200) — a third size-determining
field.

Jump before the fix (ordinary dot value-0 art, current-zoom resolution):
the step at the logo threshold is DOWN, not up — the logo size group
(2) is for MultiPOI logo art, whose value-0 dot art is the smallest.
r13 @2×: z14 grp5 16×17 → z15 grp2 10×11 → z16 grp3 12×13 → z17+
grp4 14×15 (@1×: 11×12 → 6×7 → 6×7 → 8×9). Tokyo-major: z14 grp4
14×15 → z15 10×11 → z16 12×13 → z17+ 14×15. Bus: z13 grp3 12×13 →
z14 grp2 10×11 (flat after). Water: z15 grp4 (mod 255) 14×15 → z16
grp3 12×13 → z17+ 14×15. Plus imageScale drawn-size jump (above).
2568 of 2596 first-7 rows change ordinary group at the threshold.

### S.2 Freeze rule (per row, data-driven) and edge cases

Threshold = first zoom (1…23) where the row's iconStyle is 7
(MultiPOI logos — the only logo-producing style in the faithful path,
StationLayout:102 6→transitPill / 7→multiPOI / else none), from the
row's own stops. Effective dot-size zoom = min(zoom, threshold−1);
sizeModifier, shieldVariant AND imageScale resolve there. Below the
threshold: identical to current behaviour. Why first-7 and not
"first exit from 6": the 44-row transient pattern 6→4@z7→6→7@z15 exits
6 to style 4 (draws no logo) and returns to the dot — freezing at z6
would rewrite z7…14 dot sizes below the logo level and would NOT match
the previous zoom level (z14) at the logo level (z15). First-7 equals
first-exit-from-6 for 2574/2596 rows (prev style 6). Edge cases:
never-6 rows (16: 1→0→7, and the brief-6 1→0→6→1→7 rows) freeze at
first-7−1 (previous zoom level, whatever its style) — no
first-sizeModifier-step freeze, which the data shows would lock
Tokyo-major (3731) at z3 grp3 and bus at z3, contradicting the
directive; 6-all-zooms rows (1292, selected) have no threshold and are
unchanged; a hypothetical 7-at-z0 row has no previous level → no
freeze (nil); the 4 rows 6→7@z14→6@z16 freeze at z13 (harmless:
constant modifier). `ordinaryDotSizeGroup` fallback ([group,2,3,4,5])
resolves from the frozen group, so it picks the same group above the
threshold as below (no shipped JP row has frozen group 0/1).

### S.3 Fix (both TransitCore copies byte-identical)

- `StationIconStyle.swift:86` `logoThresholdZoom(_:)` and `:103`
  `ordinaryDotSizeFields(_:zoom:)` (JTM `ios/RailKit/Sources/TransitCore/`,
  demo `Sources/RailCore/`; MD5 `95a1392539cf1091e0f3a44bd2bc1280`).
- `StationLayout.swift:102-108` `dotStyle` (frozen size fields iff
  `ordinaryDot`), consumed at :146 atlasKey, :153-161 sizeGroup
  (fallback unchanged), dots/marker style; `iconQuery` hoisted to :86
  so the query is evaluated once. Off-profile `dotStyle == style`
  exactly. MD5 `40b0a9cfdb9d8683569ae6d048a38b57`. Demo path note: the
  demo copy lives at `Sources/RailCore/` (task text said TransitCore).

After (cs2/cs1 art px, thr−2…thr+3; imageScale frozen alongside):
r13 thr15: z13 16×17/11×12, z14…z23 identical 16×17/11×12 grp5 img
0.8984375 (unfrozen z15: 10×11 img 1.0). Tokyo thr15: …14×15/8×9 grp4
constant z14+. Bus thr14: 12×13/6×7 grp3 constant z13+. Water thr16:
14×15/8×9 grp4 img 1.0 constant z15+. Group1 thr15: 16×17 grp5
constant z14+; z7/z11 unchanged grp3.

### S.4 Tests

Demo `StationLayoutTests` (+`testStationDotsOnlyDotSizeFrozenAtLogoThresholdPhaseS`,
5 rows incl. Tokyo-major, bus-never-6, water, transient group1;
existing r13@z15 expectation corrected group 2→5) and
`StationIconStyleTests` (+`testPhaseSLogoThresholdFreezesOrdinaryDotSizeFields`:
thresholds, frozen fields, below-threshold identity, dark shield 2,
no-threshold selected row, fallback constancy, frozen art px).
Red-verified pre-fix: 43 assertion failures, all at/above thresholds
(below-threshold asserts passed). Post-fix tails:

```
	 Executed 19 tests, with 0 failures (0 unexpected) in 0.197 (0.198) seconds
	 Executed 5 tests, with 0 failures (0 unexpected) in 0.004 (0.004) seconds
	 Executed 24 tests, with 0 failures (0 unexpected) in 0.201 (0.203) seconds
```
(full `StationLayoutTests` class: 26 tests, 0 failures incl. the 5
stationDotsOnly tests.) JTM TransitCore: `Build complete! (1.79 sec)`.
Temp harness (Phase S dump + census) removed; evidence logs in temp.
Residual: production pixel rendering not photographed this round —
marker texture/imageScale equality above is the harness measurement;
1× sheet imageScale is 1.0 at every zoom, so the freeze is art-only
there.

# Phase U — Station dot centering + detail misalignments sweep

Date: 2026-12-12. Scope: `StationLayout.swift` only (both TransitCore
copies, byte-identical), demo regression tests, temp harness census.
No pack/converter change (JP railpack `312f1468…` / trippack `aecf2ab0…`
unchanged). Per-attribute scoped rules (standing directive): both fixes
apply **only under `stationDotsOnly`** (ordinary dots); the faithful
Apple path is byte-behaviour unchanged. Preserved: L9/L10/L12/L15/L16
lane suites, Phase S size freeze, dots-only style (plain dots).

**Verdict: logical dot centres collapsed from 75 dots >1 pt (max 4.37 pt)
at JP z15 to zero >1 pt (max 0.008 pt); the same fix restored 44 missing
nil-style station dots incl. Keikyu Shinagawa, Mita (三田線) and
Yurikamome Shimbashi. Rendered quad centres remain ≤0.52 pt (z15, cs2)
from snap + Apple anchor asymmetry; the shipped disc art's optical
centre sits a further ≤1 texel north of the RE anchor point — measured,
not fixed (fix site is outside this phase's file scope, §U.8).**

## U.1 Ground truth (Apple model)

- STAT-004 (`handbook/09-STATIONS.md`): one `DotInfo` per occupied
  junction slot; `DotInfo.position = normal × offset` (offset forced 0
  in Apple for merge-hidden segments — D-10); a merged group shares its
  representative's slot and gives one dot. JUNC-002: slot centres are
  the centred accumulator offsets; GEOM-013: per-segment junction
  offsets against the junction main link.
- Rendered ground truth used here (per dispatch): the dot centre must
  sit on the line's **drawn lane centreline at the station's
  along-track position** — slot-centred for merged corridors — where
  "drawn" is `RibbonCenterlines.buildRibbon`'s equations
  (`q = point − normal·(offset·tpp)` over `RibbonMesh` cross-sections,
  collapsed + MOD-3-profiled `SegmentOffsets.start/end`).
- Snap: Apple `frinta` centre rounding (R-43 §2.1) is part of the model
  and is measured separately as the quad-centre term (§U.7/U.8).

## U.2 Census method (temp `kinkharness/Tests/.../PhaseUTests.swift`)

Production replication exactly as the kink harness: per-tile slice
`tileLayout` (canonical camera selection z+1.5, cs 2 unless noted),
`StationLayout` with `stationDotsOnly=true`, `separateStations=true`,
`only = homeStations`, `zL = styleZoom`. For every emitted
separateDots dot with a line and a junction: (a) logical centre =
`RibbonCenterlines.dotMapPoint` (`base/anchor + direction·extentPt`);
(b) distance pt to the nearest point on any lane piece carrying that
line at the junction (`drawnMP`, the `buildRibbon` inner loop);
(c) along-track arc pt from the junction endpoint to that nearest
point. Also recorded: origin piece (replicated `createDots` dedup),
slot-entry offset vs drawn (collapsed/profiled) junction offset,
hidden flag, slot normal presence, and the rendered geometric quad
centre (snap + `−anchor·imageScale + size/2·imageScale`, axis-identity
canonical camera). JP z15 full + z14 full; cs1 spot at z15.

## U.3 Before distributions (logical centres)

| census | dots | p50 | p95 | p99 | max | >1 pt | >2 pt | >4 pt |
|---|---|---|---|---|---|---|---|---|
| JP z15 | 9,642 | 0.003 | 0.006 | 0.007 | 4.373 | 75 | 27 | 1 |
| JP z14 | 9,461 | 0.003 | 0.006 | 0.008 | 4.103 | 82 | 9 | 1 |

The bulk was already exact (dot == drawn lane endpoint ≤0.008 pt);
the tail is three mechanisms (§U.4). Along-track error: ≤1 dot >1 pt
(z15), max raw-piece-endpoint-vs-anchor 0.008 pt — tile quantisation
and along-track node placement are **clean**.

Exclusive buckets (priority hidden > normalNil > offsetDiff > profile):

| bucket | z15 n | >1 pt | max pt | z14 n | >1 pt | max pt |
|---|---|---|---|---|---|---|
| hidden-by-merge | 939 | 33 | 4.373 | 930 | 34 | 4.103 |
| normalNil (non-hidden) | 563 | 23 | 2.532 | 518 | 20 | 2.252 |
| offsetDiff >0.25 (non-hidden) | 26 | 19 | 2.296 | 33 | 28 | 2.243 |
| profile (entry==drawn) | 112 | 0 | 0.122 | 138 | 0 | 0.060 |
| other | 8,002 | 0 | 0.008 | 7,842 | 0 | 0.008 |

Worst 30 (z15 before; entry = junction-slot offset, drawn = drawn
lane junction offset, disp = pre-fix displacement magnitude, d =
distance to lane, along = along-track pt):

| # | site | station | line | slot | flags | entry | drawn | disp | d | along |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 33.56864,130.43146 | 竹下 | 鹿児島本線 | 0 | hid | 0.000 | -4.375 | 0.000 | 4.37 | 0.079 |
| 2 | 35.39635,139.46657 | 湘南台 | 相鉄いずみ野線 | 1 | nilN | 2.525 | 2.525 | 0.000 | 2.53 | 0.003 |
| 3 | 35.76217,139.82494 | 綾瀬 | 常磐線 (各駅停車) | 1 | hidnilN | 0.000 | 2.525 | 0.000 | 2.52 | 0.000 |
| 4 | 34.95604,135.75616 | 竹田 | 京都線 | 0 | hid | 0.000 | -2.525 | 0.000 | 2.52 | 0.054 |
| 5 | 34.66696,133.91833 | 岡山 | 赤穂線 | 1 | nilN | 2.375 | 2.375 | 0.000 | 2.38 | 0.001 |
| 6 | 34.41030,132.45066 | 横川 | 山陽線 | 0 | hid | 0.000 | -2.375 | 0.000 | 2.38 | 0.047 |
| 7 | 35.60170,139.72160 | 西大井 | 横須賀線 | 0 | hid | 0.000 | -2.375 | 0.000 | 2.37 | 0.004 |
| 8 | 35.66899,139.67981 | 代々木上原 | 小田急小田原線 | 0 |  | 0.000 | -2.364 | 0.000 | 2.30 | 0.587 |
| 9 | 35.44234,139.65070 | 元町・中華街 | みなとみらい線 | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.01 | 0.001 |
| 10 | 35.76487,140.38566 | 成田空港 | 成田エクスプレス | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.00 | 0.003 |
| 11 | 35.17077,136.88196 | 名古屋 | しなの | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 12 | 34.43589,135.24337 | 関西空港 | 空港線 | 0 | nilN | -2.000 | -2.000 | 0.000 | 2.00 | 0.000 |
| 13 | 40.82934,140.73406 | 青森 | 津軽線 | 0 | nilN | -2.000 | -2.000 | 0.000 | 2.00 | 0.000 |
| 14 | 37.02109,138.82125 | 大沢 | 上越線 | 0 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.003 |
| 15 | 35.80020,140.11620 | 千葉ニュータウン中央 | 成田スカイアクセス | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 16 | 35.49798,138.76938 | 河口湖 | 富士急行線 | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 17 | 35.48356,138.79514 | 富士山 | 富士急行線 | 0 | nilN | -2.000 | -2.000 | 0.000 | 2.00 | 0.006 |
| 18 | 35.05787,136.67857 | 益生 | 名古屋線 | 0 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.029 |
| 19 | 34.85517,136.57005 | 玉垣 | 伊勢線 | 0 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.003 |
| 20 | 41.77400,140.72652 | 函館 | 道南いさりび鉄道線 | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 21 | 35.61268,138.94194 | 大月 | 富士急行線 | 1 | nilN | 2.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 22 | 35.55032,135.15141 | 岩滝口 | 宮豊線 | 0 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.012 |
| 23 | 34.82614,136.54398 | 徳田 | 伊勢線 | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.000 |
| 24 | 34.80033,136.54248 | 伊勢上野 | 伊勢線 | 0 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.022 |
| 25 | 37.21060,138.30573 | 犀潟 | 信越本線 | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.036 |
| 26 | 35.33778,135.10166 | 牧 | 宮福線 | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.004 |
| 27 | 34.84110,136.55522 | 鈴鹿サーキット稲生 | 伊勢線 | 1 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.001 |
| 28 | 35.31938,135.10570 | 荒河かしの木台 | 宮福線 | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.003 |
| 29 | 34.75874,136.51218 | 東一身田 | 伊勢線 | 0 | hid | 0.000 | -2.000 | 0.000 | 2.00 | 0.000 |
| 30 | 35.35921,135.11151 | 下天津 | 宮福線 | 1 | hid | 0.000 | 2.000 | 0.000 | 2.00 | 0.012 |

## U.4 Mechanism verdicts (proven with numbers before fixing)

- **M1 hidden → extent 0 (33/939 dots >1 pt, max 4.37):** `createDots`
  zeroed a merge-hidden member's extent (D-10 slot-entry semantics)
  while its slot lane is drawn at the slot offset. When the hidden
  member wins the slot dedup (representative not accepted, or first
  in records), the visible dot sat at the node, |slot offset| off its
  lane. 906 hidden dots have slot offset 0 and were already centred.
- **M2 missing slot normal → direction 0 (23/563 non-hidden >1 pt,
  max 2.53):** `JunctionSlot.normal == nil` (crossing/non-adopted
  pieces keep `.perpendicular` drawn ends) left `direction = (0,0)`
  while entry offset was ±2.0–2.5 pt; displacement 0, lane displaced
  by the full offset (along-track ≈0, purely perpendicular error).
- **M3 slot-entry offset ≠ drawn offset (19/26 >1 pt, mean 1.31):**
  MOD-3-profiled segments: drawn junction offset (`SegmentOffsets`
  start/end, profiled) differs from the pre-profile `JunctionSlot`
  offset (entry 0 vs drawn −2.36 at 代々木上原, along-track component
  0.59 pt). Drawn-endpoint distance ≈ perpendicular distance.
- **Collapse: absent.** 0 measured dots at z14/z15 have a collapsed
  origin segment; offsetDiff>0.25 dots are 34/60 profiled + 34/60
  hidden (overlapping), 0 collapsed. The fix reads collapsed values
  anyway (start/end are post-collapse).
- **Along-track / tile quantisation: clean** (max 0.008 pt, §U.3).
- **M6 nil-style absence (44 records, §U.5 Keikyu):** exact
  attribute-set match miss in `StationIconStyleTable.style` dropped
  the whole marker under `stationDotsOnly` too.

## U.5 Named checks + cross-ref sites

- **Tokyo majors** (東京/新宿/渋谷/池袋/秋葉原/品川/大手町, 32 dots):
  all ≤0.007 pt before and after. **Tateyama 稲荷町** (36.69687,
  137.23118, I-2 snapped): 0.003 pt before/after — end-to-end clean.
- **Shimbashi Yokosuka (Phase V before-state):** dot **exists** at z15
  as a merge-hidden member (record `6950877782217807409`, slot 0,
  hidden, entry/drawn 0.000, dLane 0.002 pt — centred on the merged
  JR slot-0 lane); **absent at z14 canonical** (zone: minZoomRank 15,
  outside at zL 14.5 — Apple zone behaviour, not suppression). After
  V's unmerge it must sit at its own slot offset; the §U.6 drawn-lane
  displacement guarantees centring on the new own lane (user override:
  own lane + Shimbashi dot regardless of tile interpretation).
- **Yurikamome (Phase V before-state):** all 15 stations ≤0.006 pt
  before, but the **Shimbashi yurikamome child record
  (`6999706412388778806`) drew no dot at any zoom** (nil-style class,
  §U.4 M6). Nearest yurikamome dots （汐留/竹芝/日の出） were clean.
  After the fix the Shimbashi yurikamome dot exists (0.005 pt);
  geometry/merge errors remain V's.
- **Keikyu Shinagawa (Phase W coordination):** record exists
  (`4305319000529517890`, 京急本線， node present, parent 品川 complex,
  zone inside from zL 14, not suppressed) but `iconStyles.style` is
  **nil at every floor 10–19** (attrs `[5:3,6:225,10:14,37:100,42:3,
  85:14,163:5,169:9]` — JR sibling differs only by missing `58:1`;
  exact-dict key miss), so `StationLayout` dropped the marker at all
  zooms: no Keikyu circle, nothing to merge into the JR Shinagawa
  dot (JR child `1356602880909612980` centre 35.62827,139.73883;
  Keikyu record point 35.62841,139.73825, ≈54 m apart — distinct pack
  nodes). Cause is layout-side (style guard), fixed in §U.6: the dot
  now draws centred on the Keikyu lane (0.003 pt z15, 0.002 pt z14).
  Same class at Mita: 三田線 child `4333653245634279358` nil-style
  absent before → present after (0.000 pt). Class size JP z15
  canonical: 44 lined zone-inside records nil-style (10
  parent-rescuable by record linkage in slice graphs).
- **Mita spike area (dots vs lane, before → after):** 新橋
  {特急草津・四万 hidden 0.002, 銀座線 0.001, 横須賀線 hidden 0.002,
  浅草線 0.002, ゆりかもめ absent→0.005}, 浜松町 京浜東北線 hidden
  0.001, 田町 山手線 0.005, 三田 {三田線 absent→0.000, 浅草線 0.002},
  泉岳寺 浅草線 0.006. All dot centres clean; the photographed V-kink
  is lane geometry (Phase W), not dot placement. Note 泉岳寺 draws
  only the 浅草線 dot: the 京急本線 segment loses the (node,slot)
  dedup to slot 0 (STAT-004 one-dot-per-slot semantics, unchanged).

## U.6 Fix (`StationLayout.swift`, both copies byte-identical)

MD5 `a9130b6a96c040fd3ede9dc9dbdbdb92` (demo `Sources/RailCore/`,
JTM `ios/RailKit/Sources/TransitCore/`). `JunctionLayout.swift`
unchanged (MD5 `3d8bda1f58325b4df1afea211c730c2c` both copies);
`RibbonCenterlines.swift` unchanged (pre-existing demo/JTM diff is
module-qualification + cache quantisation only, untouched).

1. **Drawn-lane displacement** (`createDots`, call site :209, body
   :413–436): when `centreOnDrawnLane` (ordinary dots only), extent =
   the representative segment's drawn junction offset
   (`SegmentOffsets.end/start`, collapsed + MOD-3 profiled, hidden
   members included — `hidden` flag kept for trip resolution) and
   direction = −(drawn end normal) (`.junction` vector, or
   `−perp(digitised tangent)` for `.perpendicular`). Falls back to the
   slot entry when no drawn segment exists (hand-built layouts).
   Fixes M1/M2/M3. Faithful path: slot-entry semantics verbatim.
2. **Nil-style rescue** (:86–125): under `stationDotsOnly` for lined
   records, borrow the nearest ancestor record's resolved style
   (same station complex; `iconQuery` follows the borrowed row so
   the Phase S freeze resolves from it); failing that, synthesize the
   default ordinary-dot style (group-4 art, period shield/ring,
   imageScale 1, recordId −1, constant size). Fixes M6 incl. Keikyu
   Shinagawa. Faithful path still drops nil styles.
   `radiusPx/centerPx/centerDirection` recompute from the corrected
   dots, so label icon-centres follow with no `LabelLayout` change.

## U.7 After distributions (logical centres)

| census | dots | p50 | p95 | max | >1 pt | >2 pt |
|---|---|---|---|---|---|---|
| JP z15 cs2 | 9,687 | 0.003 | 0.006 | 0.008 | 0 | 0 |
| JP z14 cs2 | 9,495 | 0.003 | 0.006 | 0.008 | 0 | 0 |
| JP z15 cs1 | 9,687 | 0.003 | 0.006 | 0.008 | 0 | 0 |

All buckets max ≤0.008 pt; along-track max 0.008 pt. Dots +45/+34 vs
before = nil-style rescues (44 class members at z15 canonical reach
the census; Keikyu Shinagawa present at both zooms, dLane 0.003/0.002).
Rendered geometric quad centres (snap + anchor asymmetry, Apple
model): z15 cs2 p95 0.417 pt, max 0.520; z14 cs2 max 0.530; z15 cs1
p95 1.310, max 1.666 — zero >2 pt at every scale.

## U.8 Detail sweep (Task 2)

- **Label anchor vs dot centre — fixed by §U.6(1), no label change.**
  Station labels anchor to `iconCentre = anchor +
  centerDirection·centerPx` (`LabelLayout.swift:141,589-592`), which
  for single-dot markers equals the dot centre. Before: 41 single-dot
  markers (z15) had label-anchor error >1 pt (16 >2 pt), inheriting
  the dot error exactly; 24/141 multi-dot markers had a >1 pt dot.
  After: extents corrected → centre/radius follow. Text offset rules
  (`StationTextOrigin` from icon centre + radius) untouched, clean.
- **Trip endpoint attach — fixed by §U.6, no `TripScene` change.**
  `liveSeparateDotPoint`/`liveMarkerPoint` resolve via
  `RibbonCenterlines.markerMapPoint(preferredLine:)` to the serving
  dot's centre (separateDots; under `stationDotsOnly` every ordinary
  marker is separateDots). Before, serving-line endpoints inherited
  the census errors (hidden lines fell through the guarded
  single-visible fallback to anchor/centre — same |slot offset|,
  max 4.37 pt at 竹下）. After: attach point == drawn lane endpoint
  ≤0.008 pt logical; hidden lines resolve via their now-nonzero
  extent. Fixture-level evidence = census rows (host-trip sample not
  run; `TripScene` resolution is dot-centre-based by construction).
- **Art quad optical centering — measured, NOT fixed (residual).**
  Geometric quad centre ≠ intended centre by `(size/2 − anchor)·s`:
  cs2 (0, +0.5 texel)·s; cs1 up to (+0.5, +1.0) texel — this is the
  RE-proven Apple corner geometry (R-43 §2.1/§5), deviation from
  Apple = 0, measured in §U.7 quadDist. The **disc's optical centre**
  additionally sits north of the anchor point in the shipped art
  (alpha/bbox centroid of value-0 art: cs2 `(W/2, W/2−1)` vs anchor
  `(W/2, W/2)` → −1 texel·s px ≈ −0.45…−0.68 pt; cs1 −0.5…−1 pt).
  A fix belongs in `StationArtwork.anchor` / the renderer's
  `anchored()` (screen-space, needs float anchor for odd-W art) —
  outside this phase's allowed files. Flagged for parent follow-up;
  snap itself is Apple-faithful.

## U.9 Tests

Demo `StationLayoutTests` +2
(`testPhaseUStationDotsOnlyCentredOnDrawnLane` — hidden-member,
no-normal and profile-offset fixtures as vector equalities, each with
faithful-path behaviour asserted unchanged, plus merged-slot sanity;
`testPhaseUStationDotsOnlyNilStyleChildBorrowParentStyle` — parent
borrow + synthesized-default cases). `scene()` gained an optional
`drawn:` segment table (default empty; existing calls unchanged).
Red-verified pre-fix for the drawn-lane cases (extent 0 / direction
(0,0) / entry-offset failures). Tails verbatim:

```
	 Executed 28 tests, with 0 failures (0 unexpected) in 0.060 (0.061) seconds
	 Executed 79 tests, with 0 failures (0 unexpected) in 1.902 (1.902) seconds
```
(`StationLayoutTests` 28 + preserved
`LaneTransitionTests|JunctionLayoutTests|LabelLayoutTests|LabelPlacementTests`
79 total, 0 failures.) JTM TransitCore + RailKit package:
`Build complete!` (both). Census harness: `testPhaseUDotCensus`
z15/z14/cs1 before+after, `testPhaseUNamedKeikyuMita`,
`testPhaseUNilStyleProbe`, `testPhaseUArtCentroid/Dump` — all passed
(temp only).

## U.10 Residuals

- Optical disc-vs-anchor offset ≤1 texel (§U.8) — parent follow-up in
  `StationIconStyle.anchor`/renderer, outside §U files.
- Shimbashi Yokosuka own-lane centring after V's unmerge is
  guaranteed by §U.6(1) but unverifiable until V lands (before-state
  §U.5). 泉岳寺 single-dot-per-slot dedup is STAT-004 semantics
  (lane geometry/spike is W's).
- 44-record nil-style class: dots restored; their **labels** depend
  on the text-style table's own exact-attribute match (unmeasured
  this round; Keikyu/Mita/Yurikamome-Shimbashi names are carried by
  sibling records at the same complexes).
- Production pixel rendering not photographed this phase (harness
  replication is the measurement, as in Phases F–S).
- Fixed-by-U sites for Phase X catalogue: all §U.3 worst-30 sites +
  Keikyu Shinagawa `4305319000529517890`, Mita 三田線
  `4333653245634279358`, Yurikamome Shimbashi `6999706412388778806`.
  Artefacts (temp): `kink-phaseU-z{15,14}-{before,after}.csv`,
  `kink-phaseU-z15-cs1-after.csv`, `kink-phaseU-*.log`.

---

# Phase W — Keikyu Shinagawa dots + Mita spike + remaining-spike sweep

Date: 2026-12-12. JP pack unchanged throughout (railpack
`312f146831d601a1b95783f58a9d7449`, trippack
`aecf2ab0a33caf04de50c7b221a8321b`, verified by MD5 at start and end);
`converter/network.py` untouched (Phase V active on it — mtime during
this round, builder remedies below are report-only for post-V
application). Harness: private copy `kinkharnessW` (temp; the shared
`kinkharness` was contended by parallel Phase U/V builds — crashes
there reproduced only under contention, private copy clean), test file
`PhaseWTests.swift` (temp only). Cross-ref (Phase X): sites fixed here
are marked fixed-by-U/W below; raw Apple tile headings are ground
truth throughout; Yokosuka own-lane/Shimbashi override untouched.

## W.1 Keikyu Shinagawa station dot — FIXED by Phase U, verified by W

Record chain (pack slices z13/z14/z15, harness inventory): the parent
`8473733376304097757` (35.62827,139.73883; lines incl. 京急本線;
node=nil, children=3, minZ=9 maxZ=14) has three children, all
minZ=14/maxZ=100, special=0, mod2=1, supp=0:

| child | id | lines | point (lat,lon) | attrs diff |
|---|---|---|---|---|
| JR (山手線他11) | 1356602880909612980 | 11 JR lines | 35.62827,139.73883 | {5=3,6=225,10=14,37=100,42=3,**58=1**,85=14,163=5,169=9} |
| Keikyu 本線 | 4305319000529517890 | 京急本線 only | 35.62841,139.73825 | JR set **minus 58=1** |
| Shinkansen | 5972500381292543454 | 東海道新幹線 | 35.62904,139.73992 | 37=101, 58=1 |

Diagnosis (pre-U-fix): the Keikyu child's exact attribute-set match
misses the style table at **every** zoom (`style=nil` z13…z21) solely
because of the missing `58=1` key; `StationLayout`'s
`guard … let style` then dropped the record under every mode/zoom
(zone was inside from zL 14.0; minZ=14 matches JR exactly, so zone
alignment was never the blocker; not the line-less-orphan suppression
either — it serves 京急本線， kind=connected, terminus node carries
the slot). Census of the same class at z15 floor 15 (harness):
9,902 distinct lined records, 47 style-nil (14 with a same-slice
parent row by my counting method; U's home-record census: 44/10 —
same population, different slice accounting).

Fix: **Phase U** (`StationLayout.swift:89-115`, both copies
byte-identical MD5 `a9130b6a96c040fd3ede9dc9dbdbdb92`): under
`stationDotsOnly` only, a nil-style lined record borrows the nearest
ancestor's resolved style (iconQuery follows the borrowed row, so the
Phase S freeze resolves from it), else a synthesized default
ordinary-dot style (recordId −1). Faithful path unchanged (still
drops nil styles). Regression:
`testPhaseUStationDotsOnlyNilStyleChildBorrowParentStyle` (demo).

W verification (U sweep rerun on current code, `kinkharnessW`):
Keikyu 品川 PRESENT (transitPill, separateDots,
`dots=京急本線s0h0e0.0d(-1.00,-0.06)`) at every inside-zone zL on
both z14- and z15-tile sweeps (zL 14.0–19.0 step 0.5; zone logic:
inside zL≥14.0, band ≥13.6, maxZ=100 → inside through street
18.5–21.5+); ABSENT only zone=outside (zL≤13.5), exactly JR child's
window. At z13 tiles the record exists (16 targets found) with the
same minZ=14 window as JR.

Transfer geometry (canonical z15 centres, harness): Keikyu dot
(35.62841,139.73825) at its node (extent 0, slot 0, not hidden);
JR dot (35.62827,139.73883) — separation ~54 m (≈1.6 pt at canonical
z15 → overlapping cluster ○, ≈12.7 pt at SELZ 18.5 → distinct
circles); Shinkansen dot (35.62904,139.73992) ~155 m east. Apple
raw nodes are likewise distinct (parent tid …7261 at JR point;
Keikyu child tid 6340990145520492900 offset (−56,+14) m in stage xy)
— no coincidence to force; each dot sits on its own lane node
(Phase U centering), which is Apple's cluster geometry. **No further
layout change.**

Faithful-path residual (catalogue for Phase X): style.pack has no
row for attrs `{5=3,6=225,10=14,37=100,42=3,85=14,163=5,169=9}`.
Remedy is RE-side (add the row via the style-query harness /
`tools/build_style_pack.py` query set), not converter `network.py`.

## W.2 Mita spike (35.64741,139.74809) — pinned-endpoint, builder-side

Chain (pack z15): e15151 Sengakuji→Mita-station node
`869483348566619371` (35.64709,139.74771), then connector e15119
→ node `3842752321232229531` (35.64741,139.74809, ~50 m ENE of the
station node — the screenshot's V arms extend west along e15119),
then e8546 → node `8233662554994448539`. Raw Apple: e15151 == raw
link4057 point-for-point in turns (max 7.2°, identical sequence);
through route is raw4106 from the Mita child node.

Pack vs raw Apple bearings (segment headings, deg):

| segment | pack | raw Apple |
|---|---|---|
| e15119 segs 1–3 (into 7015) | 58.9 / 45.9 / **30.6** | 59.5 / 55.7 / 58.5 (4106 head) |
| e8546 first seg eastbound out of 7015 | **101.4** (then 61.1, 57.2) | 59.5… |
| through-bend at 7015 | **70.8°** | ~0.3° (4057 last 59.8 → 4106 first 59.5) |
| e8546 turn at idx2 (35.64737,139.74833) | 40.3° | ≤7.3° at corresponding arc |

Node `3842752321232229531` sits **13.1 m** off raw4106 seg0
(foot at ~47 m arc from the Mita child node). Rendered follows pack
(e8546 drawn turn at idx2 measured 40.4° vs pack 40.3°; e15119
drawn end bearing ~24–31° vs pack 30.6°), so the §W.3 sweep
(rendered-vs-pack) correctly does **not** flag the chain — this is
pack-vs-Apple deviation, mechanism class **pinned endpoint**
(Phase E residual class; not in the Phase E 19 — new site,
junction of two rel-600 edges e15119/e8546).

Disposition: **catalogued, builder remedy for post-V application**
(network.py was V-active all round; no edit made). Exact request:
in `align_group`'s F7d census, treat node `3842752321232229531`
(z15 level node at 35.64741,139.74809) as a joint-move candidate to
its foot on raw link4106 seg0 (~13.1 m onto the Mita→Daimon raw
segment, arc ≈47 m from Apple node
`5801210273716083512`), covering aligned edges e15119+e8546 under
the existing bend/crossing/hairpin gates; if joint-rejected, slide
clones per Phase E. Predicted: e15119 bearings → ~59° trend,
e8546 head bearing → ~60°, through-bend 70.8° → ~3°, idx2 turn
→ raw ≤7°. Phase X: mark site W-catalogued (builder).

## W.3 Remaining-spike sweep (every-vertex, JP z15)

Method (temp harness `testPhaseWEveryVertexSweep`): every interior
vertex of every (piece, slot) drawn centreline (398,339 vertices
canonical SELZ = tile+1.5; 398,189 street SELZ 18.5) vs pack-raw
turn at the raw vertex nearest in raw arc distance; flag |amp|>25°
or rendered turn >160° (fold). Dedup by link|rep|vertex-coord
(same physical site in spill slices may still multi-count — counts
are flag counts, upper bounds on distinct sites). Baseline
(pre-fix) counts:

| class | canonical | street | meaning |
|---|---|---|---|
| amp>+25 & fold (ren>160) | 65 | 22 | **A: tile-edge penultimate fold** (below) |
| amp>+25 non-fold | 12 | 5 | **B: junction-adjacent first-vertex fold** (below) |
| amp<−25 | 206 | 230 | **C: rendered-straighter** (MOD-3 profile spread, sample below) |
| fold, \|amp\|≤25 | 11 | 11 | D: sharp raw bends rendered sharp — faithful-carried |
| faithful carried | — | 1 | 35.18368 street4 amp +36.4 in this metric (Phase I Apple-model faithful, unchanged) |

Class A mechanism (3 sites dumped end-to-end: e9731#div p1
36.950414,138.801268; e1332 p6 35.778918,140.383293; e4594 p0
35.335300,138.980469): piece ends at a tile edge; its last raw
segment is 0.64–3.10 pt at canonical (seam falls just past a link
vertex); the tile-edge end normal (scaled 1/d ≈ 1.9–2.0× from that
short segment's own tangent) displaces the seam point ~4 pt, more
than the segment length and differently from the penultimate
vertex's interior normal — drawn final segment reverses
(ren ≈179° vs raw ≤5°). Sibling-tangent renderer rule **tried and
rejected** (Phase H-style substitution gated endSegPt ≤4 pt +
siblingDot ≥0.5 + collinearity ≥0.85): folds 76→68 but samples
unfixed (sibling dot <0.5 at shallow horizontal seams) and 6 new
bends 34–79° created; reverted — `JunctionLayout.swift` restored
byte-identical to Phase I-1 (MD5 `3d8bda1f58325b4df1afea211c730c2c`,
both copies, verified 14:54; superseded 15:09 by Phase V's
Yokosuka-override edit, both copies now `4fcde26c3eacc927fa897e1b06b67c13`
— no W code in either). Builder remedy for post-V: in level piece generation,
snap a tile-edge clip point to the nearest link vertex when the
resulting edge segment is <0.005 tu (eliminates short end segments
at the source; class A+B both). Renderer alternative (seam-point
agreement redesign) not proven safe this round.

Class B sample (e392 p0, 37.757348,140.459773, ren 159.6° raw 5.7°):
junction-end piece whose first raw segment is 0.45 pt; junction
normal × offset +4 pt rotates the drawn first segment ~180° at
vertex 1 (prof=false, so Phase I-1C's profile revert does not
apply). Same short-segment family at junction ends; same builder
remedy (snap/drop sub-pt first segments at junction ends in piece
generation), catalogued.

Class C sample (e8545#div p18, 35.656915,139.750454, ren 0.7° vs
raw 71.1°): MOD-3 profile samples spread the raw corner over the
offset ramp — rendered straighter than Apple trend, **not a spike**;
catalogued, no user-visible kink; remedy would be Phase I-1C-style
scoped revert only if a corner-cut complaint appears.

Mita site in this list: **no** — rendered-vs-pack is clean on the
whole Asakusa chain (e15151/e15119/e8546 amps ≤25 at canonical and
street); the spike is pack-vs-Apple (§W.2), disposition builder.

## W.4 Files, tests, builder-change requests

Net code change by W: **none** (JunctionLayout experiment reverted
byte-identical; StationLayout fix is Phase U's, verified §W.1).
Packs MD5 unchanged (above). Demo targeted
(`swift test --filter "StationLayoutTests|JunctionLayoutTests|RailMerge"`):
```
	 Executed 52 tests, with 0 failures (0 unexpected) in 0.067 (0.069) seconds
```
(incl. Phase U centred-dot + nil-style-borrow tests, L9–L16
fixtures.) Follow-up `--filter "MergeTests|LaneTransitionTests|LanePathTileTests|RibbonMeshTests"`:
35 pass; `LanePathTileTests.testPerTileProfilesEqualWholeLevelAndAreContinuous`
fails 4 asserts (z9/z10 node n0167 大江戸線） — **pre-existing, not
W**: test file untouched since Dec 2, pack MD5 unchanged, and at
test start JunctionLayout bytes were Phase I-1 MD5 `3d8bda1f…`
(Phase V's 15:09 Yokosuka-scoped edit is line-scoped to 横須賀線
fids, unrelated to 大江戸線 n0167); flagged for parent (stale
whole-level profile expectation vs Phase H/I seam rules).

Builder-change requests for post-V application (exact):
1. **Mita pinned node** `3842752321232229531` → joint/slide onto
   raw4106 seg0 foot (§W.2) in `align_group` F7d scope.
2. **Short edge segments**: level piece generation — snap tile-edge
   clip points to nearest link vertex when edge segment <0.005 tu,
   and drop/snap sub-pt first segments at junction ends (classes
   A+B, §W.3; canonical counts 65+12 flag sites, street 22+5).
3. **style.pack row** for Keikyu Shinagawa attrs
   `{5=3,6=225,10=14,37=100,42=3,85=14,163=5,169=9}` (RE tooling,
   §W.1) — faithful-path dot parity.

Artefacts (temp): `kink-phaseW-keikyu.log` (+`-afterU`),
`kink-phaseW-mita{15,14,13}.log`, `kink-phaseW-sweep15{,street}.csv`,
`kink-phaseW-sweep15-after{,2}.{log,csv}` (rejected-rule census),
`kink-phaseW-piece{1..5}.log`, `kink-phaseW-mita-piece.log`,
`kink-phaseW-demo-tests{,2}.log`.

---

# Phase V — Yokosuka own lane (Shinagawa–Tokyo) + Yurikamome Shimbashi errors

Date: 2026-12-12. Two named-place user directives. (1) Yokosuka Line must be its
OWN line Shinagawa→Tokyo (Takanawa Gateway/Tamachi/Hamamatsucho/Shimbashi/
Yurakucho/Tokyo; no station at Takanawa Gateway/Tamachi — lane only there), not
merged into the main JR corridor, with a Shimbashi Yokosuka station dot on the
underground alignment. (2) Yurikamome near Shimbashi "has a lot of errors":
catalogue vs N02 + Apple, fix per proven cause. User override (Phase X
cross-ref): Yokosuka own lane + Shimbashi dot stand even where Apple data
suggests merging; Apple raw headings remain ground truth elsewhere.
Pack at start: railpack `312f146831d601a1b95783f58a9d7449`, trippack
`aecf2ab0a33caf04de50c7b221a8321b` (re-verified). Harness: temp
`phaseVharness` (isolated from kinkharness while Phase U/W edited it) +
Python analysis in temp (`phaseV-*.py/log`). JunctionLayout F/I-1 logic
untouched except one additive per-link scoping block (§V.2); StationLayout
untouched (Phase U owns dot placement).

## V.1 Issue 1 diagnosis (numbers)

Line records (pack `312f1468…`, z15 canonical harness): Yokosuka idx178
`apple:4961745508005500370`, system 50, rgba (8,137,70,255) → colourKey
(0,63,15), group53 68, attr50 732, routeType 100, minZoom 5. Narita Express
idx121, Yamanote 184, Keihin-Tohoku 176, Tokaido 166, Ueno-Tokyo 145, Joban 177
and the JR service records (124/125/139/151/164/144/153) are ALL system 50,
identical rgba, group53 68. Style quad from StylePack at z15 and z14 floors
(mergeTypes 0–3): record 3591, sameSysColor=1, sysThresh=10, group=1,
groupThresh=1, fill 2.50pt@z15 / 2.20@z14, spacing 1.50, sortKey 58 — identical
for every system-50 line. No per-line style distinction exists to exploit;
the merge quad is Apple-faithful. (Yurikamome idx612 for reference: sys144,
g53 −1, rec3625, fill 3.00.)

Rendered slots before (harness, z15 canonical, every corridor slice
Shinagawa→Tokyo): on **all 24** z15 links carrying 178 — 9 tunnel-only links
([121,178]: e10196#div, e10196#div2, e10212#1, e10212#div, e10212#div2,
e10212#div3, e10212#r2#1, e10212#r2#2, e10212#r3#1) and 15 surface corridor
links (13–14 relations) — slots = [121] only, slotOffset 0.00, totalWidth
2.50, Yokosuka mergeType 1, hidden=1, representative 121. Cause, exact:
`RailMerge.swift:62-67` pass 1 groups by (system, colourKey) — 178 and 121
share both on every corridor link. (Pass 2 would also merge the surface
links: 13–14 present system-50 members > sysThresh 10, RailMerge.swift:68-73;
pass 3 group53=68 count>1, :74-79. PackTile.mergeGroups agree:
[[121,178,…]] per link, network.py:2010-2022 candidate groups.)

Apple reference: RE `R1-MERGE-SPLIT.md:65` — 田町–品川 is one JR East link
with 13 relations incl. 横須賀線; `:190` system-174 JY/JS/JA pass-1 merge;
`:229` pass 1 does all JP merging. `G-SMOOTHING-CURVES.md:314` parallels stay
separate links at z11+, merge ≤z10. Apple z15 raw tiles (store
`15-2910{3,4,5}-1290{3..7}.json`, relations field): separate [121,178]
underground links exist ONLY north (node 12752490791016149506 → Tokyo-Yokosuka
node 14116540697584424828 at (35.68205,139.76582), via (35.67515,139.76247));
south of Shimbashi Apple puts 178 only on surface corridor links
(15192981315923865413→5778992122972751233→12752490791016149506…). The pack
(N02-sourced edges e10196/e10212) already carries distinct tunnel geometry
through the whole section at z11–z15 (9 links above; offsets from surface:
Yurakucho ≈62 m west, Hamamatsucho ≈81 m east, Shimbashi Yokosuka node
(35.666205,139.75873) ≈52 m east of JR main node (35.66639,139.75820)) — the
collapse is renderer merge-grouping, not builder geometry. Builder step
named: none for geometry; relations on surface links carrying 178 come from
Apple link relations (Apple surface links list 178 too, above).

External (secondary): Wikipedia "Yokosuka Line" — runs underground between
Tokyo and Shinagawa parallel to Tokaido/Yamanote/Keihin-Tohoku, opened
1 Oct 1976; JRailPass likewise. Parent-supplied tunnel-km structure:
Marunouchi 0–0.387 km, Yurakucho 0.395–1.616, Shimbashi box 1.633–1.954
(track spacing 12.2–13 m, R400), Shiodome 1.954–2.772, Hamamatsucho
2.787–3.947, Shibaura 1/2 4.024–5.936, surface from 6.212 — alignment
deviates from surface corridor south of Shimbashi, matching pack e10212
geometry (81 m east at Hamamatsucho). OSM Overpass query attempted (406);
not used — N02 pedge geometry + Apple headings already adjudicate link
identity. Conflict note: Apple tile relations suggest merging south of
Shimbashi; user override wins for slot assignment (§V.2), Apple geometry
geometry wins for the lane path (tunnel links, not a surface slot).

Shimbashi station records (pack): JR main child `667586992925245475`
(node (35.66639,139.75820), lines [125,145,166,176,177,184] — no 178),
Yokosuka child `6950877782217807409` (node (35.666205,139.75873), lines
[178] only), parents `7771166025931480680` / `2883389403456567786`. Apple:
Yokosuka-only node `5778992122972751233` at (35.66635,139.75816) lines=[横須賀線]
beside surface-only `14510660464510759823` at the same point. Before fix
(dotsOnly=true harness): Yokosuka child dot existed, slot 0, extentPx 0.00,
centre = node point on the (single, Narita-representative) tunnel lane —
present but not on a Yokosuka-owned lane; surface-corridor links carried
178 only as a hidden pass-1 member.

## V.2 Issue 1 fix (renderer, per-link scoped user override)

Three files, both TransitCore copies byte-identical (MD5 below):
`Types.swift` — `MergeLineInputs.separateLane: Bool = false` (new init
parameter with default; all existing call sites unchanged).
`RailMerge.swift` — separateLane lines are excluded from pass 1/2/3 member
lists (pass1 filter, pass2 filter, pass3 filter; single-record fast path
guarded too): type 0, hidden=false, representative=self, never a group
representative for others.
`JunctionLayout.swift` — in the per-link merge loop only (steps 1–2): set
separateLane for the Yokosuka feature id iff (a) present records ⊆
{Narita Express `apple:6548469389472684072`, Yokosuka
`apple:4961745508005500370`} by GraphLine.id, (b) records contain Yokosuka,
(c) link geometry passes through lat 35.615–35.695 × lon 139.730–139.785
(Shinagawa–Tokyo incl. throats). Scoped here because the rule is per-link
(geometry + relation set), inexpressible in RenderCoordinator's per-line
mergeInputs closure. No F/I-1 slot/normal/adoption logic changed; no
RenderCoordinator change. MD5s: Types `7ddb38ae9c77ff0e26e1600ee2adae99`,
RailMerge `6727657859eda1eefe0bbf9e4db290c3`, JunctionLayout
`4fcde26c3eacc927fa897e1b06b67c13` (demo = JTM copy each).

Changed-merge census (every corridor whose slot assignment changes):
tunnel-only links in corridor — z15/z14/z13/z11 (new pack, §V.5): 10 links
[e10212#1, e10212#r2#1, e10212#r2#2, e10212#r3#1, e12554#div, e10196#div,
e10196#div2, e10212#div, e10212#div2, e10212#div3]; z10: 5 [e10196#1,
e10212#1, e10212#2, e10212#3#1, e10212#3#3] — e10212#3#2 unchanged at z10
(its relations include 東海道新幹線 after corridor merge, so the subset
scope does not fire). Before: slots [Narita] offset 0.00 totalW 2.50,
Yokosuka hidden type1. After (harness z15): slots [Narita, Yokosuka],
offsets [−2.00, +2.00], totalW 6.50, Yokosuka type0/hidden0/rep=self/slot1,
Narita type0 (pass2 count 1 ≤ 10). Every surface corridor link verified
unchanged (slots [Narita] only, Yokosuka still hidden type1 on surface
geometry — the shared-geometry stretches e14985#2 (Yurakucho–Shimbashi)
and e8439#1/#2 (Shimbashi–Hamamatsucho) keep the single merged ribbon on
the surface polyline, which is also the tunnel's plan position there per
Apple/package above; junction adoption at fork nodes is JunctionLayout's
existing logic, untouched). Shimbashi Yokosuka dot after: line Yokosuka
slot 1, extentPx 4.00, centre (35.66620,139.75870) 2.7 m from anchor,
laneDist 0.0 m to its own lane (piece rep = Yokosuka) — centred on the
underground lane; centering verification proper is Phase U's (dot landed
on slot1 lane in harness measurement).

New demo test `MergeTests.testPhaseVSeparateLaneNeverMerges` (3 records:
separateLane member stays own slot type0 while siblings merge type1;
single-record thresh-0 case stays type0).

## V.3 Issue 2 diagnosis — Yurikamome error catalogue (point-by-point)

References: (a) N02 graph — Yurikamome = 東京臨海新交通臨海線 (line 20,
operator ゆりかもめ); pedge 2857 (pnode1932 (35.66612,139.75896) → pnode1928
(35.63833,139.75787), 77pts, sections 21002–21012), pedge 2858 balloon
self-loop at 1928, pedge 2859 east. (b) Apple basemap black-line data: NOT
in captures — transit payloads in `runtime/realdata-zoom/_store/z15/*.vmp4`
contain only transit chapters {0x1,0xa,0xb,0xd,0x80,0x81,0x82} (0x81 =
transit network sections, validate_vmp4_writer.py:73ff,394-403); no road/
basemap chapter is decoded anywhere in the repo. Used N02 + Apple transit
links as reference instead, per task fallback. Apple z15 chain (tiles
29105,12905/12906/12907/29104,12908/29106,12908): nodes 7559790545258531064
Shimbashi terminus (35.66552,139.75953) ←1532054813533043875
(35.66493,139.76070) ←81996652012515427 (35.66398,139.76093)
←13463353667100553886 Shiodome (35.66295,139.75998) ←15577808658696448065
←4324230890963230226 ←4222754692571835065 ←470592286435892557 Take-shiba
(35.65399,139.76190) ←6481076197549871345 Hinode ←1443536137752549617
Shibaura-futo ←7749116427831811486 (balloon loop south, then east).

Pack chain (z15, pre-fix): e12351 10034(6999706412388778806 Shimbashi
terminus)→10035(5487049342283677504), e12352 stub 10035→10036
(4896529437621407604), e12353 10037(336530418745959077)→10036 (59pt merged
chain), e12354, e15114, e12355, balloon e12356+e12591 (10040↔10041),
e12357 10040→10042 Daiba.

- **E1 (the Shimbashi error, proven)**: pack e12351 points [0..14] =
  terminus (35.66552,139.75954) → SE curve → (35.66380,139.76086) →
  [14] (35.66298,139.76008) = endpoint node10035 point in the INTERIOR;
  then [15..21] retraces north to (35.66529,139.75999), [22] returns to
  [14]. Turn at [14] = 132° (seg[13]→[14] bearing 218° vs seg[14]→[15]
  350°); tail points 73–87 m from the nearest Apple 612 segment (max
  86.6 m at [16] (35.66411,139.75985)); truncated [0..14] max 6.5 m from
  Apple, bearings 122°→218° matching Apple idx8 reversed (122°) and idx7
  reversed (217°). Provenance: stage 04c e12351 clean (13pts, no retrace);
  `align_group` isolated repro clean in all link orders ([8,0,7], reversed,
  singles); `extend_terminal_to_apple` simulated for node6999→Apple7559
  clean (best link 4195, prepend only); matched Apple links for e12351 in
  stage-02 are 4189/4194/4195 with hits 8/8/6 < min_hits 9 (wide-shed
  fallback at pipeline.py:4764 likely re-adds them at level time). But
  `converted/japan/network.json` e12351 lonlat already ends
  […, (35.66298,139.76008) b_pt, (35.66552,139.75954) a_pt] (19pts) —
  the retrace is introduced between stage 04c and network.json, in
  assemble-stage station handling (the only xy-mutating stage between;
  exact sub-step not isolated — candidates simulated clean above, stated
  honestly). Census: 13 source edges nationwide end […,b_pt,a_pt] with
  a≠b and endpoints coincident 0.0 m (all a-side stations: 吉原, 新宿,
  成田空港, 宮崎空港, 鹿児島中央, 高崎, 新静岡, 長野, 下高井戸, 大井町,
  富士山, 田原町, 新橋) in the pre-rebuild package; 34 in the rebuilt
  source (new captures). Pack manifestations pre-fix: 5 interior-retrace
  loops (e12351, e6870, e3299, e1998#1, e226).
- **E2 (not an error)**: duplicate nodes 10035/10036 (7.4 m apart) + 2pt
  stub e12352 — by-design `move_station_node` split of stage e12352 at the
  Apple1346 foot (pipeline.py:3953ff,4568); Shiodome record node = 10036 on
  track. Geometry ≤4.6 m from Apple.
- **E3 (not an error)**: Apple junction nodes 1532/8199/1557/4324/4222
  merged into long pack links — geometry faithful: e12353 max 5.2 m /
  mean 1.1 m to Apple 612; e12354/e15114 0.0 m; e12355 max 7.1 m (endpoint).
- **E4 (not an error)**: balloon loop e12356+e12591 vs Apple link
  7749→1443 loop pieces + N02 pedge2858: mean ≤0.3 m, max 7.1 m at the
  shared node. Pack splits the loop at mid node10041 — topology equivalent.
- **E5 (residual, out of Shimbashi scope)**: e12357 (10040→Daiba 10042)
  max 181.4 m / mean 42.9 m to Apple 612 segments near Daiba — catalogued,
  not fixed here (separate diagnosis needed; 3.5 km from Shimbashi).
- No new crossings introduced by E1 fix: truncated e12351 stays within
  6.5 m of Apple chain; tail removal only deletes the loop.

## V.4 Issue 2 fix (converter retrace guard, JP level path only)

`converter/network.py` `level_source` (after endpoint forcing + dedup,
before link append): if ea≠eb and len≥4, find first interior vertex within
2.5 m of the b endpoint whose turn is >120° (reversal) and truncate
`ded = ded[:i] + [ded[-1]]`. Head-side retraces deliberately untouched
(e3299 Kurobe Gorge out-and-back: head truncation would delete its bends —
exact residual). Benign endpoint clusters (e1998#1 turn 34°, e226 turn ≤5°)
below the turn gate, untouched. Simulation on pre-fix pack (mirror of the
guard): fires z15 e12351 (tail 14/23), e6870 (tail 14/21); z14/z13 same
two; z11 same two; z10 e6870 only. Post-rebuild pack census: interior
retrace loops remaining = e1998#1 (benign cluster) and e3299 (head
residual) only; e12351 now 15pts terminus→Shiodome clean, e6870 7pts.

## V.5 Rebuild, counts, MD5s, tests

Converter changed (guard) → JP package rebuilt via pipeline's own driver
(`convert.convert` nationwide → `japan.package`, temp driver
`phaseV-rebuild-driver.py`, 558 s), then both packs together via
`scripts/build.sh japan` (same generation). Disclosure: counts drifted
vs the 13:00 package (lines 706→710, links 10446→10427, stations
9959→9958, z15 nodes 10713→10813, links 10857→10965, vertices
416691→364584) — Phase X captures landed in the realdata-zoom store
between rebuilds (Yokosuka index 178→177, Narita 121→99, Yurikamome
612→616 in the new pack; scoping is by featureID so unaffected). This
drift is capture-driven, not guard-driven (guard fires on 2 links).

| artifact | Phase I-2 MD5 | Phase V MD5 |
|---|---|---|
| `japan.railpack` | `312f146831d601a1b95783f58a9d7449` | `f5f4eb872767df8a2789f498d2eeb6db` |
| `japan.trippack` | `aecf2ab0a33caf04de50c7b221a8321b` | `7a1e476217952cf4c1db6e6868c769dc` |
| taiwan/hk/mo.railpack | `ac712102…/37c2483d…/1f6f375b…` | unchanged |

Level counts (new package): z15 10813/10965/364584 vertices; z14
10813/10965/322787; z13 10810/10962/270103; z11 10809/10961/123261; z10
11132/11685/90719; z9 10839/11388/68023; z7 9785/10262/38973; z5
3321/3452/9902; z3 269/265; z2 264/260. railpack 11246623 bytes /
52411 tiles; trippack 2765612 B (build.sh log). TW/HK/MO railpacks
byte-identical (md5 re-verified above).

Tests (verbatim tails):
Converter `test_align_station.py`:
```
Ran 23 tests in 0.011s

OK
```
Demo targeted (`swift test --filter "MergeTests|JunctionLayoutTests|LaneTransitionTests|MOD1Tests|JapanPackTests|TripPackTests"`):
```
	 Executed 24 tests, with 0 failures (0 unexpected) in 0.008 (0.008) seconds
	 Executed 5 tests, with 0 failures (0 unexpected) in 1.527 (1.527) seconds
	 Executed 10 tests, with 0 failures (0 unexpected) in 1.249 (1.249) seconds
	 Executed 10 tests, with 0 failures (0 unexpected) in 0.003 (0.003) seconds
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.322 (1.323) seconds
	 Executed 61 tests, with 0 failures (0 unexpected) in 4.781 (4.784) seconds
```
Demo station/coordinator (`StationLayoutTests|StationIconStyleTests|CoordinatorTests`):
```
	 Executed 17 tests, with 0 failures (0 unexpected) in 0.130 (0.131) seconds
	 Executed 19 tests, with 0 failures (0 unexpected) in 0.135 (0.136) seconds
	 Executed 28 tests, with 0 failures (0 unexpected) in 0.007 (0.008) seconds
	 Executed 64 tests, with 0 failures (0 unexpected) in 0.272 (0.275) seconds
```
JTM TransitCore: `Build complete! (2.10 sec)`. Harness (temp
`phaseVharness` PhaseVTests + PhaseVMarkers): all passed; tunnel slots
[−2.00,+2.00] totalW 6.50, Shimbashi Yokosuka dot slot1 laneDist 0.0 m,
Yurikamome Shimbashi dot slot0 laneDist 0.0 m.

Residuals (exact): e3299 head retrace (Kurobe Gorge, source-level
out-and-back, untouched by design — needs its own diagnosis); e12357
Daiba deviation (max 181 m, §V.3 E5); 34 closed-loop source edges in
rebuilt network.json (assemble append class — pack guard truncates the
tail-reversal manifestations; head manifestations like e3299 remain);
z10 e10212#3#2 tunnel piece stays merged (relations include Shinkansen);
production pixel rendering not photographed this round (slot/dot numbers
are harness measurements on the rebuilt pack at canonical z15).

Artefacts (temp): `phaseV-*.py/log` (explore, pack-geo/levels, apple
corridor/yuri, n02, stages, repro, census, guard-sim, compare),
`phaseVharness/` (PhaseVTests/PhaseVMarkers), `phaseV-rebuild.log`,
`phaseV-buildjapan.log`, `phaseV-after.log`, `phaseV-demo-tests{,2}.log`,
`phaseV-jtm-build.log`. Repo hand-edits: demo+JTM `Types.swift`,
`RailMerge.swift`, `JunctionLayout.swift` (byte-identical pairs),
demo `MergeTests.swift` (+1 test), converter `network.py` (level_source
guard), regenerated `converted/japan/package/` + stages, demo
`build/japan/japan.{railpack,trippack}`, this report (§§V appended).
