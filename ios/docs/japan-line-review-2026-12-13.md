# JTM Japan line comparison, 13 December 2026

## Mini-Shinkansen display

The Yamagata and Akita branches use separate screen-space lanes alongside conventional trains. The minimum separation from the source path is 7 points, increasing with stroke width. The 10 Yamagata and 6 Akita branch link IDs are consistent across z9, 10, 11, 13, 14 and 15. The renderer accounts for reversed link directions and the Omagari turnback. Shared Tohoku trunk links keep their original layout. This pass leaves the captured coordinates, trip routing and Yokosuka overrides unchanged.

The [Mac marker export](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/mini-stations.csv>) records 15 branch stops with separate dots. At the tested camera scale the nearest other dot was 7.18–10.54 m away in map coordinates. This measures screen displacement and has no bearing on physical track spacing. Additional Mac checks covered Kita-Yamagata, Fukushima, Morioka and Shinagawa. The [79 focused tests](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/mini-tests.log>) passed. Both data packs matched the demo inputs byte for byte in the Mac, iOS and simulator builds and three installed simulator apps.

## Kita-Yamagata follow-up

The initial deduplication removed a second southbound path but left the Ou platform about 41 m north of the captured platform. The short approach also contained an alternating bend. A nearest-rail test missed it because another service followed the same alignment.

The common fork is Apple transit node 10232594311474523355. Its two branches terminate at 15164419838174126392 (Ou and Senzan) and 14527808625421764372 (Aterazawa). All eight branch vertices match the z15 capture in order, counting the shared fork on each branch. The five neighboring links were checked in both directions against their corresponding path slices. The largest sampled vertex separation was below 0.01 m in the z15 grid, which describes agreement with the capture rather than real-world survey accuracy.

The [six-level check](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/kita-platforms.csv>) compares platform positions and fork coordinates after scaling. The z13 and z14 forks fall on half-grid ties, with one common endpoint for all three arms. The overview uses the same split and stop positions at z9 and z10. The [focused tests](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/kita-tests.log>) include the ordered branch vertices.

## Shared approaches and bearing checks

All geometry decisions in this follow-up use the display graph and decoded Apple Transit VMP4 sections. Mac screenshots document rendering only.

The tram pass consolidates common approaches at Toyama and Hiroshima and removes the simplified Honmachi 1-chome overlap at z11. The [overlap inventory](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-exact-overlaps.csv>) groups identical undirected segments by link IDs. Different services can legitimately use the same corridor. The [junction inventory](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-close.csv>) samples outward from forks every five metres up to 160 m. An approach that stays within seven metres for at least 20 m or separates and rejoins is a candidate. Apple chain IDs help prioritize inspection. Coincidence alone does not establish a duplicate. Kita-Yamagata and Tenjingawa now draw the shared sections once.

The [service table](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-heading-lines.csv>) and [link measurements](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-heading-all.csv>) use z15 service keys and a local search within 100 m. Each JTM segment is divided into equal intervals no longer than 20 m. For each midpoint the nearest captured segment carrying that service provides the reference. Bearings run clockwise from north, modulo 180 degrees. Angular error is the acute angle between axes. A link's maximum angular error and maximum point-to-segment distance can occur at different places. The coordinates, bearings and lateral distance describe its peak angle. Distance totals count shared tracks once per service.

The [paired comparison](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/bearing-changes.csv>) revisits the original 30 unprotected links with more than 20 degrees of difference for at least 40 m. It uses any service assigned to the link, samples every ten metres, and compares chords reaching up to 20 m either side of the nearest point. The 13 sustained corridor cases include three superseded paths, two at Fukushima and one at Yamato-Yagi. Blanks denote removed paths. The [review file](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-heading-review.csv>) also lists sustained distances over 15 m and gaps in reference coverage. These flags can reflect service patterns, junction geometry, or protected overrides.

