# RailMap interface map and verification · 14 December 2026

[Latest audit, performance measurements and remaining limits](shared-render-audit-2026-12-14.md) · [Source ownership](railmap-file-index.md) · [Interface CSV](railmap-interface-index.csv)

## 1. Canonical Functional Interface Map (1 Interface → 1 Implementation)

### 1.1 Map Rendering & GPU Layer (`TransitCore` + `RailMetal` + `RailMap/Map`)
| Functional Interface | Single Canonical Implementation | Shared By |
|---|---|---|
| **Web-Mercator projection, camera & 2D geometry** | `TransitCore/Geometry.swift` (`Geo`, `CameraState`, `Rect2`, `Polyline`) | All-Lines + User-Trips + Labels |
| **Datum shift (WGS-84 ↔ GCJ-02)** | `TransitCore/DatumShift.swift` (region and map-point boundary) → `RailCore/Utilities/GCJ02.swift` (shared transform) | TW / HK / MO |
| **Color space (sRGB ↔ linear RGBA8)** | `TransitCore/ColorSpace.swift` | All-Lines + User-Trips + Labels |
| **Zoom-stop tables** | `TransitCore/Types.swift::ZoomStops<Value>` + `StylePack.swift::readStops` | Station icons + Text styles + Trip style |
| **Ribbon cross-section & miter/bend-fan tessellator** | `TransitCore/RibbonMesh.swift::RibbonMesh.stripCrossSections` via `crossSections` and `TripTess.ribbon` | **All-Lines (`RibbonMesh.buildOrReuse`) AND User-Trips (`TripTess.ribbon`)** |
| **All-Lines tile pack reader & decoder** | `TransitCore/TilePack.swift` (`TilePack`, `PackTile.decode`) | All-Lines (`japan/taiwan/hk/mo.railpack`) |
| **Regional decoded tile cache & network scheduler** | `TransitCore/TileCache.swift` (`TileCache`, `PackTileStore`) + `TileScheduler.swift` + `RenderCoordinator.swift` | All-Lines + User-Trip track bridges share the decoded cache |
| **All-Lines parallel layout, merging & station layout** | `RailMerge.swift` → `JunctionLayout.swift` → `LanePaths.swift` → `StationLayout.swift` → `LabelLayout.swift` | All-Lines |
| **User-Trip pack & on-device solver** | `TransitCore/TripPack.swift` + `RailCore/Routing/PackTripSolver.swift` + `RailMap/Infrastructure/Persistence/RailPackStore.swift` | User-Trips + Statistics |
| **Appendable User-Trip persistence** | `RailMap/Infrastructure/Persistence/UserTripTileStore.swift` (`user-trips.tilepack`) | User-Trips + Recompile + Status |
| **User-Trip scene, junction bridge & mesh builder** | `TransitCore/TripScene.swift` (`TripTrackBridge`, `TripScene.buildMesh`) + `TripStyle.swift` | User-Trips + Live Draft Preview |
| **Shared Metal uniforms, transient buffer pool, pipeline & texture factory** | `RailMetal/MetalShared.swift` (`CameraProjectionUniforms`, `MetalBufferPool`, `MetalPipelineFactory`) | **All-Lines + User-Trips + Icons + Labels** |
| **Top-level Metal renderer (4× MSAA resolve)** | `RailMetal/MetalRailRenderer.swift` → `RibbonBuffers`, `StationIconRenderer`, `TripLayer`, `SpriteRenderer`, `LabelSprites` | All-Lines + User-Trips + Labels |
| **MapKit + Metal host & camera framing** | `RailMap/Map/MetalRailHost.swift` + `RailMapController.swift` (`+FocusFrame`) + `RailMapCoordinator.swift` | Main Map + Draft Preview + Locate Route |

### 1.2 Journeys, Editing, Statistics & Presentation (`RailCore` + `RailApplication` + `RailPresentation` + `RailMap`)
| Functional Interface | Single Canonical Implementation |
|---|---|
| **Journey persistence & mutations** | `RailMap/Journeys/ItineraryStore.swift` + `RailCore/Journeys/Train.swift` + `StoreOperations.swift` |
| **Trip compilation & manual recompile trigger** | `MetalRailHostView` (single compile worker) + `RiddenRouteStore` (`reloadAll` / `resolveAgain` / `status`) |
| **Editor route planning & repair** | `RailCore/Routing/TripRoutePlanner.swift` + `LocalJourneyAutofill.swift` + `RouteRepairFlow.swift` |
| **Mileage & coverage statistics** | `RailMap/Statistics/MileageStatisticsStore.swift` (`PackStatisticsEngine`) + `RailCore/Statistics/Statistics.swift` (aggregation subset) |
| **Station search & normalization** | `RailCore/Search/SearchEngine.swift` + `SearchNormalizer.swift` |
| **Station labels & country-code toggle** | `RailCore/Stations/StationLabel.swift` (`displayQualifier`) + `BracketedStationText.swift` + `DisplaySettings.showStationCountryCode` |
| **Civil dates & service clocks** | `RailCore/Utilities/CivilDate.swift` + `Dates.swift` + `JourneyClock.swift` |
| **Journey card presentation & actions** | `RailPresentation/Journeys/JourneyPresentationResolver.swift` + `JourneyPresentationBridge.swift` |
| **Operator badges & line colors** | `RailMap/Infrastructure/Network/RouteBadgeIndex.swift` (loaded by `RailNetworkStore.loadAll()`) |

---

## 2. Rendering and data ownership

- All-Lines uses the railpack layout. User trips follow the original compiled references in date and departure order. A later trip covers an earlier trip. When a trip is selected, the other trips retain their chronological order. TripLayer draws the selected trip over the faded background with two passes for its outline and core using the same vertices. Clearing selection restores the ordinary chronological display. Equal-distance map hits prefer the later trip. The map retains the complete branch and shared trunk, including consecutive reference endpoints. The gap bridge uses pack junction identities and adjacent tile pieces.
- User markers retain distinct coordinates at a station. Every visit gets a separate marker, even at an identical position. Only the zoom spacing calculation is shared for matching roles at the same point. The visibility tiers reserve terminal positions at every zoom and progressively admit calls and pass-throughs on unselected trips. All selected visits bypass the zoom thresholds.
- Retained trip meshes and station instances own immutable Metal buffers. Previously the transient pool could reuse their bytes after command completion while the renderer still retained them. Corrupted triangle indices could span the screen. Style updates replace textures so earlier draws keep their own data. Only transient uploads use the pool. MetalShared owns common shader lookup and texture uploads. Specialized atlases and multisample targets still have dedicated allocation paths.
- MetalRailHost reprojects while zooming and limits intermediate style work to one pass per 100 ms within the 120 ms zoom window. A settled camera gets its final pass. Memory pressure drops decoded and GPU tile caches, bridges, solver graphs and cached trip bounds. Visible resources can immediately reload. TileCache uses a weak back link to break the LRU retain cycle.
- WorkspaceDerived preserves scoped arrays. UserTripTileStore memoizes each train fingerprint against its value and route digest. The compile worker checks pack version and train fingerprint, tracks superseding jobs and checks deletion under the file lock. Deletions come from the loaded inventory, independent of filters. Manual rebuild includes offscreen and upcoming trains. Draft previews stay out of the tilepack.
- EditorRoutePlanning chooses a physically resolved corridor and retains a valid manual selection. The editor maps line identities to database names. Merged map labels use distinct rail names separated by ・ or · in display order. Text placement can suppress a crowded label. Selected editor intervals retain generated pass-throughs as routing constraints without promoting them to passenger stops.

## 3. Live comparison

