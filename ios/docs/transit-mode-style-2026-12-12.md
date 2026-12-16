# Phase T — Apple Maps Transit-mode style comparison (2026-12-12)

New doc (not appended to `junction-kink-audit-2026-12-12.md`, which parallel
dispatches I-1/I-2 were appending to). Evidence frame: parent session
`/Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/jtm-visual-2026-12-12/`
(148 Transit city, 149 Explore city, 150 JTM city, 145/146 Transit at/street B,
102/103, 105/111 JTM street). Pixel samples below were measured from those
files with ffmpeg raw-video histograms (dominant colour in matched crops);
all style numbers are from the decoded sheets named in §T.1.

## T.1 RE mapping: record → mode → sheet → period

There is **no Explore transit-line record family and no Transit sheet**.
Mode, sheet (scale) and period are three independent matcher axes:

| Axis | Attribute / selector | Values | Owner RE |
|---|---|---|---|
| Mode (overlay) | `65549` overlayType, display-style byte 1 | `2` = Transit (`VKMapDisplayStyleTransit`); required by every transit-line leaf chain (`chain=65549:[2]`) | handbook 04 STYL-004/016 |
| Sheet (scale) | contentScale `S`, `S > 1.9` test @ `0x1cbf542c0` | Retina `default-65117@2x.styl`; 1× `default-58550.styl`; macOS Maps (Mac idiom, TargetDisplay 0) loads these, **not** `-iosmac` | 04 STYL-001 |
| Period (light/dark) | `65537` timePeriod, display-style byte 0 | 0 day / 1 night record pairs (e.g. JR 3591/3592) | 04 STYL-005/016 |
| State | `65550` applicationState | 0 Browse, 1 Route Selection, 4 Feature Selection, … (selected via `65538`) | 04 STYL-004/005 |

`runtime/transit-style-data.txt` is the **iosmac** dump (TargetDisplay 2,
widths ×1/0.77): its records 3567–3644 are retina records 3571–3648 (id +4,
INDEX change log / STYL-001). Its `CTX` lines are the matcher paths, e.g.

```
CTX style=3567 path=5:1;1:default;65537:0;65605:default;37:2;65550:0;10:default; chain=65549:[2];
CTX style=3587 path=...37:2;65550:0;10:14;  chain=65549:[2];   (JR/private rail)
CTX style=3591 path=...37:101;65550:0;      chain=65549:[2];   (high-speed rail)
CTX style=3601 path=...37:0;65550:0;10:default; chain=65549:[2]; (urban default)
CTX style=3619 path=...37:0;65550:0;10:2;   chain=65549:[2];   (metro, Significance 2)
```

Karpathy-style reading of that file as "3567 = Explore" is wrong: 3567 is
rail-default **day Browse Transit** (retina 3571); its night partner is
3572→3576. Explore (Standard mode, `VKMapType ≠ 8`, ZOOM-017) never queries
with `65549 = 2`, so no transit record matches and `TransitRenderLayer` is
not enabled — `TransitMapEngineMode.didBecomeActive`
(`analysis/VectorKit.Coverage.MapEngineMode.didBecomeActive.decompiled.txt`)
first calls Standard, then enables the type-`0xf` layer (`+0x230 = 1`, child
`+0x98 = 1`). What Explore draws instead is the basemap's ordinary-railway
styling (STYL-013 named families, records not decoded in the handbook):
thin muted lines, no vivid ribbons, no station pills from these records.
That is exactly 149 vs 148 at matched city framing.

**Correction to the dispatch evidence:** 102/103 are not genuine Explore
captures. 102≈145 and 103≈146 are pixel-identical (256² top colours equal
to ±2 px, e.g. 146/103 `(32,45,63)` 2940/2942, `(59,77,109)` 2427/2427), and
147 shows the Map Modes panel with **Transit selected** at that framing.
There is no genuine Explore street-zoom capture in this session; do not
cite "Explore shows the transit overlay at street zoom in Tokyo" from
102/103. (ZOOM-017: Transit mode 1 vs Browse mode 0 use the same station
label window anyway; the mode difference is the engine/layer, not records.)