For the [14 official-only records](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/official-corridors.csv>) and [nine coverage gaps](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/missing-corridors.csv>), compare against any captured transit segment within 30 m of each midpoint. The reported percentage requires at most 20 degrees of difference. A nearby feature is a possible corridor reference only. No service identity or replacement track was inferred from proximity alone.

The final scan checked 19,566 link and service pairs across 697 services using 33,050 captured z15 tiles. Of 45,121.64 service-km, 54.17 had no same-service segment within 100 m. All eleven Shinkansen service IDs measured zero angular error. Seventeen unprotected links still meet the initial single-service angular threshold. The [corridor retest](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-heading-corridors.csv>) found a maximum sustained run of 30 m among them. No corridor still met the 40 m angular threshold. These findings do not certify every service assignment, distance, or direction of travel. The fork screen still has 34 candidate rows with a shared nearest Apple chain.

The final pass restores a separate Omiya platform for Kawagoe and Saikyo, moves the Ou stop at Fukushima to the captured Tohoku platform and keeps the two Yamato-Yagi station nodes separate at their common location. Only the conventional associations changed on the Shinkansen platform records. All 26 Yokosuka records and all protected geometry were compared against the original snapshot. No tram pair shares an identical undirected segment on any of z9, z10, z11, z13, z14 or z15. The [regression suite](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/complete-tests.log>) passed 48 cases.

## Earlier conventional railway follow-up, two passes

The [93-link comparison](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/final-comparison.csv>) covers the original queue in order. The z15 comparison samples every vertex and subdivides long segments at 80 grid units or less (roughly ten metres). Service distance uses the nearest captured segment carrying at least one flagged service. It measures the JTM path toward the capture in one direction.

Of 76 shifts, 75 retained paths now measure at most 7.06 m, including 67 below 1 m. GALA's duplicate local connector and its overlapping approach were removed from the display. Its Shinkansen approach remains. The Chitose fork uses an intermediate split between two captured paths. The changes apply to detail levels 11, 13, 14 and 15. All 41 moved station records match their final nodes. The Yokosuka and Shinkansen links and their 26 and 198 station records were unchanged.

The eight turns include four captured switchbacks on the Hohi, Kisuki and Hakone lines. Their paths were restored. The IGR bend already matched. The Ou, Toyama and Hiroshima reversals were reduced to 13.44°, 69.25° and 2.26° respectively.

The [coverage matrix](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/gaps.csv>) reports the nearest matching geometry within the tiles crossed by each link. Across 214 fresh transit captures at z2 through z16, no usable geometry reached the nine flagged samples. Keep the three Tsugaru and six Kominato links pending better coverage.

The [national scan](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/other-links.csv>) covers 700 conventional services. Only four protected Yokosuka links and one Tsugaru gap exceed 30 m in the nearest-rail column. All five remaining angles over 90° occur in the capture.

The [48 tests](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/finaltests.log>) passed. The [trip census](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/review93/trips.log>) emitted all 256 Japan trips with no gaps. The first Mac sweep visited 62 locations covering 93 samples. The second produced 29 settled views including the original eight turn vertices. Among 216 dot observations, 201 were within one metre of their service geometry and the largest distance was 4.35 m. This comparison uses the stored centreline before rendered lane offsets.

The demo, Catalyst, iOS and three simulator installations matched byte for byte. Final Japan rail and trip MD5 values are a791980b0879f72d467ef9dceee0d141 and bc18324a46aeb337945ad699a8dc9daa.

## Earlier Shinkansen and regional follow-up

The [service comparison](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/comparison.csv>) uses decoded
Apple transit VMP4 sections. Each row compares undirected pairs of consecutive
vertices for one Apple service ID. A shared segment counts once per service.
At z15, the 11 service IDs for 10 named Shinkansen lines account for 28,272
segments. Hokuriku has two IDs. All segments match in both directions, with
no extra or repeated segments. Four short gaps were resolved by capturing
the missing tiles. The builder rejects an open end away from a platform.
Levels 9, 10, 11, 13 and 14 use this same capture rounded to each grid.
This does not test Apple's independent lower-zoom simplification.