Testing used the isolated 256-trip Japan store, All-Lines and trip layers enabled, 1366 × 877 point windows and the same cua-driver gestures. Maps used Transit mode. The optimized native arm64 Catalyst build used Release with -O and DEBUG controls enabled for storage isolation. The Maps rows are from the original comparison. RailMap Debug uses the warm repeat after the zoom changes.

| App | Activity | Mean / peak CPU % | Footprint / IOAccelerator MB | Mean / min Hz | Longest ms | Hitches |
|---|---|---:|---:|---:|---:|---:|
| Maps | Idle | 0.0 / 0.2 | 747 / 54 | — | — | — |
| RailMap Debug | Idle | 2.4 / 3.1 | 879 / 225 | 120 / 120 | 8.3 | 0 |
| RailMap -O | Idle | 1.9 / 2.5 | 463 / 86 | 120 / 120 | 8.3 | 0 |
| Maps | Pan | 40.8 / 109.8 | 649 / 109 | — | — | — |
| RailMap Debug | Pan | 43.8 / 94.5 | 926 / 255 | 118.6 / 117 | 25 | 10 |
| RailMap -O | Pan | 40.8 / 51.4 | 616 / 165 | 118.7 / 117 | 25 | 9 |
| Maps | Wheel | 66.9 / 204.3 | 857 / 173 | — | — | — |
| RailMap Debug | Wheel | 100.7 / 180.7 | 973 / 260 | 114.6 / 112 | 23.3 | 24 |
| RailMap -O | Wheel | 69.1 / 185.9 | 820 / 224 | 117 / 115 | 24 | 14 |
| Maps | Cities | 65.8 / 136.1 | 1006 / 181 | — | — | — |
| RailMap Debug | Cities | 34.7 / 134.9 | 971 / 258 | 119.5 / 118 | 18.7 | 2 |
| RailMap -O | Cities | 35.0 / 88.1 | 913 / 248 | 118.5 / 117 | 25 | 5 |

Tokyo (35.6812, 139.7671) at requested z13 was the starting point. Idle lasted 3.2 s. Pan used six 450 ms drags of 32 steps. Wheel used ten four-notch events in groups of three up, four down and three up. City jumps requested Osaka (34.7025, 135.4959), Sapporo (43.0687, 141.3508), Hakata (33.5902, 130.4207), then Tokyo with 700 ms between requests. Maps URL handling and RailMap camera command latency differ. The jump trials lasted about 3 and 5 seconds respectively. Exact viewport equivalence is unverified.

CPU is process ps sampling at roughly 200 ms intervals. Memory is end-of-workload footprint with the graphics component alongside. RailMap perf measures display-link cadence, which can include repeated frames. Maps compositor FPS and hitches were unavailable. These single runs do not establish sustained frame rates. The first optimized wheel comparison went from 76.2% mean CPU and 16 hitches to 69.1% and 14. Peak CPU rose from 154.8% to 185.9%. The new mean was 2.2 percentage points above Maps. Pan CPU rose from 37.4% to 40.8%, while pan hitches fell from 16 to 9. City jump CPU fell from 41.8% to 35.0%. Idle CPU remained above Maps. The memory warning reduced optimized footprint from 913 to 859 MB and IOAccelerator from 248 to 244 MB. Graphics memory remains higher than Maps.

The final Debug and instrumented arm64 optimized Catalyst builds passed. A separate unsigned clean Debug build for generic iOS also passed. Runtime observations are Catalyst only.

### Zoom follow-up

The existing tile selection follows the Transit reference independently of style zoom. During sustained zoom the host projects the held mesh at the live camera and stages new detail every 200 ms, or 120 ms when zooming out more than 0.65 levels. After 120 ms without zoom movement the scheduler uses the final camera. These intervals are RailMap tuning choices. Tile arrivals can still update the staged view during motion.

A five-second process sample during wheel input showed repeated tile layout and lane traversal. The renderer now stops a lane search at a second distinct neighbour. It reuses visibility between actual line thresholds and the marker view signature until the selection or installed tiles change. The host reuses validated trip inputs across camera moves and discards pending work on a reversal to a covered mesh.

| Debug pass | Wheel CPU mean / peak % | Wheel hitches | Longest wheel frame ms | Pan CPU mean % | Cities CPU mean % |
|---|---:|---:|---:|---:|---:|
| Warm before | 116.9 / 210.9 | 39 | 25 | 48.2 | 58.0 |
| First after launch | 120.7 / 250.6 | 22 | 38.1 | 39.9 | 47.1 |
| Warm after | 100.7 / 180.7 | 24 | 23.3 | 43.8 | 34.7 |

The first pan after launch included a 181.9 ms frame. The repeat peaked at 25 ms. Cache history and other processes varied, so the warm comparison is indicative. The warm Debug memory warning reduced footprint from 969 to 919 MB and IOAccelerator from 256 to 254 MB. Settled Catalyst screenshots at each Tokyo level z5–16 showed no large triangles. Across 12 fractional zoom positions including reversals, visible line membership, drawn tile keys and draw item counts matched fresh coordinators using the bundled Japan pack. All 12 views completed. The sequence z13.1, z13.4, z13.8 shared one restyle.

## 4. Verification scope

Catalyst checks included History, Statistics, a future Mishima–Numazu add, cancel, save, date edit and deletion, forced rebuild, and Locate clicks for Naha Airport–Akamine, Mishima–Numazu, Sunrise Izumo and Shitte. A z5–16 screenshot series and a closer Shitte check showed the branch entering the shared track without the detached stub or large color triangles. This sampling cannot rule out intermittent GPU artifacts. The isolated app had the country-code preference enabled. The source default is off.

The observed statistics page rounded unique coverage to 7,778 km. Merging the saved reference intervals per section independently gave 7,778.11005 km. Total reference length with repeats was 17,885.24364 km.

The audit covers the interfaces above. Legacy editor catalog and metadata dependencies remain, including RouteGraph value types. Full source removal, physical alignment of every junction, all filters and animation states, compact iPhone sheet behavior and 500+ trip scaling remain unverified. A zero gap count measures the compiled records only.

### Final build and route checks

The shared sources built for Debug Mac Catalyst and clean Debug generic iOS with signing disabled for iOS. Only the Mac app ran. A forced recompile from Upcoming settled in 5.82 seconds. Inspection of the latest tilepack entries found 256 trips, zero diagnostics and zero recorded gaps. History reported 256 drawable trips. All 49 records tagged 新幹線 used the sampled high-speed line IDs.

The Osaka–Tennoji check caught an override that showed the right pass-through list but drew the shorter side of the loop. After preserving the ordered intervals, the western override drew through Fukushima and Nishi-Kujo in the draft and after save. The separate Shin-Osaka option failed the joined physical check and is excluded from the two default options. The final editor check selected the first valid route automatically and accepted the other valid override. All temporary records were deleted.

Of 8,598 consecutive reference pairs inspected, 78 had raw endpoints more than 480 map points apart before rendering. The largest was at Shin-Osaka. The selected Sunrise line continued through that area at z16. Spot checks also covered Akabane, Matsudo, Minami-Nagareyama and four consecutive All-Lines off/on cycles at Shitte. No large triangles appeared in the captured views.

All 28 PackTripSolverTests passed using the built RailCore object and a focused Swift Testing entry point, including the longer-side loop override and Shinkansen regressions. The package-wide test target cannot compile because unrelated historical tests still reference removed RouteGraphStore and RailTopology types. UserTripTileStoreTests and TripMeshIncrementalTests type-checked against the Catalyst build but did not run.

## 5. Station and line names

The Japanese name projection keeps published English and pronunciation in separate fields. A missing English spelling can use a Japanese reading. Without a usable reading the original name stays visible. A missing Chinese name retains the original Japanese spelling. The projection excludes automatic character conversions. The app language drives label layout, including merged labels, separately from the device language. Routing, recorded IDs and saved journeys retain native names.

