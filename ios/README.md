# ios/ — the Swift fork

Native iPhone, iPad and Mac Catalyst app. Apple Maps for the basemap, the railway drawn over it, and
the pure logic ported from the web app one verified function at a time.

For a live action and outcome stream, see [Debug telemetry](docs/DEBUG-TELEMETRY.md).

See [requirements, fixes and verification](REQUIREMENTS_AND_FIXES.md) for the
current Trip, sharing, navigation and performance decisions.

Open `JTM.xcworkspace` for the main app and all three diagnostic apps, or
`RailMap.xcodeproj` for the main app alone. The local RailKit package resolves
from disk; the build phase copies railway resources from their canonical paths.
There are no remote package dependencies.

```text
ios/
  JTM.xcworkspace             main app and diagnostic project entry point
  RailMap.xcodeproj           main app and native UI regression target
  RailMap/
    App/                     lifecycle and composition
    Workspace/               resident map workspace and navigation
    Journeys/, JourneyEditor/ records, details and editing components
    Map/                     MapKit view, coordinator, rendering and annotations
    Statistics/              passport and statistics presentation
    Sharing/, Playback/      share composer, playback and video export
    Import/, Timetable/      data import and timetable selection
    Infrastructure/          network, persistence and subscription adapters
    Design/, Localization/, Settings/, Diagnostics/
  RailKit/Sources/
    RailCore/                domain algorithms, grouped by feature
    RailPresentation/        portable presentation rules, grouped by feature
    RailApplication/         snapshot use cases, grouped by feature
  RailKit/Tests/              module-level production regression tests (mirror Sources)
  RailMapTests/               native unit tests, by app feature folder
  RailMapUITests/             native UI production regression tests, by app feature folder
  auxiliary/
    RailDiagnostics/         unified Mac Catalyst diagnostics app (xcodegen project.yml)
      Modules/
        RouteWorkbench/          route solver module
        ThroughWorkbench/        historical through-service module (+ WorkbenchCore)
        RailAlignmentInspector/  display geometry module (+ InspectionKit)
  Resources/                 native packaging resources
  copy-rail-packages.sh       resource packaging build phase
  VERIFICATION.md            focused verification policy
```

See [source organization](docs/source-structure.md) for file responsibilities,
naming, access boundaries and the review inventory.

## Build Mac Debug in Xcode

Open `ios/JTM.xcworkspace`, select the shared **RailMap Debug** scheme and
**My Mac (Mac Catalyst)**, then press **⌘B** to build or **⌘R** to run.
Use the full repository checkout so the app can read the sibling `app/`
resources. The Debug product is `Debug-maccatalyst/RailMap.app` (0.2 build 9).
Mac Debug uses local ad hoc signing. Device and distribution signing stay separate.
A normal Run can open your usual library. Use an isolated profile for QA.

From the repository root with Xcode 27.3 and its Metal toolchain installed, run

```sh
xcodebuild -workspace ios/JTM.xcworkspace -scheme 'RailMap Debug' \
  -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' build
```

The four regional rail and trip pairs plus the map style ship in
`ios/Resources/RailPacks/`. No separate transit demo checkout is needed.
Refresh each region's two files together. For development, override
`DEMO_PACKS_DIR` or `DEMO_STYLE_PACK` explicitly. The build patches only
the bundle copies. The native Japanese name table is pinned in
`ios/Resources/jp-station-names.json` alongside the region packs. Refresh it
from the verified native station dataset when station identities change.
Normal builds need no external station-name archives.

To regenerate the native map labels from the pinned station table, run
`python3 tools/build-jp-display-names.py --source-data /path/to/data` from
`ios/` with the matching verified operator archives. The data directory must
contain `station-english-verified-jp-east.json` and both `central-ja.json`
and `central-en.json` under `station-english-sources/jp/`. Use
`--output /path/to/preview.json` to inspect a candidate before replacing
the bundled `jp-display-names.json`. This leaves the web tables unchanged.

See the [Mac regression checklist](docs/JTM-Mac-0.2-9-Test-Plan.md).

## Mac keyboard shortcuts

The Mac Catalyst apps expose these actions in their menu bars. Shortcuts call the
same actions as the visible controls; their availability follows the same loaded,
busy and current-selection state.

