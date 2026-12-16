# Phase X — Full Japan Apple transit-tile pull + full line comparison + error catalogue (2026-12-12)

New doc (not appended to `junction-kink-audit-2026-12-12.md`, which parallel
dispatches U/V/W are appending to). Measurement-first round: no converter
(`network.py`, V-owned) or `StationLayout.swift` (U-owned) edits; every
remedy below is catalogued for follow-up application unless stated.
Pack under test: JP `railpack 312f146831d601a1b95783f58a9d7449` /
`trippack aecf2ab0a33caf04de50c7b221a8321b` (demo `build/japan/`),
sliced from converted level network
`apple-maps-rail-re/examples/real-data/converted/japan/package/levels/`
(13:17) by the converter's own `_pieces` slicing (`network.py:2368`,
midpoint tile assignment) — tile enumeration below replicates that
slicing exactly, so "pack tiles" here are the converter package tiles
the railpack is built from.

User overrides excluded from the error catalogue (verified implemented,
§X.5): (1) Yokosuka own lane Shinagawa–Tokyo + Shimbashi dot;
(2) `stationDotsOnly` plain dots; (3) Phase S dot-size freeze;
(4) transit-mode basemap dimming 0.30.

## X.1 Data provenance — real VMP4 payloads, mode verdict (empirical)

All geometry in this phase comes from **real GeoServices VMP4 transit
tile payloads** (tile set 37), fetched through this Mac's GeoServices /
geod (`GEOTileLoader loadKey:` via the existing
`runtime/realdata_tile_probe --tiles` path, `PROBE_CLIENT=1`
GEOMapFeatureAccess client with `allowNetworkTileLoad`, options=2) and
decoded with the existing `runtime/vmp4_json` decoder (GeoServices'
own `-[GEOVectorTile initWithVMP4:…]` path). Screenshots/pictures were
never used as geometry input anywhere in this phase.

**Verdict: the store IS transit-mode tile data. Mode does not change
the tile payload.** Three empirical legs:

1. **Key structure (code).** The transit tile key
   `GEOTileKeyMake(x, y, z, 37, 2, 0, 2, 0)` (`runtime/native_tile_batch.mm:62`;
   handbook DATA-016) carries tile set 37, size 2, scale 0, class 2 —
   **no Explore/Transit mode field exists in the key**. Mode is a
   style-sheet matcher axis (`65549` overlayType=2 Transit, Phase T
   §T.1), applied client-side to whatever set-37 payload is fetched.
   `realdata_zoom_probe.mm` builds keys by copying a geod-produced
   `findTransitLinksNear` base key and replacing only z/x/y
   (`makeKey`), self-checked against 400 geod keys.