| Japanese display coverage | Count |
|---|---:|
| Station and line memberships | 10,234 |
| Published English station names | 7,660 |
| English rōmaji fallbacks | 2,354 |
| Native spelling retained in English | 220 |
| Line IDs with a published name or screened reading | 471 of 658 |

The counts include multiple memberships for a station. The map can lack a platform ID. Its name-only lookup omits conflicting readings, including 上道. Precise IDs take priority in the editor and in journey details. Line readings use the available romanized stems, with -sen for 線 when the operator spelling is unavailable. This is partial coverage and individual readings have not all been manually confirmed.

The station builder reads retained operator records and produces the station tables and RailCore’s jp-display-names resource. JR East route evidence comes from paired station records such as [Niigata](https://timetables.jreast.co.jp/en/timetable/list1137.html). JR Central names use the Japanese and English master records paired by route code. Other references include [Toei](https://www.kotsu.metro.tokyo.jp/eng/subway_stations/), [JR West](https://www.westjr.co.jp/global/en/timetable/), and Yui Rail’s [English](https://www.yui-rail.co.jp/en/), [Traditional Chinese](https://www.yui-rail.co.jp/tc/) and [Simplified Chinese](https://www.yui-rail.co.jp/sc/) station lists. Direct Tokyo Metro pages returned HTTP 403 during this review.

Catalyst screenshots confirmed Hama-Kawasaki, Shitte and Nambu Line, plus Naha Airport, Akamine and Yui Rail. Tests cover the operator name Fukuoka University, the reading Ōmura-Sharyō-Kichi and missing Chinese translations.

### Corridor names

The editor uses database names keyed by line ID and keeps operator qualifiers in the station picker. A valid manual choice takes precedence over the planner’s first proven corridor. Saved route and journey detail views call `RailPackStore.riddenLines` off the main actor. It reads the same fingerprinted trip as the map or compiles on a cache miss. `RiddenLineSequence.detected` maps the ordered references to recorded intervals, using located passes to split runs. Detection leaves saved constraints unchanged and withholds inferred names for pending routes.

Each drawn slot in `LabelLines` has its own label and placement history. All distinct railway names in that slot share a dot-separated label. Service and operator records are excluded. Nine views of Tokyo, Ōmiya and Osaka yielded 1,528 merged groups across zoom levels, including the five Shinkansen lines at Ōmiya. This count checks label construction before screen collision handling. Catalyst showed Tohoku Shinkansen · Akita Shinkansen · Yamagata Shinkansen near Shiraoka. The display catalog uses the individual Tohoku name there, reserving Hokkaido for its own track. The Ōmiya–Yokohama detail showed Tohoku Line at the origin and the next pass-throughs.

### Date scope and Shinkansen follow-up

The Metal trip mesh uses local reference indices to dash only legs outside a partial date selection. Catalyst screenshots of Sunrise Izumo showed the stroke change at Shizuoka for July 29, the reverse pattern for July 30 and a solid run when All dates was restored. The current picker offers one date or All dates.

For All-Lines in Japan, each of the three merge passes groups Shinkansen (route type 101) separately from conventional services. Shinkansen services on a common trunk retain their original merging behaviour. The personal trip layer keeps chronological overdraw. A focused layout check covered 13 locations at selection zooms 9.4, 12.4 and 15.4 with all 11 Shinkansen records represented. Across 2,231 shared-link observations including repeated coverage, no Shinkansen shared a slot or offset with conventional rail. All 910 observations with multiple visible Shinkansen on one link had a single Shinkansen slot. Catalyst screenshots at Ōmiya and Fukushima confirmed the shared trunk.

### Selection and background opacity

MetalRailRenderer draws the All-Lines labels, symbols and tracks together below the selected journey. TripLayer scales the existing overlay in the same render pass, first by 0.4 for the network and then by 0.25 after drawing other personal trips. The resulting coverage is 10% for All-Lines, 25% for other trips and full strength for the selection. Group opacity keeps repeated trips from accumulating brightness. The sRGB target uses a separate linear RGB multiplier. MapKit remains untouched.

### Personal trip markers

Map endpoints and calls use a white face with a single dark border. Endpoints are about 27% larger with a minimum radius of 3.05 pt and an extra 0.60 pt on selection. Smaller dark diamonds identify passes. A gold crescent on navy marks the overnight station. Calls draw before terminals to prevent nested outlines at shared platforms. Trip details retain their existing symbols. The screen-space shapes retain station coordinates and zoom fades. Selected markers draw last over coincident visits. Each terminal retains its own low-zoom visibility. A focused two-trip fixture retained four terminals and two pass markers on one shared track. Catalyst checks covered both directions between Hachioji and Hashimoto and the shared corridor south of Omiya. Catalyst spot checks included Numazu, Shizuoka, Hamamatsu and Yono.

### Journey timeline and optional passing stations

RideDetailView draws one continuous connector from marker centre to marker centre. Adjacent matching colours share a segment. Two different colours meet halfway when the station at the boundary is hidden. With passing stations visible, the outgoing edge at each station determines the colour.

The switch starts off. RailPackStore reads the compiled journey off the main thread and only solves on a cache miss. TripTimelineVisit walks each successful leg in travel order and retains the original indices for recorded visits. It leaves a leg unchanged if its endpoints or recorded passes cannot be reconciled. Generated rows display レ and never enter storage or exports.

### Overnight clock display

RailPresentation's JourneyTimeText uses EditorTime to display extended service hours as civil clock times. Journey detail and VoiceOver identify the next day explicitly. Compact cards and share previews use a numeric day offset. CivilClockInput carries the original day through partial edits. Saved stops, duration and delay calculations, date filtering and data exports retain service hours. In the isolated Sunrise fixture, 浜松 24:53 displayed as 00:53 the next day and 出雲市 34:00 as 10:00 the next day. The elapsed time stayed at 10 h 44 min.

## Japan route selection and persistence

### Inputs and permissions

RouteSectionServiceEditing applies selected database IDs to the requested section range. Restoring automatic routing clears the override on that range. Saved interval codes without a machine origin are treated as authored, including legacy records. The pack solver validates the ordered walk and reports an invalid span rather than silently replacing a manual route. A saved line ID restricts the search to that line, with an integer lookup accepted only for a unique match. Free-text names and operator hints guide automatic route ranking. Use the database picker for a hard override.

JapanRoutePolicy supplies the network class and dated interval exceptions for compact route planning and pack compilation. Conventional services, including sleepers, cannot take high-speed shortcuts. Shinkansen can use the specified conventional intervals of the Akita and Yamagata routes when the service and date match. Both directions and partial rides are eligible. Unknown-class trips require a decisive hint or endpoint evidence. Broadening the search, including edge-banning retries, still enforces eligibility. TripConnectivity checks reviewed, dated line changes. Pack compilation also checks matching physical endpoints within an operator. A service continuation label alone cannot prove a junction.

RecordedRouteMapping partitions mandatory visits and section overrides in travel order. The compiler applies the local segment date and validates the combined walk. Machine suggestions are checked against current eligibility. An invalid suggestion can be recalculated while the adjacent authored sections remain intact.

### Shared compiled result

RailPackStore.Entry owns a serialized solver and retains up to 32 recent outcomes during concurrent loads. The append-only UserTripTileStore record stores CompiledTrip.routeLegs alongside geometry. It carries station indices, travel origin, interval codes, status, physically shared memberships and the first differing intervals of close alternatives. Detail views, the map and statistics can reuse the same record. The JP fingerprint uses pack-v11, a digest of the pack and physical registry, and the recorded train fingerprint. Changes to the embedded service rules require a JP version increment. Old records are replaced on demand. Other regions keep pack-v5.

RiddenLineSequence locates changes by walking the codes from each origin. JourneyLineText joins successive runs with → and coincident names with ·. Exact station pairs and identical surveyed section slots and offsets establish shared labels. An operator change can retain its colour without repeating the passenger name. A later return to an earlier line still displays that line again.

When equally supported candidates are within 5% in distance, the map retains the best validated geometry. TripTimelineVisit expands the common station sequence only if all tied walks agree on the ordered stations and passenger lines. Otherwise the detail view retains the recorded rows for that leg and shows the first differing intervals when available. Invalid or unreconciled spans also retain recorded rows.

### Japan pack infill

The current source export lacks the two intervals around 手柄山平和公園 (M000001). During packaging, japan-infill.py validates the reviewed 姫路–英賀保 chain, preserves all earlier ordinals and adds the two intervals to the bundled copy. The platform offset is projected from the station coordinates onto the known middle section. It is an estimate. The source export remains untouched. A complete future export bypasses the supplement. Before 2026-03-14 the through journey stays valid and the station is excluded from calls and inferred visits.

### Focused verification

The isolated Catalyst store produced 256 drawable JP trips with no gaps. Of 1,458 legs, 1,454 had one preferred route. Three tied legs agreed on station order and passenger lines. Haruka 38 had different routes out of Tennoji. The details showed Shin-Imamiya and Teradacho as the two alternatives. A warm relaunch reported 256 cache hits, zero new map solves and an unchanged tile store modification time.

Sunrise Izumo retained 14 recorded visits and expanded to 217 rows. Hamamatsu–Himeji used conventional rail via Maibara, Hikone and Kobe. Niimi–Yonago changed at Hoki-Daisen. Checks covered reversed visits, a saved pass, the infill opening across midnight, a damaged interval, manual overrides and stale machine choices. Separate checks exercised both high-speed and conventional routes on the same endpoints, the Komachi and Tsubasa branches, the wrong service and the pre-extension date.

## 6. SwiftUI design and performance review

This review uses [Stringers at 3d00b5b](https://github.com/komako-workshop/stringers/tree/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a) as a design reference. [Flighty](https://github.com/komako-workshop/stringers/blob/3d00b5b/design-md/flighty/DESIGN.md) gives a useful hierarchy for scanning many trips. [Apple](https://github.com/komako-workshop/stringers/blob/3d00b5b/design-md/apple/DESIGN.md) reserves glass for controls over content. The [SwiftUI and CJK notes](https://github.com/komako-workshop/stringers/blob/3d00b5b/skills/stringers/references/mobile-stacks.md) and [interaction guidance](https://github.com/komako-workshop/stringers/blob/3d00b5b/skills/stringers/references/craft-floor.md) inform type, contrast, adaptive sizing and touch targets. The app keeps its own system appearance, railway colours, language settings, shared map and navigation. No Stringers runtime or external fonts are required.

### Review by surface

| Surface | Observation | Decision and implementation |
|---|---|---|
| Map, dock and tabs | Glass on the floating controls helps identify actions. Repeating it on every journey obscured the hierarchy. The map already occupies the entire window. | Keep the map, native tabs, dock stages and map controls. Remove per-row glass and use the panel as the common background. The scrollable list still extends beneath the tab bar. |
| History and search results | Large equal-weight cards repeated both date and train type, including 普通 · 普通. A reader had to compare small clocks across several cards. | JourneySummaryRow uses a 36 pt operator mark, aligned station pairs, monospaced times and a centred duration. Group all-date history and search results by day. Use the existing service title and translation preference. Retain press feedback, overdue state, selection, context menu and swipe actions. Narrow rows can stack. |
| Upcoming | A person without upcoming journeys could only jump to history from the empty state. | Provide a direct New trip action alongside History. Keep the existing editor and the tab bar's import menu. |
| Search and suggestions | The horizontal suggestion scroller took extra vertical space from results. The clear button occupied the right amount of space but the focused field had little distinction. | Clear the inherited tab-bar margin on the horizontal scroller alone, maintain 44 pt controls and draw a focus outline without changing the field's dimensions. Preserve debouncing, correction suggestions and the last completed results. |
| Selected journey | Service and date competed at the same subdued weight. The type appeared twice. | Give the service the headline role and the date its own secondary line. The opened journey still resolves all warnings and actions. Keep the original detailed stop markers, continuous connector, platform badges, pass switch, レ and overnight treatment. |
| Create and edit | Quick fill scaled two labels down on one line and used low-contrast tinted text. | Use a high-contrast primary capsule and a neutral secondary button. ViewThatFits stacks the actions if their translations exceed the width. Preserve the draft, validation, shared map and cancel behaviour. |
| Statistics | An extended list buried rankings and network detail. Each section repeated the same title treatment. | Lead with the existing ticket, then the year bar and three reports. Use numeric type, quieter surfaces and one primary chart per report. |
| Settings, import and layers | The native Form and List group related controls, with advanced settings separated from frequent changes. Import previews load on demand. | Retain native disclosure, picker, confirmation and loading behaviour. Keep the shared smaller search chip layout in station selection. These secondary screens were reviewed in source. |
| Motion, type and accessibility | Animated numeric or decorative changes in the timetable would compete with the map. The project enforces xSmall through xLarge. | Keep RailMotion, Reduce Motion behaviour and the existing type clamp. Preserve spoken timing, heading navigation, numeric delay annotations and translated service names. No new animation clock or per-frame measurements. |

### Cost and ownership

- The compact row never consumed JourneyPresentation. Only the opened journey asks for its full action and route state. The existing list partition supplies membership. WorkspaceDerived retains at most four partition results for header, list and search inputs. An empty Upcoming set reuses History's input array.
- RouteLogoSquare resolves the artwork path once per body evaluation. The expanded stop timeline resolves each distinct outgoing line once per render. The temporary dictionary lives only for that render so theme or language changes cannot reuse stale colours or labels.
- PassportWorkspaceView owns scrolling. StatisticsDashboardContent builds only the selected report. The ranking component uses the preordered count tallies or sorts by distance with count and name as tie breakers. Eight rows appear initially. Expanded rows use a lazy stack. Station and route labels resolve in the row.
- The redesign preserves saved journeys, ticket styling, date selection, route selection and Metal geometry. Coverage attribution and operator counts are described below.

### Statistics reports

The [Flighty study](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/flighty/DESIGN.md) informed the hierarchy of figures, units and supporting labels. The [Oura study](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/oura/DESIGN.md) informed the single network ring and thin breakdown tracks. The reference supplies no runtime dependencies or artwork. The existing printed ticket remains the first content under the workspace header. A day selection can still issue its companion ticket.

| Report | Primary reading | Further detail |
|---|---|---|
| Overview | The busiest period is selected initially. Choose another bar to inspect its count. | Year, month and weekday grouping, per-journey averages, links to longest and shortest trips, distance and time equivalents |
| Rankings | Stations, routes and operators share one list with explicit ranks. | Count and distance sorting for routes and operators, expansion, regions and the most frequently ridden sections by mode |
| Network | The ring measures unique physical distance against the selected network. | Category totals, historic sections, service distance including repeat journeys and expandable line coverage |

The network denominator already assigned each physical section to its primary line in the pack. Previously, the numerator assigned it to the first trip referencing that section. On shared tracks the result depended on which service appeared first. Both now use the pack assignment. The numeric ratio remains uncapped. A mismatch above 100% triggers a warning in place of a full track. Recorded journey operators supply the ticket count, ranking and share facts. A track owner can differ from the company running a train. If grouping is unavailable, the ticket falls back to the physical line operators.

#### Redesign verification

Debug Mac Catalyst ran against the isolated 256-trip Japan sample with all layers enabled. All Time showed 8,322.0 unique km, 28% coverage and 43 operators. The 2025 filter showed 22 rides and 587.2 km. Selecting January showed 17 rides. Sorting 186 routes by distance put Mishima–Tokyo first at 1,003 km. Expanding switched the control to Show less. Opening the longest record led to the Numazu–Izumoshi journey and returning preserved the selected month. The Tohoku Shinkansen row changed from 675 / 667 km to 667 / 667 km. Both Catalyst and a clean unsigned generic iOS Debug build passed. Visual checks were on Catalyst only.

### Measured navigation and limits

The measurements below predate the three-report redesign and do not measure its frame rate.

The built-in performance sampler ran on Debug Mac Catalyst with an isolated 256-trip JP store, all layers enabled, a 1366 × 1234 pt window and map zoom 7.28. Both runs began in Upcoming after opening the Sunrise journey and warming History and Stats. Each run selected History, Stats and Upcoming twice, with eleven one-second samples. These are short app-level observations. They include work in the shared map, UIKit and the graphics driver. They cannot isolate time inside SwiftUI, establish a sustained frame rate or predict native iPhone performance.

| Sample | Complete history rows above tab bar | Mean FPS | Minimum FPS | Longest frame | Hitches | Mean CPU | Maximum sampled memory |
|---|---:|---:|---:|---:|---:|---:|---:|
| Before | 3 | 106.7 | 88 | 241.7 ms | 23 | 44.1% | 729.2 MB |
| Revised list and dashboard | 5 | 108.0 | 96 | 187.0 ms | 22 | 40.5% | 764.8 MB |

The longest observed frame decreased by 54.7 ms. Stalls remain visible. The peak memory sample increased by 35.6 MB. This comparison does not establish memory savings or identify a leak. An intermediate, shorter ten-sample run also reached 809.9 MB. An intermediate process snapshot after further map and statistics interactions showed 106.4 MB resident IOAccelerator graphics and 40.1 MB resident IOSurface allocations. A priority for further profiling is separating retained basemap resources from dashboard and route allocations under sustained navigation. No graphics cache limits were changed based on these snapshots.

Catalyst checks covered opening and cancelling a new trip, searching Izumo, selecting the Izumoshi completion, clearing the query, viewing Sunrise with inferred passes, selecting 2025 and All Time, opening an operator ranking and switching between counts and distance. The search suggestion strip shrank from 129 to 44 screenshot pixels while the results retained their bottom clearance. The operator list exposed 35 additional entries and changed its action from Show more (35) to Show less, then collapsed again. The year filter showed 22 journeys for 2025 and returned to 256 for All Time. The ticket read 8,322 km and 197 h 9 min in the all-time scope. The stop and ticket visuals were compared using the screenshots in the external audit-dec14 evidence folder. These checks cover the English dark-mode Catalyst view. Other language and type-size combinations were reviewed in code.

## 7. Add trip and section editing

The [Stringers reference](https://github.com/komako-workshop/stringers/tree/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md) informed the grouped rows and restrained section hierarchy (Things 3) and the aligned scheduled times and journey duration (Flighty). The previous entry chooser obscured the map. A single panel now holds the entry choices, station and service searches, inline confirmations and the editor. Capture and file import retain the operating system's controls. The trip detail timeline and statistics ticket keep their existing styling.

New trips require a confirmed date, endpoint stations, scheduled clocks and an explicit type. Limited express and high-speed services also require a name. A scanned date or a dated completion can satisfy a field. The internal routing default and placeholder clocks cannot. Existing untimed records remain editable. Local service patterns and dated occurrences offer different evidence. The editor ranks the services calling at both stations, checks published times where present, and keeps user-entered clocks when stop-only data is available. A name outside the catalog is still accepted.

Station searches now share the regional index. Line grouping previously applied row limits in catalog order, losing higher-quality matches. Ranking now precedes both limits. Service name queries reuse SearchFold. Pattern and corridor queries use TimetableSearch, including ordered station terms. The two fill actions distinguish passenger calls from inferred passes. An insertion can target one station or an interval. The picker checks traversal order, dated candidates and existing calls. A comparison places up to four colored options on the workspace map. Tapping a shared section keeps the choices available in the legend.

Catalyst checks used the isolated JP sample store. Tokyo → Shin-Yokohama included manual and ticket input, a next-day clock, station insertion and the Nozomi stop patterns. An obsolete candidate row caused an index trap when switching to editable stops. Guarding the lookup fixed the reproduced crash. The Osaka → Tennoji check showed both loop directions and a third route. A tap on the orange branch selected the Fukushima side. The package-wide test build still encounters historical tests referencing removed RouteSolver and RouteGraph APIs. Running the current RailCore and RailTestSupport objects with the station traversal, catalog, timetable discovery and editor structure suites independently passed 38 tests. Native iOS interaction was outside the Catalyst-only GUI scope.

The final Mac Catalyst and unsigned generic iOS Debug builds succeeded. In the isolated Catalyst editor, searching for `shinagawa` between Tokyo and Shin-Yokohama ranked the Tokaido Shinkansen first and disabled unrelated lines at the same station by default. Selecting Shinagawa produced two valid sections, each with its own insertion control. The draft was ready to save and was discarded after verification.

### Bounded map choices

For an interactive section the planner keeps up to three distinct corridors. The physical search, named-line pass and transfer diagnostic share 12,000 expansions and stop beyond 1,200 km. After the first result the detour allowance is half the shortest distance, clamped between 20 and 65 km. This leaves room for short loops and avoids long diversions. These are editor defaults, not limits on the total length of a saved trip. The insertion screen reuses the current dated section and offers station search even when the search limit stops routing. The optional endpoint check reuses the prior plan when a via is added.

Both incremental builds succeeded. Four focused tests passed for choice and expansion limits, endpoint hints, a 1,202 km route split into two valid sections, and detour pruning with a shorter loop retained. In the isolated Catalyst store, Osaka → Tennoji showed three map candidates from the insertion panel. A tap on the orange line hit the second route and returned to a saveable draft. Tokyo → Kagoshima-Chuo reached the limit and kept single-station search available. Both drafts were discarded. No device latency measurements were taken.

### Guided entry and route checks

The new-trip form separates basic data, route and station editing, and final review. The panel keeps a single draft, including edits made before going back. Existing records retain the continuous editor. The route step exposes the map, individual sections, station edits and both fill actions. A preview gap holds a snapshot until the insertion is accepted. The review step shows the selected stations and civil clocks before optional vehicle and ticket details.

The shared station search already parsed line filters, but expanding a matching station back into memberships could reintroduce other lines. The catalog now preserves the parsed line and indexes multiword line names for combined queries. The picker walks directed occurrences from the opposite endpoint, using dated physical junctions. Show all lines removes the browsing scope. It does not create a connection. High-speed route suggestions require high-speed track. Timetables keep the selected range, resolve repeated occurrences using via order and clocks, and discard route sections that cannot be aligned to the retained span.

In the isolated Catalyst sample store, the combined query 東海道新幹線 品川 returned the Shinkansen row. Osaka to Tennoji offered two loop directions. A map tap on the orange stroke selected the Fukushima side. For Hakata to Oita, the shortest route went via Kurume. Matching the Sonic call order selected the surveyed route via Kokura and both occurrences of Nishi-Kokura. Choosing the service terminating in Saiki produced eight regular calls ending at Oita and the separate pass action produced 68 visits. This checks route order and the editor's slice against the bundled data. It does not establish an exact published departure or complete service coverage.

Final incremental Mac Catalyst and unsigned generic iOS Debug builds succeeded. The focused Swift Testing executable passed 46 tests across five suites, including the directed picker, confirmed junction reversal, ordered ride slicing and combined station and line lookup. The standard package test target still has the historical API issue above. In Catalyst, Shinagawa to Ueno returned no high-speed candidate and identified Tokyo as the transfer. Tokyo to Shin-Yokohama offered separate insertion controls on both sides of Shinagawa. The three steps reached review and the test draft was discarded. The interaction checks did not include an end-to-end drag or iOS device interaction.

### User-requested route search and junction choices

The basic entry step hides intermediate routing and draft geometry. Step two can collect stops before requesting paths. Each gap uses at most three alternatives and 12,000 search expansions, with a distance ceiling of twice the straight-line distance plus 25 km, capped at 1,200 km. A common fork offers one decision per distinct exit. Agreed incoming and outgoing line IDs survive a split. On failure a directed occurrence check distinguishes connected stations from a missing junction, respecting the selected rows, date and train type. A connection does not certify a scheduled through service.

Incremental Catalyst and unsigned generic iOS Debug builds passed. The focused Swift Testing executable passed 50 tests across five suites. Isolated Catalyst checks covered Osaka → Tennoji via Fukushima on the loop line, adding Shinagawa before searching, and Tokyo → Kagoshima-Chuo reaching the connected search limit then resolving in two sections via Hiroshima. Submitting 山陽新幹線 広島 returned the station on the named line. Shinagawa → Ueno still reported a disconnected high-speed route. Drafts were discarded. Successive forks were checked with fixtures. iOS was build-only. Evidence is under audit-dec14 on the external railway evidence volume.

### Trip list hierarchy, motion and group controls

Design reference reviewed in the local komako-workshop/stringers checkout at 3d00b5b, especially the SwiftUI stack, craft, list hierarchy and motion guidance.

- The old grouped history suppressed the date in every row, relying on a pinned system header that drew an opaque strip across translucent material. A scrolling divider now gives the weekday and full date between two fine rules. Each row has its own fixed trailing date. The origin and destination stay the strongest line, with the train type, running number and service name above. No departure time is inferred to be a running number.
- Group navigation has its own round control next to the scope filter. Folder rows expose count and visibility at rest. Less frequent commands expand below the relevant folder or trip. Removing a trip is a membership edit. Deleting a group has a separate confirmation and never deletes its trains. The ride card lists all memberships. Statistics still use the existing ticket and count each ridden train once within a selected group.
- The panel uses the existing press and spring tokens, short opposing offsets on entry and return, an anchored fade for contextual actions, and in-place count and symbol changes. Reduce Motion substitutes opacity for travel. SwiftUI owns interpolation. Search uses the existing debounced journey index, and the map memo includes the visibility selection. No frame-rate claim was measured.
- The first membership remains in the original journey_group field. Extra memberships travel in additional_journey_groups only when needed. Empty folders and map choices are local preferences. A shared trip is visible when any of its groups is enabled. Solo excludes ungrouped trips. Individual hiding takes precedence and does not affect the statistics ledger.

The isolated Catalyst library kept memberships and map switches across relaunch. Hiding a two-trip group changed the drawable count from 256 to 254. Adding a member to a visible second group yielded 255. Its statistics ticket showed one ride. Solo and individual hide/show gave 1 → 0 → 1. Moving a trip changed group sizes from 1 and 2 to 2 and 1. Removing the last member left an empty folder. Deleting both folders preserved all 256 records. The focused Swift Testing run passed 26 tests in JourneyGroupTests, JourneyTitleTests and StatisticsMembershipTests. Evidence is in audit-dec14 on the external railway evidence volume.

Final incremental Mac Catalyst and unsigned generic iOS Debug builds passed. Relaunch showed no remaining test groups and a 256-trip library. A one-result Haruka search showed “1 journey”, the type, 1038M, the service name and the right-aligned date. Interaction checks were Catalyst-only.

### Group editing and map preview

Naming a group temporarily clears trip overlays. Add trips draws the current members and the open card's train once, using the live store for membership. The row opens the card. A separate circle or the named card action changes membership. Date, group and individual visibility choices remain stored and resume on exit. Pending routes still require confirmation.

Incremental Catalyst and unsigned generic iOS Debug builds succeeded. All 28 focused tests passed across the group, trip title and statistics suites. In the isolated Catalyst store, naming and cancelling took 256 drawn trips to zero and back. Opening and closing an unadded card produced 0 → 1 → 0. Adding from the list focused the new route. Adding the next trip from its card kept both after closing. Removing one left one. A hidden group returned to its previous map state after editing (255 → 1 → 255). Removed the temporary group and verified 256 records and 256 drawable trips. Evidence is under group-preview-dec14 on the external railway evidence volume. iOS was build-only.

### All Railway Lines during trip and group entry

All Railway Lines starts off during new-trip entry, group creation, adding trips, route comparison and trip-note picking. The toolbar and Mac menu remain available. Nested previews keep the temporary setting. Leaving the session restores the original setting.

Incremental Mac Catalyst and unsigned generic iOS Debug builds passed. In the isolated Catalyst store, starting with the network on, group creation switched it off. Toggling on and off then cancelling restored on. Starting from off, manually enabling the network persisted through naming and a trip card preview. Done restored off. A manual change also survived the Tokyo to Shin-Yokohama route search and cancellation restored off. Removed the test group and confirmed 256 drawable trips. The updated UI test passed Swift parsing only. iOS was build-only. Evidence is under entry-network-dec14 on the external railway evidence volume.

### Motion, glass and control families

Reviewed the [Stringers motion guide](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/skills/stringers/references/motion.md) and the [SwiftUI catalog](https://stringers.io/en/motion/). The review covered all 100 examples across 13 categories. The implementation draws on multi-detent sheets, contextual popovers, shared-element selection, compact controls, calendar navigation, numeric updates and chart transitions. It adds no rendering loops, demo dependencies or custom glass shaders.

- The map, trip cards, group management, editor and reports share motion values in RailMotion. Dragging remains direct. Only release animates. Changes to search results and individual numbers use local transitions. The system retains control of native navigation, context menus, tab bars and sheet detents.
- GlassStyle provides the regular system glass surface on iOS 26 and later. Older releases use regular material. Native presentations own their background and custom floating surfaces draw it once. Interior controls use semantic fills. Reduce Transparency gets an opaque surface. Reduce Motion skips custom scaling, moving indicators and chart growth.
- Compact circles and capsules use a 36 pt visual with a 44 pt minimum touch target. Full-width actions start at 44 pt and map controls use 48 pt. Fields, cards and custom panels use continuous corners of 14, 20 and 28 pt respectively. Text may grow. Ticket art, printed exports and stop/pass markers retain their own shapes.

Both final Debug builds passed (Mac Catalyst and unsigned generic iOS). On Mac, the isolated 256-trip library exercised History, group creation and cancellation, Add Trip, route search, review, the calendar and Find Train, and the overview, year and ranking controls. Rechecked the revised group creation and quick-fill controls in the final build. Cancelling restored 256 drawable records and the network setting. The new iOS control-size regression test passed source parsing only. Older iOS material, accessibility overrides and frame timing were not measured on device. Build logs and the catalog review are in motion-glass-dec14 on the external evidence drive.

### Continuous glass from title to content

Shared inline navigation hides the extra bar background while retaining the native toolbar items. Fixed actions and editor progress now reserve their own space within the same panel as the clipped scroll viewport. Catalyst form sheets use a single stock glass presentation background. iOS retains system presentation glass and the older regular-material fallback. Search lives in the pushed Mac page so popping it releases the search field. iOS keeps its navigation drawer.

Both final incremental Debug builds passed (Mac Catalyst and unsigned generic iOS). In the isolated Catalyst library, verified the new trip header, station lookup for Shinagawa, returning with a focused Tokyo query and cancelling. Opening Layers initially crashed when the presentation lacked DisplaySettings. The workspace now supplies the map's instance. Verified opening, toggling Intermediate Stops off and back on, closing and reopening Layers. Final state had 256 drawable trips and the original network preference. Screenshots and build logs are in unified-glass-dec14 on the external evidence volume. iOS appearance was not device tested.

### Stats year transitions and journey group filters

The ticket retains a view-local copy of its printed fields during a year change. The store still invalidates report and export data immediately. The dashboard and group actions use the same group selection, restarting at All Time. A selected group offers only years with visible ridden members in scope. The ungrouped view retains its current-year shortcut.

The group member list and Add Trips share a filter editor. The date and departure-time fields support typed bounds and menus of recorded values. One date selects a service day. Overnight windows compare the local clock without changing saved times. Company, train type and endpoint-only station search intersect. Filtering never changes membership. The local Stringers Apple design reference informed the quiet form fields and separate action controls.

In the isolated Mac library, captured All Time → 2025 → 2026 without a missing ticket. The one-trip group showed 9.3 km and only All Time and 2025. All trips restored 256 journeys. December 31, 2025 returned 22 trips and the 08:00–09:00 window reduced those to the 08:05 and 08:48 departures. Endpoint search for Abiko matched both directions. The wider SwiftPM test build encountered existing retired routing references in RailCoreTests. Building RailPresentationTests directly and running the two focused suites passed all nine tests. Evidence is in stats-groups-dec14 on the external evidence volume.

Final incremental Debug builds passed for Mac Catalyst and unsigned generic iOS. Mac entry checks confirmed compact inputs format on submission, and applying the two-result filter retained the member and nonmember states. The temporary test group was deleted and all 256 trips were drawable with the network restored. iOS was build-tested only.

### Animated statistics publications

Statistics digit transitions use the native SwiftUI numeric text effect and the Stringers 3D Drum Balance Pop-In spring (response 0.60, damping 0.80). Reduce Motion uses a short fade. The dashboard keeps one display snapshot during a refresh, with old report actions unavailable until fresh numbers arrive. The export and map still read current store data. No frame timers or intermediate values are written to the statistics store.

Both unsigned generic iOS and Mac Catalyst Debug builds passed. Mac captures in stats-numbers-dec14 show 22 → 234 → 22 rides with the ticket continuously present. The final pass synchronized units with counter width. Verified year changes in Overview, Network and Rankings and restored All Time with 256 trips. iOS and Reduce Motion were not interactively exercised.

### Synchronized station and line zoom transitions

RailMetal retains the last drawn scene for a level change and resolves its outgoing rail overlay once. A 220 ms smoothstep mixes premultiplied color and alpha, with the outgoing corners projected through the live camera. Fast scale changes retire it sooner. Reversing direction captures the visible mixture. MapKit, hit testing and the trip store remain independent. The host requests the final clean frame and skips the extra transition under Reduce Motion or serious thermal pressure. Layer, pack and trip revision changes and memory pressure discard stale transition state.

Mac Catalyst and unsigned generic iOS Debug builds passed. The focused RailMetalTests target passed three tests, including GPU readback of both line and dot coverage, retargeting, camera projection and style/tile changes. The isolated Mac Ginza zoom ramps exercised the network alone, the network plus 256 trips, and trips alone. All reported zero geometry waits. Rapid network sweeps from zoom 12.34 to 16.19 and back reported maximum frame gaps of 53.3 and 41.7 ms. The slower combined-layer sweep reported 40.3 and 33.3 ms. Network visibility was restored. iOS was build-tested only. Evidence is in zoom-transitions-dec14 on the external evidence volume.

### Osaka and trip station alignment

TripScene uses fixed station vertices on the travelled section, including distinct vertices at the same mileage. Short platform ends can use the adjacent solved piece or a verified railpack path. Unresolved positions retain their compiled fallback. The stored mileage, topology and separate trip visits are unchanged.

The bundled JP/TW/HK/MO scan covered 10,620 platform records with current geometry. 9,613 resolved on the section alone. The others need route context or retain their fallback. The isolated Japan sample had 256 trips, 512 aligned endpoints (287 moved), 1,714 stop records including endpoints and 286 passes. All 2,000 marker positions coincided with their own trip mesh vertices at both 2 and 256 map points per point. Five focused Swift tests and both Debug builds (Mac Catalyst and unsigned iOS) passed. Mac screenshots in station-alignment-dec14 show one surface terminal at Osaka, with the underground call retained separately.

### Imamiya north junction

A 16.23 m intermediate section in the Imamiya approaches has no z15 chain. Drawing its detached coordinates created a rectangular excursion. TripScene now follows a shared junction of the two identified rail links only for a short, detached, same-line piece without station visits. The route records and mileage stay unchanged. Both directions on the Osaka Loop and Kansai approaches passed the new test. A focused check of the 256 Japanese trips found both Imamiya traversals and one Hakodate traversal. All 4,000 marker checks at two scales matched vertices of their trip strokes. Six focused tests and Mac Catalyst and unsigned iOS Debug builds passed. Mac evidence in imamiya-dec14 includes the same camera before, after and with selection.

### Map station dots at small scales

The Metal pixel test sampled the radial profile of both white dot sizes at 1×, 2× and 3× at style zooms 4, 7.5 and 17. All seven focused tests and both Mac Catalyst and unsigned iOS Debug builds passed. Catalyst screenshots in station-dot-dec14 cover the regional overview, Osaka and a close-up of the surface and underground platforms.

### Shared panel and motion review · 14 December, second pass

The current [Stringers motion catalog](https://stringers.io/motion/index.tsv) matched the 100 SwiftUI examples in the local reference set. RailMotion uses the multi-detent sheet spring for settling, the shared-card spring for card entry, and short control and disclosure springs for selection and editing. System sheets, tab switching, keyboard and context menu animations stay native. RailPalette uses adaptive system blue for controls, selections and chart highlights. The station timeline, operator colors, map rendering clock, ticket artwork and ticket counter timing are unchanged.

GlassStyle owns the regular glass and regular material branches. The viewport suppresses the redundant top scroll edge under fixed headings. The search field stays anchored during initial loading. Header, editor, group, station and trip rows use 16 pt outer insets. In the Mac capture the search capsule, filter and list start at the same x coordinate, with search at the same y coordinate before and after catalog load.

Mac Catalyst Debug and unsigned generic iOS Debug builds passed. Used the isolated Catalyst library for interactive review of history, groups, settings, statistics, adding a trip and station search. Checked light and dark appearances, restored the system theme, and confirmed 256 drawable trips with network visibility restored after cancellation. The external evidence folder is ui-glass-dec14. Older iOS material, device accessibility settings and animation frame timing were not exercised. Existing build warnings about regional package timestamps remain.

### System blue and history scrolling · 15 December

Controls use UIColor.systemBlue. Printed ticket colors and route colors are unchanged. The service catalog now indexes normalized names by region and initial character while retaining longest-match priority. Rows defer fallback glyph classification until artwork is missing. Both layout variants and the spoken summary reuse station names and duration. List rows skip the translated card title when translation is off.

In the isolated 256-trip store, all service IDs matched the prior implementation (91 named services). Three warm optimized runs of the matching function over the full store took a median 208.3 ms before and 15.4 ms after. This measurement excludes row layout and drawing. Two completed unprofiled Catalyst scroll runs after the change recorded one and zero long display-link intervals over ten wheel inputs each. The active stack profiler coincided with a gap above one second in both builds. An additional run switched tabs and was excluded. The unprofiled baseline also included runs without long intervals. These results establish a reduction in lookup cost only. iPhone scrolling was not measured.

Both Debug builds and 62 focused service, title and identity tests passed. The tests used the isolated SwiftPM target with workspace source links. Per request, the screenshots, previews and embedded screenshot file from the December 14 sessions were removed. Earlier screenshot references describe observations made before cleanup.

### Repeated main-thread lookups · 15 December

| Owner | Reuse and invalidation |
| --- | --- |
| TrainServiceBranding | Index bundled services by ID and region. Share positive and negative caption classifications across surfaces, keyed by region, train type and both number fields. The bounded cache never stores a date-specific logo or route decision. |
| RailNetworkStore and OperatorBadge | Reuse journey marks only for equal records and the same registry generation. Discard them when the badge package changes or on memory pressure. Load, decode and measure bundled art off the main actor. Rows share the in-flight work and result by path, including missing files. |
| EditorCatalog | Build operator, line and station indexes with the catalog. Exact station matches include compatibility-folded aliases and preserve company station identity and regional order. Station labels, import, hints and the picker read the same catalog. |
| TrainServicePatterns | Share folded fields, service membership and regional choices. Verify the entire pattern before reusing fields for an injected ID. Both timetable searches compute sort keys before sorting. Each search samples the Japanese calendar day afresh. |
| ItineraryStore | Index the working and sorted arrays independently when each is published. Edits and rollback use the working index. Map selection, details and statistics read the displayed generation. |
| Editor and group picker | Rebuild station scope separately from text results. Selection changes skip line search. Scope, query and source changes cancel superseded UI work. Station ranking and filter chips use one ride count per catalog load. Group membership and filtered trip arrays survive unrelated view updates. |

The optimized caption lookup probe compared the previous first-character index with this revision using the isolated library. All 256 IDs matched, including 91 recognized services. Five warm passes took a median 17.36 ms before and 0.32 ms after per 256 records. This measures the service function alone. Cold startup, disk I/O, layout and frame rendering are excluded.

Mac Catalyst Debug and unsigned generic iOS Debug built successfully. The focused SwiftPM targets linked workspace sources and passed 122 core and 39 presentation tests. The historical RiddenLineSequenceTests and TrainServicePatternsTests still reference removed routing APIs and were excluded. The native build still reports the regional trippack/railpack timestamp warnings.

Two completed, unprofiled Catalyst runs used ten wheel inputs each. The first visible date moved from December 31 to January 1 and back. The app recorded zero hitches in each direction and a longest sampled frame of 8.3 ms. An initial driver attempt stopped on its first event without a frame sample and was excluded. Opened the first trip, confirmed its ID and timing, and checked the origin picker with 東海道新幹線 品川 in corridor and all-lines modes. Cancelled without saving. No screenshots were saved. Physical-device frame times and the visual appearance of each badge were not verified.

## Japan regional statistics · 2026-12-15

The isolated Catalyst library contained 256 Japanese trips. The old regional filter read an empty drawing collection and returned zero for Kanto and Honshu. JapanAreaIndex now classifies the ridden portions of current and historical compiled sections off the main actor. The dashboard, date and year controls, and map share its trip IDs. Changing visible trips or rebuilding routes invalidates the index. A cross-region ride counts once per matching area, with its whole mileage. Network coverage keeps the national denominator.

Exercised all 12 regional choices during the fix. On the final Catalyst build the map and Stats agreed on Hokkaido (19), Kanto (113), Honshu (187), Japan (256) and All regions (256). Switched through the rankings and network reports and rapidly changed years. No process exit or matching crash report was observed. The original termination remains unconfirmed. No screenshots were saved.

Mac Catalyst Debug and unsigned generic iOS Debug built. Thirteen focused membership and date tests and three Catalyst tests passed, including grid bounds, island membership and actual-time cache invalidation. The native test invocation compiled only the two relevant test files because unrelated legacy tests refer to removed display and solver APIs. Regional pack timestamp warnings remain.

## Shared route and statistics work · 2026-12-15

Trip ordering, fingerprinting and statistics membership run off the main actor. The map ignores superseded preparations and keeps the previous mesh until a batch commits. Automatic map and statistics batches check the latest index under the writer lock and skip identical payloads before encoding. A repair checks the compiled fingerprints. A forced rebuild solves the eligible inventory again even when only one area is visible. Readers take an immutable snapshot of committed records. Compaction uses actual frame sizes from the scan and append paths.

Regional membership, map fitting, hit testing and sharing slice the same compiled sections. A share preview waits for the geometry of its own selection. The statistics ticket artwork is unchanged. The debug route wait now checks map inventory and statistics readiness, including the valid empty-area case.

### Route data and sample checks

The original six samples produced 286 records with four gaps across two Taiwan journeys. The TRA operator constraint keeps ordinary TRA routes off THSR. The physical junction registry now records just the reviewed row pairs at 竹南, 蘇澳新 and 八堵. Each pair matches both the surveyed vertices in `app/data/rail-sections-tw.json` and two successive TDX/NLSC slices of the same train in `app/data/matched-routes.json`. Updating the junction catalog invalidates the affected pack cache.

The supplied KLRT pack used C1’s zero offset twice. Its polyline stopped at C37. The bundle step now uses the surveyed loop from `tw-2025.json`, preserves existing platform offsets and gives C37–C1 a separate 447 m section. The upstream packs stay untouched. Retire this correction when the upstream chain contains the short closing interval. The test checks both directions, geometry and length.

The iOS simulator and Catalyst each passed 116 focused native tests across 12 suites. The sample test now requires a nonempty route with zero gaps for every journey. Japan contributed 256, Taiwan 28, Hong Kong one and Macao one. Both platforms produced 9,841 route references. These checks cover the sampled routes and cannot certify every rendered pixel or every timetable.

### Interaction coverage

On iPhone 17e, ten UI tests exercised mandatory add-trip inputs, station search focus, regional selection from a cold start, year changes, date ranges, classification switching, group selection, the two sharing modes, repair completion and stop/restart. The 2,048-stop fixture exposed an unbounded summary above the first station. The detail page now prepares that text with the route off the main actor and limits the heading to two lines. The full sequence remains in the timeline. Both the card and information view passed the open, scroll and close checks with fewer than 128 rows materialized on opening.

The iPad Pro 11-inch (M5) workflow used the ticket parser to add a Tokyo–Shin-Osaka journey, changed its date, saved and deleted only the new record. Kanto returned 113 trips, 91 with 2025 hidden and 113 after restoring the filter. Catalyst produced the same counts. A fresh Catalyst import revealed three Tokyo Metro trips that were upgraded on first read. The bundled source now includes the seven missing station identities and their eleven adjacent section references from the station-code registry.

The Tokyo debug camera probe with the full rail layer visible recorded one hitch over a 12-step pan (58.6 ms largest gap) and two over a 15-step zoom (33.7 ms). Neither gesture blocked waiting for geometry. These simulator observations do not establish physical-device frame rates.

### Final Debug runs

| Target | Force all 286 | Repair unchanged | Records reused at relaunch | New solves at relaunch |
| --- | ---: | ---: | ---: | ---: |
| iPhone 17e simulator, iOS 27.2 | 6.85 s | 15.9 ms | 286 | 0 |
| iPad Pro 11-inch M5 simulator, iPadOS 27.2 | 6.54 s | 30.9 ms | 286 | 0 |
| Mac Catalyst | 3.55 s | 25.6 ms | 286 | 0 |

These are individual app-control timings. The simulator rebuilds ran with Kanto visible and still solved the full inventory. An interrupted iPhone rebuild retained all 286 records and its immediate restart finished. The final on-disk scan checked each frame checksum and confirmed 286 live routes with references and no gaps on all three targets. A fresh Catalyst import followed by a forced rebuild went from 858 frames to 572 after coalescing duplicate writes. Repair added no extra solves.

Both Mac Catalyst and unsigned generic iOS Debug builds succeeded. The four rail and trip pack pairs, junction registry and Japanese sample store were byte-identical across simulator, Catalyst and generic iOS bundles. All four upstream trip packs have newer timestamps than their rail packs. This comparison cannot independently establish common upstream generation. No physical-device or Release profiling was performed. The original Catalyst crash was not reproduced during these checks.
