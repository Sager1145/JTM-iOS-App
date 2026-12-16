# Line-by-line Apple-data comparison plan (2026-12-13)

Goal: compare **every single line** in the shipped Japan pack against real
Apple VMP4 transit tile data (tile set 37, captured via GeoServices by-key —
proven mode-identical, §X.1 of japan-tile-full-compare-2026-12-12.md),
fix every proven deviation, and leave a per-line verdict for all 710 lines.
Screenshots are never geometry input. User overrides are excluded from
"error" verdicts but verified implemented:

- Yokosuka Line own lane + Shinagawa dot between JR and Shinkansen, merging south of Shinagawa (§§V, V2 in progress via Phase AD)
- stationDotsOnly plain dots (no logos/shields)
- Phase S dot-size freeze at logo threshold
- Transit-mode basemap dimming 0.30

## Inventory (regenerate at execution start from current pack)

Source of truth: shipped pack `z15` line table (name, company/system,
attr37 type, link count) cross-checked with Apple raw relations.
`lines.csv` from Phase X (710 lines, 19,813 links) is the starting roster;
regenerate on the current pack before Batch 0 (ids/names drift between
generations — AA1). Expected ballpark: ~710 lines.

## Per-line checklist (all 7, every line, z15 + z14)

1. **Link matching**: every pack link matched to raw Apple link(s)
   (fid/relations-seeded + geometry extension); report unmatched both sides.
2. **Geometry**: symmetric point-to-polyline deviation (max/mean m) and
   per-segment heading diff vs raw; flag max > 20 m or mean > 2 m.
3. **Endpoints/junctions**: per-end foot distance at shared nodes; flag
   node-to-raw > 10 m on any incident link.
4. **Sharp turns**: rendered-vs-raw bend amplification at interior vertices
   and junction ends (W3 + canonical chords); flag amp > 25°.
5. **Stations**: pack station node vs nearest same-name Apple node
   (distance); dot-on-lane distance under production StationLayout
   (dots-only); flag node > 25 m or dot-off-lane > 0.5 pt.
6. **Connectivity**: pack graph degree/junctions vs Apple graph at every
   junction on the line (shared node vs crossing-without-node); flag any
   mismatch. Physical topology rule: no invented connections; Apple graph
   + physical evidence decide.
7. **Relations**: service relations per link (lines/companies) vs Apple;
   flag missing/extra relations that change solver behaviour.

Verdict per line: `clean` / `fixed` (builder) / `fixed` (renderer) /
`faithful` (Apple itself bends/displaced — numbers) / `residual` (exact
reason). No line left without a verdict.

## Batches (by company/region/type; adjust to regenerated inventory)

- **B0 Baseline**: regenerate inventory + full census on current pack
  (reuse Phase X/AA1 compare scripts in temp `phaseX/scripts/`).
- **B1 JR Hokkaido + Tohoku/Hokkaido/Akita/Yamagata Shinkansen**
- **B2 JR East — Tokyo metropolitan** (Yamanote/Keihin-Tohoku/Chuo/Sobu/Keiyo/Joban/Utsunomiya/Takasaki/Saiko/Yokosuka-override-verified-only/Karasuma…)
- **B3 JR East — other** (Nagano, Joetsu, Hokuriku(west part), Shinonoi, Koumi, Tadami, Banetsu…)
- **B4 JR Central + Tokaido/Sanyo Shinkansen (Central/West sections)**
- **B5 JR West — Kansai** (Osaka Loop, Yamatoji, Hanwa, Kansai Airport, Kobe, Fukuchiyama…)
- **B6 JR West — Sanyo/Sanin/Hokuriku-west/Shikoku-approach** (Geibi, Kisei, Hakubi, Chizu, Tsuyama, Imbi, Uno…)
- **B7 JR Kyushu + JR Shikoku** (incl. Nishi Kyushu Shinkansen re-verify post-AD)
- **B8 Private railways** (Kintetsu, Keihan, Hankyu, Hanshin, Nankai, Tobu, Tokyu, Odakyu, Keio, Keikyu-verified, Meitetsu, Seibu, Sotetsu, Keisei, JR-adjacent private…)
- **B9 Subways/metros** (Tokyo Metro, Toei, Osaka Metro, Kyoto Municipal, Nagoya, Fukuoka, Sapporo, Sendai, Yokohama, Kobe, Kitakyushu…)
- **B10 Trams verified + other modes** (attr37=900 trams re-verified post-AB; monorail, AGT, cable/funicular, guided bus/BRT lines, ferries excluded if no links)
- **B11 Final**: full re-census, solver census (286/286 baseline), all-pack refresh, residual catalogue final.

## Execution rules

- One executor at a time on converter/display files (Phase AD owns
  Nishi-Kyushu/tram-intersection fixes until §§AD lands — start after).
- Fixes accumulate in converter/display builder (per-attribute scoped);
  rebuild JP pair + compare rescan **per batch**; never ship a batch
  rebuild that regresses previously fixed lines (rescan their checks).
- Renderer-side defects found per line: catalogue exact remedy; fix in
  the same batch only if file ownership is free (no parallel Swift
  dispatch active), both TransitCore copies byte-identical, tests green.
- Per batch deliverable: rows appended to this plan's results section +
  CSVs under `/Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/`
  (`lineplan-B{n}-*.csv`).
- Thresholds are flags for investigation, not auto-fixes: faithful Apple
  bends/displacements close with heading tables (standing directive).

## Results

(filled per batch during execution)

> **USER OVERRIDE LOCK — Yokosuka Line (restated 2026-12-13, applies in ALL batches incl. P0):**
> Do not use Apple data to modify the user-requested Yokosuka Line modification.
> Yokosuka Line is a user-directed override, EXEMPT from Apple-data correction:
> own separate line Tokyo→Shinagawa (through Yurakucho/Shimbashi/Hamamatsucho/
> Tamachi/Takanawa Gateway), separate Shinagawa dot between the JR dot and the
> Shinkansen line, merging south of Shinagawa. Where Apple data differs (idx177
> on surface links south of Shimbashi, merged corridor slots), that is NOT an
> error for this line and must not be "fixed" toward Apple. LP execution only
> verifies the override remains implemented (lane present, dot present/centred,
> merge south of Shinagawa) after each rebuild; if a rebuild broke it via
> generic rules, restoring the override mechanism (separateLane scoping in
> JunctionLayout/RailMerge + display tunnel geometry in `japan_display.yokosuka`)
> is allowed — redesigning it from Apple data is not. Pack lineage note: AD pack
> `4c87de2f…` (post-AD) → LP P0 `9465e07c…` → B5 `e05e1805…` → B6 `38f2250f…`
> → B8 `e16557bd…`; every LP rebuild's changed-link diff was checked to exclude
> the override links (`shinagawa-yokosuka-south`, `e10196-tunnel`,
> `e10212-tunnel` byte-identical to pre-AD display at every check), PLATFORM
> node/dot present between JR and Shinkansen nodes. Status at B8: **override intact**.

### B0 Baseline (2026-12-13, pack japan.railpack `2af566bf9a0d7028315fa76f6ce51dc5` / trippack `eb0ebdf406a235a5d6e80616b7c746ed`, post-AB; Phase AD not yet landed — §§AD absent from japan-tile-full-compare-2026-12-12.md at B0+P0-probe time, converter/display/JunctionLayout untouched by this phase)

- Roster regenerated from current display (`build/japan/display/lines.json` + z15/z14 relations): **711 lines** (711 distinct at z15, 19,922 link-relations z15 / 19,921 z14), 190 systems. Artefact: `lineplan-B0-lines-roster.csv` (evidence dir; temp `phaseLP/B0/lines-roster.csv`). Batch assignment (documented in `phaseLP/scripts/inventory.py`): Shinkansen by name (B1: Hokkaido/Tohoku/Akita/Yamagata idx 2,7,9,10; B3: Joetsu/Hokuriku idx 0,3,4; B4: Tokaido/Sanyo idx 8,6; B7: Kyushu/Nishi-Kyushu idx 1,5); JR by Apple sys49 (175 Hokkaido→B1, 174 East→B2 Tokyo-name/centroid else B3, 180 Central→B4, 182 West→B5 Kansai-centroid/Fukuchiyama else B6, 177 Kyushu + 178 Shikoku→B7; standalone JR 伊勢線→B4, 北しなの線→B3, 七尾線×2→B6); type400→B9; type900/1400/405 + AGT/guided-bus→B10; remaining rail→B8. Counts: **B1 21, B2 55, B3 54, B4 23, B5 40, B6 46, B7 55, B8 287, B9 43, B10 87 = 711**.
- Full census rerun (AA1 compare2, `PACK_BASE=build/japan/display`, gtimeout 900 each): z15 links 10,985, matched 10,928, unmatched 57, tiers spatial 10,190/path 738/unmatched 57, maxdev hist [≤1m 6868, 1-2 885, 2-5 1445, 5-10 742, 10-20 523, 20-50 371, 50-100 48, 100-200 32, 200-500 12, >500 2], rel_diff 520, fid_disjoint 18, stations_with_dev 9,854/9,959, junctions 802; **z15 links.csv byte-identical to AB final compare** (`diff` clean). z14: links 10,984, maxdev hist [6835, 909, 1441, 756, 530, 372, 49, 28, 8, 0], rel_diff 537, fid_disjoint 18.
- Review union (Y2 `review_counts.py` cls: unmatched / fid_overlap=0 / maxdev≥20 / max_rp_int≥20): **546 links (z15 540: geometry 456+, unmatched 57, no-shared-ID 18, reverse 9 by z15 cls counts in aggregate; z14 531)** — exactly the post-AB union (AB §AB.4: 571→546), entered set vs AB empty by construction (byte-identical z15). Per-line aggregation (items 1–7 flags: matching/unmatched, geometry max/mean/rp, endpoints foot, junctions footmax, stations worst-dev via stations.json `lines[]`, connectivity via junction footmax + unmatched, relations fid0/rel_diff): 306/711 lines touch ≥1 review link; 100 lines worst_maxdev≥50; artefact `lineplan-B0-perline.csv` + `lineplan-B0-review.csv` (severity-sorted).
- Station census fresh: dev>25 m = 280 records, >60 m = 96 records (worst 小谷松 454.79 idx587, 久我原 435.31 idx587, 板持 346.56 idx366 — Y2.6b catalogue class, re-verified in P0/B10); no-shared-dev (absence) records in compare2 stations.csv counted per line in perline.csv.
- Overrides at B0: present in pack by construction (Yokosuka override links e9162 maxdev 121.31 / e10196-tunnel 55.62 in review — user override, excluded from error verdicts, dedicated verification in B2; stationDotsOnly / Phase S freeze / dimming 0.30 are renderer-side, verified per batch touching them — no Swift edits in B0/P0-probe).
- Verdict counts at B0 (pre-fix baseline): clean/faithful/residual/fixed are assigned per line in B1–B11 + P0 below; B0 itself fixes nothing. MD5s unchanged (above).