2. **(c) Maps-app Transit-view tiles vs store (byte hashes).**
   `runtime/maps-app-capture/tiles/37/` holds payloads geod streamed
   while Maps.app was driven through viewports in Transit view
   (`drive_maps.py`; `REPLAY-REPORT.md`: "Tile sets in Transit view …
   37 TRANSIT"), recovered via the existing
   `maps_tile_replay.mm` cache replay. Overlap with the by-key store:
   z10 36/36 identical, z11 56/56, z14 266/266, z7 16/18 byte-identical
   (the 2 differing z7 payloads — China tiles (106,54)/(107,55) — are
   generation variants: decoded link geometry identical for (106,54),
   counts identical for (107,55); see §X.1 table in the artefact
   `mapsapp-hash-overlap.json`). Named examples (sha256[:16]):
   z14 (14551,6453) `4bee4131e76c0901` identical in both;
   z14 (13386,7147) `fb396a115141fb94`; z11 (1672,893) `cbf22f6d627c565c`.
   Maps.app itself only ever requests z7/z10/z11/z14 transit tiles
   (never z15, REPLAY-REPORT), so (c) at z15 does not exist to sample —
   legs 1+3 cover z15, leg 2 covers the same tile set at every zoom
   Maps actually requests.
3. **(a) fresh by-key fetch vs (b) store (same tiles, this session).**
   Fresh probe fetch of z15 (29105,12903), (28717,13012),
   (29248,12031), (28255,13134), (28873,12789): 3/5 byte-identical;
   the 2 byte-differing tiles (Tokyo: +1 bus line record and relation
   ordering, Osaka: one non-endpoint station-node variant ~5 m) are
   **decoded-link-geometry identical** (all link sections and relation
   line names equal after ordering; verified with `vmp4_json` on both
   payloads). These are cache-generation record-ordering differences
   between fetch lanes, not mode differences — both fetches used
   mode-less by-key GeoServices paths. Enlarged 16-tile sample across
   Japan: §X.1.3 table (`provenance.json`).

Consequently every tile used in §§X.2–X.4 — the pre-existing store
tiles (origin lanes: gap-batch, tokyo-expanded, lanec-*, R-46, etc.,
all by-key/`findTransitLinksNear` GeoServices fetches) and the Phase X
pull (probe `--tiles`, same path) — is the same set-37 payload Maps
Transit mode renders. No provenance mixing: one payload family, one
decoder. If leg 3's enlarged sample had shown mode-specific geometry,
the pull would have been re-done with mode parameters — it did not.

`native_tile_batch` by-key note: with client `com.apple.Maps` /
options=1 it returns cache-only results here (`loadTiles … is not
allowed to use the network` for uncached tiles, verified this session
on 4/5 sample tiles); the probe path above (GEOMapFeatureAccess
client, network allowed) is the working by-key fetch and is the path
the store itself was built with (`gap_capture.py`).

## X.2 Coverage pull (Task 1)

(FINAL NUMBERS after pull completes — see artefact `coverage` outputs.)

- Enumeration: converter `_pieces` tiles at z15 (segment-midpoint tile
  assignment, `network.py:2368`) = **30,303 tiles** (railpack report
  says 30,318; Δ15 = writer context/station tiles — see §X.2 note);
  z14 = 14,095 (exact match with report).
- Store before pull: 6,799 z15 tiles (14,095-tile z14 store: 343).
- Pull: temp driver replicating `gap_capture.py` exactly (probe
  `--tiles`, batches of 40, `vmp4_json` decode, `_store` layout,
  `realdata-index.json` append) under `lockf -k runtime/.capture.lock`,
  chunks of 3,000. (The stock `gap_capture.py` crashes at its index
  step in this tree — `relative_to` across the
  `apple-maps-rail-re -> JTM/apple-maps-rail-re` symlink — after
  writing tiles; the temp driver resolves `RT` and otherwise copies
  its steps verbatim. Its 200-tile test run this session landed in
  the store and was reconciled into the index by the driver.)
- Chunk incident: plan-z15-02 was SIGTERMed after 240 tiles
  (rc=143); its tiles were index-reconciled by the next chunk and the
  remaining 2,760 are re-pulled in the completion pass (driver filters
  `in_store`, so re-runs are idempotent).

## X.3 Full comparison (Task 2) — matcher and aggregates

(FINAL after full pull — matcher: pack level links vs stitched raw
Apple links, 1-to-many path extension along shared node ids, fid-seeded
plus geometry-only seed; metrics per link: symmetric point-to-polyline
max/mean deviation, per-end foot distance, endpoint deviation, heading
diff; junctions: per-incident-link foot at the shared node; stations:
pack station position vs nearest same-name raw Apple node.)

## X.4 Error catalogue (Task 3)

(FINAL table after full run.)

## X.5 Overrides verification + known-fixed cross-check

(FINAL.)

## X.6 Artefacts, tests, ownership

Temp dir: `/private/var/folders/rv/5lcwz9x15x77g62q_68lw9w40000gn/T/opencode/phaseX/`
(links.csv / junctions.csv / stations.csv / unmatched_raw.csv per run,
worst200.csv, perline.csv, provenance.json; harness scripts in
`scripts/` there). No source files edited this round except the tile
store + `realdata-index.json` appends from the capture driver and this
report (ownership check at application time in §X.6 final).

## Final JTM iOS comparison and corridor corrections, December 12

This run supersedes the preliminary pack numbers and unfinished tables above.
The simulator bundle contains the paired Japan railpack (MD5
6486d5b3455f0365164209014d3fe350) and trippack
(1c238376d6edea4bce45cf2bf468dc89). Both compared byte-for-byte equal
to the outputs of `transit-style-test-app/scripts/build.sh japan`.

### Scope and evidence

The reference is decoded Apple transit link geometry and service relations
from VMP4. JTM still combines those inputs with N02 railway data. Coverage
includes every tile crossed by the rebuilt Japan display network, its
vertices, nodes and station locations at the five captured zooms. Both
binary and decoded files were present for all 45,975 keys.

| Zoom | Keys | Check |
|---|---:|---|
| 15 | 30,306 | Full link geometry and station matching |
| 14 | 14,089 | Full link geometry and station matching |
| 11 | 1,130 | 697 of 710 service IDs shared at least one tile |
| 10 | 429 | 678 of 687 service IDs shared at least one tile |
| 7 | 21 | 594 of 603 service IDs shared at least one tile |

This footprint can miss Apple-only corridors outside the JTM network.
Tile contents alone cannot establish how Maps draws every zoom or label.

### Changes and checks

The Japan display builder feeds both writers the same ordered records.
Zoom levels 11, 13, 14 and 15 retain the two unmerged N02 tunnel paths.
Narita Express shares Yokosuka's tunnel. The separate Shinagawa platform
lies halfway between the JR and Shinkansen longitudes and joins the
existing southern node about 310 m away. This is a display override.
Physical routing was unchanged.

At Mita, tile 15/29104/12907 supplies separate Asakusa and Mita sections.
The former shared section e8546 and Asakusa approach e15162 both measured
0.00 m maximum vertex distance at z15. At Ginza, tile 15/29105/12904
removed a Marunouchi overshoot. The western approach e15040 improved
from 10.58 to 0.12 m at z15 and measured 0.27 m at z14.

The focused station test passed with a scaled end normal. TransitCore
measured both Yokosuka dots 0.0 m from their drawn lanes at z14 and z15
using the simulator bundle. At z14 Shimbashi uses the child platform base
52.1 m from the parent's anchor. These are renderer geometry measurements.
No device screenshot comparison was performed in this run.

### Open discrepancies

All 10,959 links at each detail level were compared. Three dedicated
Yokosuka override links were excluded from flags. Of the remaining
10,956 links, 57 were unmatched at z15 and 56 at z14. The union contains
667 review candidates across both levels. A flag indicates an unmatched
path, no shared service ID, or at least 20 m deviation in either measured
direction. Reverse distances cover the matched interior. Path stitching,
generalization, and terminus choices can produce false positives.
Review coordinates are sample points along the links. Large discrepancies
at both zooms include Tohoku Main e10501, Geibi e5725#r2#2 and Kisei e5565.

Evidence directory on the external drive

`/Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor`

Use links-z14.csv and links-z15.csv for the final merged measurements,
including the Ginza and boundary rechecks. review.csv combines both zooms,
lines.csv covers all 710 detail records, and overview.csv compares lower
zoom tile membership. station-review.csv flags unmatched or displaced
same-name stations over 25 m, excluding Tokyo, Shimbashi and Shinagawa
in the override area. Multiple records can represent one complex.

### Yurakucho crossing follow-up

The next simulator build contains Japan railpack 9fec2ca6cd01cc2e84f356d0fc1cd11c
and trippack 3f16c74e4cb0ee4ce8a2b044174978e6. Both matched the build outputs.
The previous comparison describes the preceding generation.

The z15 Yurakucho Line deviated 8.8 m at a shared JR crossing even though the
approaches matched Apple's transit segment within 0.1 m. Tile 15/29105/12903
shows one straight segment. The display now uses independent vertices for
the two routes. Physical routing and the Yokosuka override remain unchanged.
Local corrections apply to the four display levels from z11 through z15.

| Site | Through route | z15 turn after correction |
|---|---|---:|
| Yurakucho | Yurakucho Line | 0.00° |
| Uchisaiwaicho | Mita Line | 0.13° |
| Narimasu | Tobu and Metro corridor | 0.99° |
| Shinjohara | Tokaido Main Line | 0.63° |
| Abeno | Tanimachi Line | 1.74° |

The z15 scan compared immediate turns with chords sampled up to 380 grid
units along each arm. It flagged shared-service joins at least 25° sharp,
at most 35° wide and at least 15° different. Interior vertices used 30°,
under 30° and at least 20° difference. Junction candidates dropped from
110 to 104. With 57 interior candidates, 161 rows cover 155 coordinates.
In sharp-bends.csv on the external drive, review_first selects ten locations
where the best nearby Apple section sharing a service ID was at least 4 m
from the vertex and within 3 m of samples up to 180 units along each arm.
This is a review heuristic. A real fork can connect different Apple sections.
Some sharp turns also occur in the captured Apple geometry.

The bundled TransitCore check measured 11 dots across eight station records
at each of z14 and z15. All were 0.0 m from their rendered lines at the
reported precision. See crossing-stations-z14.log and crossing-stations-z15.log.

### Ginza and station approaches

The running Catalyst app still used f5f4eb87… when checked. The new
JTM-Ginza Catalyst build and iOS simulator build both contain railpack
b88da422a5a06a50eaf6deb44aff12d4 and trippack 796dede3547de538110e18e933161eb5.
Both pairs matched the Japan writer output byte for byte.

The western Marunouchi approach had a residual reversal at zoom 10.
Tile 10/909/403 supplies its correct first segment. At zoom 15 the peak
turn within 450 grid units of Ginza is now 10.0° versus 97.6° in the
original converter output. Visually confirmed in the new Catalyst window.

The approach scan counts the largest internal turn over 42° per station
node and incident link within 450 grid units of the platform at z15.
33 original cases fell to 23. Restored Apple sections at 馬道, 大川寺,
稲荷口, アイランド北口, 広小路, 黒薙, 羽前成田, 蓮台寺 and 十国峠山麓.
Four of these also had separate z10 hooks. Other flags require review,
including genuine curves and unmatched approaches. A zero peak means
there is no remaining interior turn in the measured span.

The station-approaches.csv comparison uses the original converter geometry.
The ginza-approaches-z14.log and ginza-approaches-z15.log checks in the
same external evidence directory measured 0.0 m from the drawn lines for
all three Ginza dots and nine other platform dots at each zoom.

### Osaki and the south junction

Transit tiles 15/29102/12910 and 15/29103/12910 show one Osaki node
(8851527549857803558) serving six lines. Use a single display record with
two operator dots. Preserve the underlying station codes. The Rinkai spur
previously ended 32.79 m from the Apple approach. Its replacement follows
the shared approach at z9 and above. The display graph also restores the
seven services on the stem and five on the south branch at detail levels.

At z15 the maximum distance from each converted vertex to the corresponding
Apple polyline on e12554#div fell from 13.78 m to 0.17 m and on e7831#div
from 9.26 m to 0.17 m (0.121 m per grid unit). The east Shinkansen
continuation uses the adjacent tile. Checked all endpoints at z9, 10, 11,
13, 14 and 15. Native station layout returned one visible marker with two
dots, both 0.0 m from their respective lanes at z14 and z15. Evidence in
osaki-z14.log and osaki-z15.log in the corridor session. The simulator
bundle matches the rebuilt Japan pair feec1c741eb26019bb928ad9c7853450
(railpack) and 051dabce7b88c5df71abbbec53acaf1d (trippack).

---

# Phase Z — Flashing-fix verification, LanePathTile diagnosis, art-anchor verdict, visual verification (2026-12-12)

Scope: owned TransitCore files in both copies (`TileScheduler`, `LabelLayout`,
`LabelAnimator`, `StationLayout`, `StationIconStyle`, `JunctionLayout`,
`RibbonCenterlines`) + the Ginza test extension. No converter/pack edits.
Packs pinned by geometry measurements: demo `build/japan/japan.railpack`
MD5 `1b9f7f375fd1303f3a27ba6a96193390` / `japan.trippack`
`051dabce7b88c5df71abbbec53acaf1d` at start (19:13) and end — **unchanged
under this phase** (mtime 17:56 throughout; Phase Y python jobs observed
running twice, neither rewrote the pair; Catalyst bundle copies verified
byte-identical to the same MD5s). Note this railpack is newer than the
`feec1c741…` generation of the Osaki section above (trippack identical);
the Osaki display record is unchanged between them (below).

## Z.1 Flashing claim-by-claim verification

Prior claim (pan-flicker doc, “Station dots during zoom”): retain previous
markers during tile-level switch; opacity preserved by stable station ID;
dot visibility independent of station names; stale async label results
discarded; Ginza alpha 1 through 3 zoom crossings on simulator. All five
map to current JTM code and reproduce programmatically:

| # | mechanism | code (JTM) | verdict |
|---|---|---|---|
| 1 | Retain previous markers during tile switch | `RenderCoordinator.publishDots`: incomplete view (`TileScheduler.hasCompleteMarkerView` false) → `heldDots = dotSnapshot.markers`; `MetalRailRenderer.encodeIcons` draws `frame.displayMarkers` (`heldDots ?? markers`), reprojected per-frame by `StationIconRenderer` with the live camera. Host labels gated `!f.holdingDots`; graph consumers keep `frame.markers`. | Verified (traces §Z.1.1) |
| 2 | Opacity by stable station ID | Animator keyed `st:<record.id>`; publishDots applies placed/band only on a newly completed view, `zoomOutside` only for keys absent from the new complete snapshot; no events while holding. | Verified |
| 3 | Dots independent of names | `StationLayout` (JTM): ordinary dots `labelKey = st:` (`!ordinaryDot &&` guard); `LabelLayout` under `stationDotsOnly` emits no `st:`events and no marker-key subtraction; icon alphas keyed by `marker.labelKey`. Caption `sn:` events cannot touch dot opacity. | Verified; demo copies of both guards ported this phase (now byte-identical, §Z.4) |
| 4 | Discard stale async labels | Async `labels(...)` guard `view == currentViewId && frame.revision == revision && !frame.holdingDots` → `completion(nil)`, `skippedLabelKeys` reconciled on next accepted pass; host clears `labelPassInFlight`, re-dirties, resumes. | Verified deterministically in extended test (holding-frame pass completes nil, alpha unchanged) |
| 5 | Ginza 100% / 3 crossings | `ginzaZoomContinuity` (SystemTripsMetalCompileTests): prior `GinzaDotsScoped.xcresult` = 1 passed (`GinzaDots.xcresult` = 0 tests, wrong filter — reproduced this phase). Extended + rerun §Z.1.1. | Verified, extended to 4 crossings |

Older pan-flicker fixes still present: `beginPass` is public
(`MetalRailRenderer.swift:250`) and now called internally by
`encodeOverDrawable` (`:353`), the host’s only encode path
(`MetalRailHost.swift:1108`, no bare `encode(` call site);
`activeGestureCount` willPause gate (`:1132`, tracking `:921-922`) plus the
300 ms camera-stable grace (`:1133`); pause watchdog
`startPauseWatchdog` (`:947-955`, armed in `pause()`, invalidated in
`resume()`); held trip mesh kept on key change; quantized trip key.

### Z.1.1 Programmatic zoom-crossing reproduction (extended Ginza test)

`ginzaZoomContinuity` extended (traces, 4th cached-down crossing,
holding-frame async-discard assert; original assertions intact) and rerun
on iPhone 17e simulator, bundle pack = pinned pair, result
`GinzaDotsPhaseZ.xcresult` in the corridor session (**Passed**, 1 test,
0.632 s). Deduped traces (display count never drops while interim
`markers` hit 0; Ginza `st:2180765779891788663` alpha 1.0 at every poll):

```
z=16.03 tile=Optional(14) holding=true disp=68 markers=68 alpha=1.0
z=16.03 tile=Optional(15) holding=true disp=68 markers=0 alpha=1.0
z=16.03 tile=Optional(15) holding=true disp=68 markers=18 alpha=1.0
z=16.03 tile=Optional(15) holding=false disp=46 markers=46 alpha=1.0
z=15.96 tile=Optional(15) holding=true disp=46 markers=46 alpha=1.0
z=15.96 tile=Optional(14) holding=true disp=46 markers=0 alpha=1.0
z=15.96 tile=Optional(14) holding=true disp=46 markers=68 alpha=1.0
z=15.96 tile=Optional(14) holding=false disp=68 markers=68 alpha=1.0
z=16.03 tile=Optional(14) holding=true disp=68 markers=68 alpha=1.0
z=16.03 tile=Optional(15) holding=true disp=68 markers=0 alpha=1.0
z=16.03 tile=Optional(15) holding=true disp=68 markers=46 alpha=1.0
z=16.03 tile=Optional(15) holding=false disp=46 markers=46 alpha=1.0
z=15.96 tile=Optional(15) holding=true disp=46 markers=46 alpha=1.0
z=15.96 tile=Optional(14) holding=true disp=46 markers=0 alpha=1.0
z=15.96 tile=Optional(14) holding=true disp=46 markers=68 alpha=1.0
z=15.96 tile=Optional(14) holding=false disp=68 markers=68 alpha=1.0
[GinzaDots] staleAsyncChecked=true crossings=4
```

Residuals (noted, not fixed — dots-immune or host-gated): the synchronous
`labels(...)` path has no holding/stale discard (host uses async only;
under `stationDotsOnly` it emits no `st:` events anyway); a cold first
frame before any complete snapshot holds `[]` (no previous dots exist to
retain). Demo copy: flashing machinery’s core (`publishDots`/`heldDots`)
remains JTM-dotsOnly-scoped outside owned files because the demo host is
faithful-profile (no `stationDotsOnly` coordinator parameter; demo
`MetalRailRenderer` draws `frame.markers`); the owned-file guards were
ported so the mechanism is parity-ready (§Z.4).

Excluded-file report (Task 2 note): the prior session’s excluded file is
`JTM-iOS-App/ios/RailMapTests/Map/TripNoteGeometryTests.swift`. It still
does not compile (reproduced this phase, exit 65): line 271
`MapTripNoteLayer.annotations(snapshot, rides:selectedTrainID:routesDrawn:playbackActive:isInScope:)`
— instance property `annotations: [MKAnnotation]`
(`MapTripNoteLayer.swift:37`) shadows the static func (`:65`) for external
callers (“instance member ‘annotations’ cannot be used on type”), and
`playbackActive:` no longer exists (playback deleted). Not fixed here
(outside owned files; proper fix is in `MapTripNoteLayer`/test API owned
elsewhere). The Ginza run above used
`EXCLUDED_SOURCE_FILE_NAMES=TripNoteGeometryTests.swift` (build setting,
file untouched — verified unmodified in git status). Note the filter must
include `()` (`…/ginzaZoomContinuity()`); without it xcodebuild silently
runs 0 tests (the empty first `GinzaDots.xcresult`).

## Z.2 LanePathTileTests — diagnosis and renderer fix

Reproduced exactly: 4 asserts, all
`testPerTileProfilesEqualWholeLevelAndAreContinuous` :288 —
z9 n0167 大江戸線 `0.14053947 ≠ −1.3749999`, `1.3749999 ≠ −0.14053947`;
z10 `-0.2627715 ≠ −1.425`, `1.425 ≠ 0.2627715` (±1e-3). Per-tile equality
half passed throughout.

Diagnosis (whole-level dump, z9; z10 analogous): node `n0167` joins
piece168 (incoming, 2 pts / 0.00245 tu, slots 京王線 −1.225 / 大江戸線
+1.375, totalWidth 3.95) to piece237 (outgoing, 大江戸線 only, slotOffset
0, Apple start +1.375). Piece168’s 大江戸線 MOD-3 profile ends at −0.141
(the ramp from the 685 event still running over the 1.8 pt fragment);
piece237 was profiled to meet it (−0.141) but Phase I-1C’s sharp-junction
revert then un-profiled 237/246 because at its *far* junction 686 the
through-turn to piece239/248 computes 123.1° (z9) / 130.3° (z10) — inside
I-1C’s 115–165° window. Result: drawn step 1.52 pt at n0167 (same junction
normal both sides). A/B proof: with the revert temporarily disabled the
test passes and 237’s profiled start −0.1405 meets 168’s end exactly.
Verdict: **renderer regression in I-1C** (post–Dec 2 test baseline; the
continuity half uses the Dec 1 native fixture graph, not the Dec 3
fixture railpack, so pack change is excluded). Raw Apple headings are not
implicated — Apple’s own junction offsets (+1.375 both sides) are
continuous; MOD-3’s relational invariant is what the revert broke.

Fix (`JunctionLayout.swift`, both copies byte-identical MD5
`a961a23acbde0f5c3db4185145780214`): I-1C revert candidates are pruned to
a consistent subset — a segment reverts only if its Apple value at every
junction end with a unique continuation partner (LanePaths’ definition)
still meets that partner’s final value in the node frame
(`va == −vb`, tolerance 1e-3; partner final = Apple iff it also reverts;
iterate removal to fixpoint). Ends without a unique partner (hairpin
throats, branch/terminus ends) are unconstrained, so the evidenced I-1C
feeder sites revert exactly as before (hand fixture
`testSharpFeederJunctionRevertsToAppleRamp` still passes: branch Apple
start meets trunk profile at the sharp end, terminus end unconstrained).
`LanePathTileTests` is the regression test (red pre-fix, green post-fix).

## Z.3 Art optical anchor — verdict: faithful, no fix

RE (`R-43-DOT-SIZES.md` §2.1, A4; handbook `09-STATIONS.md:80,239`):
VectorKit `renderIcons` places each dot quad by the `infoForIcon` anchor
`(⌊W/2⌋, min(⌊W/2⌋, ⌊H/2⌋))` from the art’s top-left around the `frinta`-
snapped centre — no optical-disc compensation anywhere in the chain. In
the shipped art the disc centre itself sits 1 px above the anchor at 2×
(all groups; 1× g2–g4 0.5 px above, g5 also 0.5 px right), so Apple draws
the disc 1 texel north of the station pixel by construction. Ours already
implements the RE anchor exactly: `StationArtwork.anchor`
(`StationIconStyle.swift:221-223`, both copies MD5 `95a13925…`) and
`StationIconRenderer.anchored()` `post = −anchor·s` (R-43 A4’s prescribed
fix; the old `disc = (W/2, W/2−1)` compensation is gone from both
RailMetal copies). Numbers (Phase U census, consistent with HB09:239):
cs2 disc-vs-anchor −1 texel·s ≈ −0.45…−0.68 pt (s = 0.898…1.36 image
scale), cs1 −0.5…−1 pt; deviation from Apple = 0. **Closed faithful; the
Phase U residual’s suggested compensation would deviate from Apple.**
No placement edit made in either copy.

## Z.4 Copy parity and tests

Owned-file MD5s after this phase (demo = JTM unless noted): `TileScheduler`
`2f7c8333…`, `LabelLayout` `2738d967…`, `LabelAnimator` `ceccee2b…`,
`StationLayout` `235b414e…`, `StationIconStyle` `95a13925…`,
`JunctionLayout` `a961a23a…` (all byte-identical pairs);
`RibbonCenterlines` intentionally divergent pre-existing (demo `b9895370…`
quantized-tpp/PolyKey vs JTM `f1bbc40a…` exact-tpp — pan-flicker static-
compare item 4, untouched). Demo ports this phase (faithful path
unchanged): LabelLayout dotsOnly event guard, StationLayout `!ordinaryDot`
labelKey guard, TileScheduler `hasCompleteMarkerView` (no demo consumer).

Demo targeted (`StationLayoutTests|JunctionLayoutTests|LabelLayoutTests|LabelPlacementTests|LaneTransitionTests|LanePathTileTests|MergeTests|RibbonMeshTests|StationIconStyleTests|LabelAnimatorTests|RibbonCenterlineFallbackTests`):

```
	 Executed 139 tests, with 0 failures (0 unexpected) in 4.943 (4.948) seconds
```

(incl. `LanePathTileTests … passed (2.931 seconds)`.) JTM
`swift build --package-path ios/RailKit --target TransitCore`:
`Build complete! (2.70 sec)` (rerun clean after ports). Ginza simulator:
`✔ Test "Ginza stays visible across cold and cached tile zoom changes" passed after 0.632 seconds.`

## Z.5 Visual verification (Mac Catalyst, current pack 1b9f7f37…/051dabce…)

Built Mac Catalyst (`** BUILD SUCCEEDED **`, bundle packs MD5-verified
against §Z preamble), launched per-shot with
`RAILMAP_UI_TEST_CAMERA=lat,lon,span`, network toggled on via AX
(`mapNetworkToggle`; default launches start `network:off`), captured with
cua-driver to `diagnostics/sessions/jtm-visual-2026-12-12/` (numbering
continues at 194):

| file | framing | finding |
|---|---|---|
| `194-jtm-phasez-shinagawa-wide.png` | 35.6270,139.7385 span 0.035 | Corridor context: JR cyan / Yokosuka green / Shinkansen blue at Shinagawa; Osaki single “Osaki” label mid-frame |
| `195-jtm-phasez-shinagawa-close.png` | 35.6283,139.7387 span 0.010 | Green Yokosuka dot labelled Shinagawa sits on its own lane between JR (west) and Shinkansen (east); green lane visibly merges southward into the JR corridor below the station |
| `196-jtm-phasez-shinagawa-dot.png` | 35.6281,139.7388 span 0.004 | Two Shinagawa dots on the middle (Yokosuka) strands at one latitude between cyan JR centreline (west, no dot at this latitude) and blue Shinkansen (east, own dot NE) |
| `197-jtm-phasez-osaki.png` | 35.6197,139.7285 span 0.006 | Single “Osaki” label ✓; one dot discernible (see 198) |
| `198-jtm-phasez-osaki-close.png` (+ `198b-…-crop.png`) | span 0.0022 + crop | Single label ✓; **two-dot claim not visually separable**: harness layout (predecessor railpack `feec1c741…`, `osaki-z14/z15.log`) = 1 marker, 2 dots (Yamanote slot0 −4.00 px, Rinkai slot1 +4.00 px, centres 2.7 m either side of anchor) — 8 device px separation < disc diameter, renders as one blob. Current pack display record unchanged (child `1220973101607641933`, lines incl. 546 りんかい線, `display/stations.json` 17:56). Flagged for Y/parent: if two visibly distinct Osaki circles are required, slot separation must grow pack/style-side; renderer faithfully draws both layout dots |
| `199-jtm-phasez-yurikamome-shimbashi.png` | 35.6645,139.7600 span 0.005 | Yurikamome (cyan) terminus→SE→Shiodome clean; **no E1 retrace loop north of Shiodome** (Phase V.4 guard held in current pack) |
| `200-jtm-phasez-yurikamome-balloon.png` | 35.6383,139.7579 span 0.008 | Balloon loop complete oval; loop strand **passes the entry curve without joining** (clean crossing at loop top, no blob/kink) |

Discrepancies flagged to Phase Y (pack-side, not edited here): only the
Osaki two-dot visual separability above. Shinagawa/Yurikamome geometry in
the pinned pack matches the §V/§X-fourth-section expectations as rendered.

## Z.6 Residuals

- TripNoteGeometryTests compile break (§Z.1) blocks the whole RailMapTests
  target for everyone until `MapTripNoteLayer` API/test is reconciled by
  its owner; Ginza evidence above used build-setting exclusion.
- I-1C guard leaves branch/terminus ends unconstrained (no unique
  partner): reverting there changes the segment’s boundary-end value to
  its collapsed Apple offset; branch junctions have inherent lane-end
  steps in Apple too — accepted, unmeasured beyond suite green.
- Demo dotsOnly flashing parity is guard-level only (§Z.1 residuals);
  full held-dots behaviour remains JTM-host-scoped by design.
- Physical pinch pixel output unmeasured (simulator animator/marker
  arrays + Catalyst settled frames are the evidence, as before).

---

# Phase Y — Full-Japan geometry error catalogue completion (2026-12-12)

Scope: converter-side JP pack builder only. Edits are in
`transit-style-test-app/tools/japan_display.py` (the display stage that has
carried every scoped JP correction since Phase X corridor work: Yurakucho,
Mita, Ginza, Osaki, Rainbow). `converter/network.py` and `source_jp.py`
were **not** edited and the converter package was **not** rebuilt (root-cause
lines cited below for a future converter rebuild; a rebuild now would drift
fids/ids against the verified display topology). No Swift edited (Phase Z
owned Swift; its cross-ref is answered in §Y.7). Pack at start:
`japan.railpack 1b9f7f375fd1303f3a27ba6a96193390` /
`japan.trippack 051dabce7b88c5df71abbbec53acaf1d` (verified by MD5; display
levels in `build/japan/display` are byte-identical to the tested candidate
at every zoom after regen). Tile store at start: z15 32,997 tiles, z14
14,216 tiles (complete for all sites below; no pull needed). Apple VMP4
geometry is truth throughout; user overrides (Yokosuka own lane, Shinagawa
platform dot, dots-only, Phase S freeze, dimming) untouched and excluded
from error counts. Evidence CSVs are the Phase X corridor set; new
artefacts: `phaseY-review-{before,after}.csv`,
`phaseY-sharp-{before,catalogue}.csv` in the corridor session dir, plus
temp `phaseY/` probes (`sharp_probe.py`, `approach_probe.py`, `site_probe.py`,
`simulate.py`, `section_sim.py`, `yuri_final.py`, `before2-*/`, `after-*/`).

Builder mechanisms added in `japan_display.py` (all gated, z-scoped):
(1) `junction_repairs` — joint-move of a pinned junction node to its foot on
the listed Apple through-section plus per-arm first-point drops (table
`JUNCTION_MOVES`, 9 sites); (2) `arm_drops` — drop the first k interior
points of a named station arm (`APPROACH_DROPS`, 10 sites); (3)
`interior_drops` — drop one interior kink vertex (e2110);
(4) `section_restores` — replace a link interior with its Apple section
between pack endpoints (e10501, e5565; decimation spacing only ≤z11);
(5) `apple_arm_dips` generic — at z≥11, drop an arm-initial point only when
it lies >3 m off the nearest same-service Apple section, the next point lies
on it (<2.5 m), the immediate turn is >40° and Apple's turn at the foot is
<20° (never moves nodes; excludes tunnel/Rainbow/Osaki scoped links);
(6) `dedup_micro` — drop interior points <1.5 m from a neighbour carrying a
>25° turn (1-grid-unit duplicates from level rounding; genuine Apple sharp
vertices have 5–230 m segments and are untouched).

## Y.1 Yurikamome Rainbow Bridge loop — verified complete, no further fix

Current-pack verification (not summaries): converter pack has the degree-4
node (transit 3786601534300009192) joining e12355/e12356/e12595/e12357.
Display (`rainbow_loop`, pre-existing) separates it correctly per Apple
graph: the self-crossing Apple link 7749116427831811486→1443536137752549617
is one continuous route — pier pass, western arc, bridge pass — with three
degree-2 joins (crossing at pier[2], bend at arc[14], exit at bridge[3]);
both passes cross inside segments, no shared junction node is created.
Final per-zoom state (through-route chain
e12355→e12356→e12595→e12357, all node degrees 2):

| zoom | join turns (°) | max chain turn (°) | dist to Apple (mean/max, m) |
|---|---|---|---|
| 15 | 2.2 / 5.5 / 0.9 | 19.6 | 0.05 / 3.67 |
| 14 | 2.0 / 5.5 / 1.0 | 20.2 | 0.12 / 3.58 |
| 13 | 2.6 / 7.4 / 0.1 | 19.3 | 0.17 / 3.33 |
| 11 | 1.6 / 11.3 / 9.9 | 26.3 | 1.52 / 4.30 |
| 10 | 3.2 / 11.3 / 12.5 | 27.7 | 2.68 / 9.61 |
| 9 | 0.0 / 29.7 / 5.4 | 41.3 | 4.42 / 10.36 (vs z10 Apple; store has no z9 Yurikamome tile) |

Low-zoom rounding artefact verdict: **no right-angle turn remains at any
zoom or join**. The stage is the display builder's own decimation subsets
(`rainbow_loop` z9/z≤11 point lists) plus `scaled()` grid rounding — not
converter `_pieces` (`network.py:2368`, verified: midpoint tile assignment
only, no snapping). The z9 bend join (29.7°) is the arc[10]→arc[13]→arc[15]
chord at overview decimation, within 10.4 m of Apple z10. At z7/z5 the loop
links collapse to single e12357 (converter overview generalisation; Apple
store has no z7 Yurikamome tile to adjudicate). Phase Z's Catalyst balloon
frame (200-…png) independently shows the loop passing without joining.
Dot centring at Shimbashi is Phase Z/U territory; geometry needs no change.

## Y.2 sharp-bends.csv (161 rows / 155 coords) — disposition

Re-probed every row pack-vs-raw at z15 on the current display pack
(`sharp_probe.py`: pack immediate/wider-380 turns, Apple gap, Apple turn at
foot, segment lengths). Final disposition (artefact
`phaseY-sharp-catalogue.csv`):

| disposition | rows |
|---|---:|
| fixed Phase Y builder | 64 |
| already <25° at Phase Y start (prior-session fixes) | 7 |
| faithful Apple sharp (Apple turn ≥25°, gap <4 m; pack turn ≈ Apple turn) | 16 |
| catalogued renderer (gap <4 m, wider <35°, first-segment mechanism; §Y.6) | 38 |
| residual pinned/divergent (gap ≥4 m, approach >3 m; builder catalogue) | 35 |
| link absent (Osaki e8142#2, removed by prior Osaki fix) | 1 |

review_first 10 coords (11 rows): all fixed. Through-turns before→after:
e1111/e1112 80.9→2.1, e8064/e8079#div 79.9→0.7, e9452/e9474 71.2→1.2,
e7850/e7851 62.0→0.3 (plus its third-arm pair e7850/e7844#div 33.2→1.8),
e12205/e12206 60.2→2.0 and e12206/e12208 35.4→1.5 (same node),
e3955/e3982 47.3→0.3, e5725#r2#1/e5727#1#1 43.0→0.8 (through kink only;
§Y.4 Geibi branch residual stands), e9761/e9762 42.2→16.3 (drops only, no
node move; degree-4 double-track split), e6823#2/e10162#2 40.0→0.9,
e2110 interior 41.6→0.2. Mechanism proven per site: Apple turn at the foot
≤15° (mostly ≤6°) while pack immediate turn was 35–81° and the vertex sat
6–11 m off the Apple through-section or the arm dipped off it; wider-380
turns were already ≤33°. Third arms at moved nodes deviate ≤10 m at the
endpoint (e3957/e9456/e15054 maxdev 8.9/10.0/7.7 m after, still unflagged).

Interior micro class (35 rows): segment length exactly 1.0 grid unit
(0.12 m) beside a 30–80° turn, wider turn ≤16° — duplicate point from level
rounding (converter root: `level_source` dedup threshold `>1e-6` mercator,
`network.py:1349`). Fixed pack-wide by `dedup_micro` (57 candidate points
at z15 before; all 35 CSV interior rows now ≤14°).

Faithful 16: e18554 (×2), e13050 (×4), e14478 (×2), e9345 (×2), e4615,
e7477 (×2), e6510, e2074 (×2) — pack turn equals Apple turn to ≤0.2° in
most cases (Apple digitisation notch copied exactly). Kept.

Renderer-catalogue 38 (§Y.6): pack points on/near Apple (gap <4 m, mostly
<0.1 m), wider turn <35°, immediate turn sharp only through a short first
segment (50–170 units). Dropping on-Apple points would lose Apple vertices,
so these are not builder fixes.

Residual pinned/divergent 35 (gap ≥4 m, CSV approach gap >3 m): junction
nodes off the Apple through-track whose arms also diverge (source-level
divergence, needs converter `align_group` F7d joint-move/slide work, not a
display splice). Exact list in `phaseY-sharp-catalogue.csv`
(disposition=residual-pinned-divergent-builder), incl. e8062/e8061 (78.4°),
e7411/e12592 (71.1°, degree-4, approach 22 m), e20/e28 (63.0°),
e6068#1/e6070 (56.3°), e1695/e16461 (54.7°, gap 18.8 m) at the head.

## Y.3 station-approaches.csv (33 rows) — remaining 23 dispositioned

Prior-session restorations (10 rows incl. Ginza) verified still in pack
(updated peaks from CSV): 馬道 175→1.4, 大川寺 167→0, 稲荷口 139→0,
アイランド北口 102→0, 広小路 98→5.0, 銀座 98→10.0, 黒薙 97→21.9,
羽前成田 92→0, 蓮台寺 89→1.8, 十国峠山麓 89→0.

Phase Y fixed (10 unique sites, peak within 450 units after): 南安城
e12141 75.5→6.3 (drop 2), 糸崎 e5762 69.6→0.1 (drop 2), 諫早 e12500#div3
68.1→17.2 (drop 2; the link's separate 180° terminus fold at former idx61
is catalogued residual below), 溝の口 e15325 62.8→1.7 (drop 2), 為栗
e15793 60.9→16.5 (drop 1), 影野 e4169 56.0→0.8 (drop 2), 蚊爪 e11843
54.3→2.7 (drop 2), 土佐昭和 e4275 51.8→14.4 (drop 1), 吉良吉田 e12129
50.5→6.0 (drop 2), 青山一丁目 e8284#div2 42.5→24.7 (drop 1). Mechanism in
every case: station/fork node on or near the Apple section (gap 1–11 m),
arm's first 1–2 points dipping off it (Apple max turn near foot ≤18° vs
pack 42–76°), arm rejoining Apple within the dropped run. No station node
was moved (dot positions unchanged for Z).

Residual (13 rows / 11 unique station+link; peaks unchanged, verified):
新倉敷 e6059#div3 74.0° (3-point Shinkansen connector, no rejoin within
arm; approach gap 16.4 m), 的場町 e3130 73.4° + e3133 44.7° (Hiroshima tram
loop terminus, genuine loop geometry, Apple turn 13.7° at foot but pack
arms form the loop), 西船橋 e8363#div 59.1° (4-point Tozai connector to a
station node 8 m off the Apple segment; chord-only fix rejected), 博多南
e6528#div 58.0° (degree-1 terminus spur, node 28 m off Apple segment),
那須塩原 e10555#div 55.0° (junction-complex zigzag, approach 17.2 m),
センター北 e9225#div 51.6° (3-point fork connector, no clean rejoin),
博多 e6087#div 50.0° (station-complex connector, approach 42.4 m), 小屋平
e3299 48.4° (Kurobe Gorge genuine curves + Phase V head-retrace residual;
Apple turn 32° at foot), 新白河 e10540#div 44.8° (conventional-line
connector, gap 40.7 m), 徳山 e6080#div2 43.9° (Shinkansen connector,
approach 53.4 m). Counts: approaches >42° at z15 go 33 rows → 23 (prior)
→ 13 rows after Phase Y (21 unique sites → 11).