### Widths (retina sheet, Browse; day = night except ferry)

Fill `0x5e` pt (VALUE-004; 1 pt × contentScale in px, VALUE-012),
casing `0x61` pt/side (VALUE-006; absent = 0), spacing `0x108` pt:

| record (retina) | z0 | z8 | z10 | z12 | z13 | z14 | z15 | z16 | z18 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| JR rail 3591/3592 fill | 0.9 | 1.15 | 1.6 | 1.9 | 2.0 | 2.2 | 2.5 | 3.0 | 7.0 |
| JR casing | 0 | 0.5 | 0.5 | absent | absent | absent | absent | absent | absent |
| Metro urban 3623/3624 fill | 1.0 | 1.0 | 1.3 | 1.75 | 2.3 | 2.9 | 3.55 | 4.65 | 8.5 |
| Metro casing | 0.25 | 0.25 | 0.25 | 0.5 | 0.5 | 0.5 | 0.5 | 0.5 | 0.5 |
| HSR 3595/3600 fill | 1.5 | 2.0 | 2.25 | 2.75 | 2.75 | 3.0 | 3.25 | 4.0 | 5.0 |
| Rail default 3571/3576 fill | 0.4 | 0.9 | 1.15 | 1.25 | 1.5 | 2.0 | 2.5 | 3.0 | 4.0 |
| Urban default 3605/3610 fill | 0.7 | 0.7 | 1.0 | 1.25 | 1.5 | 2.0 | 2.5 | 3.0 | 4.0 |

Spacing `0x108`: 0.75 (urban z<9) / 1.0 (rail z<9), 1.0–1.25 at z10–12,
1.5 from z13 (retina). The 1× sheet is a separate low-DPI design, not a
scale copy (STYL-001): fills wider at low zoom (e.g. rail default z0
1.3 vs 0.4 pt, z8 1.3 vs 0.9), rail/HSR casing 0 at z2–z10 (vs 0.5 retina),
urban casing 1.0 pt at every zoom (vs 0.25→0.5), spacing 1.5 low / 2.0
from z13 (vs 1.0–1.5). Full tables: `handbook/machine/style-zoom-stops.json`
(retina, 854 stops) and `style-zoom-stops-1x.json`.

Colours (VALUE-001/002): fill = feature RGBA unless `0x5c` authored
(unselected/route records: rail `#3F4143`–`#606872` by zoom, VALUE-003);
casing `0x5d` day `#FFFFFF`, night `[1583,1719,1862]` ≈ `#060707`;
HSR dash `0x12c` from z7 (30,30 → 80,80) with stripe `0x97` white day /
`#060707CC` night, inset `0x146` 1.0–1.5. Day and night widths are
identical for rail/metro/HSR; period changes casing/ring colours only
(station ring `0xac` white day / `#03050B` night, STAT-019).

## T.2 Our side: which sheet JTM renders, and is it Transit mode?

Demo `transit-style-test-app/tools/build_style_pack.py`:
`encode_sheet(retina:false)` reads `style-zoom-stops-1x.json` etc.
(`default-58550`) → pack section 3 (sheet1x); `encode_sheet(retina:true)`
reads `style-zoom-stops.json` etc. (`default-65117@2x`) → section 4
(sheet2x). `parse_context_branches` (build_style_pack.py:121-154) **requires**
`65549:[2]` and stores the other axes per record (37 route type, 65537
period, 65550 state, 65538 selected, attr-10 system, 65557 merge) — 78
records/scale, including Browse day/night pairs. There is no Explore sheet
in the pack because there is none in Apple either (§T.1).

JTM host selection (all verified in current tree):