| App | Shortcuts |
|---|---|
| RailMap | `⌘F` search, `⇧⌘L` railway network, `⌥⌘←` / `⌥⌘→` previous/next date, `⌘+` / `⌘-` zoom, `⌥⌘S` panel, `⌘N` new journey |
| RouteWorkbench | `⌘F` search, `⌥⌘←` / `⌥⌘→` previous/next journey, `⌘O` import, `⌥⌘E` export resolved journeys, `⇧⌥⌘E` export report |
| ThroughWorkbench | `⌘F` search, `⌥⌘←` / `⌥⌘→` previous/next pattern, `⌘O` import working document, `⌥⌘E` export working document, `⇧⌥⌘E` export expanded catalog; existing `⌘N` adds a pattern and `⌘1` returns to the overview |
| RailAlignmentInspector | `⌘1`…`⌘6` view modes, `⌥⌘←` / `⌥⌘→` previous/next viewpoint, `⇧⌥⌘←` / `⇧⌥⌘→` previous/next station, `⇧⌘N` next pending interval, `⇧⌘C` capture current interval, `⌥⇧⌘C` capture current line, `⌥⌘E` extract, `⇧⌥⌘E` export extraction, `⇧⌘S` export viewpoint record, `⌘F` search; Return selects an exact single result in the Lines tab |

When using Xcode beta in the app, point command-line builds at that same Xcode
without changing the machine-wide selection:

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  xcodebuild -project ios/RailMap.xcodeproj -scheme RailMap \
  -destination 'platform=macOS,variant=Mac Catalyst' build