## Y.4 review.csv (667) — classes, named big errors

Recomputed on current display pack (compare2 matcher, z15+z14, before =
pack at Phase Y start): union 667 exactly as evidence (z15 660: geometry
572, unmatched 58, no-shared-ID 17, reverse 13; z14 652). Classification
(union, priority order; metrics from compare2 links.csv):

| class | before | after |
|---|---:|---:|
| truncated-raw coverage (matcher artefact) | 213 | 213 |
| pinned-endpoint, foot-dominated | 238 | 238 |
| interior deviation (splice/generalisation/local) | 105 | 103 |
| unmatched (pack-only / no chain) | 58 | 58 |
| uniform divergence (wrong/stale alignment) | 16 | 16 |
| reverse-only | 14 | 14 |
| no shared service ID | 17 | 17 |
| endpoint-extension matcher artefact | 6 | 6 |

Named sites:
- **e10501 Tohoku Main — FIXED (builder).** Source bulge deviates up to
  649 m from the single Apple link 10495650601859655917→11216658403030821142
  whose endpoints coincide with pack nodes. Interior replaced by Apple
  section: z15 max/mean 648.84/149.51 m → **0.17/0.01 m** (z14 likewise;
  removed from review at both zooms).
- **e5565 Kisei — FIXED (builder).** Pack chord cuts Apple's L-bend corner
  by 398 m; parallel twin e5566 already follows Apple (mean 6 m). Interior
  replaced by Apple subchain between kept pack endpoints:
  398.11/165.78 → **8.19/0.22 m** (residual max is the 8.2 m endpoint
  offset, shared with e5566/e5546 nodes). Removed from review both zooms.
- **e5725#r2#2 Geibi stub — catalogue residual (converter-level).** The
  517.63 m figure is the matcher pairing the 50 m stub to the Geibi Apple
  chain 9158758331485908461→3622087900939401042 ~500 m north; against the
  nearest Apple section (Sanyo/Kure 11116478188125522172→9158758331485908461)
  the stub lies 7.6–30.6 m away. The through-kink at its west node is fixed
  (§Y.2), but the pack Geibi branch (e5725#div → #r2#1 → stub → #div2)
  runs 140–240 m south of Apple Geibi and #div2 terminates at a degree-1
  node — a corridor-merge topology problem in source edges e5725/e5727
  (`align_group`/fork-div stage), not display-spliceable safely. Residual.
- **e2889 / e2570 — no such link.** Absent from converter source
  `network.json`, from display levels at every zoom, and from evidence
  `links-*.csv`/`review.csv`. Stale ids from the preliminary Phase X pack;
  nothing to fix or verify in the current generation.
- **e10426#3 — no such link** at any zoom (verified). Closest current link
  e10426#1 remains review-geometry (z14 evidence 32.55 m max, 20.14 m mean;
  pack points offset 10–32 m from the matched Apple JR chain, growing to
  the fork-div endpoint). Parallel-track/pinned-endpoint class; deciding
  which Apple track the 10-relation corridor link represents is a
  converter corridor-merge question. Residual.
- **日田彦山線 e2154/e2159 (+e2153/e2155) — pack-only vs Apple BRT.**
  Matched Apple successor is ひこぼしライン (BRT road alignment 200–400 m
  west of the pack rail alignment, converging at the north end). Pack
  retains the physical rail alignment; snapping rail geometry onto the
  BRT road would violate physical-topology. Catalogue, not fixed.
- **美祢線 e6027/e6033 (+e6026/e6028/e6029/e6031/e6032/e6034, e17958,
  e17995) — false positive.** Apple tiles at these coordinates contain
  zero links/lines (e6027 tile 15/28324/13054: lines=[], links=0); Apple
  transit omits the line entirely. Pack retention is correct.
- Same pack-only-with-empty-Apple-tile class covers the other unmatched
  lines: いすみ線 (tile carries only いすみシャトルバス, 0 links), 小湊鐵道
  is present in Apple but its pack segments remain unmatched by the
  matcher (no chain within thresholds — geometry spot-checked smooth,
  max turn ≤17°), 津軽線/久留里線 segments on Apple-present lines, and
  ガイドウェイバス志段味線 (no Apple feature at all). e12356 (Yurikamome
  lower arc) is unmatched by the matcher only — its points are exact Apple
  points (§Y.1). 58 unmatched at z15 = this class, not missing geometry.

Other large residuals (unchanged, in `phaseY-review-after.csv`): top of
the after list is again e6081#div2 (956.01 m z15 but 20.32 m z14 — long
290-point Shinkansen link, single-vertex/path-extension matcher artefact;
pack max turn 11.7°, no spike), then the Joetsu-line cluster
(e9741/e13755/e9762/e9737…: source divergence 60–380 m over multi-link
spans, matcher single-chain limitation compounded), e12465#r2 (425 m z15 /
47 m z14, endpoint-dominated), e6166, e5696, e2404#div, e354, e4185 —
all in the pinned-endpoint / interior-deviation / uniform-divergence
classes above (16 uniform-divergence links are the true wrong-alignment
residual set; e10501/e5565 were two of the 18 before).

## Y.5 station-review.csv (418) — disposition by class

Recomputed join of evidence rows to current pack records (name+lonlat) and
level-node positions. Classes (precedence S1 > M in counting):

| class | rows | disposition |
|---|---:|---|
| station lonlat >25 m from own level node | 9 | catalogue for converter scoped snap (below) |
| multi-record complex, same point (parent+children) | 99 | matcher false-positive class (duplicate rows at one point; dots node-based) |
| single record, lonlat==node, dev 25–60 m | 143 | catalogue (nearest same-name raw node is a sibling/parent node; pack node on track) |
| single record, lonlat==node, dev >60 m | 62 | catalogue (same mechanism, larger complexes — 旭川-class parent points, 新白河 142 m own-node dev 1 m in node-id terms) |
| unmatched (no same-name raw node <500 m) | 105 | catalogue (Apple absence/name variant: 津軽線 closed-section stations incl. 大平/中小国/三厩, 青函トンネル記念館/体験坑道, etc.) |

S1 exact records (station lonlat ≠ node; renderer dots are node-based via
`station_g`, so no display-stage snap was applied — the converter Phase I-2
`STATION_SNAP_SITES` mechanism with its common-foot/min-other gates is the
correct stage): 郡山 child (東北新幹線) 54 m, 郡山 child (conventional)
26 m, 那須塩原 child 37 m, 太田 child 36 m, 拝島 child+parent 56 m (×2
rows), 甲府 child 32 m, 伊賀上野 child 30 m, 天下茶屋 child 32 m, 鳥羽
child 27 m. No systematic display-fixable class remains in station-review;
the 418 rows reduce to matcher/complex artefacts (204), Apple absence
(105), node-position offsets needing converter-scoped snaps (205, of which
9 are lonlat≠node and 205 have lonlat==node with the offset in the node
position itself — `align_group` station scope territory).

## Y.6 Renderer catalogue for Phase Z (exact sites, no Swift edited here)

38 sharp rows (§Y.2) share one mechanism: pack geometry is on Apple
(gap <4 m, mostly <0.1 m; Apple turn at foot <20°), wider-380 turn <35°,
but the first segment at the junction is short (50–170 units ≈ 6–21 m,
≈2–5 pt at canonical z15) and angled away from the chord, so the immediate
pack turn is 25–71°. In the rendered ribbon the junction-end normal is
taken from that first segment alone, rotating the drawn first segment.
Exact remedy sites (demo copy lines at reading time; Phase Z's I-1C guard
may have shifted them — functions named):
- `JunctionLayout.swift` `startTangent`/`endTangent` (**demo :553–571**):
  tangent = first/last segment only. Remedy: when the end segment renders
  <~4 pt, use the chord tangent (node→second vertex, or arc-sampled
  ~150–380 units) for the junction-end normal.
- `JunctionLayout.swift` `.junction` case (**demo :214+**) and
  `TileNetwork.outwardTangent` (**TileNetwork.swift:174**): same
  first-segment tangent feeds slot adoption/normals; apply the same
  short-segment chord rule there (or centralise in the tangent helpers).
- Tile-edge variant (Phase W class A, still catalogued): seam-point
  displacement via `tileEdgeNormal` (**JunctionLayout.swift:574–579**,
  scale limit `:64`) from a 0.64–3.10 pt end segment vs the penultimate
  vertex's interior normal; sliver gates at **:149–213**. Phase W's
  sibling-tangent rule was tried and rejected — do not retry it verbatim.
  Builder alternative already noted in §W: snap tile-edge clip points to
  the nearest link vertex when the edge segment is <0.005 tu
  (converter `_pieces`, `network.py:2368`).
- MOD-3 profile spread (Phase W class C, rendered-straighter): profile
  application **JunctionLayout.swift:322–393**, sharp-junction revert
  window **:104–105** (115–165°). No kink; catalogue only.

## Y.7 Phase Z cross-refs

- **Osaki two dots:** no pack change made. The pack already provides both
  slots on one Apple node (8851527549857803558): display record
  1220973101607641933 serves 6 lines incl. りんかい線; stem carries JR
  merged slot + Rinkai own slot (osaki-z15.log: slot0 −4.00 px / slot1
  +4.00 px, both laneDist 0.0 m, centres 2.7 m either side of anchor).
  The ±4 px centre spacing is style-fill arithmetic (fill/spacing from
  style.pack), not link geometry; widening pack-side would require
  inventing a second node contrary to the Apple graph (physical topology
  only). If visibly distinct circles at canonical zoom are required, the
  lever is renderer/style slot spacing — flagged to Z/parent, pack stands.
- **LanePathTileTests fix (Z, JunctionLayout MD5 a961a23a…):** noted; this
  rebuild changes lane geometry only at the §Y sites above (74 links at
  z15, plus low-zoom analogues). Demo JapanPack/TripPack tests green on
  the new pack (§Y.8); LanePathTileTests itself is Z's restart-verified
  suite (not re-run here — JunctionLayout bytes are Z's, pack-side inputs
  are fixture graphs, not this railpack).
- **Art optical anchor:** faithful, no action (agreed, §Z.3).
- **TripNoteGeometryTests.swift:271 compile break:** outside both
  ownerships; noted in §Z.1, unchanged here.

## Y.8 Rebuild, reruns, tests, residuals

Rebuilt same-generation pair (`scripts/build.sh japan`), then refreshed
all from the display package (`build_region_packages.py --only all
--jp-pkg build/japan/display` — note: previous `all` was built from the
converter package and lacked display overrides; it now includes them).
Converter package unchanged (mtime 16:06 generation).

| artifact | before (MD5) | after (MD5) |
|---|---|---|
| japan.railpack | `1b9f7f375fd1303f3a27ba6a96193390` | `1b054cefb9f893e3842d103b2a899e73` |
| japan.trippack | `051dabce7b88c5df71abbbec53acaf1d` | `71dfa85eca3a6e07856f77ccc7e0646c` |
| all.railpack | `e660402a904b72086ddb61618c05fcd0` | `ac0ac666e67b2ad0dbc95ed554def6d4` |
| all.trippack | `5ce2a312fb6713cde499dcd467387400` | `0465f454536ddca606a735c400e24b70` |
| taiwan/hk/mo.railpack | ac712102…/37c2483d…/1f6f375b… | **unchanged** (byte-identical) |

Rerun counts (compare2 matcher on final display, byte-identical to the
tested candidate at every zoom): review union **667 → 665** (only e10501
and e5565 leave; no link enters review; 3 third-arm links worsen ≤10 m,
all <20 m threshold). Sharp-bends: 64 rows fixed, 38 renderer-catalogued,
35 residual pinned/divergent, 16 faithful. Approaches >42°: 33 → 13 rows.
Solver census (temp `packcensus`, final packs): **JP 256 emitted /
0 diagnostics; TOTAL 286 trains / 286 emitted / 0 diagnostics** —
identical to baseline.