- `MetalRailHost.swift:452-453`: `retinaLoader: { sheet(contentScale: 2) }`,
  `oneXLoader: { sheet(contentScale: 1) }` per pack coordinator.
- `RenderCoordinator.swift:198`: `sheet(retina: isRetina(camera.contentScale))`
  re-evaluated per restyle; `RailStyleSheet.swift:20-22`: `> 1.9`.
- Camera scale: `MetalRailHost.swift:989` `traitCollection.displayScale`.
- Stamp identity: §5.1 of `style-transfer-audit-2026-12-12.md` proved
  cs 1.0/1.9 → 1× sheet, cs 2.0/3.0 → 2× sheet, on JTM's own loader calls.

So at retina Mac (cs 2) and iPhone (cs 2/3) JTM renders **section 4 =
`default-65117@2x` = the Apple Transit-mode retina sheet**; at 1× it
renders section 3 = `default-58550`, also the correct Apple 1× sheet.
Period (dark rows) is applied per-coordinator at
`MetalRailHost.swift:475-482`. **No sheet-selection mismatch exists**;
no style.pack rebuild is needed or was done (pack byte-identical to demo,
style-transfer-audit §2.3). JTM is always in the Transit overlay
presentation for lines/dots (its MKMapView basemap is standard/Explore
styling underneath — that presentation gap is §T.3, not a sheet gap).

## T.3 Visual delta audit (matched framings)

Dark mode (all parent captures are dark; light-mode basemap delta is
**unmeasured** — no matched light Explore/Transit pair in this session):

| Framing | Apple Transit (148/145/146) | Apple Explore (149) | JTM before (150/105/111) | JTM after (151/152) |
|---|---|---|---|---|
| City (style z≈12, land dominant colour) | land (35,48,71), water (23,40,91); roads barely above land; hub place labels only | land (55,73,94), water (30,51,120); roads/shields prominent; transit lines absent | land **(45,61,80) = 0.85×Explore**; roads bright white; romaji station/place labels | land (41,51,65), water (24,38,86) — within ±6/channel of Transit |
| Mid (145, scale 375 m) | station pills: JR shield + name (東京/有楽町), line-coloured dots | — (102 is a Transit duplicate, §T.1) | plain dots + romaji labels, no shields (111) | unchanged by Phase T (see stations row) |
| Street B (146, scale 24 m) | building footprints prominent, vivid lines, JR pill at 東京 | — (103 duplicate) | flat #2b2d2f, no basemap (105/111) | buildings/roads/406 shields visible (152), vivid lines; slightly darker/more desaturated than 146 |

Stations/labels (all zooms): Apple Transit draws TransitPill icons
(STAT-018: `0xaa=6` to z14, MultiPOI from z15), capsule/transfer markers
for flagged nodes (STAT-005/010), line-coloured mode-0 dots with
white (day) / near-black (night) rings (STAT-019), plus curved line-name
labels. JTM deliberately uses `HostLabelProfile(stationDotsOnly: true)`
(`MetalRailHost.swift:454`; gate at `LabelLayout.swift:212`): ordinary
dots for every station record, no shields/operator art in layout, own
romaji/kana label system. That is the documented intentional divergence
(style-transfer-audit §6); it is outside the Phase T fix menu and was
**not** changed here. Line widths/colours at matched style zoom come from
the identical records (§T.1/T.2), so no width/colour delta is expected or
claimed beyond the casing/period rows already in the pack.

### Dimming diagnosis (why 150 looked undimmed)

Not wiring, not order, not selection-only — **alpha**:

- `BaseMapDimming.swift`: one world-sized overlay at `.aboveRoads`
  (black in dark, white in light), installed at `RailMapView.swift:434`,
  recoloured on trait change (`RailMapView.swift:541`);
  `emphasisStyle: .default` at `RailMapView.swift:428` with the explicit
  no-muted-transition-on-selection comment (`:426-427`).