```

## The rule this whole directory exists to enforce

`RailCore` imports Foundation, with SQLite3 restricted to the read-only
`TrainTimetableDatabase`. It has no MapKit, SwiftUI or app-owned persistence.
`RailPresentation` and `RailApplication` depend on Core independently; neither
imports the other. `RideLedger` lives in RailCore beside `Statistics.isRideSegment`.
`RegionClock` and `JourneyClock` stay in RailPresentation. The domain functions can be run against
the same inputs as the JavaScript, and `port-fixtures/` at the repository root
holds those inputs and the answers the JavaScript gives.

    cd app && node scripts/build/build-port-fixtures.mjs   # regenerate
    cd ios/RailKit && swift test                           # check this port against them

The fixtures preserve the JavaScript contract, including explicitly isolated
legacy browser routing. Native production routing additionally requires physical
source edges and dated reviewed identity boundaries; passenger-transfer shortcuts
are not native railway paths. History tests keep original browser golds while
checking native outcomes separately. A fixture change still requires review.

## What porting this way has already caught

Two disagreements, both invisible to review and both found on the first run:

**Coordinate keys.** JavaScript prints an integral number without a fractional
part, so `quant5(139)` becomes `"139"`; Swift's `String(139.0)` is `"139.0"`.
Those keys are a *persisted* format — route caches, stats edge keys and overlap
buckets are all keyed on them — so a port that spells one coordinate
differently computes a different identity for the same point, splits every
graph node in two, and cannot read a cache the web app wrote. `JSNumber`
implements ECMAScript's `Number::toString` and `Math.round` for this reason,
and the fixtures lead with integral, negative-zero and `0.00001` cases so a
naive port fails immediately rather than in production.

**Haversine distance.** 24 of 803 cases differed by 1–2 ULP. The obvious
suspect was a transcription slip — the JavaScript writes `sin(x) ** 2`, the
first Swift draft wrote `pow(sin(x), 2)` — but rewriting it as a plain
multiplication changed nothing, so the residue is `sin`/`cos`/`asin`
themselves: V8 and Darwin ship different implementations and neither promises
the other's last bit. The test therefore carries a 2 ULP ceiling *measured*,
not a tolerance chosen to make it pass. At these magnitudes that is about
6 × 10⁻¹⁴ m on a 300 m interval, far below the app's tightest threshold (the
2.5 m overlap snap), and a ULP ceiling — unlike a relative epsilon — still
fails if someone mistypes the Earth radius.

Everything else matches bit for bit: quantisation, coordinate keys, segment
keys, Douglas–Peucker vertex selection, and the decoded interval geometry.

## Why Apple Maps and not MapLibre

The plan originally assumed MapLibre Native, since the web app is built on
MapLibre GL JS and the style JSON would have carried over. Apple Maps is the
better fit, and not only because it is native: this project's drawing rules
were derived from Apple Maps in the first place. The stroke weight and station
bead diameter in `railmap-style.js` are measured against macOS 「地圖」→
大眾運輸 at 東京駅. Putting the railway back over the reference it was designed
against is the shorter distance.

The standard basemap always uses MapKit's default emphasis, including while a
journey is selected. Highlighting changes railway styling without changing the
basemap configuration or triggering a muted-cartography transition. Only the
railway is tiered by zoom (see `NetworkLOD`). Points
of interest are excluded so Apple's station pins do not compete with our own
station marks. Picking a journey frames its complete route even from an overview;
its highlight fades in and out, and another pick retargets the running fade.

Every railway mounts at `MKOverlayLevel.aboveLabels` for the same reason. The
base map's own labelling — road names, expressway shields — is drawn between
`.aboveRoads` and `.aboveLabels`, so a railway at the lower level is a railway
a motorway badge can be printed on top of. The web app stacks its rail layers
above the whole OpenFreeMap style, labels included; this is that order. The
one overlay below them is `BaseMapDimming`: a world-sized 15 % wash at
`.aboveRoads` (black in dark mode, white in light mode) that quiets Apple's
roads, land and its own rail lines while leaving its labels and our railway
untouched. It is fixed to the map, not the screen, so camera movement cannot
shift it.

The cost is that the S tier does not port as data. MapLibre style JSON would
have been read by both renderers; MapKit has no style spec, so the design
tokens have to become renderer parameters instead. That is a real loss and it
is worth being explicit about it.

## The interface

### SwiftUI design references

Use [Stringers](https://github.com/komako-workshop/stringers/tree/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a) as a visual reference for new and revised SwiftUI screens. The local checkout is at `../../../stringers` relative to this directory. The links below pin the reviewed edition. The app builds independently of that checkout.

| Surface | Reference | How to apply it in RailMap |
|---|---|---|
| Map and navigation | [Apple](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/apple/DESIGN.md) | Use `railGlass` for floating controls over the map. Keep journey rows and station labels legible on a single panel surface. |
| Journeys and stop lists | [Flighty](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/flighty/DESIGN.md) | Give the next or selected journey the most space. In `JourneyListRow`, align times with monospaced digits and let long station names wrap before shrinking type. In `RideDetailView`, put day changes and status beside the relevant stop. |
| Route detail | [Uber](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/uber/DESIGN.md) | Keep the route visible above the docked panel. Group origin, destination and duration together and give Locate route one clear action. |
| Statistics | [Strava](https://github.com/komako-workshop/stringers/blob/3d00b5b1a5b7fa57a1fcadd166fe948af12f7a1a/design-md/strava/DESIGN.md) | In `StatisticsDashboardContent`, pair a prominent distance with its unit and date range. Use quieter labels for supporting counts. Keep railway colours meaningful across the map and charts. |

Use [RailType](RailMap/Design/RailType.swift), [RailSpacing](RailMap/Design/RailSpacing.swift) and [ControlSizing](RailMap/Design/ControlSizing.swift) for the actual dimensions. Check long Japanese and English names, light and dark appearance, and both ends of the supported Dynamic Type range. Use [RailMotion](RailMap/Design/RailMotion.swift) for transitions and respect Reduce Motion.

### Workspace and map responsibilities

`AppShell` owns the shared stores and the single `PlaybackController`.
`RailWorkspaceView` connects those owners to the resident list/detail layers and
the shared map, and retains selection, search and presentation coordination.
`WorkspaceTabs` hosts the four system destinations through the existing non-generic
`WorkspacePage` boundary. `WorkspacePanelPage` owns header/content layout, and
`WorkspacePanelActions` renders resolved actions and supplied scope menus without
owning stores. `WorkspacePresentations` hosts the dialog and sheet bindings and
waits for confirmation teardown before invoking the workspace's delete callback.
`WorkspaceSheetContent` renders sheet payloads; its detail sheet resolves a record
by ID from `ItineraryStore`, including after a nested editor changes that ID.
`JourneyEditing` pairs ordinary in-memory mutations with the existing queued
snapshot save. Import still uses `ImportFlow` and its awaited persistence path;
changing reviewed text invalidates its report before another commit is allowed.
The import flow also owns its region: cancelling and reopening retains the manual
choice together with the report; loading a new document resets region inference.

`WorkspaceJourneyRules` in RailPresentation owns filtering, date choices and
default-region rules. Callers evaluate these inside the existing `WorkspaceDerived`
cache closures, preserving the cache keys and input generations. Date buckets and
journey spans keep their existing, distinct meanings.

`RailMapController` owns camera commands. `Surface.Coordinator` connects the MapKit
lifecycle to `MapNetworkBuildState`, which adapts build coverage and LOD inputs to
`MapRebuildPolicy`. `MapNetworkGeometryCache` owns reusable network/ride geometry;
`MapOverlayInstaller` prepares, reuses and installs overlays in their drawing order.
`MapLineGeometry.prepare` projects, offsets, rounds and chunks line geometry on a
cancellable worker. Camera motion and resizing cancel its request; publication
checks both request identity and scale key before installing the result. Mounted
overlays remain available during preparation. Pinches retain renderer styles and
annotation layouts until settling; playback defers installation.
Network overlay preparation and overlay installation remain separate steps;
style-only updates retain their independent path. Playback, ride markers and layer
styles remain in `MapPlaybackLayer`, `MapRideMarkers` and `MapLayers`.

`RailApplication` owns import preflight/staging, typed draft validation,
route-repair search, route-proof admission, and cached mileage matching.
A 2026-10-15 deletion test kept the product: each of the six files owns a
snapshot policy or a transaction boundary, and moving those rules into SwiftUI
would hide them from the package tests. App stores retain cancellation acceptance, generation
checks and publication. `RideLibrary` owns save coalescing and visible status;
`RidePersistenceQueue` orders operations and `RideStorage` performs disk access.
Debug UI tests can set `RAILMAP_UI_TEST_STORAGE_ID` to a UUID. AppShell injects
an isolated RideStorage directory for that case, preserved across its relaunches.
This prevents sample merges in one test from changing another test's statistics;
normal launches and release builds keep the historical store location.

Map interaction indexes, label scheduling/election caches and debug diagnostics
belong to `MapInteractionCoordinator`, `MapStationLabelCoordinator` and
`MapRenderDiagnostics`. The map, player and authoritative stores retain their
existing AppShell lifetimes.

Every active Swift source has an explicit responsibility in `source-ownership.json`.
Review ownership and imports for changed sources in chat. Add the source owner
to `source-ownership.json` when necessary. The retired scripts are explained in
`VERIFICATION.md`; use focused existing tests only when the change needs execution.
See the historical refactor plan (`docs/reports/integration/full-codebase-refactor-plan.md`, 外部证据盘) and the historical responsibility matrix (`docs/reports/integration/refactor-feature-matrix.md`, 外部证据盘) for product
scope; their historical verification commands are superseded by this policy.

Resource assembly consumes verified inputs. If a timetable is stale, run
`python3 ios/tools/build-train-timetable-db.py` explicitly and review its outputs;
Xcode no longer rewrites source-tree artifacts during a build.

Use `VERIFICATION.md` to select evidence for the changed behavior. A UI change may
need one existing test on an affected device; reuse a suitable incremental build
and keep its log/result. Broad simulator matrices are no longer a default gate.

### Layout

Two layouts, chosen by the window's shape rather than the device. A phone in
landscape has almost no height for a bottom sheet but plenty of width for a
side panel, and it reports a *compact* horizontal size class on every model but
the largest — so size class alone would put a sheet there and leave the map a
letterbox.

    tall windows   a sheet over the map, dragged between three stops
    wide windows   the same menu docked as a floating card on the leading edge

Both are the same four destinations in the same `TabView`. The wide
composition docks that menu as a card — 300 to 440 pt, `RailSheetBackground`
behind it, rounded corners and a shadow — over a full-window map rather than
narrowing the map into a second column. Its `TabView` is forced to a compact
horizontal size class from inside the card, which is what keeps the tab bar in
its phone form (four icon tabs at the bottom) instead of iPadOS's own top tab
capsule — a `.regular` size class is what draws that capsule, and the window
around the card is regular-width on any iPad or Mac Catalyst screen wide
enough to dock one. This used to be two separate wide compositions, the
narrower one docked like this and a third, native `NavigationSplitView` with
its own `List` sidebar above 1,180 pt; the sidebar is gone; one docked
composition now covers every window from 692 pt up, because size alone is what
this rule has ever been about — no idiom check, no Catalyst check.

The docked card keeps the sheet's own three stops — compact, half, full —
rather than always sitting expanded: anchored to the window's bottom-leading
corner and growing upward as it opens, dragged by its own panel header since
there is no system sheet here to drag, and reachable by the same VoiceOver
stage actions ("Expand panel", "Half-height panel", "Collapse panel") the
phone sheet offers. A visible button beside the card's upper trailing corner
and ⌘⌥S also collapse and reopen the docked menu on iPad and Mac, restoring
the previous open height. The dock width leaves at least 360 pt of map
plus its gutters, including portrait windows near the 692 pt breakpoint.
Cancelling a header drag releases its temporary offset.
The whole padded header accepts mouse or touch drags, including the blank area
around its title. Drag translation is measured in window coordinates so moving
the header does not change the gesture's own reference point.

The map's own framing follows the card rather than sitting under it: the
controller is told how wide the docked card is and pads its camera calls by
that much on the leading edge, the same way it already pads them by the
resident sheet's height on the bottom, so "frame this" and the map's own Legal
label both land in the strip the reader can actually see.

The map's controls run down the right edge in both, because they act on the map
rather than on the app: network, 定位, zoom in, zoom out, compass, and the
device's own position. That last is new here. The web app's 定位 (`fit-selected`)
frames the *selected railway* and says nothing about where the reader is
standing, so the two are separate buttons rather than one with two meanings.
In the sheet layout the panel publishes its live height and the controls keep
clear of it — a control the panel slides over is one that stops working without
ever looking broken.

Dark mode is not just a darker basemap. The packages carry a `colorDark` per
line (`rail-network.js` reads `colorDark || color`), so the overlays are rebuilt
with the other palette when the trait flips. Ignoring it would make dark mode a
different map rather than a darker one.

## The typography contract

**Every text role in this app has a stated font-size floor and ceiling, and
this rule may not be removed.** It is spelled once, in `RailMap/Design/RailType.swift`,
and applied with `.railType(_:)`.

This is a contract rather than a convention because the same failure has
arrived four separate times, each from a piece of text that was free to grow or
shrink without a stated bound:

| What broke | How |
| --- | --- |
| 統計「概要」 row | 「197 時間 9 分」 wrapped to two lines, so its caption sat a line below the other three and the row lost its shared baseline |
| Editor navigation title | reached the toolbar as 「乗車記録…」 |
| Journey card date chip | crushed to a sliver at an accessibility size, with the train name drawn over it |
| A row's quiet button | carried `minimumScaleFactor`, so it reported that it fitted any width and the `ViewThatFits` above it never reached the candidate that actually fitted |

### The roles

| Role | Dynamic Type range | Lines | For |
| --- | --- | --- | --- |
| `.metricValue` | `xSmall … xLarge` | 1 | a figure in a dense tile; states its true width |
| `.metricValueStacked` | `xSmall … xLarge` | 2 | the same figure in the grid's last candidate, where it must wrap rather than overflow |
| `.metricLabel` | `xSmall … xLarge` | 2 | that figure's caption; held at or below the value |
| `.chrome` | `xSmall … xLarge` | 1 | control glyphs, bar labels, scope capsules |
| `.title` | `xSmall … xLarge` | 2 | headings |
| `.content` | `xSmall … xLarge` | unbounded | reading text |

### Permanent app-wide bounds

`AppTypographyPolicy.supportedSizes` permanently limits every app surface,
including DEBUG test surfaces, to `.xSmall ... .xLarge`. Scene roots, each
`RailType` role and UIKit preferred-font measurements use the same bounds.
An AX5 system setting therefore renders the app at xLarge; it does not enable
an AX5 app layout. Layouts must still wrap or change arrangement within these
bounds, and must not shrink text to hide an overflow. Scoped review and existing
typography tests retain these requirements.

### Two rules that are easy to get wrong

1. **Never put `minimumScaleFactor` on anything that is, or is inside, a
   `ViewThatFits` candidate.** It satisfies any width by squashing its own text,
   so the candidate always "fits" and every later candidate is dead code. The
   rule is transitive: `StatisticsMetric` is a candidate's subtree even though
   the `ViewThatFits` lives in `StatisticsMetricGrid`. A candidate must state
   its true width — `lineLimit(1)` plus `fixedSize(horizontal: true, …)`.

   `minimumScaleFactor` is still legitimate where nothing above is choosing
   between candidates and several controls share a width — see
   `JourneyComponents.quietButton`, which is a terminal fallback.

2. **`Text` answers a height proposal that is too short by dropping a line and
   truncating, not by overflowing.** A reserved height computed from a
   `@ScaledMetric` under-estimates real line height at accessibility sizes and
   truncates silently. Release the height constraint once the container is
   fully open and pair it with `fixedSize(horizontal: false, vertical: true)`.

Both were found by measurement rather than by reading.

## Performance: what the simulator said, and what fixed it

Parallel lines share the `ContinuousStroke` offset/fillet pipeline. The native app
enables strict corner validation: emitted arcs must meet
`RailStyle.minimumCornerRadius(atScale:)` (a 1 pt absolute construction floor,
3 pt at full weight). If short edges cannot accommodate that radius, the corner
stays unrounded. Station anchors remain exact vertices, avoiding the reflex arcs
previously drawn through an apex. Existing geometry scales with MapKit during a
pinch; screen-space radii and lane spacing are rebuilt after the camera settles.
Detached preparation returns only Sendable coordinate chunks. After checking the
request generation, the main actor creates the native MapKit polylines and
publishes them to the geometry cache; native overlay objects do not cross the
worker boundary.
Follower substitution locates cumulative-distance samples with a lower-bound
binary search. This preserves endpoint and duplicate-point behavior while
avoiding a full source-path scan for every output vertex on long parallel lines.
The web-parity mode remains available in RailCore for its existing fixtures.

Sparse surveyed edges now sample lane-ramp boundaries before offsets, so a
complete parallel-lane excursion between two source vertices cannot disappear.
Sampling retains original station measures and bounds interpolation error;
16-lane regressions check order, spacing and feasible corner radii across scales.
Native offsets also derive tangents from significant alignment vertices and
interpolate their miter vectors along each segment. This retains every station
and lane-ramp sample without letting a near-collinear follow sample reverse the
offset edge beside a bend. Previously, fold cleanup could delete both points
and turn a surveyed bend into a long chord at app zoom 13.
Cleanup protects the surveyed alignment's significant vertices at the existing
0.0625 pt tolerance, including moderate bends made sharper by lane offsets. It
removes redundant folded samples one at a time and rechecks their neighbours.
Where a bend is too tight for the requested lane offset, the offset is constrained
by adjacent surveyed edges and tapers along the approaches. Recovery is at most
one offset pixel per twenty source pixels, and slower beside near-reversals.
A monotonic soft limit preserves lane order; it avoids
the tiny self-crossing that retaining an over-offset apex alone would leave.

Run the production geometry sweep with:

```sh
python3 ios/tools/audit-zoom-chords.py \
  --json /tmp/jtm-zoom-chords.json --fail-on-candidates