The [station comparison](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/platforms.csv>) covers 120
active platform records and 151 service associations. The reference is an
on-line station vertex with matching services, distinct from an interchange
centre. At Shin-Osaka one through platform replaces two displaced points.
The before column uses the surviving record. The retired Sanyo record was
174 m from the through point. GALA Yuzawa and Akita now include their
Shinkansen services. The three local-only Ou stops keep their local service.
Yokosuka station records and all its path coordinates match the saved input.
Where a Shinkansen service previously shared its line, only that service was
separated. Physical routing remains independent of the display graph.

The [other services](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/other-lines.csv>) screen covers
700 service IDs. The [link file](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/other-links.csv>)
checks JTM vertices and inserted samples at most 700 z15 grid units apart.
It reports nearest rail at the largest same-service deviation. Blank distances
mean no candidate in the local search window. The [dot screen](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/other-platforms.csv>)
uses the nearest node carrying the same service, so a flag can reflect a
different parent, platform or stopping pattern. Review flags before moving
anything. Some Kominato and Tsugaru samples have no local reference.

After adding 47 tiles, the z15 store held 33,050 files. No further
cross-boundary endpoints pointed into missing tiles in this service set.
The [review queue](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/review.csv>) excludes Yokosuka
and contains 76 links with a measured separation above 30 m, 9 without
a same-service reference at the sample, and 8 sharp-turn candidates.
The coordinates identify the distance sample. A turn on the same link
may occur at a different point. Switchbacks need individual review.

The [tests](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/final-layout-tests.log>) passed 47 of
47 cases. The [trip census](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/regional-trips.log>)
emitted all 256 Japanese trips with zero gaps and zero diagnostics.
Japan pack MD5 values are `0f24b395697005e8cb56d78ba3b4bc61` for rail
and `6801a56bc1f7860b2005862621af7de4` for trips.

The [Mac marker measurements](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/mac-live/shinkansen/mac-verified.csv>)
use the actual held frame at a requested camera zoom of 17 (reported 16.33,
tile level 15). The centre of a group can lie between its dots. After fixing
the shared slot at Akayu, all 120 platform records had a Shinkansen dot
at full opacity within 0.069 m of the reference. The controller reports six
decimal places and measures before final pixel rounding. This is a settled
frame check and does not quantify flicker during camera motion.

The regional pass separates Kintetsu Kyoto from the Shinkansen, restores
the north approaches at Yamagata and Shinjo, joins the west throat at
Fukuchiyama and restores the Furano branch east of Asahikawa. The tile
writer retains the adjacent piece where short sections borrow a tangent.

### Orio