Tests (verbatim tails):
Converter `test_align_station.py`:
```
Ran 23 tests in 0.011s

OK
```
Demo (`swift test --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'JapanPackTests' passed at 2026-12-12 19:41:03.385.
	 Executed 1 test, with 0 failures (0 unexpected) in 0.819 (0.819) seconds
Test Suite 'TripPackTests' passed at 2026-12-12 19:41:05.111.
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.726 (1.727) seconds
	 Executed 12 tests, with 0 failures (0 unexpected) in 2.545 (2.546) seconds
```

Residuals (exact): sharp pinned/divergent 35 rows and renderer 38 rows in
`phaseY-sharp-catalogue.csv`; approach residuals 11 sites (§Y.3);
review residual classes §Y.4 table (665 links in
`phaseY-review-after.csv`) incl. Geibi Saijo complex (e5725 branch offset
+ dangling #div2 terminus), e10426#1 parallel-track offset, Joetsu-line
source-divergence cluster, e6081#div2 matcher artefact, e12500#div3
180° terminus fold; station-review classes §Y.5 incl. 8 S1 records for
converter scoped snap; e3299 head retrace (Phase V residual, unchanged);
Yurikamome z7/z5 overview collapse (no Apple tile). Repo hand-edits:
`transit-style-test-app/tools/japan_display.py` only (plus regenerated
`build/japan/display/`, demo `build/japan/*.railpack|trippack`,
`converted/all-east-asia/package/` from the all refresh, and this report).
Artefacts (temp `phaseY/`): probes above, `before2-z{15,14}/`,
`after-z{15,14}/`, `display-test/` (byte-identical to final display),
`build-japan.log`, `build-all.log`, `packcensus-after.log`,
`demo-tests.log`, `converter-tests.log`.

---

# Phase Z2 — Renderer catalogue (Phase Y §Y.6), Osaki dots, TripNote fix (2026-12-12)

Scope: owned TransitCore copies only — `JunctionLayout.swift` (both copies,
MD5 `e057609b…`, byte-identical), `TileNetwork.swift` (both, `d2ac1f9a…`),
plus demo tests (`JunctionLayoutTests`, `TileNetworkTests`) and the
test-side TripNote fix (§Z2.4). `StationLayout.swift` unchanged
(`235b414e…` both) and `RibbonCenterlines.swift` unchanged (intentionally
divergent copies): both consume `LayoutResult` normals/offsets, so the
junction fix reaches dots/trips through `endNormals` without edits there.
No converter/pack edits. Pack pinned throughout: demo
`build/japan/japan.railpack` `1b054cefb9f893e3842d103b2a899e73` / trippack
`71dfa85eca3a6e07856f77ccc7e0646c` (Phase Y pair; Catalyst bundle copies
MD5-verified identical). Harness: temp `kinkharnessW` (canonical
SELZ=tile+1.5, street SELZ=18.5) + new temp `PhaseZ2Tests` census of the
38 `catalogued-renderer-first-segment` rows of
`phaseY-sharp-catalogue.csv` (37 junction + 1 interior). Artefact CSVs
(before/final × census/audit/sweep) copied to the corridor session dir as
`phaseZ2-*.csv`.

## Z2.1 Before-census: the 38 rows are mostly raw-faithful

Rendered-vs-raw pair bends (harness `nodePairs`, common-lane through pairs)
at canonical z15, **before** any fix: W3 (3 pt window) max|amp| 16.6°
(idx8, below), mean|amp| 1.65°, **0 rows amp>25**; W10 max|amp| 4.0°.
Street (SELZ 18.5): W3 max|amp| 43.0° (idx8 only), mean 1.84°. I.e. for
37 of 38 rows the drawn ribbon already follows the pack polyline
(ren ≈ raw to ≤7° at W3, step/nodeStep 0 except idx0 MOD-3 nodeStep —
§Z2.2d); the sharpness at W3 (ren>25° on 34/37 canonical) is the pack's
own first-segment angle (Apple points, gap <4 m), faithfully drawn by
Apple's first-segment-tangent rules. Two pt-scale notes vs §Y.6: at the
harness canonical camera 1 pt = 11.3 mp (`tpp=0.001381` tu/pt, z15 tile =
724 pt), so the catalogued 50–170-unit first segments render 4.4–15 pt,
not 2–5 pt (§Y.6's pt conversion implies ~34 units/pt); and only idx8's
west piece is a true micro-segment (0.76 pt = 8.6 units, 3-point piece
then a 91.8 pt straight). The interior row (idx24 `e617`/`5`,
33.840105,132.75853) is an interior vertex of a zero-offset single lane
(site dump: all offsets 0) — drawn = raw miter exactly; no junction end
exists for a chord to act on.

## Z2.2 Per-class implementation and census

Variants measured (catalogue census + JP z15 audit W3/W10 + every-vertex
sweep, canonical and street, before/after each): (i) gate-200 chord
everywhere (decisions+normals+tile-edge): canonical catalogue **worse**
(max|amp| 16.6→20.4, mean 1.65→2.07; idx11 ren +14.0°, idx0 MOD-3
profiles vanish via main flips, nodeStep 4→2 pt); (ii) gate-50 same
scope: sweep canon flags 286→293 / fold sites 60→60 by site cluster but
amp>25 sites 63→69, street 250→259 (+2 fold sites) — decision/tile-edge
chord rejected; (iii) bisector-only, arc-380 sample: e392 class-B fold
flips 0→1 canonical; (iv) bisector-only, two-segment chord (final, with
arc gate below).

Final rule (`JunctionLayout.swift:108,113,314,605+`; both copies):
`normalForLinkPair(..., chord: true)` inside `compute` only, where
`chordTangent` replaces the end segment with the two-segment chord
(node→second vertex) **only** when the first segment is <50 grid units
(mp at tile scale; ≈4.4 pt canonical) **and** the arc to the second
vertex reaches ≥380 units — a micro-segment before a long straight.
Decisions (mainLink, adoption, Phase F, collinearity), the tile-edge
tangent, sibling tangents and the I-1C window all stay first-segment
(`chord: false` defaults; `StationLayout` injectable default unchanged).
`TileNetwork.swift:174` `outwardTangent(..., quantum:)`: same gates in
quantum units, only when built with a quantum — pack-decoded slices
(stored shared runs) are inert; fixture-verified
(`testSharedRunPairUsesChordTangentForShortFirstSegment`, red pre-fix:
sharedRun.x 0 → >0 at quantum 8191, still 0 without quantum).

**(c) Tile-edge variant: catalogue-only.** Own-piece chord at tile-edge
ends (variant (ii) above, distinct from Phase W's rejected sibling rule,
which was not retried) regressed the sweep (canon +7 flags/+1 fold site
by key, street +9/+2 with decisions; not separable to a safe gate), so
`tileEdgeNormal` keeps the first-segment tangent (§W class A stands;
builder remedy in converter `_pieces` remains the §W.3 request).
**(d) MOD-3/I-1C:** final variant leaves profiles untouched on all 38
rows (prof flags identical before/after; idx0's gate-200 profile flip is
gone); the I-1C 115–165° window stays first-segment-calibrated by
design, and `LanePathTileTests` + `testSharpFeederJunctionRevertsToAppleRamp`
stay green.

Final census (before → after):

| measure (JP z15) | before | after |
|---|---|---|
| Catalogue W3 canon | max\|amp\| 16.6, mean 1.65 | **14.7, 1.60** |
| Catalogue W10 canon | 4.0, 1.22 | 4.0, 1.22 |
| Catalogue W3 street | 43.0, 1.84 | **32.7, 1.56** |
| Catalogue W10 street | 6.0, 0.75 | 6.0, 0.74 |
| Audit W3 canon (11,521 pairs) | amp>25 = 1, max 31.4 | 1, 31.4 |
| Audit W3 street | amp>25 = 1, max 43.0 | 1, **32.7** |
| Audit W10 canon/street | amp>25 = 0/0 | 0/0 |
| Sweep canon (354,561 verts) | flags 286, folds 64 (60 sites) | 287, 65 (60 sites) |
| Sweep street (354,420 verts) | flags 250, folds 25 (25 sites) | 250, 25 (25 sites) |

Touched pairs, complete: catalogue material change is **idx8 only**
(`e7504#2`/`e16021#2`, 35.183683,136.872901: W3 ren 60.06→58.20 canon,
84.52→74.20 street; W10/W25 ≤0.2°). Audit pairs changed at >0.005°:
32/32/25/18 (W3/W10 × canon/street) over 15–21 nodes, but every
non-idx8 change is ≤0.46° ren (most ≤0.14°); no new/removed audit keys,
no nodeStep/profile flips. Sweep sites changed: exactly one —
`e7504#2` vertex 1 (canon amp 159.7→173.4 on an already-folded sub-pt
vertex, ren 162→176; street 36.4→25.7 improved); fold **sites** unchanged
at both zooms (key-level canon +1 flag is a second rep key at that same
site). The other 37 catalogue rows are byte-identical rendered bends:
catalogue-only, with the §Z2.1 numbers as the proof (their immediate
turns are raw pack/Apple geometry; dropping the on-Apple points remains
the builder question §Y.6 already declined). Residual renderer-adjacent
items unchanged: idx0 MOD-3 nodeStep (4.0 pt canon / 7.0 street,
profile discontinuity at 33.157477,133.095867 — LanePaths, not tangents);
`StationLayout` pair search + `.perpendicular` dot fallback still
first-segment (dots at chorded junctions now take the chorded
`junctionSlots` normal via `createDots` centreOnDrawnLane).

Fixtures (demo, red-verified pre-fix with the recorded values):
`testShortEndSegmentJunctionNormalUsesChord` (micro-seg+long straight →
(0,−1); controls: 0.15 tu end segment and 269-unit curved approach →
(0.5,−0.866) both, pre-fix the short case gave exactly (0.500,−0.866))
and the TileNetwork shared-run fixture above. The earlier tile-edge
chord fixture was removed with the variant (catalogue-only, §Z2.2c).

## Z2.3 Osaki two dots — geometry verdict: centring stands, no clamp

Harness layout on the current pack (dotsOnly, canonical z15): one
marker, 2 dots — JR/Yamanote slot0 extent −4.00 px (−2.00 pt), Rinkai
slot1 +4.00 px (+2.00 pt), `laneDist 0.0 m` both, centres 2.74 m either
side of the anchor (separation 4.00 pt = 8 px @2× = 5.49 m;
1 pt = 1.373 m, 1 px = 0.687 m at canonical). Texture 16×17 px @2×
(8×8.5 pt quad, sizeGroup 5 at z14/z15/street alike). Two
non-overlapping circles need disc radius < half the separation:
<2.00 pt (<2.74 m ground); the shipped disc (quad 8 pt wide, disc
≈4.5 pt diameter measured on the §Z2.6 crop) cannot satisfy that while
centred on lanes 5.49 m apart. Options evaluated: (i) minimum-separation
clamp — at canonical it must push centres to ≥~7 pt separation, i.e.
≥1.5 pt (2.06 m) off-lane each, violating the standing dot-centring
directive (`laneDist` 0.0 m); where lanes permit (street: separation
7.0 pt, discs just touching) the dots already separate without a clamp;
(ii) smaller art for paired dots — radius <2 pt is <half the shipped
ordinary-dot size everywhere else (Phase S freeze), rejected.
**Verdict: no StationLayout change.** Visually (§Z2.6 crop 201b) the
two operator discs *are* discernible enlarged — green (Yamanote) and
blue (Rinkai) circles touching on their own lanes — but at full-frame
canonical they read as one small blob (201). An Apple Maps Osaki shot
was not captured this phase (Maps pid 10649 exists but the screen was
locked, AX input refused; window showed Hamilton, not Tokyo).

## Z2.4 TripNoteGeometryTests.swift:271 — fixed test-side, all green

Removed the stale `playbackActive:` label/parameter and its assertion
(playback was deleted from `MapTripNoteLayer.annotations`; the
`badges(overview, playback: true).isEmpty` expectation was stale against
that API) and updated the test title. With the label gone the static
`func` resolves despite the instance `annotations` property (the
compile break was the missing-label candidate failure). Result:
**13/13 pass**, no assertion failures against current behaviour — no
production edit made or needed. The `EXCLUDED_SOURCE_FILE_NAMES`
workaround (§Z.1) is no longer required.

## Z2.5 Tests (verbatim tails)

Demo targeted (`StationLayoutTests|JunctionLayoutTests|…|TileNetworkTests|JapanPackTests|TripPackTests`):
```
	 Executed 170 tests, with 0 failures (0 unexpected) in 6.971 (6.977) seconds
```
(incl. `LanePathTileTests`, L9–L16 fixtures, sharp-feeder I-1C, both new
Z2 fixtures). JTM `swift build --package-path ios/RailKit --target TransitCore`:
`Build complete!`. Simulator (iPhone 17e): TripNoteGeometryTests
`✔ Test run with 13 tests in 1 suite passed`; Ginza
`✔ Test "Ginza stays visible across cold and cached tile zoom changes" passed`
(traces identical in shape to §Z.1.1, alpha 1.0 throughout — flashing
fixes preserved). Pre-existing unrelated failure, A/B-proven not Z2:
`SystemTripsMetalCompileTests` trip-compile test `mismatches → 13/13/109`
at `SystemTripsMetalCompileTests.swift:303` — identical counts with the
chord gate forced to 0 (gate0 A/B run), so it predates this phase
(Phase Y pack generation / bundle pack mix; pack-side, not edited here).

## Z2.6 Visual verification (Mac Catalyst, pack 1b054cef…/71dfa85c…)

Built Mac Catalyst (`** BUILD SUCCEEDED **`, bundle japan.railpack
MD5-verified `1b054cef…`), launched per-shot with
`RAILMAP_UI_TEST_CAMERA=lat,lon,span` + `RAILMAP_UI_TEST_LAYERS=network`,
settled-frame capture via cua-driver to `jtm-visual-2026-12-12/` from 201:

| file | framing | finding |
|---|---|---|
| `201-jtm-phasez2-osaki-close.png` | 35.6197,139.7285 span 0.0022 | Osaki on green/blue lanes; dots merge at full frame (see crop) |
| `201b-jtm-phasez2-osaki-crop.png` | 4× crop of 201 | **Two touching operator dots discernible**: green on Yamanote lane, blue on Rinkai lane, each centred on its lane |
| `202-jtm-phasez2-osaki-wide.png` | span 0.006 | Corridor context; single Osaki dot at this scale |
| `203-jtm-phasez2-yurikamome-z10.png` | 35.6383,139.7579 span 0.045 | Yurikamome loop oval complete over the bay; no right-angle join visible at low zoom |
| `204-jtm-phasez2-yurikamome-z9.png` | span 0.09 | Loop still a smooth oval at wider framing; no right-angle/kink |
| `205-jtm-phasez2-ginza.png` | 35.6713,139.7639 span 0.008 | Ginza dots present/stable on Marunouchi/Hibiya/Yurakucho lanes (spot-check) |
| `206-jtm-phasez2-idx8-site.png` | 35.183683,136.872901 span 0.004 | Sakō junction: branch joins corridor with its raw bend, no fold/spike blob at the node |

## Z2.7 Residuals

- 37 junction + 1 interior catalogue rows: catalogue-only (§Z2.1–2.2
  numbers); closing them needs a builder decision (drop/snap on-Apple
  dense points) or acceptance as Apple-faithful dense geometry — Y2/
  parent territory, no renderer lever proven safe.
- idx8 canonical vertex-1 fold amp worsens on an already-folded sub-pt
  vertex (pair metrics improve at both zooms; street vertex improves).
- Tile-edge class A (§W.3, canon 64 fold keys / 60 sites) untouched:
  builder snap request stands; Phase W sibling rule still rejected.
- `TileNetwork` chord is inert on pack-decoded slices; a future pack
  rebuild through `TilePackWriter` (quantum path) would apply it at
  gated pairs — fixture-measured only, census on rebuild required.
- `StationLayout` first-segment pair search/perpendicular dot fallback
  (§Z2.2) and idx0 MOD-3 nodeStep remain as noted.
- SystemTrips mismatches (§Z2.5) pre-existing, pack-side.
- Apple Osaki comparison shot not captured (screen locked, §Z2.3).

---

# Phase Y2 — Converter residuals from Phase Y (2026-12-12)

Scope: converter residuals only (`converter/network.py`, `source_jp.py` untouched,
`transit-style-test-app/tools/japan_display.py` extended) + JP pack rebuild. No Swift
edited (Phase Z2 parallel owns the renderer catalogue). Pack at start:
`japan.railpack 1b054cefb9f893e3842d103b2a899e73` /
`japan.trippack 71dfa85eca3a6e07856f77ccc7e0646c` (verified by MD5; converter package
z15 level MD5 `fac384ad92f71690389058c2a5cf5546`). Apple VMP4 geometry is truth
throughout; user overrides (Yokosuka own lane etc.) untouched and excluded.
New artefacts in temp `phaseY2/`: `probe35b.{py,json,txt}` (35-site through-chain
diagnosis), `probe2/3/4/5/6/7/8b/9/10` (Geibi, e3299, e12500, Daiba, Joetsu, e6081,
e10426, stations), `verify_display.txt`, `sharp-probe-after.csv`,
`approach-probe-after.txt`, `phaseY2-review-after.csv`, `census-full.jsonl`,
`full-run.log`, `build-japan.log`, `build-all.log`, `packcensus-after.log`,
`demo-tests.log`, `converter-tests.log`, `station-class-before.csv`, backup package.

## Y2.1 Converter rebuild path — id-drift verdict (load-bearing)

A full converter rebuild was run (`python3 -I run.py japan`, 623.6 s < gtimeout 900)
with the Y2 scoped rules below. It completed stages+package, then **failed station
validation only on 狸小路** (counts in §Y2.6a; entries removed, see there). Decisive
side-finding: **two full runs do not reproduce link ids.** Between the 16:06 package
and the Y2 full-run package at z15: 1,001 piece ids only in the old package and 1,030
only in the new one (1,064 common ids kept; source `network.json`: 8,337/10,427 links
keep id+endpoints, link count 10,427 -> 10,432). Edge-id assignment in assemble is
order-dependent on regenerated stage content, so the display builder's hardcoded
piece ids (Rainbow, Osaki, Geibi pieces, SECTION_RESTORES, APPROACH_DROPS) cannot
survive a converter rebuild — exactly the drift Phase Y warned about. The verified
16:06 converter package was therefore **restored byte-identical** (z15 MD5
`fac384ad…` re-verified) and the shipped pack was rebuilt from it plus the
display-builder equivalents of the converter scoped rules (node-id keyed, source
node ids are stable 64-bit values). The converter mechanisms/tables below are
implemented, unit-tested (26 tests) and census-verified in the full run; they take
effect in the pack on the next converter generation once display id dependence is
removed (parent decision, not taken here). No Swift, no TW/HK/MO rebuild.

Converter changes (all JP-scoped; TW/HK/MO caller `build_region_packages.py:1070`
passes no scopes, defaults None, behaviour unchanged by construction):
- `network.py:352` `JUNCTION_JOINT_SITES` (13 non-station junction nodes, §Y2.2
  evidence strings) + `network.py:761` scoped joint-move block in `align_group`
  (signature `:602`, `junction_scopes` param; nearest candidate within
  JOINT_MAX_M lying within CLONE_SEP_M of a matched link of *every* incident aligned
  edge, short-edge gate, F7b revert applies; stations excluded, never cloned) +
  `network.py:1405-1410` level_source passes JP scopes only.
- `network.py:307` `STATION_SNAP_SITES` Y2 additions (17 entries: 10 sharp-bend
  station sites minus 狸小路x2 removed, plus 7 S1 sites; same I-2 gates) +
  `test_align_station.py:424` `AlignJunctionJointScopeTest` (test_x/y/z: scoped
  joint overrides the 35 m cap to the common foot, no-common-point stays unscoped,
  stations never joint-moved).

Full-run census (NW_ALIGN_CENSUS, real run): before (Phase V, 135 reverted nodes:
joint-moved 106, cloned 3, slide-cloned 0, no-candidate-group 8, station-keep 8,
joint-rejected-new-crossing 5, joint-rejected-bend 2, joint-rejected-end-hairpin 2,
feet-coincide 1) -> after (153: joint-moved 122, station-keep 10, rest unchanged,
**slide-cloned still 0**). The 18 new census entries are cascade reverts around
scoped nodes. Scoped sites that fired in the full run (level-node position changed
vs the 16:06 package, first-occurrence mapping): junction `780354727081755150`
(e5819 node, 54.7 m) and `6367207923775838105` (e10114 node, 99.8 m to the common
endpoint); stations なんば `5997618542166434002` (21.1 m), 水戸
`8949973886180128844` (10.8 m), 的場町 `5315521932848069380` (6.8 m). All other
scoped entries did not fire in converter matched-link space (no common candidate /
gates declined; their display equivalents below were verified pack-vs-raw).
**Slide-clone verdict: no real site fires it in either census** — of the 35 residual
sharp sites only e5361/e5381's node appears in the Phase V census at all
(no-candidate-group; §Y2.2), the rest were never F7b-reverted, so no slide-clone
gate extension is evidenced; the scoped joint route is the correct remedy class.

## Y2.2 Sharp residual 35 — disposition (20 fixed, 15 catalogued)

Method: per-site through-chain trial on the Y display pack (probe35b: Apple chain
minimising node+arm-sample distance, move-to-foot + drop-k search, crossing check
vs pinned). Applied in `japan_display.py:613` `JUNCTION_MOVES` Y2 entries (node moved
to its foot on the listed Apple through-section, so node-to-raw = 0 m by construction
(grid rounding only); adjacency unchanged — shared-node moves, no clones, link id
set identical, 66 links changed at z15/z14). Immediate/wider-380 turns before
(Y display) -> after (this pack), verified by re-running Phase Y's sharp_probe
(161-row set: pack_turn >= 25 deg rows 89 -> 69; no row enters >= 25):

Fixed (20 rows): e8150#2/e8284#div2 48.1->10.0, e10712/e10716 55.8->0.1,
e5819/e5817#div 54.8->0.6, e3532/e3536 54.1->0.3, e4617/e15461 (五井) 51.3->0.1,
e10114/e10116 51.4->2.8, e1973/e1973#div (なんば) 50.4->1.6, e5819/e13786#1
50.1->0.1, e1924/e16505 50.4->3.3, e6360#2/e13759#r2#1 43.6->0.3,
e6457#r2#2/e6663#1 43.4->0.4, e4351/e4368 (水戸) 41.4->0.7, e8357/e8356#div
41.4->1.9, e3130/e17741 (的場町) 37.5->1.4, e4617/e4616 35.5->0.7,
e10218/e13185 (新月) 34.4->0.3, e8634/e8635 (羽後本荘, move only) 32.6->15.2,
e1332/e12542 31.5->0.1, e5414#1/e5432 30.1->0.2, e6712/e6713 (国分寺, move only)
26.7->13.3. (e8150 csv-before was 74.8; Phase Y arm-dips had already brought the
display turn to 48.0.)

Residual catalogued (15 rows, exact reasons; turns unchanged this pack):
- e8062/e8061 78.4 (wider 4.1): 2-point fork-div connector; move-to-foot trial
  66.8 deg, kept point 11.4 m off through chain. Fork-piece/renderer class.
- e20/e28 63.0 (wider 30.8): node coincides with Apple junction endpoint
  8481644067173306037 (0.0 m, 3 links); first segment 0.3 m. Moving to the
  through-chain foot (7.57 m) would detach it from the Apple junction. Renderer.
- e6068#1/e6070 56.3 (wider 34.6): degree-4 Shinkansen crossover, node on Apple
  chain (0.06 m). Double-track split first-segment class.
- e1695/e16461 54.7, e9261/e9265 50.8, e8530/e15068 28.1: node on an Apple chain
  (<= 0.07 m) but the named pair is a branch pairing (branch arm samples diverge
  8.8-17.8 m by design at the fork). Fork-pairing catalogue.
- e4214/e17633 (児島) 47.2: station node; move-to-foot trial worsens 47.2->55.7
  (2-point arm to the next node). Station-keep.
- e3707/e12725 45.1 and e3707/e12719 35.6 (狸小路 tram loop, both sibling nodes):
  scoped snaps removed after full-run station-validation failure (§Y2.6a);
  best trials keep points 33.7 m off the through chain. Domestic-tram loop.
- e5361/e5381 42.6: converter census no-candidate-group — e5355/e5362 matched
  links end 88.47 m clamped from the node, so no point within 120 m lies on a
  matched link of every incident aligned edge. Matched-link coverage gap.
- e12381/e17266 (市民広場) 36.0: best trial's first kept point lies 62.9 m off the
  through chain; converter snap did not fire in the full run. Catalogue.
- e5721#2/e5727#div 35.1 (西条 junction 7167591261088233826): node lies exactly on
  the Apple Geibi chain (e5712 points 0.0 m) and 10.78 m off the Sanyo chain; the
  common-point gate correctly refuses — the two Apple chains meet 180 m west at
  fork node 9158758331485908461 (§Y2.3), not here. Faithful fork node.
- e12119/e12120 33.0: 2-point 5.1 m connector arm; move trial 73.1 deg (worse).
- e6371#2/e6380#1 31.5: move trial introduces a new crossing vs pinned
  (trial_cross true, pinned false); arm samples diverge to 17.7 m. Divergent.
- e8038/e8037 26.7 (wider 3.0): 2-point 9.7 m arm, move trial 59.3 deg (worse).
  Renderer first-segment class.

Station approaches rerun (Phase Y approach_probe): arms > 42 deg within 450 units
13 -> 12 (unique sites 11 -> 10); 小屋平 e3299 (48.4 deg) leaves the list (§Y2.4).
的場町 e3130/e3133 approach peaks unchanged (73.4/44.7 deg — interior loop turns,
not the node turn fixed above; §Y.3 genuine-loop verdict stands). All other
residual approach sites unchanged (新倉敷 74.0, 西船橋 59.1, 博多南 58.0,
那須塩原 55.9, センター北 51.6, 博多 50.0, 新白河 44.8, 徳山 43.9).

## Y2.3 Geibi Saijo complex + related

**Geibi — FIXED (label/topology).** Evidence: Apple Geibi chain
9158758331485908461->3622087900939401042 (fid 13639367344754262106) runs north from
fork node 9158758331485908461 (132.485377, 34.393601 — exactly the pack fork-div
node `fork-div:e5725:30`); its far endpoint 3622087900939401042 coincides within
2 m with the north node of pack e5712, and pack e5712 lies on that chain at mean
0.1 m / max 2.0 m — the pack already carries the true Geibi alignment there.
The e5725-only pieces east of the fork (e5725#1, #div, #r2#2, #div2) carried
芸備線 alone while following Sanyo track geometry: pack points 0->239 m from the
Apple Geibi chain along #div and 451->580 m along the stub pieces; against the
Apple Sanyo chain (11116478188125522172->9158758331485908461) the shared piece
#r2#1 lies at mean 11.4 m / max 32.6 m. The branch track is real N02 track
(source e5725, Hiroshima->天神川, services Sanyo/Kure/Geibi); the phantom was the
Geibi *label* (J6/fork-div assignment), not the track — and the correct Geibi
through-route already exists in the pack (e5721#1 -> e5721#2 -> junction
7167591261088233826 -> e5712 north). Fix (`japan_display.py:892` GEIBI_PHANTOM,
`:901` geibi_relabel, z >= 11): remove 芸備線 from e5725#1/#div/#r2#2/#div2
(restoring Sanyo/Kure from the source edge's services, n02 drawn lists repaired
to match) and from #r2#1 (keeps WEST EXPRESS/山陽線/呉線). Matcher effect at z15:
#r2#2 517.63/483.58 -> 30.59/16.82 m, #div 239.13/144.46 -> 142.42/86.24 m,
#div2 unmatched -> geometry 38.34/35.45 m (§Y2.7). The stub still terminates at
the 天神川 station node (now a Sanyo/Kure spur; through Sanyo continues via
e5727#1#1 from the same fork node) and still sits 30-38 m off the matched Sanyo
chain near the fork-div node — same pinned-fork-offset residual class as
e10426#1 below (move-to-foot trials there worsen the through turn: Geibi fork
node 10488 trial 1.2->108.5 deg, rejected). Root cause for next converter
generation: J6 through-path Geibi assignment onto e5725 pedges (pipeline stage,
outside Y2 ownership); the fork-div labelling in `network.py` then propagates it.

**e10426#1 — catalogue residual (unchanged).** Pack points offset 0.0->32.4 m from
the matched Apple JR chain (16197428148178445452->3022646968375153415), growing to
the fork-div endpoint; neighbouring pieces converge to 0.0 m within 2 points.
Moving the fork node (`fork-div:e10427:24`, 32.4 m off chain) to its foot worsens
the through turn 8.5->55.8 deg (trial), so no move: parallel-track/fork-div
assignment residual, numbers unchanged this pack (32.44/20.62 m z15, 32.55/20.14 z14).

**Joetsu cluster — e13755 FIXED, rest catalogued.** e13755: pack endpoints coincide
with Apple chain ends (1.8 m / 0.1 m) but the interior bulges to 319.5 m off chain
15457444156450856620->11480433559394229993 (pts 112-130, smooth detour; chain has
no stitch gap > 224 m near the bulge). Fixed by SECTION_RESTORES addition
(`japan_display.py:767`, e10501 class): interior replaced by the Apple chain,
endpoints kept — max 319.5 -> **1.8 m**, mean 18.8 -> 0.0 m; link leaves review at
both zooms. e9741 (383.18/76.48 m), e9737 (211.28/73.73 m), e9762 (216.15/76.19 m)
unchanged: no unique endpoint-coincident Apple chain exists for them (best-chain
endpoint distances 383-1,560 m; multiple same-service chains share frm/to pairs),
so section restore is not safely defined — uniform-divergence residual class stands.

**e12500#div3 folds — catalogue, no excision (evidence).** Head fold at pt2
(179.9 deg): pts 0-3 lie on Apple chain 3549746252442693064->2741877999052786196
(0.1-0.4 m) — the hook follows an Apple segment; dropping pts 1-2 makes the pt3
turn ~140 deg (computed), worse. Middle fold at pt61 (180.0 deg): pt61 is exactly
Apple node 9087774465158789078 (0.0 m) where the link's out-and-back legs converge;
pts 57-65 are an exact mirror (57=65, 58=64, 59=63, 60=62). The link is a source
down+up pedge concatenation (both endpoints at Isahaya: fork node and station node
5044646179769981372 = Apple node 2741877999052786196 position exactly); excising
the mirror run would chord pt61->pt73 across ~4.6 km of curved double track.
Split-at-fold is converter fork-div/corridor territory — catalogued with numbers,
link remains unmatched-class in review (unchanged).

**e6081#div2 — matcher artefact CONFIRMED, closed.** Pack points (290, max turn
11.7 deg) lie <= 20.4 m from the union of same-service Apple chains (most < 15 m,
tail segment 0.0 m); z14 matcher max is 20.32 m while z15 single-chain extension
reports 956.01 m. No geometry change; verdict stands with per-point numbers
(`probe3.txt`).

## Y2.4 e3299 head retrace — FIXED (splice artefact, not faithful)

Source edge 3299's lonlat contains pt95 == pt0 exactly (137.658408, 36.6957998):
the N02 pedge splices the terminus point back in mid-edge. align_to_apple then
lays the return chord along the track, producing a 179.9 deg fold at pack pt34
followed by reverse (src 93->0) and forward re-traversals (pack->src nearest-index
sequence in `probe5.txt`; exact duplicate point pairs (0,84), (1,85), (11,105)...).
Pack points 0-34 lie on the Apple chain (<= 0.1 m, probe3) and pt34 -> end node is
65.6 m at turn 0.1 deg, i.e. the head traversal already reaches the far terminus.
Fix (`japan_display.py:923` e3299_fold, gated on > 170 deg fold with the fold
point < 400 m from the end node): truncate at the fold and close to the end node —
131 -> 36 points at z15, max remaining turn 59.5 deg at pt1 (the terminus-throat
bend present in the kept head, on Apple at <= 0.1 m). Link leaves review
(135.61/29.24 m z15 -> out; §Y2.7) and the 小屋平 approach peak leaves the > 42 deg
list (§Y2.2). Other zooms: same gated pattern (no-op where the fold is decimated away).

## Y2.5 Yurikamome Daiba e12357 — artefact, closed faithful (no fix)

All 72 pack points lie 0.0 m from the same-service Apple union (probe3). Section-
correct check (probe7): pts 0-5 are verbatim points of the Rainbow Bridge section
(tile 29105 sec0, incl. the 707.5 m segment pt1->pt2, which is Apple's own segment
between adjacent section points), and pts 40-46 are verbatim points of the
tile29106/tile29107 Daiba sections (0.0 m), with the 216.6 m seg43 spanning the
section junction point (139.7790527, 35.6329539) which lies on the chord.
The Phase V "max 181 m" is a matcher/stitch artefact (single-chain pairing across
section junctions), not pack geometry. e12357 is absent from review at both zooms
before and after. Closed with numbers; no geometry change.

## Y2.6 Station-review classes (§Y.5)

Full per-row join recomputed (`station-class-before.csv`, 418 rows; pack record by
name+lonlat, level node by source id, node-to-same-service-Apple distance).

### Y2.6a S1 snap candidates (record lonlat != level node)

13 records > 20 m found (9 in the §Y.5 review subset + 米原 51.0 m, 小山 23.1 m,
勝田 22.7 m, 桜川 22.8 m extra finds). Applied (display JUNCTION_MOVES move-only
entries + record re-pointing, `japan_display.py:644` MOVED_STATION_RECORD_NODES;
converter equivalents in STATION_SNAP_SITES): 太田 1579375966175983971
(rec-node 34.2 -> 0.0 m, node-to-foot 3.79 m, through turn 7.3->19.5 deg),
伊賀上野 5249902997725316612 (28.7 -> 0.0, foot 0.17 m, turn 2.0->1.4),
天下茶屋 2734318742422519404 (28.3 -> 0.0, foot 0.51 m, turn 3.6->0.1),
鳥羽 6516421825613188500 (25.1 -> 0.0, foot 0.58 m, through turns -> 0.0).
All 11 moved station records now rec-node = 0.0 m (verified §Y2.7 list), and the
nodes sit on their Apple foot (<= 1 m class by construction); dots are node-based,
so rendered dots move with them and remain on the (retapered) lanes.
Rejected/catalogued with trial numbers: 郡山x2 (6050705510066222167 rec 53.6 m,
355142883859398009 rec 20.8 m; shared level node — move-to-foot trial worsens the
through turn 15.0->101.0 deg), 那須塩原 7795345890821730488 (rec 32.0 m; pair trial
17.1->82.1 deg on the Shinkansen arm), 拝島 4539380752876529093 (rec 55.7 m;
node-to-foot 29.6 m exceeds the 25 m snap cap, endpoint 42.4 m), 甲府
6776785977102351393 (31.2 m; node on lane 0.0 m, nearest endpoint 145.9 m — snap
target unreachable within cap; dot already on lane), 米原 36341205320891336
(51.0 m; nodeAmp 0.0 m, endpoint 52.0 m — same class), 小山 1585713216076003203
(23.1 m; nodeAmp 30.8 m > cap), 勝田 1919422727976078077 (22.7 m; 0.0 m / EP 93.2 m),
桜川 2367879869605130311 (22.8 m; already in STATION_SNAP_SITES since I-2 and
still scoped-not-fired — common-endpoint condition fails on the 千日前線 arm;
display move not attempted, same hazard class as 那須塩原）.
狸小路 sharp-bend station nodes 4790074255519977344 / 5993037234592748384:
scoped snaps **removed from STATION_SNAP_SITES after the Y2 full run failed
station validation on exactly these sites** (childOpensAtParentStart x1,
r47 handoffNotMaxChildStart x2, child169NotParent85 x1, parentStartAboveRank x1 —
the I-2 久留米 sibling-collapse hazard: the two tram-loop sibling nodes 30 m
apart snap onto shared Apple endpoints). Both stay pinned; catalogue.

### Y2.6b Single-record offsets (205 rows: 143 @ 25-60 m + 62 @ > 60 m, lonlat == node)

180 of the 205 join to a level node with rec-node < 2 m. Node-to-same-service-Apple
distance buckets: <= 2 m: 33 (of which dev > 60 m: 12/47 measured, dev 25-60 m:
21/133 — along-track Apple-node placement differences, dots on lane: artefact),
2-15 m: 56, 15-25 m: 24, > 25 m: 67 (lane-divergence class: pack lane geometry
diverges from the Apple lane — e.g. 初台 Keio New Line node 91.8 m from its
same-service chain, 27.5 m from any chain — dot remains on the pack lane by
construction since dots are node-based endpoints). No systematic snap fix is
proven for this class: on-lane rows are artefacts and off-lane rows exceed the
25 m snap cap or are geometry divergences (Joetsu class), not node snaps.
Worst-20 sample (dev, verdict; full rows in `station-class-before.csv` + probe9):
小谷松 454.8 / 久我原 435.3 / 板持 346.6 — Apple tile link absence at the station
(0 links in all surrounding z15 tiles for the first two; 板持 station tile 0 links,
1,880 m to any chain): absence artefact. 宮ヶ浜 344.9 (node 7.0 m off lane),
箱根ヶ崎 302.1 (0.0 m), 学研奈良登美ヶ丘 299.6 (3.9 m), 野町 194.8 (0.0 m) —
on-lane along-track artefacts. なんば・大阪難波 272.9 — parent record (node None).
名古屋 240.3 (6 records, node 43.9 m), 汐留 209.8 (2, 38.4 m), 大垣 178.5 (3, 57.7 m),
中百舌鳥 173.5 (3, 3.9 m), 折尾 163.1/144.2 (3, 29.2 m / parent rows), 新白河 142.5
(3, 42.4 m), 福知山 140.0 (3, 68.0 m), 甲府 149.3 (3, node 0.0 m, rec-node 31.2 m —
§Y2.6a) — complex sibling/parent artefacts (nearest same-name Apple node is a
sibling platform's node). 大鶴 163.0 (node 150.6 m from any Apple chain; lane
divergence), 初台 136.3 (lane divergence above). Catalogue stands for all 205;
no pack node was moved for this class except the §Y2.6a S1 overlaps.

### Y2.6c Multi-record (99) + Apple-absence (105) classes — artefact verdicts confirmed

Multi-record: 52 review points carry > 1 row (106 rows by exact lat/lon grouping;
§Y.5 precedence count 99) — duplicate rows at one point with identical tid/dev
(spot checks: 旭川 66.41 m x2, 盛岡 25.46 x2, 北山形 41.07 x2, 新潟 33.2 x2,
郡山 25.37 x2). Dots are node-based at the shared point; matcher duplicate rows,
not placement errors. Absence (105 empty-dev rows): spot-checked tiles at the
station coordinates carry links but no same-name Apple node (仁山： 6 links/14 lines
in bbox tiles, pack node 0.0 m on lane; 三厩/津軽浜名/今別/大川平/津軽二股：
closed 津軽線 section, 2-6 links, no Apple node; 青函トンネル記念館/体験坑道：
4 links, museum/tunnel facilities not Apple stations; 東多良木 node 0.1 m on lane,
川村 1.6 m, 神田（交通局前） 0.0 m with 40 links/458 lines in tiles — name-variant
absence). Pack retention correct; verdicts confirmed.

## Y2.7 Rebuild, reruns, tests, residuals

Rebuilt from the restored converter package (`scripts/build.sh japan`), then all
refresh (`build_region_packages.py --only all --jp-pkg build/japan/display`).
TW/HK/MO untouched (byte-identical). Converter code changes are in the tree for
the next generation (§Y2.1); the shipped pack carries their display equivalents.

| artifact | before (MD5) | after (MD5) |
|---|---|---|
| japan.railpack | `1b054cefb9f893e3842d103b2a899e73` | `633481ef284de375712476e5792be315` |
| japan.trippack | `71dfa85eca3a6e07856f77ccc7e0646c` | `10a9f90c369710365beddfb4ca9e2e56` |
| all.railpack | `ac0ac666e67b2ad0dbc95ed554def6d4` | `b6193163850a1d67269be8e96052d8fa` |
| all.trippack | `0465f454536ddca606a735c400e24b70` | `825ee340eb16fa091fba41fe969d93a4` |
| taiwan/hk/mo.railpack | ac712102…/37c2483d…/1f6f375b… | **unchanged** (`ac712102d36e1384d5a52fd05516a18a` / `37c2483d7a6305c45307d5b7f27f34ac` / `1f6f375b031b01a435c336379e58e0ed`) |

TW/HK/MO census-only (no rebuild): the shared `align_group` gains an optional
`junction_scopes=None` parameter; the TW/HK/MO caller passes no scopes, and their
packs/solver results are unchanged (below). No TW/HK/MO evidence of firing exists
(scoped tables key JP source node ids only, passed only from JP `level_source`).

Rerun counts (compare2 matcher on final display): review union **665 -> 663**
(z15 656: geometry 569, unmatched 57, no-shared-ID 17, reverse 13; z14 648:
560/56/17/15); left review {e13755, e3299}, **no link enters** (66 links changed
geometry/relations at z15/z14, id set identical). Sharp-bends: 20 of 35 residual
rows fixed (§Y2.2), 15 catalogued; 161-row set >= 25 deg rows 89 -> 69.
Approaches > 42 deg: 13 -> 12 arm-peaks (§Y2.2). Solver census (temp packcensus,
final packs): **JP 256 emitted / 0 diagnostics; tw 28/28/0; hk 1/1/0; mo 1/1/0;
TOTAL 286 trains / 286 emitted / 0 diagnostics** — identical to baseline.
Station records moved (§Y2.6a): all 11 rec-node distances now 0.0 m (五井， なんば,
水戸， 的場町， 新月， 羽後本荘， 国分寺， 太田， 伊賀上野， 天下茶屋， 鳥羽）.

Tests (verbatim tails):
Converter `test_align_station.py`:
```
Ran 26 tests in 0.012s

OK
```
Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'TripPackTests' passed at 2026-12-12 20:38:30.474.
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.370 (1.370) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-12 20:38:30.474.
	 Executed 12 tests, with 0 failures (0 unexpected) in 2.025 (2.025) seconds
	 Executed 12 tests, with 0 failures (0 unexpected) in 2.025 (2.026) seconds
```

Residuals (exact): sharp residual 15 rows (§Y2.2 reasons; artefacts
`phaseY2/sharp-probe-after.csv`); approach residual 12 arm-peaks (§Y2.2);
review residual 663 links (`phaseY2-review-after.csv`) incl. Geibi stub fork
offset (e5725#div 142.42/86.24 m, #r2#2 30.59/16.82 m, #div2 38.34/35.45 m —
label fixed, geometry pinned-fork class), e10426#1 parallel residual
(32.44/20.62 m), Joetsu e9741/e9737/e9762 uniform divergence, e12500#div3 folds
(unmatched), e6081#div2 matcher artefact (956.01 m z15 / 20.32 m z14, points
<= 20.4 m from Apple union); station-review classes §Y2.6 (S1 rejected sites
listed with trials; 205 single-record catalogue; multi/absence artefacts
confirmed); converter id-drift (§Y2.1: 1,001/1,030 piece ids differ between full
runs — display builder id dependence blocks taking the converter generation
until refactored; scoped converter tables/mechanism are in-tree and tested).
Repo edits: `converter/network.py`, `converter/test_align_station.py`,
`transit-style-test-app/tools/japan_display.py` (plus regenerated
`build/japan/display/`, demo `build/japan/*.railpack|trippack|all.*`, restored
`converted/japan/package/` + `network.json` byte-identical to the 16:06
generation, and this report). Artefacts (temp `phaseY2/`): probes and logs
above, `display-test/` (byte-identical to final display), `after-z{15,14}/`,
`backup/` (pre-Y2 package), `full-run.log` (623.6 s, station-validation failure
on 狸小路 only), `census-full.jsonl`.

---

# Phase AA2 — Swift-side residuals (2026-12-13)

Scope: SystemTripsMetalCompileTests diagnosis/fix (§AA2.1, the only repo
edit by this phase besides this report) + renderer verdicts on the §Y2.2
sharp-residual renderer subset (§AA2.2; no JunctionLayout edit) + Osaki
Apple shot (§AA2.3). No converter/pack edits. Pack pinned by MD5 at start
(01:0x) and at every verification run: demo `build/japan/japan.railpack`
`633481ef284de375712476e5792be315` / `japan.trippack`
`10a9f90c369710365beddfb4ca9e2e56` (the Phase Y2 pair). AA1 python rebuilds
ran in parallel (converter runs 00:58–01:31, both failing only the known
狸小路 station validation; display-builder temp runs after); every swift
build below waited for quiescence (pgrep bracket check) and the pack MD5
was unchanged before/after each run and at last check before this append.
Evidence: temp `phaseAA2/` (systemtrips-before/diag/after logs,
diag-summary, census-{canon,street}.{log,csv}, packcensus.log, demo and
build logs, sites.py output, Osaki shots); census CSVs + diag summary
copied to the corridor session as `phaseAA2-census-{canon,street}.csv` /
`phaseAA2-systemtrips-diag-summary.txt`.

## AA2.1 SystemTripsMetalCompileTests — stale tolerance, not pack evolution, not a compile regression

Reproduced on the current pack before any edit: compile counts are already
at census baseline (`jp inputs=256 emitted=256 diagnostics=0`, tw 28/28,
hk 1/1, mo 1/1, `total emitted=286/286 tripsWithRefs=286 totalRefs=9380`;
jp batch `emitted=256`), and the only failing assertion is
`checkTokyoView`'s `mismatches == 0` at :303 with counts **13/13/109**
(mpp 10/10.25/100; segments 302/306/1276) — identical to §Z2 on the
previous pack generation (batch vertices moved 552456→552420 across the
Y2 pack change while these counts did not move, so pack evolution through
Phases B–Y2 is not the cause; §Z2 gate0 A/B already proved not-Z2).
Instrumented diag run (per-segment print, then removed): every mismatching
segment lies essentially on a lane. Per-point min distance to any lane:
mpp10 max **0.0026pt** (13 segs, 5 unique mids, all 35.677–35.682 /
139.765–139.768 Tokyo–Yurakucho), mpp10.25 max 0.0025pt, mpp100 max
**0.512pt** (one short-segment seam cluster at 35.6568–35.6570 /
139.7504–139.7512; next cluster 0.082pt at Ginza; rest ≤0.03pt). No
segment deviates by a lane spacing (~4pt slot centrelines); the deviations
are Float quantisation plus TripScene's designed seam easing
(`appendStitched`: a ≤2pt junction step is eased by half, ≤1pt;
`smoothAttachEndpoints` station attach) measured against the test's
`scale * 0.001` = **0.001pt** tolerance — unattainable by design. The
suite had also never been executed on a real pack before §Z2
(handoff-2026-12-11: "Never executed"), consistent with stale expectation
rather than regression. Cross-check (temp packcensus, AA2 run):
`jp: trains=256 emitted=256 diagnostics=0`, tw 28/28/0, hk 1/1/0,
mo 1/1/0, `TOTAL: trains=286 emitted=286 diagnostics=0` — identical to
the Y2 baseline; no leg dropping/merging regression in the solver, and
`TripScene` chains pass within ≤0.512pt of drawn lanes everywhere.

Fix (test only, `SystemTripsMetalCompileTests.swift` `checkTokyoView`):
tolerance 0.001pt → **1pt per point** (any lane per point, not one lane
per segment — segments straddling junctions/tile-run boundaries touch
adjoining lanes), with the measured margin printed every run
(`maxDevPt`). 1pt is the renderer's own designed seam-ease bound and is
still well below half the ~4pt adjacent-slot spacing, so a chord onto the
neighbouring track (midpoint ~2pt from both lanes) still fails. No
renderer/solver edit. Suite green with no `EXCLUDED_SOURCE_FILE_NAMES`
(see §AA2.4 tails; maxDevPt 0.0026/0.0025/0.5120).

## AA2.2 Sharp-residual renderer subset (5 rows) — all faithful, closed with numbers

Method: temp kinkharnessW census (PhaseAA2Tests, modelled on PhaseZ2Tests:
`nodePairs` rendered-vs-raw bends at W3/W10/W25, canonical SELZ=tile+1.5
and street SELZ=18.5, JTM TransitCore) + junction-slot dumps, on the
pinned pack. `nodeStep` is the path-frame junction-offset discontinuity
between the paired lanes (a swap/cross would read ~2× slot spacing,
4–5pt); `amp = rendered − raw`. JunctionLayout both copies byte-identical
MD5 `e057609b6e8e2471f2e1f06b3d5ac0a5` before and after — **no edit**:
every named pair has nodeStep **0.00pt** at all windows/zooms and slot
identity preserved per shared line. Per site (canon amps W3/W10/W25;
street amps in brackets):

- **e20/e28** (39.706551,141.130368; node 1321478786990409293 = Apple
  junction endpoint 8481644067173306037, 0.0m; degree 3; main e20):
  raw 40.3/39.2/29.1, ren 50.1/38.4/25.6, amp **+9.8/−0.8/−3.6**
  [+1.3/+1.3/+0.5]. Slots: e20 L145 slot0 −2.000pt / e28 L145 slot0
  +2.000pt opposite normals; e20 L77 slot1 +2.000 / e23 L77 slot1 −2.000
  opposite. The pack 63.0° immediate turn is the 0.27m micro-segment
  (2.2 units; slice piece 0.20pt canonical, first e28 vertex at 13.89pt);
  the +9.8° is a W3-window sliver effect only (≥W10 and street ≤1.3°).
  Pairing correct — closed faithful.
- **e6068#1/e6070** (34.488791,133.354110; node 1526261716790604824,
  0.06m on Apple chain; degree-4 crossover; main e6070): raw
  56.2/54.4/41.4, ren 53.3/53.5/42.0, amp **−3.0/−0.9/+0.6**
  [−1.4/−1.4/−1.1]. Slots: L6 (Sanyo Shinkansen) slot1 +2.000pt same
  normal on both pieces; L322 slot0 −2.375pt shared e6070/e5766#div;
  L318 −2.375pt vs +2.375pt opposite normals (same junction point). No
  crossover swap — closed faithful.
- **e1695/e16461** (34.984578,135.756840; node 1784572956569414728,
  0.04m; degree 3; main e1695): raw 54.7 at all windows (genuine fork
  bend; first segs 80.2/17.3pt), ren 57.8/53.3/35.4, amp
  **+3.2/−1.4/−4.8** [+1.8/+1.3/−1.3]. Slots: branch L413/419 slot0
  −2.375pt normal (0.432,−0.902) identical on e1695 and e16461; trunk
  L8 slot1 ±2.000pt opposite normals. Apple branch samples diverge
  17.8m because the branch is a different Apple chain at the fork —
  renderer pairs by shared-line identity as Apple does. Closed faithful.
- **e9261/e9265** (35.587611,140.127965; node 8175521777452540722, 0.07m;
  degree 3; main e9261): amp **0.0/0.0/0.0** at both zooms, prof 0/0,
  all junction offsets 0.000pt. Exact — closed faithful.
- **e8530/e15068** (35.666730,139.763420; node 2439403931694417878,
  0.02m; degree 3; main e8530): raw 28.2/28.2/15.1, ren 27.5/26.9/12.3,
  amp **−0.7/−1.2/−2.8** [−0.3/−0.3/−0.3]. Slots: L604 slot1 +2.525pt
  same normal (0.744,0.669) on e8530 and e15068; L603 slot0 ∓2.525pt
  opposite normals. Closed faithful.

Trunk-through controls at the same nodes (e20/e23, e6070/e671,
e6070/e5766#div, e1695/e1697, e9261/e9262, e8530/e8531) also nodeStep
0.00 with amps ≤5.0° canon / ≤3.8° street. Artefacts:
`phaseAA2/census-{canon,street}.csv` (corridor copies as above).

## AA2.3 Osaki Apple shot — captured (screen unlocked this time)

Maps pid 10649 existed; AX read succeeded on retry (Z2's screen-lock
refusal did not recur). Drove Maps.app: Map Modes → Transit, searched
"Ōsaki Station JR", selected the station (card: jointly JR East + Tokyo
Waterfront Area Rapid Transit), closed the card, framed at transit zoom.
Shots: `jtm-visual-2026-12-12/207-maps-phaseaa2-osaki.png` (MD5
`a538b2baf0a0e65ebed970c5510d8dc5`) + `207b-…-crop.png` (3× crop).
Finding: single "Ōsaki Station" label; the blue place pin sits on the
green Yamanote lane with the blue Rinkai lane coincident/parallel
through the station — no two discernible operator dots in Apple either
at this zoom (pin obscures the dot point; enlarged crop shows one small
dot at the pin tip on coincident lanes). Consistent with the §Z2.3
geometry verdict (both layout dots laneDist 0.0m, centres 5.49m apart
< one disc diameter): no renderer change indicated.

## AA2.4 Tests (verbatim tails)

Simulator (iPhone 17e, no EXCLUDED files), SystemTripsMetalCompileTests,
after fix:
```
[SystemTrips] Tokyo mpp=10.0 dots=26 labels=8 segments=302 mismatches=0 maxDevPt=0.0026
[SystemTrips] Tokyo mpp=10.25 dots=26 labels=9 segments=306 mismatches=0 maxDevPt=0.0025
[SystemTrips] Tokyo mpp=100.0 dots=414 labels=9 segments=1276 mismatches=0 maxDevPt=0.5120
✔ Test run with 2 tests in 1 suite passed after 19.366 seconds.
** TEST SUCCEEDED **
```
(compile lines in the same run: jp 256/256, tw 28/28, hk 1/1, mo 1/1,
total 286/286, batch emitted=256 vertices=552420.)

Demo targeted (Z2's 170-test filter, `swift test --disable-sandbox`):
```
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 01:37:23.809.
	 Executed 170 tests, with 0 failures (0 unexpected) in 10.435 (10.443) seconds
```

JTM TransitCore build:
```
Build complete! (0.91 sec)
```

## AA2.5 Residuals

- Sharp residual: AA2 closes the 5 renderer rows (e20/e28,
  e6068#1/e6070, e1695/e16461, e9261/e9265, e8530/e15068) as faithful
  above. The other 10 rows stay pack-side catalogue (§Y2.2 reasons):
  e8062/e8061, e4214/e17633, e3707/e12725 + e3707/e12719, e5361/e5381,
  e12381/e17266, e5721#2/e5727#div (faithful fork node per Y2), e12119/
  e12120, e6371#2/e6380#1, e8038/e8037 — AA1 territory.
- e20 canonical W3 amp +9.8° remains measured (0.20pt tile-sliver piece
  at the node; ≤1.3° at W10/street, nodeStep 0) — catalogue only; the
  Z2 chord gate needs a >2-point piece and no safe scoped fix is
  evidenced for a 2-point sliver.
- SystemTrips 1pt tolerance: watch the printed `maxDevPt`
  (0.512pt worst on this pack); a future pack/seam exceeding 1pt would
  fail loudly rather than silently pass a wrong-lane chord.
- Demo/JTM TripScene copies remain intentionally divergent (pre-existing,
  MD5 `09542b51…` demo vs `c947e5ba…` JTM at AA2 check); untouched here.
  JunctionLayout copies byte-identical (`e057609b…`), untouched.
- Osaki: Apple dot pair not separable under the place pin (§AA2.3);
  two-dot visual separability remains the standing §Z2.3/Y2 style-fill
  question, unchanged by this shot.

---

# Phase AA1 — Adopt converter generation natively (2026-12-13)

Scope: converter determinism (`converter/run.py` only; `network.py`/`source_jp.py`
audited, no output-changing edit) + `transit-style-test-app/tools/japan_display.py`
stable-key refactor + JP pack rebuild from the new converter generation. No Swift
edited. Pack at start: `japan.railpack 633481ef284de375712476e5792be315` /
`japan.trippack 10a9f90c369710365beddfb4ca9e2e56` (Phase Y2 pair, verified by MD5;
converter package z15 `fac384ad92f71690389058c2a5cf5546`). Runs used
`python3 -I run.py japan --no-capture` (`gtimeout 1700`): the default capture step
fails in this environment (`ModuleNotFoundError: numpy` under `-I` in the gap-capture
subprocess; 3 tiles listed to fetch), `--no-capture` skips only that fetch. Every run
exits 1 at japan.py station validation on 狸小路 only (the §Y2.6a counts, unchanged:
childOpensAtParentStart x1 — the removed scoped snaps are still in the validation
input via the station records themselves), after stages+package are written
(`japan.py:443` package precedes `:936` exit). Artefacts in temp `phaseAA1/`:
`run{1,2}.log` (pre-fix, random hash seeds), `run{3,4}.log` (post-fix, pinned),
`run{1,2}/` + `run3pkg/` packages, `shipped/` (shipped package+network copies),
`diff-shipped-run1.txt`, `diff-run1-run2.txt`, `probe_sig.txt`, `link_specs.py`,
`display-{shipped-newcode,new1}/`, `verify_sites.py`, `sharp-probe-new.csv`,
`compare-z{15,14}.log`, `after-z{15,14}/`, `build-japan.log`, `build-all.log`,
`packcensus.log`, `demo-tests.log`, `shipped-packs-backup/` (pre-AA1 packs+display).

## AA1.1 Id-drift root cause — positional numbering, generation-to-generation (not run-to-run)

Four full converter runs in this phase (same tree) are **byte-identical**:
pre-fix runs 1–2 (each subprocess with its own random `PYTHONHASHSEED`;
`sys.flags.hash_randomization = 1` verified) and post-fix runs 3–4 (seed pinned,
§AA1.2) all produce `network.json 816233eab0a6fc6baa734cf2f0ea6153`, package z15
`6b024412e9610e4b01b37f7f2352d87b`, lines `eed03c1ccd019dd7c42f731c28c9f85e`,
stations `f4ea0617ba5a3a500414ccee8dbdbdcc`, manifest
`a9620207082c2782ec7c7c9d3f4d3696` (run totals 884.3 s / 1044.0 s / 1011.0 s /
1063.3 s; `diff-run1-run2.txt`: 0 differing ids at every zoom). The converter is
already run-to-run deterministic on this code: no set/dict iteration reaches an
id assignment unsorted on the exercised paths (`level_source` emits links sorted
by source edge id, `network.py:1447`; scoped tables iterate in literal order;
`assemble` line order is sorted by (Apple order, name, key)).

The §Y2.1 drift (1,001 only-before / 1,030 only-after piece ids at z15, reproduced
exactly here: shipped→run1 z15 ids onlyA=1,001 onlyB=1,030, common=9,964;
`diff-shipped-run1.txt`) is **between code generations**, and it is positional
numbering all the way down:

- Source edge ids are sequential (`source_jp.py:297` `id=len(edges)`; derived
  edges take `max+1` in `pipeline.py:1011`/`:4030`). Any upstream stage change
  that inserts/removes a derived edge renumbers every later edge. Shipped→new
  evidence: source ids e15325→e15327, e15461→e15464, e15793→e15796,
  e17741→e17755, e16505→e16514 (same endpoint node-id pairs, same relations;
  8,337/9,534 common ids keep endpoints, 8,320 keep geometry, link count
  10,427→10,432, one added line key `official:157` plus 348 renumbered line
  indices — the Y2 scoped converter rules and intervening stage changes, not
  hash order).
- Piece ids are positional within a split: `_split_at_fork_divergence`
  (`network.py:1954-1962`, `#div`/`#rN` by run order along the link) and
  `corridor_merge` host/guest pieces (`#1`/`#2`, `e5565@1` split nodes). When a
  fork cut moves one vertex or a corridor merge flips host, every later piece
  of that link renumbers even where geometry is unchanged (shipped→new:
  `fork-div:e12500:217`→`:229`, `fork-div:e5819:57`→`:56`, e5817's `#div` arm
  absorbed into the un-div piece; e5565/e5566 twins separate in shipped,
  corridor-merged into `e5565#1`/`e5566#1`/`e5565#r2#2` in the new generation).

So `assemble` order-dependence (§Y2.1) is real but deterministic: identical code
+ inputs reproduce identical ids forever; any code/stage delta renumbers
positionally. The display builder was therefore coupled to a generation, not to
randomness — the fix is stable keys (§AA1.3), with the hashseed pin (§AA1.2) as
belt-and-braces.

## AA1.2 Determinism pin (run.py)

`converter/run.py:80-85` (japan branch): the `japan.py` subprocess (and its
`capture_gaps` child) now inherits `PYTHONHASHSEED=0` unless the caller already
set one. Output-neutral by evidence: post-fix runs 3–4 byte-equal the pre-fix
random-seed runs 1–2 (hashes above), so TW/HK/MO generation is provably
unaffected by construction (JP-only caller, no shared-code change: `network.py`
and `source_jp.py` are **unchanged** by this phase). Direct `python3 -I japan.py`
invocation bypasses the pin (documented in the run.py comment).

## AA1.3 Display stable-key refactor (japan_display.py)

New `LINK_SPECS` (`japan_display.py:30`, 73 entries measured on the shipped z15
package): per site, source members, endpoint node-id sets (stable uid64 /
`fork-div:<base>:<cut>` / `<host>@<n>`), relation feature-id keys, endpoint
lon/lat. Resolvers: `_resolve_link` (:140, exact normalised ends win, else
nearest endpoint pair <400 m with compatible relations; z<11 strict except an
exact shipped-id match, preserving historical low-zoom skips, with a `merged_ok`
tier for structural Rainbow/Osaki pieces), `_resolve_arm` (:198, junction arms
by member/relation/far-endpoint), `_section_chain` (:1036, graph path between
spec endpoints for corridor-merged sections). Converted call sites: Rainbow
(:292), Osaki (:362), junction repairs + drops (:875), approach/interior drops,
section restores (:1080, chain-aware for e5565), scoped-link exclusion in
`apple_arm_dips` (`_SCOPED_LABELS` :1134), Geibi relabel (:1228, by endpoint
node sets + Geibi-only relations), e3299 fold (:1252, by endpoint node pair).
Node-keyed rules (junction node ids, `MOVED_STATION_RECORD_NODES`) unchanged.

Two adoption hazards found and fixed with trials, both from converter-native
scoped rules now firing in the raw generation (§Y2.1: junction
`780354727081755150` +54.7 m, `6367207923775838105` +99.8 m; stations なんば
`5997618542166434002` +21.1 m, 水戸, 的場町):

- **Double-apply guard** (`junction_repairs`, z15 only): if a site's
  move-to-foot + drops make the straightest incident pairing sharp (>25°) and
  worse than before the repair, the whole site repair is reverted to the
  converter-native geometry. Namba: raw pairing 2.7° → moved+dropped 33.1°
  (display foot on its Apple pair sits off the converter common foot, and the
  drop was tuned to the superseded arm) → reverted, 2.7° stands. 7803 junction:
  raw 10.4° → repaired 13.5° (not sharp, guard passes; still fixed vs shipped
  raw 54.8°).
- **Station-record carry** (`prepare`, :1384): records at a moved-station node
  always take the final node point. The converter's unscoped F7 move leaves the
  Namba record 14.9 m off its node in the raw package; with the guard reverting
  the node, old==new previously skipped the carry. All 11 `MOVED_STATION_RECORD_NODES`
  records are now rec-node 0.0 m in the adopted display (verified below).

Regression lock: new display code on the **shipped** package reproduces the
shipped display **byte-identical at every zoom** (`display-shipped-newcode/` vs
pre-AA1 `build/japan/display`, `diff -rq` clean) — the refactor is
semantics-preserving on the old generation, and the same code builds the new
generation (`display-new1/`, byte-identical to the final adopted
`build/japan/display`).

## AA1.4 Adopted-generation verification

Rebuilt: `scripts/build.sh japan` (from run-4 package in place) →
`buildRegionPackages --only all --jp-pkg build/japan/display`. TW/HK/MO not
rebuilt (MD5s unchanged, table below).

| site / class | shipped display | adopted display | verdict |
|---|---|---|---|
| Tokyo B clones (Yokosuka tunnels + south throat) | e10196/e10212 `-tunnel`, throat present | identical ids/geometry class, both present | ✓ |
| Toyohashi joint (2062027888640660323) | 1.6° imm | 1.6° imm | ✓ |
| Sharp fixed-20 (§Y2.2) | all ≤10.0° imm | all ≤15.2° imm (worst Ugo-Honjo move-only 15.2° = shipped; 7803 pair 13.5° vs shipped 0.6°, converter-raw already 10.4°) | ✓ |
| Geibi relabel | Geibi off e5725 pieces, on e5712 | relations identical link-for-link | ✓ |
| e3299 fold | 36 pts, max turn 59.5° | 36 pts, max turn 59.5° | ✓ |
| Section restores | e10501 ≤0.2 m, e13755 ≤1.8 m, e5565 ≤8.2 m to Apple | e10501 ≤0.2 m, e13755 ≤1.8 m, e5565 chain pieces ≤8.9 m (merged chain restored per piece; raw chain already ≤8.9 m) | ✓ |
| Station snaps I-2 (111 sites) | 110 with record+node, 4 rec-node >2 m (max 53.55 m) | 110 with record+node, 4 rec-node >2 m (max 53.55 m); MOVED-11 all 0.0 m both | ✓ (converter-native, no double-apply: records follow final node) |
| Rainbow / Osaki structural | topology checks pass | pass (resolved by spec incl. z9/z10 merged stem) | ✓ |
| Approach peaks >42° (station arms) | 12 arm-peaks / 10 links | same 10 links; peaks identical except 的場町 e3130 interior loop 73.4°→78.5° (loop interior, node turn fixed 37.5°→0.1°; §Y.3 genuine-loop verdict stands) | ✓ with note |

Sharp rerun (Phase Y probe, adapted copy in `phaseAA1/`): 134/161 rows measured
by old piece id (27 rows name renumbered source/piece ids — verified
separately where load-bearing: e15461→e15464 Goi 0.1°, e17741→e17755 的場町
0.1°, e16505→e16514 Asunarou node min-pair 3.3°, e9669#3#2→e9669#3 node turn
30.7°→0.1°). The probe's 6 apparent 180.0° rows (e3955, e10114, e1973, e12466,
e6169, e9669#3#2) are probe artefacts: it locates the junction vertex by nearest
old site coordinates, which misfires once the converter moves the node;
direct shared-node turns are 10.8° / 0.0° / 2.7° / 0.0° / 3.6° / 0.1° (all fixed,
e3955 0.3°→10.8° from the converter arm change, still <25°). Measured rows
≥25°: 69 shipped → 62 adopted (27 unmeasured-by-id rows excluded both sides;
direct checks above cover the load-bearing ones).

Review matcher (compare2, final display vs raw Apple): union **663 → 571**
(z15 656→565: geometry 569→481, unmatched 57→57, no-shared-ID 17→18, reverse
13→9; z14 648→556: 560→473, 56→56, 17→18, 15→9). The +1 no-shared-ID is e4790
北神線, identical relations in both displays — a nearest-chain matcher artefact
(geometry differs only by the converter generation's own arm points), not a
display regression. Id-set overlap between generations is not meaningful
(renumbering, §AA1.1); the class counts are.

| artifact | before (MD5) | after (MD5) |
|---|---|---|
| japan.railpack | `633481ef284de375712476e5792be315` | `ca3094558080a5b84349cb25c004194a` |
| japan.trippack | `10a9f90c369710365beddfb4ca9e2e56` | `4e484d4c95689539a06f5eb4fd323d17` |
| all.railpack | `b6193163850a1d67269be8e96052d8fa` | `6bee26ecb20f9cc9dd510acea43efc09` |
| all.trippack | `825ee340eb16fa091fba41fe969d93a4` | `9d6d8ab073c861215634a1b6fb542d59` |
| taiwan.railpack | `ac712102d36e1384d5a52fd05516a18a` | **unchanged** |
| taiwan.trippack | `17b142993482730f738d688e9984c212` | **unchanged** |
| hk.railpack | `37c2483d7a6305c45307d5b7f27f34ac` | **unchanged** |
| hk.trippack | `3c544eefa5b912f36aa923183cf1d6a2` | **unchanged** |
| mo.railpack | `1f6f375b031b01a435c336379e58e0ed` | **unchanged** |
| mo.trippack | `43ea078de234fd12be352c7e182a6765` | **unchanged** |

Solver census (temp packcensus on final packs): **JP 256/256/0; TW 28/28/0;
HK 1/1/0; MO 1/1/0; TOTAL 286 trains / 286 emitted / 0 diagnostics** — identical
to baseline.

Tests (verbatim tails):
Converter `test_align_station.py`:
```
Ran 26 tests in 0.026s

OK
```
Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'JapanPackTests' passed at 2026-12-13 02:26:59.381.
	 Executed 1 test, with 0 failures (0 unexpected) in 1.294 (1.295) seconds
Test Suite 'TripPackTests' passed at 2026-12-13 02:27:02.145.
	 Executed 11 tests, with 0 failures (0 unexpected) in 2.763 (2.764) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 02:27:02.145.
	 Executed 12 tests, with 0 failures (0 unexpected) in 4.057 (4.059) seconds
```

Residuals (exact): converter station validation still fails on 狸小路 only
(§AA1 header — pre-existing §Y2.6a input, package written before the exit;
scoped snaps for those nodes remain removed); sharp residual 15 rows (§Y2.2
reasons stand; e3955 site now 10.8° from converter arm change, 7803 pair 13.5°
converter-native vs 0.6° shipped-display — both fixed-class <25°); approach
residual 12 arm-peaks (same 10 links, 的場町 loop interior 78.5° noted above);
review residual 571 links (`phaseAA1/after-z{15,14}/links.csv`) incl. Geibi
stub fork offset and e10426#1 parallel residual (unchanged classes from §Y2.7,
geometry now from the adopted generation); display specs are measured on the
shipped generation — a future generation whose fork cuts move >400 m endpoint
distance or whose relations change set-wise will fail loudly at z15 (by design)
rather than silently mis-resolving. Repo edits: `converter/run.py`,
`transit-style-test-app/tools/japan_display.py` (plus regenerated
`converted/japan/package/` + `network.json` from run 4, `build/japan/display/`,
demo `build/japan/{japan,all}.*` packs, and this report). No TW/HK/MO rebuild;
their generation code path shares `network.py` unchanged by this phase.

---

# Phase AB — Tram lines full comparison + fix (2026-12-13)

Scope: every Apple tram line in the JP pack, compared against raw Apple VMP4
(z15/z14 store), fixed in the display builder, JP packs rebuilt. No Swift and
no converter-generation edits (JunctionLayout both copies byte-identical
`e057609b6e8e2471f2e1f06b3d5ac0a5` before/after; converter `network.py`/
`source_jp.py` unchanged — the shipped JP pack is the display output, and the
proven converter-side gates are documented in §AB.2 with their display-layer
equivalents applied, the §Y2 precedent). Pack at start: `japan.railpack
ca3094558080a5b84349cb25c004194a` / `japan.trippack
4e484d4c95689539a06f5eb4fd323d17` (AA1 pair, MD5-verified).

## AB.1 Inventory + definition

The brief's "attr37 == 0" is the renderer's family-0 set
(`RailStyleTable.family`: 0,1,5,6,7,108,116,400...405,500,600,900...906,... →
family 0), which includes tram 900; literal Apple style-attr 37 == 0 matches
no line in the raw z15 store (distribution of 28,8xx sampled lines: 700 bus,
100 rail, 1000, 400 metro, **900 tram (83 incl. foreign tiles)**, 1400, 1300,
101, 405, ...). Evidence-based scope = **pack lines with attr37 == 900**:
49 lines, indices 641–689, 19 systems — 江ノ島電鉄 江ノ電 (641); 阪堺電気軌道
阪堺線/上町線 (642-643); 福井鉄道 福武線 (644); 函館市 2/5系統 (645-646);
広島電鉄 1-9号線・循環線・宮島線 (647-656); 伊予鉄道 松山市内 5系統
(657-661); 鹿児島市 1/2系統 (662-663); 京福電気鉄道 嵐山本線/北野線 (664-665);
熊本市 A/B系統 (666-667); 万葉線 (668); 長崎電気軌道 1-5系統 (669-673);
岡山電気軌道 東山線/清輝橋線 (674-675); 札幌市電 (676); 東急電鉄 世田谷線
(677); 東京都 東京さくらトラム (678); とさでん交通 伊野線/後免線/桟橋線
(679-681); 富山地方鉄道 1-6系統 (682-687); 豊橋鉄道 東田本線/豊鉄市内線
(688); 宇都宮ライトレール ライトライン (689). Not trams by this evidence:
えちぜん鉄道 (attr37 100), 銚子電鉄 (no 900 line in pack), 福井鉄道 福武線
*is* 900 in pack/raw Apple despite its rail-like operation (kept in scope).

Census method: `phaseAB/census.py` (tram-tile-restricted compare2-style
matcher: pack z15/z14 links carrying a 900 relation vs stitched raw Apple
chains with fid overlap, path extension along the Apple graph; station
records vs nearest same-name raw Apple node, node point and record lonlat
separately; raw tram chains vs pack coverage). Artefacts in temp `phaseAB/`
(`before/`, `final/`, `per-operator.csv`, `compare-z{15,14}/` = AA1 compare2
on final display, `display-test/`, logs); key CSVs copied to the corridor
session as `phaseAB-{before,final}-z{15,14}-{links,stations}.csv`,
`phaseAB-per-operator.csv`, `phaseAB-compare-z{15,14}-links.csv`.

## AB.2 Census before + mechanism classes

Geometry (z15, 650 tram links, 0 unmatched): maxdev hist
[≤2m 353, 2-5 138, 5-10 87, 10-20 47, 20-50 25], mean-of-means 1.18 m,
max 41.36 m. Ranked systems (links >10 m / worst): とさでん交通 32/76
(後免線 worst 41.4 m, 伊野線 40.4 m), 万葉線 7/24 (e11845 whole-link ~26 m
mean offset), 広島電鉄 11/104 (loop ends ≤17.4 m), 伊予鉄道 5/34 (loop
21.1 m), 京福 3/22, 札幌市電 3/25, 熊本市 2/35 (A系統 23.8 m endpoint),
富山地方鉄道 1/44 (22.4 m endpoint), 鹿児島市 2/37. z14 near-identical
(hist 353/134/88/48/26+1 artefact, max 77.0 m matcher artefact on e4286).

Stations (624 tram records): node-to-nearest-same-name-Apple-node ≤2 m only
398/591 with-dev (p50 3.9 m, p90 12.6 m, max 77.1 m 高見馬場）; 267 records
sit >2 m off their own node lonlat (max 14.7 m, N02 platform centroid vs
projected node). Worst node offsets concentrate in 松山市 loop stations
(本町六丁目 64.8 m, 古町 63.7 m, 南堀端 56.2 m), 高知 後免線 (北浦 56.5 m,
清和学園前 55.7 m, 小篭通 48.7 m, 住吉通 41.4 m), はりまや橋 child 40.1 m,
富山 新富町 38.0 m, 万葉線 六渡寺 36.6 m, 鹿児島 高見馬場 77.1 m.

Connectivity: 755 raw tram chains in tram tiles, **1 unmatched** (松山市
chain 12308734654197675864→5534834766122391954, mindist to pack 0.0 m —
a parallel per-direction Apple chain over e574's corridor; geometrically
covered, chain-level duplicate). Pack topology matches the Apple graph 1:1
at every evidenced site (Kagoshima fork, はりまや橋 children, 狸小路 pair,
的場町 loop split e3130/e3133, Matsuyama loop): no missing links, no
invented connections — the defects are geometry + node placement only.

Mechanisms (all converter-side gates in `network.align_group`, proven by
site dumps): (T1) station nodes move only to a non-clamped *foot* within
`STATION_ALIGN_M`=15 m lateral — along-track displacement to the Apple
station node (高見馬場 77 m along-track, node already on-chain) is never
taken; (T2) lateral >15 m keeps taper-only behaviour, and short tram
sections (200-500 m) are taper-dominated, leaving whole-link offsets of
10-40 m (Kochi street-running follows the N02 road-centreline digitisation,
Apple track sits on its own alignment); (T3) scoped I-2/Y2 snaps cover only
listed sites (≤25 m), no tram-general rule existed; (T4) station *records*
keep the N02 platform centroid while the node is the projected point
(rec-node class, 267 tram records); (T5, found during this fix)
`_apple_chains` stitch orientation is not reliably frm→to — tid↔point
pairing by chain position swaps for some chains, and backward path
extension through a reversed chain scrambles the assembled path, dropping
bow/throat vertices from a splice (e12516/e12521, see §AB.4).

## AB.3 Fix (display builder, `transit-style-test-app/tools/japan_display.py`)

Generic tram mechanism `tram_fix` (:1180, called in `prepare` :1701 for
z>=11 after junction repairs/arm dips; tram scope computed from lines.json
attr37==900 at :1670), no per-site tables:

- **Splice**: every z11/z13/z14/z15 link carrying a 900 relation is matched
  to its Apple chain path (seed by relation-fid overlap in bbox tiles,
  extension along the Apple graph like compare2's `build_path`, whole-path
  oriented to the pack direction) and its interior replaced by the Apple
  subrange between its endpoints' feet (foot points rounded to the level
  grid :1431 — the Swift pack writer rejects fractional grid coords, hit
  and fixed during this phase; hairpin guard vs original geometry).
- **Node snaps**: a node whose incident links are *all* tram links moves to
  an Apple node id lying on every incident link's matched path within
  100 m (the common Apple station/junction node the pack node conflates —
  covers T1 along-track and T2 lateral cases: 高見馬場→Takamibaba 75 m,
  はりまや橋 EW child→Apple node 12654417166704245037 40 m, 狸小路 children
  →the two distinct Apple 狸小路 nodes). Non-station junctions on a single
  Apple chain (pack-only splits, e.g. 的場町 loop node
  6287533505897514750) move to the common foot (≤25 m, feet agree <3 m).
  Guards (I-2 set): target claimed by another node (<2 m), two nodes
  snapping to the same Apple id/point (sibling hazard — both stay), station
  target within 10 m of another station node, incident neighbour <12 m
  after the move, mixed tram/rail incidence (endpoint kept, interior still
  splices to its feet). No links added/removed anywhere.
- **Tid pairing**: `_apple_nodes` (:824, tile node records) pairs Apple ids
  to points authoritatively (T5), and chains are oriented frm-first inside
  `tram_fix` using those points (:1221) so extension flips are correct.
- **Records**: after the loop, every tram record with a node takes its
  final z15 node point (`prepare` :1737, AA1 carry principle generalised
  to the tram scope); parents sharing a moved child's old point follow.
  A final dedup pass (:1449) removes consecutive duplicate points created
  when a moved node lands on an existing interior point (e3125 z14 — the
  pack writer rejects repeats; hit and fixed during this phase).

Regression scope proof (final display vs AA1 display, byte diff by level):
z15/z14/z13/z11 changed links are tram-relation links only (**0 non-tram
links changed**, 0 added/removed at every level); z09/z07/z05/z03/z02
byte-identical; station lonlat changes 605 records, **0 non-tram records**.
Toyohashi joint (2062027888640660323, Phase H site, non-tram e12208):
immediate through-bend 1.6° in final z15 — unchanged.

## AB.4 Census after (final display)

Geometry z15: maxdev hist **[≤2m 641, 2-5 3, 5-10 5, 10-20 1]**, mean-of-means
**0.02 m** (was 1.18), max **11.27 m** (was 41.36). z14: [640, 4, 5, 1],
mean 0.11 m, max 11.26 m. Every system collapses to ≤~0.3 m mean except the
endpoint-residual links below (per-operator table `phaseAB-per-operator.csv`;
worst before→after: 後免線 maxdev-mean 17.08→0.00 m / max 41.4→0.0,
伊野線 9.02→0.00 / 40.4→0.0, 万葉線 7.40→0.00 / 32.6→0.0, A系統熊本
23.8→0.0 m endpoint, 嵐山本線 20.2→0.0, 広島循環線 loop 17.4→0.0).

Stations z15: node dev ≤2 m **583/591** (was 398), record dev ≤2 m 587
(was 168), rec-node >2 m **0** (was 267). Exact-name >2 m residuals (8):
five are name-variant matcher artefacts at **0.0 m** to the nearest Apple
node of any name (本町六丁目 children → 本町6丁目 tids
7010850800807354980/15889730902760201281, 南堀端 → Minami-Horibata
17858535906309144271, 本町三丁目 → 本町3丁目 16861556209928324536,
本町五丁目 → 本町5丁目 15607051381965395210 — verified by proximity scan);
three are true residuals, all endpoint-only with dot-on-lane proven in
§AB.5: 天王寺駅前 11.27 m (7 m link e3533, neighbour guard), 松原 6.43 m
(9 m links e8088/e8089, neighbour guard), 富山 tram child 4.41 m on e12406
(複合駅 guard set at 富山駅 complex).

Geometry residuals (all endpoint feet, interiors on Apple): e3533 11.27 m
（天王寺駅前 above), e586/e585 8.71/8.56 m at Matsuyama junctions
8073171235159465150/560786587669035604 (mixed 高浜線 rail incidence — nodes
kept by design), e1560 7.85 m at 帷子ノ辻 junction 7479638221736956940
(candidate Apple junction point 7.2 m from sibling node 274596251132944822
which already sits on it — neighbour guard; pack fork split retained),
e3556 7.19 m at 住吉 junction 3666547703992634430 (candidate 3.3 m from
sibling node 7964156551678254971 — same class), e8088/e8089 （松原 above),
e12406 4.41 m （富山 above), e3524 3.0 m interior (阪堺線， path-assembled
link, ≤3 m class), e3188 2.75 m endpoint (Hiroshima fork node
1445547956966648819). Junction census (41 tram-node rows): footmax >2 m now
5 rows (the above; was 14).

Connectivity after: 754/755 tram chains matched, the same 1 duplicate
parallel chain at mindist 0.0 m (§AB.2) — deliberate divergence list is
exactly: that duplicate chain (pack single link covers the corridor), the
mixed-incidence junction nodes 8073171235159465150/560786587669035604
(physical junctions kept at pack points, Apple per-street corners retained
as separate Apple nodes — moving them would falsify the 高浜線 junction),
and the two fork-sibling nodes above (pack retains both fork nodes; Apple
has one junction node already occupied by the sibling). No real connection
gained or lost: link/node counts unchanged at every level, solver census
§AB.6 identical.

AA1 compare2 matcher on final display (same matcher as §AA1.4 baseline):
review union **571 → 546** (z15 565→540, z14 556→531; entered set **empty**
at both levels; 25 links left review at both levels: e7414, e7425-e7427,
e7433-e7436, e7439-e7442, e7476-e7478 (Kochi), e11845/e11846 (Manyo),
e13826 (Toyama), e1555/e16382 (Keifuku), e18370/e18445, e18839 (Kumamoto
A), e589/e617 (Matsuyama)). The T5 orientation bug was caught here first
(e12516/e12521 entered review with maxrp 67.87/38.36 m on the pre-fix
build while pack→raw was 0.0 m); after the frm-first orientation fix they
measure maxrp 1.44/0.00 m (z15) and the fix touches exactly 4 links per
level (e7488 Kochi 桟橋線， e11216 Fukui 福武線， e12516/e12521 Utsunomiya).

## AB.5 Dots (StationLayout replication, temp kinkharnessW PhaseABTests)

Production replication (makeContext/tileLayout, StationLayout, dotsOnly)
on the final pack, tram records = routeType 900:

```
TRAMAB z=15 selZ=16.5 styleZ=15.5 tramLines=49 decoded=30307 homeTramRecords=620 markers=604 dots=608 noJunction=0 laneMaxM=0.01 laneGt2m=0 missing=16 terminus=53/53
TRAMAB z=14 selZ=15.5 styleZ=14.5 tramLines=49 decoded=14088 homeTramRecords=620 markers=594 dots=603 noJunction=5 laneMaxM=0.02 laneGt2m=0 missing=26 terminus=48/53
TRAMAB z=15 selZ=18.5 styleZ=17.5 tramLines=49 decoded=30307 homeTramRecords=620 markers=604 dots=608 noJunction=0 laneMaxM=0.01 laneGt2m=0 missing=16 terminus=53/53
```

(street = SELZ 18.5 run.) Every measured dot is centred on its rendered
tram lane (laneMax 0.01-0.02 m, 0 dots >2 m). Terminus dots (degree-1
nodes incl. loop termini 的場町/狸小路 children) present 53/53 at z15
canon+street; at z14 48/53 own markers, the 5 collapsed to their parent
marker (children window starts at 15.0 — by design below handoff).
"Missing" records are exactly the by-window ones: z15 missing 16 = all
parent records whose window ends/opens outside the style floor (15 parents
window-end 15.0 + 狸小路 parent window-start 16.0, verified against
stations.json); z14 missing 26 = children with window-start 15.0 (parent
shown instead) + 1 ended parent. Labels anchor at the record point, which
is now the node point for every tram record (rec-node 0.0 m, §AB.4).

## AB.6 Rebuild, solver census, tests

Rebuilt `scripts/build.sh japan` + `build_region_packages.py --only all
--jp-pkg build/japan/display`. Two build faults were hit and fixed in
`tram_fix` en route (fractional foot grid points rejected by the Swift
pack writer; e3125 duplicate point) — both now covered by the int-grid +
dedup guarantees in §AB.3 and by `test_japan_display_tram.py` test_c.

| artifact | before (MD5) | after (MD5) |
|---|---|---|
| japan.railpack | `ca3094558080a5b84349cb25c004194a` | `2af566bf9a0d7028315fa76f6ce51dc5` |
| japan.trippack | `4e484d4c95689539a06f5eb4fd323d17` | `eb0ebdf406a235a5d6e80616b7c746ed` |
| all.railpack | `6bee26ecb20f9cc9dd510acea43efc09` | `aed88981cfdaf8e74286310523c84920` |
| all.trippack | `9d6d8ab073c861215634a1b6fb542d59` | `10153fefa602feaa2a2687931313ea4a` |
| taiwan/hk/mo | AA1 values | **unchanged** (`ac712102…`/`37c2483d…`/`1f6f375b…`, trip `17b14299…`/`3c544eef…`/`43ea078d…`) |

Solver census (temp packcensus, final packs): **JP 256/256/0; TW 28/28/0;
HK 1/1/0; MO 1/1/0; TOTAL 286 trains / 286 emitted / 0 diagnostics** —
identical to baseline, topology untouched.

Tests (verbatim tails):
Converter `test_align_station.py` (in converter dir):
```
Ran 26 tests in 0.028s

OK
```
New `tools/test_japan_display_tram.py` (synthetic tile, splice+snap,
reversed section points, backward-extension bow regression):
```
Ran 3 tests in 0.005s

OK
```
Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'TripPackTests' passed at 2026-12-13 03:17:40.384.
	 Executed 11 tests, with 0 failures (0 unexpected) in 2.565 (2.567) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 03:17:40.384.
	 Executed 12 tests, with 0 failures (0 unexpected) in 4.073 (4.075) seconds
```
(JapanPackTests 1 + TripPackTests 11 = the 12 executed; suite line for
JapanPackTests is in `phaseAB/demo-tests2.log`.)

## AB.7 Residuals (exact)

- Geometry endpoint residuals ≤11.27 m at the 8 links/nodes listed in
  §AB.4 (5 junction/station guard cases + e3524 3.0 m interior + e3188
  2.75 m endpoint): interiors are on Apple everywhere (mean dev ≤0.11 m
  project-wide at z14, 0.02 m at z15); these are pack-node-vs-Apple-node
  placement at fork/complex nodes where a sibling pack node already sits
  on the Apple junction, the link is <12 m (neighbour guard), or incidence
  is mixed tram/rail (Matsuyama 485/487). Deliberate, with evidence above.
- Station exact-name residuals: 5 name-variant artefacts at 0.0 m
  proximity (§AB.4); true node residuals 天王寺駅前 11.27 m, 松原 6.43 m,
  富山-child 4.41 m (dots on-lane per §AB.5 harness, laneMax 0.02 m).
- Connectivity: the 1 duplicate parallel Apple chain at Matsuyama
  (mindist 0.0 m to e574) remains chain-unmatched by design (single pack
  link covers the corridor; solver topology unchanged, 286/286).
- Converter-side equivalent (not taken this phase): a tram-general station
  scope in `network.level_source` (along-track common-endpoint snaps to
  100 m + lateral gate for rtype-21 stations) would fix T1/T2 at source;
  the display-layer fix above ships the same geometry in the pack. If a
  future converter generation is taken, `tram_fix` is idempotent against
  it (splice-to-Apple again = same points) but the node-snap guards should
  be re-checked against the new generation's validation (狸小路 sibling
  class, §Y2.6a).
- Review residual after AB: 546 links (`phaseAB/compare-z{15,14}/links.csv`),
  all pre-existing non-tram classes from §AA1 (entered set empty).
Repo edits: `transit-style-test-app/tools/japan_display.py`,
`transit-style-test-app/tools/test_japan_display_tram.py` (new), regenerated
`build/japan/display/`, demo `build/japan/{japan,all}.*` packs, and this
report. No converter, no Swift, no TW/HK/MO edits.

---

# Phase AD — Nishi Kyushu Shinkansen + tram intersection disconnects (2026-12-13)

Scope: two user-named defects — (1) "big problem with nishi kyushu shinkansen"
(screenshot 232: red line bends oddly/east stub at Nagasaki), (2) "intersection
issues with surface trams still not fixed, intersections appear disconnected".
Apple VMP4 is truth; physical topology only (crossing ≠ connection unless the
Apple graph/physical junction says so). Pack at start: `japan.railpack
2af566bf9a0d7028315fa76f6ce51dc5` / `japan.trippack
eb0ebdf406a235a5d6e80616b7c746ed` (AB pair). No Swift edited (both TransitCore
copies verified byte-identical before/after: JunctionLayout
`e057609b6e8e2471f2e1f06b3d5ac0a5`, RailMerge `6727657859eda1eefe0bbf9e4db290c3`,
StationLayout `235b414e8c950449a034a1b73583fb43`); no converter edits (display-layer
fix per §AB/§Y2 precedent, converter gate in §AD.1). Artefacts in temp `phaseAD/`;
key CSVs in the corridor session as `phaseAD-tram-xing-{A,B}.csv`,
`phaseAD-nishi-z{15,14}-links.csv`, `phaseAD-compare-z{15,14}-links.csv`.

## AD.1 Nishi Kyushu Shinkansen — census, mechanism, fix

**Apple truth (z15, 14 chains carrying fid 7299692522016367250).** One linear
chain Nagasaki→Takeo-Onsen. Nagasaki terminus: tid 9087774465158789078
'(129.869028,32.751936) deg 1, parent 10984696931822791469; Main Line terminus
tid 10744628989013999716 (129.868702,32.751947) deg 1, same parent — distinct
children 30 m apart, pack nodes 10136/2349 exact. Isahaya throat: unnamed
junction tids 5972386600825743047 (130.03720,32.84234) → 2389987063406824230
(130.03839,32.84343) → 7207917129171363548 (130.04146,32.85121) → '諫早'
3549746252442693064 (130.04129,32.85174) → '諫早' 2741877999052786196
(130.04102,32.85260, = pack Shinkansen child node 10137) → 5010151484154073613
(130.04060,32.85418) → 12934688951870440298 (130.03778,32.86325) → '諏訪' →
'新大村' 10281520991540139958 (129.95735,32.93262) / 2511594142653875591
(parent 12342442438668647830) → 9117021962138484161 → '嬉野温泉'
8946215371932834864 (129.99896,33.10640) → 17286437692171601081 (fork,
130.01655,33.19279) → '武雄温泉' 1061658713050798636 (130.02271,33.19614,
parent 14927807065215432159) on the merged みどり・ハウステンボス/Sasebo/
Shinkansen chain. Gauge-change relay at Takeo-Onsen: Apple Shinkansen chain
terminates at tid 1061658713050798636; JR child tid 13271602523744425250
(130.02348,33.19656) is a separate child of the same parent — pack mirrors
this (Shinkansen child node 10140 vs JR child node 1967; connector
e2280#div carries only Sasebo/Kamome relations, no line 5). No through
physical connection east of Takeo-Onsen in either graph.

**Defect census before (z15, AB-after pack).** Of 15 line-5 links, 11 are
Apple-faithful (max ≤1.41 m). Four are not: **e12500#div3** (Isahaya throat
piece, endpoints 50 m apart) is *unmatched* — 119 points, 39,403 m: it runs
from fork node 10414 out along the full Nagasaki approach, folds at pack
pt61 == the Nagasaki terminus node point exactly, and retraces back to
Isahaya (outbound chord pt53→pt54 is a 1.2 km straight ~1 km east of the
e12500#div corridor — the "east stub"/odd bend of screenshot 232, crossing
the Nagasaki tram terminus spuriously). **e12500#r2**: mean 4.97 / max
19.56 m, max_rp_int 19.53, headmax 24.5°. **e2280** (Takeo stem): mean
4.91 / max 13.40 m, foot_a 12.27 m. **e12500#div2**: mean 1.34 / max
3.33 m. Same retrace at z14 (39,312 m, 85 pts), z13 (72 pts), z11 (7,012 m
decimated); absent at z10/z9 (overview pieces are short sub-segments).

**Mechanism (proven).** Converter fork-div/condition assembly
(`network._split_at_fork_divergence` :1901 slices the source piece
e12500 at fork indices 200/202/219/229; the far piece div3 is then laid
from its Apple-aligned subrange): the assembled div3 wraps the whole
source chain — Isahaya→Nagasaki→Isahaya. The Phase V retrace guard
(`network.py:1467`) only truncates interior vertices coinciding with the
*B* endpoint within 2.5 m with a >120° fold; div3's fold at pt61
coincides with *neither* endpoint (fork 10414 / station 10137), so it
escapes into the pack at every detail level. Renderer is innocent: it
faithfully draws the retrace chords.

**Fix (display builder, `nishi_fix` in `japan_display.py`, called in
`prepare` for z>=11 after `tram_fix`, scoped to fid 7299692522016367250).**
Links carrying the line are tested for retrace (polyline length >
4× endpoint span + 500 m) or Apple-path deviation (mean > 1 m and max >
3 m, path assembled as in `tram_fix` with frm-first orientation §AB.3);
retrace links are endpoint-seeded (both feet on the seed chain within
25 m — midpoint seeding picks the Nagasaki chain, whose midpoint the
retrace visits). The interior is replaced by the Apple subrange between
the endpoint feet (int grid, dedup; retrace links must collapse in
length, others must improve the deviation score; hairpin guard as in
`tram_fix`). No node moves (Isahaya/Takeo station nodes are
mixed-incidence; feet ≤12.3 m). Regression scope (before/after display
byte diff): z15/z14/z13 changed links = **e2280, e12500#r2, e12500#div2,
e12500#div3 only**; z11 = e2280/#r2/div3 (div2 deviation 0.71/1.99 m at
z11 grid, below trigger); z10 and below byte-identical; 0 nodes moved,
0 links added/removed at every level; lines/stations/manifest identical.

**Census after (compare2, same matcher as §AB.4).** div3: unmatched
39.4 km → mean **0.08** / max **0.09** m, len **50.6 m** (z15; z14
0.12/0.18). #r2: 4.97→**0.13** / 19.56→**0.70** (z14 6.02→0.18 /
19.68→0.83). div2: 1.34→**0.03** / 3.33→**0.70**. e2280: mean
4.91→**1.36**, max_rp_int 7.23→**0.0** (interior on Apple); max 12.27 m
remains at foot_a — the Takeo Shinkansen child node point itself (§AD.3).
All other line-5 links unchanged (≤0.84 m feet). Full-pack compare2
review union **546 → 545** (z15 540→539, z14 531→530; **entered set
empty** at both levels; exited = e12500#div3 only). Station dots: every
line-5 station node is a link endpoint (Nagasaki child foot 0.0 m,
Isahaya child div3 foot_b 0.09 m, Takeo child = e2280 endpoint) — dots
sit on their lanes by construction; stations.json byte-identical.

## AD.2 Tram intersections — full census vs Apple graph

Method: pack z15 graph census (`tram_xing.py`: pack shared-node sites +
geometric segment crossings tram×non-tram/tram, clustered) classified
against raw Apple z15 chains (tram-tile load, 3 m stitch; shared = same
tid is endpoint of a tram-fid chain and an other-fid chain within 40 m),
plus rendered-gap harness (temp kinkharnessW `PhaseADTests`: production
`tileLayout`/`drawnMP` replication; LANE-GAP = max pairwise distance
between drawn endpoints of same-lane pieces at a node, XGAP = drawn
lane-to-lane min distance at non-node crossings; canonical SELZ 16.5,
street SELZ 18.5, z14 SELZ 15.5).

| class | count | Apple verdict | rendered |
|---|---|---|---|
| A pack shared node, tram+non-tram | **4** (Matsuyama 8073171235159465150, Matsuyama 560786587669035604, Tennoji 2962503470087176366, Abeno abeno-north) | Apple shared tid at all 4 (8.6 / 8.5 / 7.8 / 0.0 m from pack node) | LANE-GAP **0.00 pt** every lane (canonical+street+z14); branch-lane endpoint == stem-lane endpoint exactly (site dumps) |
| A′ tram-only junctions deg≥3 | **37** pack nodes | matches Apple 1:1 (§AB.2) | LANE-GAP **0.00 pt** all measured lanes |
| B non-node crossings tram×non-tram | **34** clustered rows | nonode (grade-separated) 28 rows; Apple crossing-split artefact 4 rows (Ōji, below); unresolved 2 rows resolved nonode (Toyama) / false (Nagasaki div3, §AD.1) | XGAP **0.00 pt** at all 8 measured sites |
| B tram×tram crossings | **2 sites** (的場町 e3134×e19083, はりまや橋 e7413×e7490) | nonode diamonds, separate child tids under one parent in both graphs | XGAP **0.00 pt** both |
| I interchange termini (distinct nodes, walk) | Hiroshima tram terminus, Kochi 高知駅前， Nagasaki 長崎駅前， Tennoji tram stub | distinct tids, no shared parent in Apple *or* pack (below) | lanes correctly do not meet; dots on own lanes (§AB.5) |

**Class A detail.** Matsuyama 485/487 and Tennoji keep their §AB.4 pack
points (8.6/8.5/7.8 m from the Apple junction tids 1353006011699907277 /
3550325072079071950 / 8167153172803723042 — mixed-incidence keep by
design); Abeno abeno-north sits on Apple tid 13286282039182140876
(0.0 m). At all four, the tram lane's drawn endpoint coincides with its
own lane's endpoint in the merged stem (0.00 pt); the 2.77–4.00 pt
(canonical) / 4.72–6.64 pt (street) distance from the tram endpoint to
the *other* system's centreline is the parallel slot separation inside
the stem bundle (e.g. Matsuyama stem slots −1.5/+2.0 pt in a 5.5 pt
bundle), not a gap — lanes meet at the shared endpoint point. No
renderer change is justified (JunctionLayout/RailMerge behaviour is
Apple slot assignment; same-lane continuity is exact).

**Class B detail.** The 28 nonode crossings are street-level tram
crossings of rail/metro viaducts and tunnels (Sakura Tram×subways,
Hankai×Osaka Loop/Nankai/Metro, Hiroshima×Astram, Sapporo×Nanboku,
Keifuku×Hankyu/Sagano, Kumamoto×Hohi, Kochi×Dosan, Matsuyama loop×
Takihama south arm): lanes cross without a junction — correct, and
rendered XGAP is 0.00 pt at every measured site (的場町， はりまや橋，
Ōji×3, Toyama, Matsuyama-south, Nagasaki control). The 4 "Apple shared"
rows are Tokyo Ōji only: tids 11282196263772988831 / 551621060797695420
are unnamed Apple crossing-split nodes (deg 3 = tram-through +
Shinkansen-through with 2 pt / 8 pt merged segments; the tram neither
forks nor terminates there; the JR row's matching tid does not even
carry the JR fid). Physical Sakura Tram×JR/Shinkansen/Namboku at Ōji is
grade-separated/under-viaduct: pack X-crossing is correct (Apple
geometry is truth; Apple graph node ≠ physical junction here).
Matsuyama-south (e588×e18176) is nonode in both graphs (the shared node
is the north junction 485). Toyama e12477×e13786#div: Apple shinkansen
chain passes 22.7 m from the pack crossing (merged-stem geometry class,
§AB.4) — nonode, lanes cross at 0.00 pt. The Nagasaki
e7249×e12500#div3 row was the §AD.1 retrace's false crossing: after the
fix the harness finds no div3 geometry at the tram site (NOTFOUND) and
the crossing is gone from the pack census.

**Tram×tram diamonds.** 的場町/稲荷町 (Hiroshima): Apple has four
稲荷町 tids (2769776305121193587, 3656400383186407161,
5071366272675364720, 12940399932990796331; parent 10854687169964075234)
and two 的場町 tids (parent 16004373355358183511); the 5号線 crosses the
loop without a shared tid — pack children nodes 2697/10165 + junctions
2654/2698 mirror it 1:1 (§AB.2 verdict stands); rendered crossing gap
0.00 pt. はりまや橋 (Kochi): Apple NS tid 9526402191604261730 + EW tid
12654417166704245037 (parent 6507460786549199696), nonode diamond; pack
two children + parent; 0.00 pt. (First-pass XGAP at はりまや橋 read
19.7 m from an endpoint-only distance metric on properly intersecting
segments; corrected proper segment-intersection measurement = 0.00 m —
harness bug, not pack geometry.)

**Interchange termini (walk — correctly disconnected).** Hiroshima:
Apple tram tid 11484722044444854671 '広島' parent=None deg 1 vs JR tids
5637643398430130481/10973938969058740239 parent 11509106426135527722;
pack tram record standalone node 10164, ~90 m from JR child node 4921 —
identical structure. Kochi: Apple 高知駅前 tid 6248363848290724426
parent=None deg 1 (133.543670,33.566789) vs JR 高知 tid
14891546628776049682 parent=None (133.543612,33.567179), 44 m; pack
matches. Nagasaki: Apple tram tid 9816382724184007553 parent=None vs JR
parent 10984696931822791469, ~263 m station-front walk; pack matches.
Tennoji: Apple tram tid 8167153172803723042 parent=None; pack tram
terminus node 2993 on its own stub lane 13 m from junction node 2991
(§AB.4 residual, dot on-lane). Toyama 富山 is the opposite control:
Apple children 4593192014260142378/11434828084917895561 coincide and
share parent 500603010079769533; pack children are parent-linked
(475099458686420285) and cluster. 松原 short links e8088/e8089 and the
帷子ノ辻 (7479638221736956940, LANE-GAP 0.00: e1551+e1553) / 住吉
(3666547703992634430, 0.00: e3518+e3531) junctions meet at their pack
nodes exactly as in §AB.4 — no change.

**Conclusion for defect (2):** no builder or renderer fix is justified
at any tram site. Every at-grade physical junction in Apple/pack meets
with rendered gap 0.00 pt; every non-member crossing is correctly
drawn crossing (0.00 pt where measured); every remaining visual
separation is the Apple-faithful walk interchange or slot separation
above. The one real disconnected-appearance defect in the tram
evidence was Nishi Kyushu div3's retrace crossing the Nagasaki tram
line (§AD.1), now removed. Parent photographs after the rebuild are
expected to show the Nagasaki red approach on the div corridor with no
east chord, and tram diamonds/junctions unchanged (already meeting).

## AD.3 Rebuild, solver census, tests, residuals

| artifact | before (MD5) | after (MD5) |
|---|---|---|
| japan.railpack | `2af566bf9a0d7028315fa76f6ce51dc5` | `4c87de2f2a541dd7eef4c9976f00f6bd` |
| japan.trippack | `eb0ebdf406a235a5d6e80616b7c746ed` | `81206ce2c1ce198834dd8af1b088ffc4` |
| all.railpack | `aed88981cfdaf8e74286310523c84920` | `7998a15b0b56b0022119b862d3538571` |
| all.trippack | `10153fefa602feaa2a2687931313ea4a` | `b2f2863727d6b4c8ed4cea877511a5bf` |
| taiwan/hk/mo railpack | `ac712102d36e1384d5a52fd05516a18a` / `37c2483d7a6305c45307d5b7f27f34ac` / `1f6f375b031b01a435c336379e58e0ed` | **unchanged** |

Solver census (temp packcensus, final packs): **JP 256/256/0; TW 28/28/0;
HK 1/1/0; MO 1/1/0; TOTAL 286 trains / 286 emitted / 0 diagnostics** —
identical to baseline, topology untouched.

Tests (verbatim tails):
Converter `test_align_station.py`:
```
Ran 26 tests in 0.027s

OK
```
New `tools/test_japan_display_nishi.py` (synthetic tile: retrace
excision by endpoint seeding, deviation splice, clean-link no-op):
```
Ran 3 tests in 0.005s

OK
```
`tools/test_japan_display_tram.py` (§AB, regression):
```
Ran 3 tests in 0.003s

OK
```
Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'TripPackTests' passed at 2026-12-13 03:58:08.652.
	 Executed 11 tests, with 0 failures (0 unexpected) in 2.588 (2.588) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 03:58:08.652.
	 Executed 12 tests, with 0 failures (0 unexpected) in 3.855 (3.856) seconds
```

Residuals (exact):
- e2280 endpoint: Takeo-Onsen Shinkansen child node 10140 sits 12.27 m
  off Apple tid 1061658713050798636 / its chain (foot_a 12.27 m,
  headmax 88.9° on the node tail segment, z15); interior is on Apple
  (max_rp_int 0.0 m). Mixed-incidence station node kept (§AB.4
  Matsuyama class); the dot is at the node = lane endpoint.
- div3 at z14 keeps a 0.3 m foot-to-node micro-segment (headmax
  104.8° in compare2's heading metric; mean/max dev 0.12/0.18 m) —
  sub-metre, invisible at any zoom.
- e12502 (2 pt Shin-Omura connector, unchanged): mean 0.81 / max
  0.84 m, feet 0.8 m — on Apple.
- Toyama merged-stem crossing offset: Apple shinkansen chain 22.7 m
  from the pack e12477×e13786#div crossing point (pre-existing
  §AB.4 complex class); crossing itself is nonode in both graphs.
- All §AB.7 residuals stand unchanged (no tram link changed): Matsuyama
  junctions 8.6/8.5 m, 帷子ノ辻 link 7.85 m, 住吉 7.19 m, 松原 6.43 m,
  天王寺駅前 11.27 m, 富山-child 4.41 m — pack-node placement at
  fork/complex/mixed-incidence nodes with lanes meeting at the pack
  nodes (0.00 pt measured §AD.2) and dots on-lane (§AB.5).
- Converter-side equivalent (not taken): `_condition_merged` astr
  assembly for fork-div pieces must not wrap the full source chain
  into a short piece, and the Phase V retrace guard should also catch
  folds at interior vertices coinciding with neither endpoint (any
  interior revisit of the far terminus with a >120° fold). The
  display-layer fix above is idempotent against such a generation
  (a faithful short div3 scores mean ≈ 0 and never triggers).
- Review residual after AD: 545 links (`phaseAD/compare-z{15,14}-links.csv`),
  all pre-existing non-tram classes from §AA1 (entered set empty).
Repo edits: `transit-style-test-app/tools/japan_display.py`,
`transit-style-test-app/tools/test_japan_display_nishi.py` (new),
regenerated `build/japan/display/`, demo `build/japan/{japan,all}.*`
packs, and this report. No converter, no Swift, no TW/HK/MO edits.