```

The tool loads all four supported regional display models, compiles the actual
Swift stroke/LOD/simplifier code, and checks the follow, offset, fillet and final
simplification stages at app zooms 10–16. Each is a cold build; camera-history
hysteresis is exercised by the simulator tests instead. Findings are geometric
review candidates, not evidence that a surveyed alignment is wrong.
Self-intersection diagnostics are reported separately: source loops, repeated
vertices and grade-separated crossings require review. `--fail-on-candidates`
gates visible skipped bends; `--fail-on-crossings` additionally gates those raw
intersection warnings.

`MapZoomPerformanceTests` exercises repeated zooms across Japan and dense Tokyo,
with ordinary and all-287-journey inputs. It checks camera progress, covered
nonempty overlays, no gesture-time rebuilds and display-link delivery stalls;
these main-run-loop measurements do not measure GPU presentation. Initial and
settled screenshots are retained for inspection; overlay submission alone does
not establish that MapKit has finished drawing.

The suite also covers iPhone portrait locking, iPad device rotation, and
in-map two-finger rotation followed by zoom. Rotation uses the same rebuild
deferral as pan and pinch. Dismantling cancels camera, resize, matching and
geometry tasks and releases only the controller hooks owned by that map. The
controller copies the outgoing camera and restores it before publishing a
replacement map as ready. Camera callbacks defer style changes until the same
120 ms quiet period as geometry; playback applies its own frame's style directly.
iPhone remains portrait-only; wide iPad windows use the docked layout.

For a zoom change, review the relevant existing tests and captures first. Run one
affected test on one selected simulator only when fresh runtime evidence is needed.
Coordinate an idle simulator and one shared build across chats. Expand device or
OS coverage only when the changed API or behavior requires it.
Instruments can distinguish background `map.geometry.prepare` from main-thread
`map.rebuild` and its overlay/annotation phases.
Recorded platform results, including unresolved intermittent timing failures,
are in the September 8 validation report (`docs/reports/map-display/PARALLEL_RAIL_ZOOM_VALIDATION_2026-09-08.md`, 外部证据盘).

The first version drew one SwiftUI `MapPolyline` per station interval. On
Japan that is 9,568 overlays, and the simulator was explicit about the result:

    Exceeded Metal Buffer threshold of 50000 with a count of 50796 resources,
    pruning resources now
    _UIInterruptScrollDecelerationGestureRecognizer has been in possible phase
    for 21.899041125 seconds

Every overlay carries its own renderer and its own Metal buffers. VectorKit hit
its ceiling and began pruning mid-render, and the gesture recogniser stalled for
twenty-two seconds. SwiftUI's `Map` cannot fix this: `MapPolyline` initialises
from coordinates, `MKMapPoint`s, an `MKPolyline` or an `MKRoute`, and there is
no batch form — one polyline is always one overlay.

So the map moved to `MKMapView` behind `UIViewRepresentable`, where
`MKMultiPolyline` exists. (Superseded decision: the batched
`MKMultiPolyline` shipping path is replaced by the Apple-rail Metal plan —
see ADR 0006 stub and `docs/apple-rail-rendering-plan.md`; retained below as
performance history.) Three changes, in order of how much they bought:

1. **Batching.** Every line sharing a colour becomes one `MKMultiPolyline`
   drawn by one `MKMultiPolylineRenderer`.
2. **Level of detail.** `RailCore.Visibility` is the web app's own rule ported
   over, not an iOS invention — a line whose group is short drops out of the
   wide views. Reproducing it is what keeps both apps showing the *same*
   railway at a given zoom; the culling is a side effect.
3. **Decimation.** Douglas–Peucker with epsilon set to half a pixel at the
   current zoom. This one *is* ours — MapLibre gets it free from geojson-vt and
   MapKit has no equivalent. Bounded at half a pixel it cannot change what a
   reader sees.

Japan (652 lines / 9,568 intervals / 394,285 vertices), measured on the iPhone
17 Pro simulator:

| | before | after, national view (z4.7) | after, city view (z13.3) |
| --- | ---: | ---: | ---: |
| overlays | 9,568 | **165** | 340 |
| drawn vertices | 394,285 | **12,433** | 89,785 |
| lines drawn | 652 | 262 | 652 |
| rebuild | — | 98 ms | 229 ms |
| Metal prune events | yes | **0** | **0** |
| gesture stalls | 21.9 s | **0** | **0** |

Package decode is unchanged at ~270 ms and happens off the main actor.

### Then: only what the zoom warrants, and only what is on screen

Batching made a national view *possible*; it was still drawing 262 lines over a
basemap that, at z4, is a country outline with a few motorways. `NetworkLOD`
adds three rules — and lives outside `RailCore` on purpose, because there is no
JavaScript to check it against and mixing a policy of our own into the ported
tier would make the parity fixtures meaningless.

1. **High-speed backbones remain at the widest MapKit view.** Japan's nine
   Shinkansen entries (including short branches) and Taiwan HSR stay eligible
   at globe scale.
   Ordinary lines retain complete-group length/rank floors: 300/120/50/20 km
   at app zoom 4/5/6/7, all lines eligible at zoom 8. Stations still wait for
   their own density floor and their line. `NetworkVisibilityPolicy` owns the
   native thresholds; both lazy region loading and network drawing resolve
   them at runtime, rather than using historical floors in generated geometry.
   The same camera scale yields the same eligibility on phones, tablets and
   resized windows, in both zoom directions; there is no device detail delay.
2. **Nothing far off screen is built.** The build covers the visible rect plus
   half a screen each way and is remembered, so panning inside it does no work.
3. **A vertex budget is the backstop**, shedding least-important first, so the
   worst case is a function of the budget rather than of the data.

| Japan, national view — first LOD pass | batched only | with LOD |
| --- | ---: | ---: |
| lines drawn | 262 | **33** |
| drawn vertices | 12,433 | **3,192** |
| rebuild | 98 ms | **19 ms** |

The finer 2026-08-23 ladder changes Japan's all-package eligibility at app
zoom 4–8 from `41/62/262/431/652` lines to `24/51/195/337/652`, before the
visible-rect cull. This keeps the close-view endpoint unchanged while reducing
each wider tier.

Panned away from Japan, all 652 lines cull to nothing rather than being built
off screen.

The budget was wrong on the first attempt, instructively: applied to the
*stored* vertex count it cut that same view to 7 lines, weighing 394,285 stored
vertices against a budget meant for the ~12,000 actually drawn. It now runs
after decimation, on what the lines will really cost.

Still unmeasured: a sustained pinch across many zoom tiers in quick succession.
That is the next thing to put a number on rather than assume.

### Then: the rest of the app, and what measuring it moved

The numbers above are all about the map's *geometry*. A second pass went after
everything else a reader touches, and it was run the same way — measure first,
in release, over the real data. `ios/tools/bench` is the harness and its README
says what it can and cannot answer; `RailMap/Infrastructure/Network/RailSignpost.swift` is the
instrumentation that ships in the app for the half no host benchmark can see.

Four findings, in the order of how much they were worth:

**A tap on the map cost the whole store.** `handleMapTap` projected every
vertex of every ride into screen space before asking which one was under the
finger — 180,447 `MKMapView.convert` calls on the national sample, for every
tap including the ones that land on sea. `RideTapIndex` cuts each stroke into
64-segment chunks with a bounding box in `MKMapPoint` space, and a tap projects
only the chunks whose box is within the tolerance. On the same geometry that is
**≤ 674 projections instead of 180,447**, and the arithmetic around them falls
from 1.94 ms to 0.009 ms per tap. The cull is conservative rather than
approximate — a box contains its chunk, `hits` scores a ride by its *minimum*
distance, and the map-point→view-point transform is a similarity while the
camera is unpitched — so the answer cannot change; a pitched camera or a view
across the antimeridian declines the cull and projects everything, as before.
`RideTapCullTests` checks the property over a thousand generated taps.

**The playhead rebuilt the whole app twenty times a second.** `progress` is
`@Observable`, and the transport that read it was eleven computed properties on
`RailWorkspaceView` — so every display-link tick invalidated that view's entire
body: the map's inputs, the journey list, every derived summary. The transport
is now `PlaybackTransportBar`, a view of its own, and `progress` publishes on a
20 Hz ladder with the terminal values forced. What is drawn is unchanged; who
has to be redrawn when it changes is not.

**One body evaluation asked the same question three times.** On the search
destination `filteredDays` ran for the header's count, for the list, and for
`playbackScope` behind the play button's `disabled` — and with a query in the
field that is a locale-aware substring search over every field of every
journey, 4.9 ms a time. `WorkspaceDerived` memoises it, and `todayByRegion`,
`upcomingTrains`, the statistics scope and the drawn-ride summaries with it,
each keyed on the *generation* of its input rather than on a summary of it.

**A statistics reload re-matched every journey.** The numbers reload on every
edit, and matching all 201 journeys onto the 377,620-edge Japanese index is
425 ms; matching one is 1.96 ms. `MileageStatisticsStore` now keeps each
journey's entry against a digest of the four things
`collectTrainStatsEntry` reads, so an edit re-matches what was edited.

And two things measurement said were *not* worth changing, which is the more
useful half of a benchmark:

- The map rebuild's geometry — level of detail, Douglas–Peucker, the vertex
  budget — is **6.7 ms at a national zoom and 24.2 ms at a city one** over the
  whole Japanese network, against a rebuild this file records at 150–460 ms. So
  moving it off the main actor, which is the obvious thing to reach for, would
  move under a sixth of the cost at best; the rest is `MKPolyline`
  construction, overlay teardown and annotation work that has to stay where it
  is. `map.rebuild.*` signposts now name each phase so a device trace can say
  which, and that trace has not been taken.
- The editor's authoritative validation is **3.9 ms on the longest journey in
  the store** (217 stops) — inside a frame, so the debounce that was planned
  for it would have been complexity bought with nothing.

## Two environment notes that cost time

**Build outside the repository.** The repo lives under `~/Documents`, which is
file-provider backed (iCloud). The provider re-adds `com.apple.FinderInfo`
to build products, and `codesign` refuses to sign anything carrying it:

    error: resource fork, Finder information, or similar detritus not allowed

So `swift test` needs a scratch path off the synced volume:

    swift test --scratch-path /tmp/railkit-build

Xcode's own derived data is already outside the repository and is unaffected.

**First launch shows no basemap.** MapKit's tile requests time out on a fresh
simulator (`ActiveTileGroup.pbd` missing, then `NSURLErrorTimedOut`) and the
map draws only its graticule. Relaunching once fixes it. The region here is
`zh_TW`, so MapKit resolves to Apple's GCJ-02 tile host and attributes to
高德地图. The tile request's `vertical_datum=wgs84` is an elevation datum and
does not describe the horizontal coordinate system. Direct `MKLocalSearch`
checks against geographically distributed station anchors show that Taiwan,
Hong Kong and Macao are exposed in GCJ-02 on this service (median residuals
fall from 504/596/615 m to 37/30/7 m). These three WGS84 packages are converted
only at the MapKit presentation boundary; the WebUI, route cache, statistics
and Japan coordinates remain WGS84.

## Current implementation and acceptance

The package contains Core, Presentation and Application modules. Routing,
overlap geometry, mileage matching, station resolution, train models,
validation and localization have production implementations. The app also
implements persistence, import, journey editing, playback and video export.
Their existence does not establish complete acceptance.

Removed: dated acceptance-suite results and automatic verification stages were
retired 2026-10-10; see `VERIFICATION.md` and
`docs/requirements-satisfaction.md` (in this directory's docs). Full-viewport
basemap dimming remains NO-GO, and comparable cold/warm device performance
acceptance is still outstanding. See the execution ledger
(`docs/reports/integration/refactor-execution-2026-10-03.md`, 外部证据盘) and
the responsibility matrix (`docs/reports/integration/refactor-feature-matrix.md`, 外部证据盘) for recorded evidence.

The app supports jp/tw/hk/mo. North America resources remain offline under
`backups/north-america/2026-10-03/` and are never app inputs. iPhone is portrait
only; iPad retains four orientations. Through-service display stays independent
of physical route proof, and unresolved railway paths remain pending rather
than receiving invented connections or complete precise mileage.

## Documentation

See [the documentation index](../docs/README.md), [current features](docs/features.md),
[porting shared behavior](docs/porting.md) and [source ownership](docs/source-structure.md).