[Kitakyushu's project record](https://www.city.kitakyushu.lg.jp/contents/924_00784.html),
[aerial view](https://www.google.com/maps/@33.8637,130.7127,1100m/data=!3m1!1e3)
and [platform photographs](https://soramichi.sakura.ne.jp/rail/jr-kyushu/KAGOSHIMA-LINE/01a_KOKURA/ja19_orio/ja19_orio.html) confirm the relocated
Chikuho approaches. The present station has the connecting tracks on the
south, Kagoshima in the middle and Wakamatsu on the north. The captured
transit diagram groups the connector with Kagoshima at the platform.
The two JTM station dots reflect this grouping. The physical station has
three distinct track corridors, so this map cannot be read as a track plan.

## Regional repairs after the screen

The comparison below records the original baseline. The follow-up used six
additional z15 Apple transit vector tiles to close gaps and remeasured both
versions against the same expanded capture. The repair pass does not use
screenshots or basemap tracks. Line identities and station order are unchanged.

Of the 25 priority links, 23 received a geometry or topology correction.
Kintetsu Toba e1719 measured 15.8 m with the missing coverage restored and
stayed unchanged. Hita–Hikosan e2161 lacks a matching Apple service key.
Its blank result is unresolved. The two merged or removed duplicates use
the surviving Chūō and Sekihoku links in the follow-up measurements.

| Area | What changed |
|---|---|
| Jōetsu | Separate the two passes at Yubiso and Tsuchitaru, retain the Tsuchitaru bypass and move the Dōai merge to the tunnel entrance. |
| Hokuriku and Nakamura | Traverse the Tsuruga spiral once, keep the direct route, and separate Wakai's crossing from its junction with the Yodo approach. |
| Chūgoku and Shikoku | Restore the Geibi and Gomen–Nahari arcs, correct the Hiroshima shared approach and move the two Seto-Ōhashi arms to their captured junction. |
| Kyūshū | Correct Orio, Kokura, Kanmon, Takeo-Onsen and the Yoake reverse step. |
| Tōhoku and Kantō | Rebuild Nagamachi, the Rias and Suigun sections, Akasaka-mitsuke, Haijima, Onda and the two Tōbu junctions. |
| Kansai and Chūbu | Repair Kitano, Kintetsu Kyoto and Nara, Fukuchiyama, Himeji and Ōgaki. |

The [shift measurements](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/shifts.csv>)
use JTM vertices and intervals of at most 18 m, with local scale at the link
start. They measure the maximum distance to any captured chain sharing a
service with the measured link. Both levels use the same z15 source rescaled
to their grids. A zero can result from using the captured geometry directly.
These are one-way residuals, not an independent survey of track location.
Splits change link extents, so the table identifies the successor where a
link disappeared. The initial national screen below used separate zoom sources.

[Junction turns](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/junctions.csv>) ·
[Interior turns](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/interior.csv>) ·
[Protected links by zoom](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/levels.csv>)

“Reconfigured” means the former link pair no longer carries a common service
through that junction. Real switchbacks on Hōhi, Hakone and Kisuki remain.
An immediate turn by itself does not establish a defect, especially where
the captured tram tracks also make the turn.

### Verification

At z14 and z15 the largest sampled residual among the 23 corrected links
was 13.6 m at Dōai. At z15 Geibi fell from 328.5 to 3.2 m, Orio from
274.3 to 0.8 m and Gomen–Nahari from 204.3 to 2.2 m. Of 59 distinct
flagged junction pairs, 38 improved at one or both levels or were
reconfigured. No comparable flagged pair had a larger immediate angle.
The other 21 pairs remain unchanged. In particular the 60.5° tram turn
on e11088/e11082 follows the captured arms. The Saikyō e9626/e9637
and Gamagōri e12119/e12120 sites still need branch identification.

The z15 graph has 121 changed link IDs including added and retired links.
Eleven station positions moved with their anchors. All 26 Yokosuka station
records and the protected links at all ten levels matched the saved baseline.
The six detailed levels have exactly one proper crossing for each Jōetsu
spiral and the Tsuruga spiral. The new JapanPackTests regression checks
the shared bend, distinct ends and crossing count in the pack input.

[Focused tests](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/swift.log>)
passed 13 of 13. The [trip check](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/packcensus.log>)
produced 256 Japanese trips without gaps or diagnostics. The
[pack build](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/AG/seto-build.log>)
mapped 3,598 of 3,604 ridden sections at z15. This coverage measure
is separate from trip completion. Railpack MD5 `fe9cf915e48fef75fa26fc981d42af02`
and trippack MD5 `be03c2cb41eeb02a069bb56b07884d73` came from the same build.
These checks do not measure rendered pixels or animation during zoom.

## Original national screen

All 711 JTM line records were screened at z15 and z14. The highest priority is
25 distinct links affecting 27 services. On each link a sample was more than
50 m from even the nearest captured rail geometry at both zooms. This verifies
a discrepancy. It does not decide which geometry reflects the physical track.

[Line by line results](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-lines.csv>) ·
[Priority sites and Apple node pairs](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-priority.csv>) ·
[Two measurements per line](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-measurements.csv>)

## Plan and execution order

1. **Fix the baseline.** Use the current Japan display graph supplied to the JTM
   pack writers. Japan railpack MD5 `1b1b908a94f57173d47ada3614097897`,
   trippack `8db0915daf1692fdcf55b69c115106aa`. The previously compiled
   simulator and Catalyst bundles have older hashes. This is a data comparison
   of the current build inputs. No installed app was replaced.
2. **Protect requested changes.** Exclude `e10196-tunnel`, `e10212-tunnel`,
   `shinagawa-yokosuka-south` for both Yokosuka and Narita Express. These
   three link records match the pre-Shinkansen backup at z11, 13, 14 and 15.
   Exclude the custom Shinagawa platform and the Tokyo corridor from those
   services' station review. For reverse distances exclude Apple samples at
   139.73–139.78 E, 35.616–35.685 N on both services. This intentionally broad
   mask may hide nearby issues. Keep the separate lane, Shimbashi dot, Shinagawa
   platform and southern merge. No changes to the builder, geometry or routing.
3. **Work in severity order.** Start with services on the 15 previously observed
   sharp sites, then descending prior maximum displacement with station distance
   as a tie breaker. Repeat the order at z14. The CSV records the execution order
   separately from the new review priority. Match by the stable `apple:` key,
   since names repeat and line indices have changed across generations.
4. **Measure each service independently.** Read the captured Apple VMP4 transit
   sections from 32,997 z15 and 14,216 z14 tile files. Reassemble continuous
   chains with the existing transit matcher. Measure every JTM vertex and insert
   samples at intervals of at most 25 projected metres. Measure the reverse
   direction the same way. Use local Mercator ground scale at each sample.
   Count shared track for every service using it. The two levels had 19,918 and
   19,917 included service-link assignments and 5,065,744 JTM samples combined.
5. **Separate wrong branches from missing service IDs.** Compare outliers above
   20 m with the full captured rail network. Reuse the current generation's
   path, heading and endpoint results after checking the link IDs and vertex
   counts. A near-zero distance to another service calls for a membership
   review. A gap in the reference requires coverage review. Neither justifies
   moving a track on its own. Name-only and corridor-only results cannot establish
   service identity. Reverse results for a name may include unrelated namesakes.
6. **Check turns and connectivity.** For each pair of incident links sharing a
   service, compare the immediate turn with the turn to the first vertices at
   least 40 m along each arm, or to their ends for shorter links. Flag an
   immediate turn of at least 25°, a wider turn up to 36° and a difference of
   at least 20°. Check for four incident links to three neighbors carrying a
   common service, the topology seen in the old Rainbow Bridge loop. This
   particular pattern does not detect every possible bad crossing.
7. **Check stations and prioritize follow-up.** Join all 9,959 current records
   to the prior same-generation Apple station comparison by name, position and
   record order. Skip suppressed and protected records. Review separations over
   25 m and missing exact names within 500 m. Check candidate branches against
   neighboring raw tiles before proposing edits. Exact platform identity,
   physical connectivity and rendered dot centering require separate evidence.
8. **Before accepting a future fix**, identify the specific service, operator,
   zoom and endpoints. Preserve branches, station codes and underlying route
   connections. Remeasure both directions, test adjacent zooms and inspect the
   affected native layout. Verify the protected override remains unchanged.
   This comparison did not perform a nationwide visual or train-routing test.

## Findings to examine first

Distances are from the JTM link to the same Apple service, in metres. A maximum
can occur at a different point at the other zoom. Coordinates are latitude,
longitude at z15. The priority file adds a local check on unstitched sections
within the surrounding nine tiles. Rounding and tile quantization can change
the last few centimetres.

| Service and link | z15 | z14 | Location | Interpretation |
|---|---:|---:|---|---|
| Geibi e5696 | 356.66 | 328.54 | 34.704821, 132.769419 | Check the entire alignment between common endpoints |
| Gomen–Nahari e4185 | 299.13 | 299.15 | 33.505934, 133.876915 | Repeated mid-link separation |
| Fukuhoku Yutaka e2495 | 274.35 | 274.45 | 33.859818, 130.711755 | Wakamatsu also uses this link, check both branches |
| Jōetsu e9762 | 216.15 | 216.27 | 36.892420, 138.837020 | Two same-service paths near the loop |
| Jōetsu e9737 | 211.42 | 211.36 | 36.816003, 138.988540 | Reconcile both passes through the loop |
| Sanyō and Kure e5725#div | 142.42 | 142.40 | 34.391760, 132.488490 | Shared fork, inspect sibling links |

**Loops.** The two Yurikamome arc links e12356 and e12595 measured 0.00 m at
z15 and at most 0.24 m at z14. The highest z15 interior turn on those arcs is
12.1°. The new east join has two incident links at all six loop levels.
The Jōetsu sites at 36.805877, 138.988795 and 36.896370, 138.842310 still
have the four-way pattern. The Apple paths pass within 0.05 m and 2.14 m of
the junctions, respectively. The large errors occur elsewhere along the arms.
Snapping only the crossing points would leave the shifts.

**Spikes.** There are 59 distinct flagged junction pairs across both levels.
At z15 the Marunouchi join e8289/e15025 turns 96.8° immediately versus 31.3°
on the longer arms. The nearest same-service Apple section is 13.43 m away
and turns 2.2° over 20 m per side. Kitano e1551/e1560 measures 111.2° versus
20.0°, with an Apple section 7.9 m away. Kodomonokuni e8062/e8061 measures
78.3° versus 1.8°. Ōme e9418 has a 129° interior turn and a 29.6 m maximum
offset. The maximum angle and maximum distance on an edge need not coincide.
Branch selection and tiny endpoint segments can amplify these measurements.

**Service ambiguity.** Biwako e5920 has a 36.67 km same-service gap at z15
but only 0.02 m to other captured rail at that point. Check service assignment
before geometry. Similar caution applies to reference gaps on Kominato and
Tsugaru. Do not treat absent Apple sections as evidence for deleting JTM track.

## How to read the files

The line table assigns one primary review category per line in this order.
Lower priority findings can coexist and are retained in the detail tables.
The categories are screening results, not counts of proven app bugs.

| Category | Lines | Rule |
|---|---:|---|
| Repeated corridor offset | 27 | Same link matched by path at both levels and over 50 m from any reference rail at each worst service sample |
| Sharp junction | 44 | Flagged join with immediate turn ≥45° |
| Coverage or alignment | 2 | Any-rail separation >100 m and at least one unmatched path on the service |
| Identity unresolved | 14 | Six name-based and eight spatial-only comparisons, no exact service key |
| Service geometry review | 305 | Maximum >20 m or sample mean >2 m in either direction at either zoom |
| Local review | 98 | Station, turn, unmatched path or zero shared service ID flag |
| Within screen | 221 | None of the above rules triggered |

[Link details](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-sites.csv>)
contain 3,644 service-link-zoom observations including path, heading and
interior-turn flags. The nearest-rail distance in this file is measured at
the largest service separation, whereas the line measurements file takes
the maximum over all service outliers. An empty distance means no applicable
measurement. Sample means weight original vertices as well as inserted points.

[Junctions](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-junctions.csv>) ·
[Loop candidates](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-loops.csv>) ·
[Station review](</Volumes/Untitled/JTM Railway Evidence/diagnostics/sessions/JTM-20261212-corridor/lineplan-AF-station-review.csv>)

The station file covers 391 distinct records across multiple services and zooms.
These are geographic station-name comparisons. They do not measure the pixel
distance between a dot and its rendered lane.