- Stacking: `MetalRailHostView` adds `mapView` then `metalView` above it
  (`MetalRailHost.swift:280-290`) — wash is above the basemap and below
  all railway drawing, per `ios/AGENTS.md`. Labels/shields draw above
  `.aboveRoads`, hence stay crisp (by design, Nov 26 decision).
- `DisplaySettings.dimOpacity` (0.18) is **off-date ride** dimming
  (`MapDateScope.swift:81`), unrelated to the basemap wash — the dispatch
  conflated two different dims.
- Measurement: JTM-before land (45,61,80) is 0.82/0.84/0.85 × Explore
  land (55,73,94) — i.e. the 15 % black wash applied exactly as coded.
  Transit land is 0.64/0.66/0.76 × Explore; water ratios ≈0.76 both.
  150 was therefore ~40 % of the way from Explore to Transit on land.
- 105/111 flat-black basemap at street zoom was a tile-loading moment,
  not a defect: 152 at the same B framing (stored camera zoom 19.03,
  centre 35.67711/139.76523) shows full basemap once tiles land.

## T.4 Fix

One constant, mechanism/order unchanged
(`ios/RailMap/Map/BaseMapDimming.swift:37`, comment `:14-23`):

```diff
-        return 0.15
+        return 0.30
```

α = 0.30 is the balanced equivalent across the land (needs ≈0.34 R/G,
0.24 B) and water (≈0.24) samples; predicted land (38,51,66) vs Transit
(35,48,71). This supersedes the 2026-11-26 15 % choice — which was made
against the standard/Explore basemap — under the 2026-12-12 Transit-mode
directive. Preserved: `.aboveRoads` level (labels/shields above wash),
full-viewport world overlay, no per-tile dimming, no selection animation,
DEBUG env override `RAILMAP_UI_TEST_BASEMAP_SCRIM`, dark/light wash
polarity, geometry packs, style.pack, and all style/host sheet logic.
Residual (documented, not fixed): a uniform wash preserves road:land
contrast and cannot reproduce Apple's per-feature muted basemap styles
or its shield/label suppression at city zoom; adopting
`emphasisStyle: .mutedStandard` would grey place names (the Nov 26 reason
it was rejected) and needs an explicit product decision. Light-mode
α=0.30 (white wash) is symmetric/unmeasured.

## T.5 Confirmation

Bracket rule used throughout: no build started while
`pgrep -x swiftc/swift/xcodebuild` matched (checked before each job);
one native app job at a time; the stale 12:47 Mac instance (pid 93677,
idle) was terminated before launching the Phase T build via
`app-control.py`, and the Phase T instance was terminated after capture.

| Check | Result |
|---|---|
| `gtimeout 900 python3 -I ios/tools/app-control.py --target mac build` | `{"built":true,...} ** BUILD SUCCEEDED **` (Debug-maccatalyst, includes the α change) |
| Demo style tests `swift test --filter 'StyleSheetScaleTests\|StationIconStyleTests\|StyleTableTests'` | `Executed 43 tests, with 0 failures` |
| City after-shot `151-jtm-city-transitdim.png` (app-control camera actual zoom 12.03 @ 35.68/139.77, network on) | land (41,51,65), water (24,38,86) vs Transit (35,48,71)/(23,40,91), Explore (55,73,94)/(30,51,120), JTM-before (45,61,80) |
| Street-B after-shot `152-jtm-streetB-transitdim.png` (actual zoom 19.03 @ 35.67711/139.76523) | basemap buildings/roads/shields restored vs 105/111; top colours (44,55,72)/(59,65,87) vs Apple Transit street (32,45,63)/(59,77,109) — comparable, slightly darker |

Before/after files: `150-jtm-city.png` (before, α=0.15) →
`151-jtm-city-transitdim.png`; `146-transitmode-Bzoom.png` (Apple target)
↔ `152-jtm-streetB-transitdim.png`. Files changed by Phase T:
`ios/RailMap/Map/BaseMapDimming.swift` (α + comment) and this doc.