### P0 Confirmed big errors first (redirect 2026-12-13; before B1)

Scope built (`lineplan-P0-list.csv`, 149 links from named sources ∪ review maxdev≥50 ∪ Sanyo-Shinkansen/Tohoku-Main review clusters; distinct lines touched 135 by link relations — many are through-service relations, per-line verdicts in P0 table below keyed by primary named line). Tier-A named sites union-probed (`lineplan-P0-probe-union-tierA-z15.csv`: pack points → union of same-fid Apple chains + best single chain + endpoint/interior turns, z15). Headline re-measures on the **current** pack (catalogues are Y2/AB-generation, so re-measure governs):

- **e6081#div2 Sanyo Shinkansen 956.01 m — matcher artefact CONFIRMED again**: unionSame max **20.37 m**, mean 3.38 m, 1/294 pts >20 m (argmax pt146); single-chain 956 m is the §Y2.3 stitch artefact. Verdict faithful (no geometry change).
- **e3707 狸小路 (e12725/e12719) — bends fixed by AB**: unionSame max 0.0 m all three; endpoint turns now e3707↔e12725 **0.1°**, e3707↔e12719 **10.1°** (catalogue was 45.1°/35.6° pre-AB). Named pairs closed fixed-by-AB; remaining 狸小路 pairing e12719↔e3701 84.6° (immediate, 2-pt arm) stays for B10 tram verdict with heading table.
- **Joetsu e9741/e9737/e9762 — real deviations persist**: unionSame max/mean (gt20 pts) e9741 126.9/52.44 (33/50, single-chain 383.18/76.48), e9737 211.27/78.48 (63/74), e9762 216.15/76.19 (29/53); no endpoint-coincident single chain → section-restore not safely defined (Y2.3 stands, numbers updated: union max replaces single-chain max for e9741). Neighbouring Joetsu cluster links in Tier-B probe (e9764, e9744#div/#r2, e12593, e9660#div) show the same uniform-divergence corridor (see Tier-B below).
- **e12500#div3 180° fold — pending AD**: current relations = 西九州新幹線 only; union probe vs that fid gives max 1808.89 m (97/119 pts >20 m) which contradicts Y2.3's on-chain evidence for pts 0–3/pt61 — fid/chain identity for Nishi Kyushu is exactly AD's territory; fold numbers unchanged (interior turn 180.0°@pt61, 179.9°@pt2 in Y2.3). No P0 edit; verdict after §§AD.
- **Geibi Saijo stub (label fixed Y2.3, geometry pinned-fork)**: unionSame e5725#div max/mean 142.42/86.24 (31/35 >20 — matcher pairs to Sanyo chain; vs nearest Sanyo section Y2.3 measured 7.6–30.6 m for #r2#2 stub), e5725#r2#2 30.59/16.82, e5725#div2 38.34/35.45 (5/5), e5725#r2#1 32.62/11.45. Fork pair e5721#2 unionSame max 0.5 m (on Geibi Apple chain) so its 35.1° Saijo turn is the faithful fork-node pairing (Y2.2); e5727#div unionSame 32.62/8.06 (2/12 >20, argmax = fork endpoint).
- **e10426#1**: unionSame 32.44/20.62 (6/12 >20, growing to fork-div endpoint) — unchanged pinned-fork residual (Y2.3 numbers reproduced).
- **Sharp-residual named sites (unionSame max)**: e8062 11.43 (2-pt, 11.4 m off through chain; catalogue turn 78.4° reproduced as e8061@B 78.3°), e4214 8.5 (turn vs e17646 47.2° — partner id drifted from catalogue e17633, site same; e17633 absent at all zooms), e5361 2.32 (on Apple; 42.6° is branch pairing vs e5381), e12381 7.91 (36.1° vs e17277, catalogue partner e17266 now pairs at 6.3° — site re-probe in P0 trials), e12119 15.5 (33.0° vs e12120; interior 45.7°@pt29 near end), e6371#2/e6380#1 **absent at z2–z15** (AA1 generation merged/renumbered; site hunt by catalogue lat/lon in P0 trials), e8038 15.62 (26.7° vs e8037 reproduced).
- **Approach residuals (12 arm-peaks, unionSame)**: e3130/e3133 的場町 0.0/0.0 (on Apple — genuine loop, faithful); e6059#div3 新倉敷 33.18 (3-pt connector, interior turn 74.0°@pt1); e8363#div 西船橋 20.63 (59.1°@pt2); e6528#div 博多南 39.18 (58.0°@pt1, 3/4 pts >20); e10555#div 那須塩原 19.52 (55.9°@pt2, not in review — sharp only); e9225#div センター北 13.47 (51.6°@pt1); e6087#div 博多 43.88 (50.0°@pt3, 4/6 >20); e10540#div 新白河 42.44 (44.8°@pt2, 4/5 >20); e6080#div2 徳山 57.71 (43.9°@pt3, 5/7 >20). Drop-k/move trials re-run in P0 before any verdict (below).
- **Tier-B (review maxdev≥50, 95 links) union probe** (`lineplan-P0-probe-union-tierB-z15.csv`): unionSame max <20 m for **30 links** (matcher artefacts incl. e6081#div2 20.37 borderline, reverse-class e6636/e12594/e9761/e4221/e12595 pack→raw ≤8.59 m); 20–40 m for 6; **≥40 m for 59 links** — real-deviation candidates headed by e5696 芸備線 353.26/69.12, e2495 福北ゆたか 272.71, e4185 ごめん•なはり 264.55, e13242 羽越本線 227.46 (best-chain ends 0.0/0.0 — section-restore class), e6084 山陽新幹線 207.84 (ends 3.9/17.0), e354 両毛線 191.38, e18988 鹿児島本線 180.0, e6151#div 179.69 (ends 0.4/0.4), e18955 九州新幹線 147.52 (ends 0.4/0.0), e2660 筑肥線 124.12 (ends 0.1/0.0), e6593 日本海ひすい 112.05, e11552 室蘭本線 81.41 (ends 1.2/0.1). Endpoint-coincident interior deviations (best-chain end distances ≈0 at both ends, interior max ≫20) are the proven `SECTION_RESTORES` builder class (§Y e10501 648→0.17 m, §Y2 e13755 319→1.8 m) — exact remedy catalogued per link in the P0 table; **fixes wait for §§AD** (display builder ownership).
- Station P0: S1-rejected snaps (郡山 ×2, 那須塩原， 拝島， 甲府， 米原， 小山， 勝田， 桜川 — Y2.6a trial numbers stand as catalogue unless re-probe proves a safe move; all worsen through-turn or exceed snap cap) + fresh >60 m worst list (`stations-fresh-worst.csv`, 96 records) dispositioned per Y2.6b classes in P0 table (absence / on-lane along-track / sibling-parent artefacts vs lane-divergence e.g. 大鶴 163.03 node 150.6 m off any chain, 初台 class).

P0 fix status at this entry: **no converter/display/Swift edits yet — Phase AD still running** (§§AD not landed; japan_display.py mtime still 03:08, network.py 20:31 previous day at last check). P0 trials (next entry) determine fixable-vs-faithful per site; builder fixes land in one P0 rebuild after §§AD, with rescan + solver census + tests, then the per-line P0 table (line, max dev before→after, bend before→after, verdict) is completed **before B1 starts**.

#### P0 completion (after §§AD landed 03:59; AD pack `4c87de2f2a541dd7eef4c9976f00f6bd`/`81206ce2c1ce198834dd8af1b088ffc4`, review 546→545, tram intersections all 0.00 pt — no renderer/builder fix at tram sites)

Trials (`lineplan-P0-trials-tierA.csv`, move-to-foot+drop-k per site + approach chord-vs-union/crossing checks): **no junction move and no approach drop proved safe** beyond the Y/Y2 catalogues — e8062 move 66.8° (worse), e4214 best 30.6° with kept pts 16.5 m off chain (station-keep), e5361 kept pts 136.7 m off (invalid), e12381 kept pt 62.9 m off (invalid), e12119 move 73.3° (worse), e8038 move 59.3° (worse), e5721#2 move would detach the Geibi arm (node on Geibi chain 0.0 m, 10.78 m off Sanyo — common-point gate refuses, faithful fork); approach drops: e10555#div/e9225#div chords **cross** other incident arms, others start 20–58 m off the Apple union at the node (chord max = node offset, no rejoin) — all 12 arm-peaks stand catalogued with updated numbers (的場町 faithful loop). 狸小路 named pairs re-measured **imm 0.1° at both degree-2 nodes** (AB-fixed; earlier probe_union endTurn 84.6° was an orientation artefact of that probe, overridden by outward() trials). e6371#2/e6380#1 site: AA1-merged successor node imm **5.6°** (fixed-AA1).

Fixes landed (display builder only, `transit-style-test-app/tools/japan_display.py`): 13 `SECTION_RESTORES` additions + `LINK_SPECS` entries (specs generated from shipped z15, verified resolve-exact at z15/14/13/11; z10/z9 restore only where the piece survives unmerged, historical semantics). Rebuild `scripts/build.sh japan` + `build_region_packages.py --only all --jp-pkg build/japan/display`: **japan.railpack `9465e07cc3aac831e1641213e2541a69`, japan.trippack `624c4f3f4a55b7732fff153ae18a963b`, all.railpack `49cb15cbb33644904d8a51becdfd26cb`, all.trippack `5ca880eac908decef4bcec08c6152b70`; TW/HK/MO unchanged** (`ac712102…`/`37c2483d…`/`1f6f375b…`). Geometry-changed links vs pre-AD display = exactly AD 4 + P0 13 at z15/z14/z13 (z11: div2 below AD trigger), nodes/lines/stations/manifest byte-identical.

P0 table (line, max dev before→after z15, bend before→after, verdict; full 165-link table `lineplan-P0-verdicts.csv`):

| link (line) | maxdev before→after (m) | bend before→after | verdict |
|---|---|---|---|
| e13242 (羽越本線/いなほ) | 227.47→**0.0** | interior 29.1°→21.7° | fixed (builder) |
| e6084 (山陽新幹線) | 207.85→**17.04** | 13.9°→15.7° | fixed (builder; after-max = 17.0 m endpoint offset, mean 0.19) |
| e354 (両毛線) | 191.38→**19.57** | 28.8°→9.8° | fixed (builder; endpoint 19.7 m kept, mean 0.39) |
| e18988 (鹿児島本線) | 180.0→**13.66** | 16.6°→26.8°@pt1 | fixed (builder; pt1 turn is Apple-chain bend at kept endpoint) |
| e6151#div (山陽線/いなば) | 179.72→**0.44** | 15.9°→19.3° | fixed (builder) |
| e18955 (九州新幹線) | 147.54→**0.4** | 17.9°→9.5° | fixed (builder) |
| e2660 (筑肥線) | 124.12→**0.09** | 26.1°→18.0° | fixed (builder) |
| e6593 (日本海ひすいライン) | 112.05→**8.82** | 12.6°→10.6° | fixed (builder) |
| e16019 (南アルプスあぷとライン) | 91.37→**0.12** | 35.6°→16.2° | fixed (builder) |
| e11552 (室蘭本線/北斗) | 81.4→**1.17** | 21.9°→21.9° | fixed (builder) |
| e12498#div2 (相鉄新横浜線) | 77.05→**6.94** | 17.2°→8.3° | fixed (builder) |
| e12498#div (相鉄新横浜線) | 50.5→**0.95** | 36.7°→5.8° | fixed (builder) |
| e17716 (山陽新幹線) | 46.23→**0.25** | 15.0°→4.5° | fixed (builder) |
| e12500#div3/#r2/#div2, e2280 (西九州新幹線) | unmatched/19.56/3.33/13.4→**0.09/0.70/0.70/12.27** | fold 180°→≤0.9° | fixed (builder, AD §AD.1) |
| e6081#div2 (山陽新幹線) | 956.01 single-chain; union 20.37 unchanged | 11.7° | faithful (matcher artefact, §Y2.3 re-confirmed) |
| e3707/e12719/e12725/e3701 (札幌市電 狸小路) | 0.0→0.0 | catalogue 45.1/35.6°→**0.1°** | faithful (fixed-AB, re-verified) |
| e6371#2/e6380#1 (はなあかり) | — | 31.5°→**5.6°** | faithful (fixed-AA1 merge) |
| e5721#2 (芸備線 Saijo) | union 0.5 unchanged | 35.1° branch / 1.4° through | faithful fork node |
| e3130/e3133 (的場町 loop) | 0.0→0.0 | peaks 13.7/12.4° (arm) | faithful (genuine loop on Apple) |
| e8062, e4214, e5361, e12381, e12119, e8038 (+partners) | union 11.43/8.5/2.32/7.91/15.5/15.62 unchanged | imm 78.3/47.2/42.6/36.1/33.0/26.7 unchanged | residual (exact reasons in CSV; trials above) |
| e6059#div3, e8363#div, e6528#div, e10555#div, e9225#div, e6087#div, e10540#div, e6080#div2 (approaches) | union 33.18/20.63/39.18/19.52/13.47/43.88/42.44/57.71 unchanged | peaks 74.0/59.1/58.0/55.9/51.6/50.0/44.8/43.9 unchanged | residual (chord/crossing trials above) |
| e5725#div/#r2#2/#div2/#r2#1 (Geibi stub), e5727#div, e10426#1 | 142.42/30.59/38.34/32.62/32.62/32.44 unchanged | — | residual pinned-fork-offset (label fixed Y2.3) |
| e9741/e9737/e9762 (+e9764, e9660#div, e9744#div/#r2) Joetsu cluster | union 126.9/211.27/216.15/145.44/187.41(same-fid)/103.73 unchanged | — | residual uniform-divergence (no safely-defined restore; e9764 track adjudication → B3) |
| Tier-B/cluster remainder (union<20: 42 links; endpoint-only: e10033/e13552 etc.) | unchanged | — | faithful (matcher/endpoint artefacts, per-link in CSV) |
| Tier-B/cluster remainder (uniform-divergence ≥40: e5696 芸備線 353.26, e4185 ごめん•なはり 264.55, e2495 福北ゆたか 272.71, e2404#div, e3834, e1058/e1052 京王新線, e9162 横須賀線 override-adjacent…; short connectors ≤15pts: 40 links) | unchanged | — | residual (per-link exact reason in CSV; batch disposition B1–B10) |
| S1 rejected station snaps 郡山/那須塩原/拝島/甲府/米原/小山/勝田/桜川 + fresh >60 m stations (96) | unchanged (no node moved) | — | residual/faithful per Y2.6 classes (absence/on-lane/sibling artefacts; lane-divergence catalogue) — per-line verdicts in B-batches |

Counts (165 probed/named links): **fixed (builder) 13 + fixed (AD) 4; faithful incl. fixed-AB/AA1 55; residual 93** (exact per-link reasons in `lineplan-P0-verdicts.csv`). Rescan (compare2 on P0 display): **review union 546 (pre-AD B0) → 532; exited = exactly the 13 P0 restores + e12500#div3; entered set EMPTY** at z15+z14. Regression sites unchanged vs B0 (Mita e8546/e15162 0.0, Ginza e15040 0.12, Osaki e8142#2 0.01/e12588 1.42, Yurikamome e12355 3.67/e12357 0.0, Toyohashi e3125 0.0, Geibi e5712 1.99, AB tram set all 0.0, e10501 0.17). Solver census: **JP 256/256/0, TW 28/28/0, HK 1/1/0, MO 1/1/0, TOTAL 286/286/0**. Tests verbatim tails:

Converter `test_align_station.py`:
```
Ran 26 tests in 0.016s

OK
```
Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'TripPackTests' passed at 2026-12-13 04:05:58.753.
	 Executed 11 tests, with 0 failures (0 unexpected) in 2.427 (2.427) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 04:05:58.753.
	 Executed 12 tests, with 0 failures (0 unexpected) in 3.820 (3.821) seconds
```
(Also `test_japan_display_tram.py` + `test_japan_display_nishi.py`: Ran 3 tests OK each.) Repo edits: `transit-style-test-app/tools/japan_display.py` (LINK_SPECS + SECTION_RESTORES above), regenerated `build/japan/display/`, demo `build/japan/{japan,all}.*` packs, this plan. No converter, no Swift edits.

**P0 complete — B1 starts next.** Lines fixed in P0/AD get verified-clean verdicts in their batches (not rework); P0 residual links keep their CSV reasons as the starting disposition for their batch.

### B1 JR Hokkaido + Tohoku/Hokkaido/Akita/Yamagata Shinkansen (21 lines: clean 3 / faithful 3 / residual 14 / fixed 1 line (P0 link))

Method per batch (also B2–B10): perline flags on current compare2 → union probe of batch review links not yet probed (`lineplan-B{n}-probe.csv`, merged into cumulative `probes-all.csv`) → sharp catalogue re-probe on current pack (`current/sharp-reprobe.csv` + interior vertex reprobe) → station probe (node-to-same/any-fid Apple chain for all dev>25/no-dev records, `current/station-probe.csv`) → per-line verdicts (`lineplan-B{n}-verdicts.csv`) with precedence residual > fixed > faithful > clean. No restore candidates in B1 → no rebuild (MD5s stay P0 values).

- Clean: 北海道新幹線 idx2 (3 links, worst 13.87 m, station worst 13.83 m), 釧網本線 idx202, 函館線 idx208 (1 link, 0.08 m).
- Faithful: 学園都市線 idx193 + 日高本線 idx197 (no review links; 札幌 dev50.68 node-to-chain 0.16 m / 苫小牧 27.12→17.43 m along-track artefacts), 根室本線 idx203 (新得 62.42→0.05 m on-lane). Fixed (P0 link verified): 室蘭本線 idx194 (e11552 restored in P0: 81.4→1.17 m; remaining comps faithful).
- Residual (exact per line in CSV): 東北/秋田/山形新幹線 idx7/9/10 (shared review links e9121#div union 31.78/16.47 gt32/85, e9121#r2#2 2-pt 30.92 m, e10394 spike 50.66 m at pt25 mean2.46 gt5/164 — localised, no coincident-end single chain; 小山 child station dev110.69 node-to-same-chain 30.77 m, S1 snap rejected §Y2.6a); 石北本線 idx200 / オホーツク idx206 (e11682 uniform divergence union 292.12 m — the batch's largest true deviation, no coincident-end path); 富良野線 idx195 (e12645 union 66.41); 宗谷本線 idx207 (e11634 48.52); 北斗・すずらん idx192 / 千歳線 idx199 / 石勝線 idx205 (e11676#1/#div 6-pt connectors union 40.88, e11423 33.19); 快速エアポート idx196 (e11677#1 27.78); 函館本線 idx198 / カムイ・ライラック idx201 (e11636 union 39.19 argmax endpoint, 旭川 station node 39.2 m off any Apple chain); おおぞら・とかち idx204 (e11456 union 36.05 gt21/444).
- Sharp: no B1 line carries a residual sharp site on current reprobe (imm≥25 sites in B1 are faithful/fixed catalogue rows — see `sharp-reprobe.csv`).
- Artefacts: `lineplan-B1-verdicts.csv`, `lineplan-B1-probe.csv` (evidence dir).

### B2 JR East — Tokyo metropolitan (55 lines: clean 4 / faithful 18 / residual 33 / fixed 0)

- User overrides verified implemented (excluded from errors): **Yokosuka own-lane + Shinagawa dot** — `japan_display.yokosuka()` (PLATFORM node asserted between JR/BULLET longitudes, tunnel pieces `e10196-tunnel`/`e10212-tunnel` restricted to Yokosuka+Narita pair, throat `shinagawa-yokosuka-south` PLATFORM→SOUTH smoothstep); station record 品川 child node=`9040950000000000177` lines[177,99] at lon 139.739376 between JR 139.7388334 and Shinkansen 139.7399191 — dot sits on the platform node between the lanes. Override links' union deviations (49.12 m throat, 55.62 m / 203.92 m tunnels vs Apple surface chains) are by design. **stationDotsOnly** plain dots: `StationLayout.swift:89,118,125` (both TransitCore copies byte-identical MD5 `235b414e…`). **Phase S freeze**: `StationLayout.swift:126ff` (size frozen at logo threshold−1 under stationDotsOnly). **Dimming 0.30**: `RailMap/Map/BaseMapDimming.swift:37 return 0.30`. No Swift edits (JunctionLayout copies identical `e057609b…`).
- Clean: 東金線 idx101, 鹿島線 idx138, 久留里線 idx140 (3.43 m worst; the idx189 久留里線 entry below is the unmatched segment set), 伊東線 idx142.
- Faithful (18): incl. 成田線 idx125 (e9882 union 12.55 m artefact), 相鉄・JR直通線 idx133 (e12440#r3#1 union 0.62 m vs single-chain 118.45 m artefact), 特急かいじ idx146 / 中央線（快速） idx169 / 成田線 idx175 (all review links union<20; stations along-track/on-lane: 千葉 dev105.56→node-to-chain 18.53 m, 八王子 42.47→1.46 m, 茅ヶ崎 121.07→18.45 m), 山手線 idx185 / 京浜東北線・根岸線 idx179 / 横浜線 idx172 / 南武線 idx174 / 鶴見線 idx183 (no review links; station artefacts only), 総武本線 idx162 / 特急しおさい idx147 / 総武線快速 idx181 / 中央・総武線 idx164 (e9277 union 18.71 m), 武蔵野線 idx126, 相模線 idx111 (茅ヶ崎 station faithful along-track), 常磐線（各駅停車） idx156.
- Residual (33, exact per line in CSV): 横須賀線 idx177 (override links faithful above; residual via e9162 uniform divergence union 121.31 m at lat35.267 — south of Yokohama, NOT override corridor — plus shared e10426#1 P0 fork residual), 成田エクスプレス idx99 (shared e10426#1/#r2#1#2 pieces; override tunnels faithful), 久留里線 idx189 (**Apple-absence corridor**: e9388/e9389/e9390 no same-fid chain in bbox, nearest any-fid 2594/4317 m/none), 鹿島線 idx191 (e14342 relations: on any-fid union 12.86 m, no same-fid chain), 川越線 idx124 (e9627#div same-fid 37.48 vs any-fid 14.06 wrong-track), 五日市線 idx88 / 青梅線 idx116 (e9417/e9418 short connectors 29.6 m + 拝島 S1-rejected station), 八高線 idx121 (e6708 union 31.34; 箱根ヶ崎 dev302.05 node-to-chain 0.01 m faithful station), 常磐線 idx180 / 常磐線臨時特急 idx167 (e4352#div etc.), 水戸線 idx158 (e14113 union 110.71 TierB), 臨時特急 idx112 (Joetsu P0 cluster links e9741/e9737/e9762/e9764 + neighbours), 東海道線-family idx148/152/153/160/163/168/171 (shared e10426#1/#r2 pieces + e7598 moderate), 中央本線 idx154 (e10312#1 union 55.53 short), 両毛線 idx139, 内房/外房 idx122/123 (e15314 same-fid 28.51 vs any-fid 18.51 wrong-track), 埼京線 idx184 (e9637), 宇都宮線 idx187, 特急草津・四万 idx131 / 特急あかぎ idx176 / 高崎線 idx182 (e9477 union 24.67 gt7/84), 京葉線 idx188 / 特急わかしお idx186 / 特急さざなみ idx178 (e8270/e8271 union 26.17).
- No restore candidates (coincident-end single-chain criterion) in B2 → no rebuild; MD5s unchanged from P0.
- Artefacts: `lineplan-B2-verdicts.csv`, `lineplan-B2-probe.csv`.

### B3 JR East — other (54 lines: clean 12 / faithful 22 / residual 20 / fixed 0)

- Joetsu cluster adjudication (e9764): coincident-end Apple chain exists (ends 0.0/4.7 m) but pack interior deviates from it mean 335.29/max 904.16 m while following same-fid union within mean 27.9/max 145.44 (42/127 pts >20 m) — track identity between the endpoints is ambiguous from geometry alone (multiple same-service chains), so **not restored**; cluster verdict residual uniform-divergence with converter source-edge audit as remedy (same class as e9741/e9737/e9762 §Y2.3). 上越線 idx118 residual (22 review links: cluster + e9660#div/#2, e9744#div/#r2, e9619#1, e9723/e9725 endpoint-faithful, e12594/e9761/e9763 artefacts).
- 津軽線 idx190 (official:346, no Apple fid) + idx104 northern pieces: **Apple-absence corridor** — e10361–e10367 no same-fid chain, nearest any-fid 670–2448 m (104 chains in bbox); e8848 same-fid chains 4113.26/2146.43 m away (57/58 pts >20). Residual, pack rail alignment retained (closed section; §Y2.6c station-absence spot checks consistent).
- Residual lines: 上越新幹線 idx0 (e9659 union 134.25 TierB + shared pieces), 北陸新幹線 idx3/idx4 (e12465#div unionSame 71.66 vs single-chain 1175.61 matcher artefact on top; e9669#1 faithful 16.3), 奥羽本線 idx95 (e9106#div union 113.64), 水郡線 idx103 (e14027#1 union 40.34), 東北本線 idx157 (P0 Tohoku cluster div pieces 20–53 m + 新白河 station), 特急ひたち・ときわ idx129, 羽越本線 idx136 (e13232 coincident-ends 0.1/0.1 but union 31.37<40 restore threshold — moderate residual), 特急いなほ idx173 / 白新線 idx132 (short pieces e9902#r2/e10679#1), 小海線 idx96 (e250: same-fid 26.88 vs any-fid 3.21 wrong-track), 特急しなの idx106 / 特急信州 idx130 / 信越本線・篠ノ井線 idx143 / 北しなの線 idx531 (e237#div/e9985#div 4-pt connectors 23.93 m), 釜石線 idx114, 中央本線辰野支線 idx87 (e8038 P0 sharp residual — line verdict residual via sharp comp), 津軽線 idx104/idx190 above.
- Faithful incl. lines whose only flags are station along-track/on-lane artefacts (坂町 dev128.05 on 米坂線 idx135/羽越 idx136-station comp, 越後湯沢 on 上越新幹線 station comp) and endpoint-only links (e8761 any-fid 18.57 for しらゆき idx107/信越 idx119).
- No restore candidates → no rebuild. Artefacts: `lineplan-B3-verdicts.csv`, `lineplan-B3-probe.csv`.

### B4 JR Central + Tokaido/Sanyo Shinkansen (23 lines: clean 7 / faithful 10 / residual 6 / fixed 0 new; P0-fixed Sanyo links verified in-line)

- 山陽新幹線 idx6 residual: P0-fixed e6084 (207.85→17.04) + e17716 (46.23→0.25) verified clean in rescan; remaining review links are fork-div connectors (e6081#div faithful artefact union 20.37, e18129#div2 union 74.41 short, e6081#div 58.75, e6059#div/e16768#div2 ≈36–38 m pinned — per-link reasons in `lineplan-P0-verdicts.csv` + B4 CSV). 東海道新幹線 idx8 residual via short div pieces (e7831#r2#1 union 28.09 gt5/12 any-fid 9.57, e7837#div 27.49 4pts, e7872-family 22–27 m) and e1695 (AA2-closed faithful sharp pair; geometry moderate in probe — see CSV).
- JR (東海道本線系) idx273/277/279 residual via e7881#div (union 46.85 gt5/13, ends 526/982 m — fork piece at 富士 area) + 富士 station; 飯田線 idx276 residual via e7993/e7994 (union ≈38 m, endpoint argmax0, gt5–8).
- Clean: 伊勢線 idx76, 南紀 idx262, 名松線 idx263, 武豊線 idx264, しらさぎ idx270, 太多線 idx272, 踊り子 idx275. Faithful: 身延線 idx265 (甲府 dev149.34 node on lane 0.0 m §Y2.6a — S1 snap rejected, dot already on lane), ひだ idx266, 快速みえ idx267, 紀勢本線 idx268, 関西本線 idx269 (e5326#div union 19.35<20), 参宮線 idx271, 御殿場線 idx274, しなの idx278 / 中央本線 idx281 (e7732#div endpoint-only gt1/71), 高山本線 idx280.
- No new restore candidates → no rebuild in B4. Artefacts: `lineplan-B4-verdicts.csv`, `lineplan-B4-probe.csv`.

### B5 JR West — Kansai (40 lines: clean 12 / faithful 5 / residual 23; fixed 1 link in B5 + P0 links verified)

- **Fixed (builder)**: e16527#div 草津線 (idx353) — coincident-end chain 2676610465771352302→9676039598468127573 (ends 0.0/2.1 m): z15 44.98/17.97→**0.17/0.0 m**, z14 44.21→0.32 m, interior turn 15.7°→16.5°. `SECTION_RESTORES`+`LINK_SPECS` in `japan_display.py` (resolves exact z15–11). Rebuild: japan.railpack **`e05e1805aace3b35923dffdfe45a0249`**, trippack unchanged `624c4f3f…` (verts identical 88220 — div piece not in trip chains), all.railpack `86cd4d07a42ebfebf2e26429a0fd356e`, all.trippack unchanged `5ca880ea…`. Display diff vs pre-B5-fix: exactly e16527#div changed, nodes identical. Rescan: review union 532→**531**, exited {e16527#div}, **entered empty**. Solver census **286/286/0**. Tests: converter 26 OK; demo TripPackTests 11 + total 12 passed (tails in `phaseLP/B5/demo-tests.log`).
- Faithful notable: e6636 北陸本線 (unionSame max **0.08 m** 0/502 pts >20 — reverse-class review was raw-extra artefact; interior hairpin 138.6°@pt352 is on-Apple faithful bend); 小浜線 idx292 (e6330/e6332 endpoint-only gt2); 神戸線 idx359; 湖西線 idx364 (station-only: 近江塩津 dev84.56 probe in CSV).
- Residual (23 lines, exact in CSV): 福知山線-family idx310/320/327/346 via e5885 (unionSame TierB 245.4) + e5878/e5879#div (49.46, 14/14 pts>20 short div) + 福知山 station (child node-to-chain 68.0 m §Y2.6b catalogue); くろしお idx282 / はるか idx284 / 阪和線 idx323 (e5571/e5572 moderate 32.54, e6370#div 4-pt 32.24, e17430 25.62); JR idx305/324 + 琵琶湖線 idx362 + はなあかり idx355 (e6455 union TierB 51.95 moderate + 草津/岡山 stations); 草津線 idx353 residual remains via e6369#1 (42.48 gt9/13) + e6370/e6371 pieces despite e16527#div fix; 播但線 idx361 / はまかぜ idx342 (e16717 TierB 70.71); しらさぎ idx341 / 北陸本線 idx351 (e6662#div TierB 57.16); 大和路線 idx344 / 大阪環状線 idx349 (e5402 5-pt 30.27 + e5403); 学研都市線 idx290 / 奈良線 idx365 via e5361 sharp residual (P0); 紀勢本線 idx300 (e17936#2 short 25.14 + 和歌山市 station), 加古川線 idx356. (サンダーバード idx312 faithful on fresh probe: e6636 unionSame 0.08 m artefact, e5737 endpoint-faithful — placeholder fix.)
- Clean (12): 羽衣線 idx301, 関西線 idx303, JRゆめ咲線 idx306, JR宝塚線 idx307, 和田岬線 idx314, 嵯峨野線 idx318, おおさか東線 idx326, 万葉まほろば線 idx328, 舞鶴線 idx340, 和歌山線 idx343, JR東西線 idx360, JR京都線 idx363.
- Artefacts: `lineplan-B5-verdicts.csv`, `lineplan-B5-probe.csv`.

### B6 JR West — Sanyo/Sanin/Hokuriku-west/Shikoku-approach (46 lines: clean 4 / faithful 10 / residual 31 / fixed 1 line)

- **Fixed (builder)**: e5687 木次線 (idx297) — switchback overshoot tip pt89 (34.3 m off all Apple chains, neighbours on-Apple, nearest station 693 m): new scoped `lp_tip_fold` in `japan_display.py` drops only the tip point (gated >170° fold, neighbour segments 5–60 m, neighbourhood-max-turn must improve; continuation on-Apple pts kept — NOT e3299 truncation). z15 max/mean 34.28/0.5→**8.01/0.08 m**, z14 34.4→0.34 m; turn 179.3°→129.9° genuine switchback reversal remains faithful (compare2 headmax 137.6→126.3). Rebuild: japan.railpack **`38f2250f6fa13c300088e8b365b28ba4`**, trippack unchanged `624c4f3f…`, all.railpack `d89ee1198080b3af9d78b484c6fa380e`, all.trippack unchanged. Display diff: exactly e5687. Rescan union 531→**530**, exited {e5687}, entered empty. Solver **286/286/0**; tests converter 26 OK + demo 12 passed.
- 美祢線 idx366 **Apple-absence corridor** (official:496): e17972/e18010/e6026–e6034 no same-fid chain in bbox, nearest any-fid 3625–6690 m or none (B6 probe) — residual; e6266 piece (Sanyo relations) union 24.02 moderate. 板持 station dev346.56 is the §Y2.6b absence artefact (0 links in station tile).
- Geibi/Saijo P0 residuals stand: 芸備線 idx350 (e5696 uniform 353.26 + e5721#2 faithful fork comp), 山陽線 idx347 / 呉線 idx357 (e5725#div/#r2#1/#r2#2/#div2 pinned-fork + 天神川 station). 山陽線-family idx296/334/335/336/352(faithful)/354/358 + WEST EXPRESS idx325 (21 review links, shared moderate pieces e5160#1 union 36.22 gt10/16, e6041 TierB 60.83, e5447/e5448 endpoint-moderate 32.13) + 岡山/徳山/福山 stations per CSV.
- Faithful notable: 木次線 remaining links endpoint-only (e5685/e5686/e5935/e15816 gt2 each); 小野田線 idx293 (e5097 union 8.24); 因美線 idx288 residual via e5040 (26.81 gt3/16 short-ish) — see CSV.
- Clean: 七尾線 idx286/idx490, 山陰本線仙崎支線 idx294, 境線 idx331.
- Artefacts: `lineplan-B6-verdicts.csv`, `lineplan-B6-probe.csv`.

### B7 JR Kyushu + JR Shikoku (55 lines: clean 7 / faithful 18 / residual 27 / fixed 3 lines (AD idx5 + P0 links idx220/226))

- **西九州新幹線 idx5 fixed (AD, re-verified post-AD)**: rev0, worst e2280 12.27 m (Takeo child node endpoint kept, interior on Apple rp0.0 §AD.3); e12500#div3/#r2/#div2 spliced by AD (0.09/0.70/0.70 m). 諫早 station comp faithful in CSV (tablet: node-to-chain small; dev59.56 is sibling-child Apple node placement).
- 日田彦山線 idx243 (official:58 BRT section) residual: e2153–e2161 pack rail alignment vs Apple BRT road alignment — nearest any-fid 330.52/374.19/178.05/40.54/12.75/26.56/273.86/98.07/107.45 m (§Y.4 class, per-link in CSV; e2157 faithful geometry at convergence). idx215 (apple fid rail section) faithful: e2765 union 5.95 m, e2763#div union 9.15 m (single-chain 206.42 m matcher artefact), e2783#div union 8.08 m.
- Residual notable: 鹿児島本線-family idx222/228/233/239 (e2466#1 TierB union 179.86 + e18140#1/e18296/e2458#2/e2462 relations/e2492 moderates + 折尾 station dev163.13 node-to-chain in CSV §Y2.6b complex class), 若松線 idx234 / 福北ゆたか線 idx242 (e2495 union 272.71 uniform), 山陽線 idx232 (e2404#div unionSame 120.05 TierB uniform), 筑肥線（伊万里） idx216 (e2677 union 72.53 endpoint argmax), 豊肥本線 idx227 (e2137 comp faithful but other links/station in CSV), 佐世保線 idx238 / みどり・ハウステンボス idx240 (e18690 union 42.07 gt7/118 + 佐世保 station), 唐津線 idx211, 久大本線-family idx231/237 via 博多 station comp (links endpoint-faithful), Shikoku: 特急 idx249 / 土讃線 idx255/256 / 予讃線特急 idx246 (moderate endpoint pieces 20–36 m, per-link in CSV), JR idx261 (児島 e17646 sharp pair P0 residual).
- Faithful notable: e4221 瀬戸大橋 (unionSame 0.05 m — review was reverse-only rp577 artefact), e4040 徳島線/剣山 (union 1.39 m), e19084 きりしま (18.23 m gt0/99), 宮ヶ浜 dev344.87 on 指宿枕崎線 idx213 (station probe node-to-chain small — §Y2.6b on-lane artefact, line faithful).
- No new builder fixes in B7 → no rebuild. Artefacts: `lineplan-B7-verdicts.csv`, `lineplan-B7-probe.csv`.

### B8 Private railways (287 lines: clean 136 / faithful 106 / residual 43 / fixed 2 lines (P0 links); fixed 1 link in B8)

- **Fixed (builder)**: e6987 南アルプスあぷとライン (idx32) — coincident-end chain 1018785648087710287→5286682560988609401 (ends 0.1/0.0 m, same chain end as P0 e16019 restore): z15 40.0/7.23→**0.04/0.0 m**, z14 40.02→0.33 m, interior turn 40.0°→14.0°. Rebuild: japan.railpack **`e16557bde1a107d46214641b72756d5f`**, trippack unchanged `624c4f3f…`, all.railpack `420f74ed5f1cdab824dc7005ae03954b`, all.trippack unchanged. Display diff: exactly e6987. Rescan union 530→**529**, exited {e6987}, entered empty. Solver **286/286/0**; converter 26 OK + demo 12 passed. **Yokosuka override re-verified post-B8 rebuild** (see lock note at Results head): override link metrics/geometry unchanged (49.12/55.62 m, byte-identical to pre-AD). Line idx32 remains residual via e16181 (union 24.83 gt4/79) — fixed link credited in CSV.
- Apple-absence corridors (residual): いすみ線 idx587 (e92–e104: no Apple chain in bbox / nearest any-fid 1149–5596 m), 小湊鐵道 idx427 (e106/e123–e126/e15878 unionSame 1557–5775 m, 41–93 pts >20 — whole line absent from Apple transit tiles; stations 里見/上総大久保 node-to-any 1835.89/1556.83 m), ごめん•なはり線 idx551 (e4185 TierB unionSame 264.55 uniform).
- Residual notable: 京王新線 idx386 (e1052/e1058/e1059#div union 79–98 m + 初台 station node-to-same 91.77 m lane-divergence §Y2.6b), りんかい線 idx547 (e8442#div union 100.55 single-chain / TierB probe + div2 22.9; 新木場 child same100.55/any27.58 sibling-complex), 特急 idx444 / 空港線 idx455 (e12143 union 100.71 gt?/8pts + 常滑 station 100.98), 西九州線 idx439 (e2322 union 77.76), リアス線 idx508 (e3834 TierB 79.11), 阪神本線 idx59, 浅野川線 idx67, 箱根登山電車 idx45 (e11058 40.19), あおなみ線 idx469 (e7552#div 43.89 5pts + 名古屋 station dev240.32 node-to-chain in CSV), 東急こどもの国線 idx539 (e8062 P0 sharp residual comp), 養老線 idx584 (TierB e12453 57.7), 西武拝島線 idx523 / 拝島ライナー idx525 (e6708 31.34 shared with 八高線 B2), 京王新線-family above; full per-line reasons in CSV (43 residual lines listed there).
- Faithful (108) incl. 京急本線 idx379 / 京急空港線 idx382 (e1486 union 8.53 m artefact vs single-chain 72.1 m; 京急蒲田 on-lane any-chain 0.02 m — Keikyu verified), all station-artefact-only lines (along-track/on-lane/sibling probes), endpoint-only long links (gt≤2), matcher artefacts (union<20). Clean (136): no review links, no residual sharp site, no station flag beyond ≤25 m.
- Artefacts: `lineplan-B8-verdicts.csv`, `lineplan-B8-probe.csv` (both probe chunks merged in cumulative probes-all.csv).

### B9 Subways/metros (43 lines: clean 13 / faithful 13 / residual 16 / fixed 1 line)

- **Fixed (builder)**: e17305 西神・山手線 (idx640) — coincident-end chain 14861033684070912255→5316850912201081105 (ends 20.0/7.5 m): z15 40.59/20.36→**19.89/2.1 m**, z14 40.74→19.79/2.13 m (after-max = kept endpoint offsets; interior turn 14.0°→20.5°@pt1 first-segment). Rebuild: japan.railpack **`dd85d33aca3f495c9e2ae53fe75c09cb`**, trippack unchanged, all.railpack `80ad4df651171d50889f66f96c167e32`, all.trippack unchanged; display diff exactly e17305; **Yokosuka override links unchanged vs pre-B9** (verified in rebuild diff). Rescan union 529→**528**, exited {e17305}, entered empty. Solver **286/286/0**; converter 26 OK + demo 12 passed.
- Residual notable: 千代田線 idx590 (e8468#div TierB + div2 20.21 short), 有楽町線 idx592 (e8435#div2 TierB 100.55 short + 新木場 station), 丸ノ内線 idx593 (e8294 TierB 53.53 + e8350/e8324/e8293/e8323/e8351 moderates 20–29 m + 本郷三丁目 station), 銀座線 idx595 (e8284#div TierB 56.4 — Ginza station links themselves verified clean in regression: e15040 0.12 m unchanged), 半蔵門線 idx596 (e8150#1 union 29.27 gt9/15), 大江戸線 idx604 (e8544#div 48.96 + 汐留 station node-to-same 38.41 m §Y2.6b complex), 東西線(Tozai) idx594 via P0 e8363#div approach residual, グリーンライン idx620 via P0 e9225#div approach residual (chord-crossing trial §P0; junction pair itself renderer-faithful), 名古屋市営 idx623/625/627 (e11923 42.52, e11970/e15991 31.63, e11896 TierB 87.36), 福岡市 idx600 空港線 (e2667/e2690 37.49 + 博多 station parent comp), 七隈線 idx598 (博多 station residual comp only — links worst 2.74 m), 長堀鶴見緑地線 idx635, ニュートラム idx636 (e7133/e17363 26.22 — AGT in B9 by type400, not B10).
- Faithful notable: Mita — 三田線 idx603 clean/faithful (e8299 worst 3.83; Mita links e8546/e15162 0.0 m regression-verified), 浅草線 idx605 faithful; Ginza線 station comp faithful (浅草 9.62). 千日前線 idx637 faithful (e7121 endpoint gt1/27 + なんば parent station artefact §Y2.6b: dev272.89 parent record node None).
- Artefacts: `lineplan-B9-verdicts.csv`, `lineplan-B9-probe.csv`.

### B10 Trams verified + other modes (87 lines: clean 43 / faithful 36 / residual 8 / fixed 0)

- Trams post-AB re-verified: 49 tram lines (type900) essentially exact — most worst_maxdev 0.0–0.83 m (AB splice §AB.4 stands, entered set empty through AD/P0/B5/B6/B8/B9 rescans); 狸小路 idx676 faithful (both sibling-node pairs imm 0.1°, unionSame 0.0 m — AB-fixed, §P0); 的場町 loop lines faithful (union 0.0 m, genuine loop geometry); AB tram set spot links all 0.0 m (regression §P0). Tram intersections per AD §AD.2: all meet at 0.00 pt rendered — no LP tram geometry changes.
- ゆりかもめ idx617 faithful: e12356/e12595 unionSame **0.0 m** (0/26 pts >20; review was reverse-class rp artefact), e12355 regression 3.67 m single-chain unchanged — Rainbow Bridge loop joins verified §Y.1 numbers stand (2.2/5.5/0.9° at z15).
- Monorail/AGT: 千葉都市モノレール idx602 faithful (千葉 station along-track), 北九州モノレール idx607 faithful, 多摩モノレール idx615 clean, 大阪/湘南/ゆいレール/ディズニーリゾート clean-faithful; ポートライナー idx434 residual via P0 e12381 sharp site (first kept pt 62.9 m off chain, move invalid — catalogue); 六甲ライナー idx433 clean; ニューシャトル idx505 residual (e3700 union 40.19 gt3/31 + 大宮 child station node-to-same 40.19 m); 東京パノラマライン idx616 residual (e15400/e15409/e7857/e7859 moderates 27–36 m + 新整備場 station 27.0 m); アストラムライン idx64 clean; 東部丘陵線 idx25 clean.
- ガイドウェイバス志段味線 idx588 residual (Apple-absence corridor, official key: e11873–e11878 nearest any-fid 404–1609 m, e11897 28.78 m; e11879/e11880/e11902 faithful on any-fid <5 m pieces).
- Cable/funicular (type1400, 22 lines): 18 clean, faithful 鋼索線 idx706 (e12331 any-fid 15.59 m) / 摩耶ケーブル idx696; residual ケーブルカー idx690 (e3052 union 25.11 gt3/13 short), 別府ラクテンチ idx708 / 青函トンネル竜飛斜坑線 idx709 / 鞍馬山鋼索鉄道 idx710 (Apple-absence: nearest any-fid 1505.05 / 109.02 / 397.03 m, no same-fid chain — pack-only alignments retained).
- No builder fixes in B10 → no rebuild (pack stays B9 `dd85d33a…`). Artefacts: `lineplan-B10-verdicts.csv`, `lineplan-B10-probe.csv`.

### B11 Final — full re-census, solver census, residual catalogue (711/711 lines with verdicts)

- **Verdict tally (all 711 regenerated-roster lines, exactly one verdict each; per-batch table in section headers above): clean 241 / faithful 241 / residual 221 / fixed 8 lines** (fixed lines: idx194 室蘭本線・idx297 木次線・idx5 西九州新幹線・idx220 鹿児島本線・idx226 筑肥線・idx14 日本海ひすいライン・idx500 相鉄新横浜線・idx640 西神・山手線 — lines whose only deviations were LP/AD/P0-fixed links; two further lines carry fixed links but remain residual via other comps: idx353 草津線 (e16527#div fixed B5), idx32 南アルプスあぷとライン (e6987 fixed B8)). Fixed **links** total: P0 13 section-restores + AD 4 (nishi_fix) + B5 e16527#div + B6 e5687 tip-drop + B8 e6987 + B9 e17305 = **21 links**, each exited review with entered set empty at its batch rescan.
- Final census (compare2 on final display, z15 **528-link review union** — trajectory 546 (pre-AD B0) →545 (post-AD) →532 (P0) →531 (B5) →530 (B6) →529 (B8) →528 (B9); z15 matched 10,929/10,985, unmatched 56, fid_disjoint 18, stations_with_dev 9,854/9,959, junctions 802). Every rebuild's entered set was empty; previously fixed sites re-verified at each rescan and again here: Tokyo B e10501 0.17 m, Toyohashi e3125 0.0 m, Geibi e5712 1.99 m, Mita e8546/e15162 0.0 m, Ginza e15040 0.12 m, Osaki e8142#2 0.01 m/e12588 1.42 m, Yurikamome loop e12355 3.67 m/e12357+e12595 0.0 m (e12356 union-probe 0.0 m, matcher-unmatched in compare2 loop path), AB tram set all 0.0 m.
- Final packs (all-pack refresh done at every fix batch; B10/B11 no geometry change): japan.railpack **`dd85d33aca3f495c9e2ae53fe75c09cb`**, japan.trippack `624c4f3f4a55b7732fff153ae18a963b`, all.railpack `80ad4df651171d50889f66f96c167e32`, all.trippack `5ca880eac908decef4bcec08c6152b70`, taiwan/hk/mo railpacks unchanged (`ac712102…`/`37c2483d…`/`1f6f375b…`). Pack lineage: AB `2af566bf…` → AD `4c87de2f…` → P0 `9465e07c…` → B5 `e05e1805…` → B6 `38f2250f…` → B8 `e16557bd…` → B9 `dd85d33a…` (final).
- Solver census (final rerun, temp packcensus on final packs): **JP 256/256/0; TW 28/28/0; HK 1/1/0; MO 1/1/0; TOTAL 286 trains / 286 emitted / 0 diagnostics** — identical to baseline at every batch.
- Tests (final pack, verbatim tails — converter + demo run at B9 on this pack; B10/B11 changed no code/pack): converter `Ran 26 tests … OK`; demo:
```
Test Suite 'TripPackTests' passed at 2026-12-13 04:47:04.532.
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.644 (1.645) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 04:47:04.532.
	 Executed 12 tests, with 0 failures (0 unexpected) in 2.620 (2.621) seconds
```
- **Yokosuka override (USER OVERRIDE LOCK) final status: INTACT.** `shinagawa-yokosuka-south`, `e10196-tunnel`, `e10212-tunnel` geometry byte-identical to the pre-AD shipped override display at final check; PLATFORM node present (lon 139.7393767 between JR 139.7388335 and Shinkansen 139.7399186), 品川 dot record `node=9040950000000000177` lines[177,99] present; separateLane plumbing intact (`Types.swift:337`, `RailMerge.swift` passes, `JunctionLayout.swift:134` Yokosuka comment; both TransitCore copies byte-identical: JunctionLayout `e057609b…`, StationLayout `235b414e…`); every LP rebuild diff excluded the override links. No Apple-data "correction" was applied to idx177 override pieces in any batch (e9162 south of Yokohama, outside the override corridor, remains residual on its own numbers).
- Residual catalogue final: `lineplan-B11-residual-catalogue.csv` (221 residual lines, each with exact per-link/per-station reasons from its batch CSV — classes: uniform divergence (no coincident-end Apple path), short-connector pinned-fork, moderate pinned-endpoint, relations/wrong-track, Apple-absence corridors (いすみ線・小湊鐵道・美祢線・久留里線 idx189・津軽線 idx190 northern pieces・日田彦山BRT・ガイドウェイバス・cable pieces), sharp/approach catalogue sites (§P0 trials), station lane-divergence/S1-rejected snaps). No residual line is without an exact reason; no line lacks a verdict.
- Repo edits by LP phase: `transit-style-test-app/tools/japan_display.py` (LINK_SPECS + SECTION_RESTORES additions P0/B5/B8/B9, `lp_tip_fold` B6), regenerated `build/japan/display/` + demo `build/japan/{japan,all}.*` packs per fix batch, this plan. No converter edits, no Swift edits.
- Artefacts: `lineplan-B11-residual-catalogue.csv`, `lineplan-B11-perline-final.csv`, per-batch `lineplan-B{n}-verdicts.csv`/`lineplan-B{n}-probe.csv` (evidence dir); temp `phaseLP/` (scripts, probes-all cumulative 559 links, current compare outputs).

### AE All Shinkansen lines — full re-measure on current pack + fixes (2026-12-13, pack at start japan.railpack `dd85d33a…` / trippack `624c4f3f…`)

Scope enumerated from the current pack line table: 11 records idx0–10 (attr37=101), 351 distinct links carrying them (z15=z14 set), 55 in the review union before (identical set both zooms). 北陸新幹線 ×2 identified: **idx3** `apple:6521984560555130702` = Tokyo→Nagano eastern section (lon 139.78→138.13) and **idx4** `apple:7807261128123658249` = Nagano→Tsuruga western section (lon 138.25→136.08), meeting at the Nagano relay pieces (e9669#2/#3). Fresh compare2 on the dd85 pack at z15/z14 was **byte-identical to the B11 final census** (`lines.csv` stale Phase-X generation not used; B1/B4/B7 verdicts + B11 residual catalogue used as starting dispositions, every number re-measured). Named services （のぞみ/ひかり/こだま/やまびこ/なすの/とき/たにがわ/かがやき/はくたか/あさま/はやぶさ/はやて/こまち/つばさ/さくら/みずほ/みどり等） are not pack line records — they ride as relations/trip services on the 11 lines' links (relations check below); 博多南線 idx330 is the only extra Shinkansen-family line record touching idx1 pieces.

Stale-flag re-measures (current pack, unionSame probe of all 351 links at z15): **e6081#div2 956m single-chain = matcher artefact stands** (union 20.37/3.38, 1/294 pts >20 — since fixed by AE window splices to 6.13/0.79); **Hokuriku 425m-class link = e12465#div** (single-chain compare2 1175.61, union 71.66/10.33 at Itoigawa, pt29–38 — fixed by AE fragment-walk splice to 7.55/1.22); **e13755 Joetsu fixed verified** (compare2 maxdev 1.81/mean 0.01, SECTION_RESTORES intact); **Kyushu 147m link e18955 fixed verified** (0.4m, P0 restore intact); e6084 (17.04 endpoint-pinned) + e17716 (0.25) P0 restores verified.

Connectivity finding (checklist 5) — **real defect fixed**: the Tokaido Shinkansen child node at Shin-Osaka (tid 894028005049961179, node1459, deg1) and the Sanyo child node (tid 99600772569764100, node5199, deg1) had **no connecting piece** in the pack graph at any zoom (147-link detour via conventional lines; Shinkansen-relation subgraph split into 8 components), while Apple has a single junction tid 7088781560072162524 where the Sanyo chain (fid 2493032340660630850) meets the Tokaido chain (fid 11735791572871186634). Fixed by a new display piece `shin-osaka-shinkansen-junction` (relations Tokaido+Sanyo, 176m, interior on the Apple chains, end turns 17.1°/9.1° at 60m chords) at z9–z15. Verified no other missing junction: Shin-Aomori (node9169 deg2 Tohoku+Hokkaido), Hakata (node5222 joins Sanyo+Kyushu pieces), Takasaki/Fukushima/Morioka relays, Echigo-Yuzawa through, Tsuruga/Tokyo/Nagasaki termini deg1, and **Tokyo Tokaido↔Tohoku**: Apple's termini tids (5745759676633192797 northern / 2479336917939667504 Tokaido, 51.4m apart) have no connecting chain — pack mirrors Apple, no piece added. Takeo-Onsen relay re-verified: Shinkansen child node deg2 with only e2280 carrying line 5, connector carries Sasebo/Kamome only — no through-connection invented (§AD precedent). Remaining Shinkansen-subgraph fragments are the Yamagata mini-Shinkansen Ou-line shared sections (connected in the full graph via Ou pieces) and Nishi Kyushu (relay-isolated by design).

Coverage (Apple-only corridors): 14 unmatched raw chains carry Shinkansen names in the fresh compare2 — all are matcher fragments of existing pack lines (Sanyo short frags, the Itoigawa connector fragment chain 17706694582752884456→6670988573022740978, Tokyo-throat e14825 pieces, Yamagata/Tohoku fragments near Sendai/Koriyama). **No Apple-only Shinkansen corridor exists in the tiles** (no 中央新幹線 or other missing line); nothing invented into the shipped network.

Fixes landed (display builder only, `transit-style-test-app/tools/japan_display.py`, all z>=11 except connector z>=9; no converter, no Swift edits):
- `shinkansen_node_fix`: Shinkansen-only short-piece nodes 15–100m off the Shinkansen chain move laterally to their chain foot (on-chain Apple junction tid fallback when the foot fails a guard) and incident short pieces splice onto the chain. Moved at z15: 徳山 node5217 (57.7m, tid 13544564819412239866), 博多 node5222 (43.9m foot, sibling 46.7m), 新潟 node7961 (33.2m to tid 14188037389313290804), 上田 node8006 (17.0m), fork nodes 10480 (27.6m) + 10625 (26.2m). Rejected with evidence: 富山 node10112 (foot 2.1m from conventional child node — sibling guard), 岡山 node5204 (foot through-turn 42.2° guard; tid target kink guard), fork 10472 (far node 10481 at 2.3m from foot — far-endpoint guard), conflated nodes 郡山7582/小山7586 (multi-tid mixed incidence), 静岡6546 (mixed JR incidence).
- `shinkansen_fix`: per-link local subrange splice — runs >8m off the same-service union (boundaries extended to ≤3m pts, merged) replaced by the Apple subrange between boundary feet (single chain, else spatial fragment walk over tile-store fragments, e.g. e12465#div Itoigawa and e10394). Trialled offline on all 45 union>20m links first (`sim-local2`); guards: boundary feet, window mean/length ratio, real-kink (≥8m segments), crossings vs incident arms, endpoint immediate turns (60m chord **and** first-segment). First build iteration regressed sharp sites e7850/e7844#div (imm 42.5°) — fixed by any-fid-union trigger (e7850 now byte-identical to dd85 geometry) + first-segment guard; final sharp reprobe: e7850/e7851 imm 0.2°, e7850/e7844#div imm 22.5° (<25° flag, wider 12.6°), e8760#2/e9619#1 imm 0.8° (was 13.6°). Probe interior-turn spikes >45° on spliced links (e10394/e12465#div/e17722#div2/e14825) are 1.8–3.3m micro-segments at fragment joins; real-kink (≥8m) maxima 5.3–16.6°.
- `shin_osaka_connector`: connector piece above.

Per-line verdicts (unionSame worst before→after z15; review = compare2 cls union z15∪z14; full table `lineplan-AE-verdicts.csv`):

| idx | line | links | union worst before→after | review before→after | verdict |
|---|---|---|---|---|---|
| 0 | 上越新幹線 | 33 | 38.87 (e14825) → 17.41 (e9659 endpoint gt0) | 6→4 | fixed (builder AE) |
| 1 | 九州新幹線 | 27 | 43.88 (e6087#div) → 14.07 | 1→0 | fixed (builder AE) |
| 2 | 北海道新幹線 | 3 | 14.77 → 14.77 | 0→0 | clean |
| 3 | 北陸新幹線 (Tokyo–Nagano, apple:6521984560555130702) | 32 | 38.87 (e14825) → 16.31 | 3→2 | fixed (builder AE) |
| 4 | 北陸新幹線 (Nagano–Tsuruga, apple:7807261128123658249) | 20 | 71.66 (e12465#div) → 22.91 (pinned) | 3→3 | residual (pinned 富山 node; e12465#div fixed) |
| 5 | 西九州新幹線 | 15 | 12.27 → 12.27 | 0→0 | fixed (builder AD, re-verified) |
| 6 | 山陽新幹線 | 55 | 110.76 (e17722#div2) → 60.14 (pinned) | 18→14 | residual (pinned-fork endpoints; 6 links fixed) |
| 7 | 東北新幹線 | 66 | 50.66 (e10394) → 34.01 (pinned) | 15→12 | residual (Morioka/小山 pinned) |
| 8 | 東海道新幹線 | 53 | 28.09 → 28.09 (e7831#r2#1 crossings-guarded) | 11→10 | residual (short div connectors) |
| 9 | 秋田新幹線 | 89 | 38.87 → 34.01 (shared) | 14→12 | residual (shared throat pieces) |
| 10 | 山形新幹線 | 85 | 38.87 → 34.01→30.77 (小山 pinned) | 9→7 | residual (shared throat pieces) |

Geometry changed at z15: 34 links + connector added; nodes moved 6; z14: 34+connector; z13: 32; z11: 33; z10/z9: connector only. Station records carried for 4 moved child nodes （徳山/博多/新潟/上田）.

Stations (checklist 3/5): 198 Shinkansen records; 31 flagged dev>25/no-dev probed (mostly along-track artefacts, node-to-chain ≤5m: 盛岡/山形/京都/新大阪/諫早 etc.). Lane-divergence nodes are exactly the pinned-fork sites above （徳山/博多/岡山/静岡27.17/小山30.77 S1-rejected/郡山21.6 mixed). Production dot census (kinkharnessW PhaseAE, StationLayout replication, canonical SELZ16.5, stationDotsOnly): **146 dots measured, laneDist max 0.01m, 0 dots >0.5pt**, noJunction=0; named sample all 0.00–0.01m （東京/品川/新横浜/京都/新大阪 Tx2/岡山/徳山/博多/新潟/上田/盛岡/仙台/高崎/福島）. 72 no-marker records are parent-cluster records (children carry the dots). **Shinagawa triple arrangement intact**: JR child lon 139.7388334, PLATFORM override child node 9040950000000000177 lon 139.7393763, Shinkansen child lon 139.7399191 with dot on-lane 0.01m; override links `shinagawa-yokosuka-south`/`e10196-tunnel`/`e10212-tunnel` **byte-identical to the dd85d33a generation** (and to pre-AD per B11), no AE rule touched them (relations carry no idx0–10 except the excluded throat pieces, which the trigger/guard stack left unchanged).

Relations (checklist 7): of 351 links, 68 have true fid name-set diffs vs the matched Apple chain (rest order-only): mostly Apple-extra through-route fids on shared sections (e.g. e12463 大糸線/日本海ひすいライン， e12500#r2 大村線/島原鉄道/長崎本線， Sanyo div pieces carrying 山陽線/WEST EXPRESS 銀河 sets) and a few pack-extra （田沢湖線 e10389, 奥羽本線 e9111#div/e9113, 上越線 e9659). Only one fid_overlap failure (e9619#r2, matcher artefact, union 10.41m faithful). Relations are converter-source assignments (LP precedent: all 520 pack-wide rel_diffs catalogued, none edited); solver census unchanged (below) proves no solver-behaviour defect — catalogued as residual-relations with converter-source audit as remedy. The new connector carries [Tokaido, Sanyo] per the Apple chains it joins.

Rescan (compare2 on final display): review union **528 → 517** (z15 522→510, z14 513→499); exited = 12 Shinkansen links (e10394, e16768#r2#1, e17722#div2, e6068#div2, e6080#div2, e6081#div, e6085, e6087#div, e7826#div2, e7833#div, e7837#1, e9115#div, e9619#1 — e12465#div/e14825/e6081#div2 additionally exit at z14); **entered = {shin-osaka-shinkansen-junction} only** (new link; maxdev 23.88m = pinned Tokaido-child endpoint foot, interior on Apple); entered non-Shinkansen set empty. Regression sites unchanged (e10501, e18955, e13755, tram set — display diff outside the 34+connector is empty).

Packs (all-refresh once after fixes): japan.railpack **`1b1b908a94f57173d47ada3614097897`**, japan.trippack `8db0915daf1692fdcf55b69c115106aa`, all.railpack `1b001dec03a75c3b8fa625b146b10e86`, all.trippack `4a4ce99283ba2a245acac1312a378480`; TW/HK/MO unchanged (`ac712102…`/`37c2483d…`/`1f6f375b…`). Lineage: `dd85d33a…` → AE `1b1b908a…`. Solver census (temp packcensus, final packs): **JP 256/256/0; TW 28/28/0; HK 1/1/0; MO 1/1/0; TOTAL 286 trains / 286 emitted / 0 diagnostics** — identical with the connector added.

Tests (verbatim tails): converter `test_align_station.py` Ran 26 tests OK; new `tools/test_japan_display_shinkansen.py` (window splice, clean no-op, node move+splice, sibling-guard rejection, connector add-once):
```
Ran 5 tests in 0.007s

OK
```
`test_japan_display_tram.py` + `test_japan_display_nishi.py`: Ran 3 tests OK each. Demo (`swift test --disable-sandbox --filter "JapanPackTests|TripPackTests"`):
```
Test Suite 'TripPackTests' passed at 2026-12-13 05:37:16.819.
	 Executed 11 tests, with 0 failures (0 unexpected) in 1.890 (1.891) seconds
Test Suite 'RailCoreTests.xctest' passed at 2026-12-13 05:37:16.819.
	 Executed 12 tests, with 0 failures (0 unexpected) in 2.854 (2.855) seconds
```
Dot harness PhaseAETests: 1 test passed, `SHINKAE … laneMaxM=0.01 laneGt05pt=0` (log in temp phaseAE/out/shink-dots.log).

Exact residuals after AE (per link in `lineplan-AE-verdicts.csv` + probes): pinned-endpoint short div connectors whose removes are station/fork nodes off the Apple chain with mixed or guard-blocked incidence — e18129#div2 (far fork 10426), e16768#div2/e6059#div (岡山 5204 + fork 10472/10480 cascade ends), e6087#div far end now on-chain but e18129#div2 still 60.14 max, e9121#r2#1/#r2#2 + e9121#div run0–51 (Morioka endpoints), e9120 run137–175 + run99–100 (multi-chain windows), e9118#1/e9119/e10129 （小山/盛岡 throat endpoints), e7831#r2#1 (crossings-guarded walk), e7837#div (静岡 mixed node), e7844#div far endpoint, e12466#div2/e13786#div （富山 sibling guard), e17722#div start (node 10498 touch), e1697 end (新大阪 node1459 foot 23.9m kept — connector endpoint), e14825/e12465#div compare2 matcher artefacts (union-clean, matcher still flags at z15); relations set-diffs (68 links, converter-source class above). No residual lacks numbers; no Apple-only corridor was found; no line was invented.

Repo edits: `transit-style-test-app/tools/japan_display.py` (`_shink_pool`/`_shink_walk`/`_shink_between`/`_proper_cross`/`_xing_vs`/`_real_kink`/`_chord_at`, `shinkansen_node_fix`, `shinkansen_fix`, `shin_osaka_connector`, prepare wiring + station carry), new `transit-style-test-app/tools/test_japan_display_shinkansen.py`, regenerated `build/japan/display/` + demo `build/japan/{japan,all}.*` packs, this plan. No converter, no Swift edits (rendering innocent at every site measured — all defects were builder-side geometry/topology).
- Artefacts: `lineplan-AE-verdicts.csv`, `lineplan-AE-probe-z15-all.csv` (351 links before), `lineplan-AE-probe-z15-after-changed.csv`, `lineplan-AE-station-probe.csv` (evidence dir); temp `phaseAE/` (scripts, sims, before/after compare outputs, packcensus + dot logs, dd85 display backup).

## AF — Independent service geometry, 13 December 2026

[Execution plan, per-line results and evidence](japan-line-review-2026-12-13.md).
All 711 current lines at both z15 and z14, including 697 exact service identities.
Found 25 recurring offsets over 50 m across 27 lines and 59 sharp junction
pairs. Verified the Rainbow Bridge arc and identified two Jōetsu loop candidates.
Compared the AE display generation read-only. Protected Yokosuka links match
the preceding generation at z11, z13, z14 and z15.
