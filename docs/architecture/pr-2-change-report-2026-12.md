# PR #2 change report: main-thread rescans and interface review

Dec 17, 2026

## Summary

PR #2 ([Sager1145/JTM-iOS-App#2](https://github.com/Sager1145/JTM-iOS-App/pull/2), branch `claude/main-thread-scans-interface-audit`, commit `4d0659f` on `main` @ `42a78ba`) removes 9 places where SwiftUI `body` re-walked every journey, station name or network line on the main thread. It also deletes 2 uncalled interfaces and adds a Chinese review doc, `docs/architecture/main-thread-and-interface-review-2026-12.md`. Diff: 16 files, +408 / −150 lines.

**The problem.** SwiftUI re-runs `body` on every keystroke, every frame of a sheet drag and every tab switch. Several views did work in `body` that grows with the number of journeys or lines: filtering, matching, label lookups, sorting. The answer was the same each time, because the inputs had not changed. This is the same class of bug as the trip-card service-name and logo scans that `42a78ba` fixed.

**The rule applied everywhere.** `body` only reads answers that are already computed. Every whole-collection computation is either:

1. **memoised** on the identity of its inputs (`ArrayGeneration.same` buffer identity, `stationNamingGeneration`, `MileageStatisticsStore.publishGeneration`), so it runs once per real input change, or
2. **moved off the main thread** into the `Task.detached` worker that already prepares that screen.

**What I avoided, per your brief.** No second “provisional” answer computed synchronously while the real one loads (a fallback). No new abstraction layers: each fix either reuses an existing owner (`JourneySearch`, `WorkspaceDerived`, `AppLocalization`, `MileageStatisticsStore`, the detail view’s prep task) or splits one function into “count” and “format”. One feature keeps one entry point: for example, journey marks now resolve only through `RailNetworkStore.logo(for:)`.

**Behaviour.** Every on-screen result is meant to be the same as before, apart from two small loading states, explained in changes 4 and 9.

## Changes, one by one

All line numbers refer to commit `4d0659f` on `claude/main-thread-scans-interface-audit` (base `42a78ba`), all under `ios/RailMap/`. The pattern is the same throughout. A value was rebuilt from the full journey or line list inside a SwiftUI `body`, which runs on the main thread on every keystroke, sheet-drag frame and tab switch. Each fix computes the value once, either on an existing background worker or behind a memo keyed on something that already changes exactly when the input changes (array buffer identity via `ArrayGeneration.same`, `stationNamingGeneration`, or `MileageStatisticsStore.publishGeneration`).

### 1. Journey search: “matches in the other list” hint

- **Files:** `Journeys/JourneySearch.swift` (lines 11-13, 24, 38-41, 45-56, 68-101, 120-152); `Workspace/RailWorkspaceView.swift` (deleted `otherListMatches(_:in:)` at old 2206-2217; empty state at 2899; `journeySearchRequest` at 3210-3220).
- **Before:** when a search in Upcoming or History found nothing, the empty state called `otherListMatches`, which ran the full name matcher over every journey of the other list on the main thread, once per `body` pass.
- **After:** `JourneySearch.Request` gains `otherDays`, filled by `journeySearchRequest` with the other list’s days (empty for the Stats list). Its `==` compares it by buffer identity, like `days`. The existing detached worker searches `days` and, only if that result is empty, checks `otherDays` with the same `JourneySearchMatcher.matches`. It publishes `otherListHasMatch` with the result. The name snapshot (`sources`/`snapshotCovers`) now covers both lists. The vocabulary (`vocabularySource`) is still built only from `days`, so suggestions don’t change. An empty query resets the flag.
- **Logic:** the hint is the same question the worker already answers (“does any journey match this query?”), asked of one more set of days. Asking it in the worker removes a second matcher implementation and the main-thread scan.

### 2. Journey dates for the date strip

- **Files:** `Workspace/WorkspaceDerived.swift` (`JourneyDatesKey` and `journeyDatesCache` at 430-449, `journeyDates(trains:regionCode:upcoming:history:today:manualDates:)` at 450-466); `Workspace/RailWorkspaceView.swift` `journeyDates(for:in:)` at 3227-3231.
- **Before:** the view called `WorkspaceJourneyRules.journeyDates(...)` directly, so the set of dates was rebuilt from every journey on every `body` pass.
- **After:** `WorkspaceDerived.journeyDates` wraps the same rule (same `Region.scopeRule`). A 3-entry cache is keyed on the train array’s buffer identity, the region, both list flags, today and the manual dates. The view calls it in place of the rule.
- **Logic:** `WorkspaceDerived` is already the one place that memoises list-derived values (`listDays`), so the dates join it. No second rule is introduced.

### 3. Origin and destination names

- **Files:** `Localization/AppLocalization.swift` (`EndpointNames` and `endpointNameCache` at 175-188); `Localization/StationNaming.swift` (`originName`/`destinationName` at 189-190, `endpointNames(of:)` at 192-208).
- **Before:** every row asking for a journey’s first or last station name redid the station lookup and localisation on each `body` pass, across every visible row.
- **After:** both functions go through `endpointNames(of:)`. It reads `stationNamingGeneration` first, so SwiftUI observation still fires when names change. It returns the cached pair when the generation matches and the `Train` is equal; otherwise it computes both names once and stores them. The cache is `@ObservationIgnored`, so writing to it doesn’t re-render anything. It is cleared when it reaches 1024 entries.
- **Logic:** names change only when the station naming generation changes or the journey itself changes. Those two things are the key, so no invalidation code is needed.

### 4. Route logo square without a network store

- **File:** `Design/RouteLogoSquare.swift` (line 41 and `mark` at 59-66).
- **Before:** when no `RailNetworkStore` was in the environment, `mark` fell back to `JourneyBranding.logoPath` and `isLimitedExpress`, a second, synchronous way of finding the same logo that scanned branding data on the main thread.
- **After:** with no store, `mark` returns the default glyph (`tram.fill`). With a store, nothing changes.
- **Logic:** one interface, one implementation. The store is the source of logos, and a second lookup path was the kind of fallback the request asked to remove.
- **Visible difference:** in any view that has no network store, the square shows the default tram glyph instead of a line logo. In the app the store is always present, so this mainly affects previews and isolated views.

### 5. Editor region load decoded the region file twice

- **File:** `JourneyEditor/TripDraftModel.swift` `loadRegion()` at 1191-1195.
- **Before:** `loadCatalog(for:)` and the later network package load each decoded the same region JSON.
- **After:** `DisplayNetworkCache.shared.package(country:)` runs first. `loadCatalog` then builds the station catalog from the package that is already cached.
- **Logic:** same data, decoded once. This is an ordering change only.

### 6. Share card list totals

- **Files:** `Sharing/ShareCardBuilder.swift` (`ListTotals` at 226-243, `listTotals(_:)` at 244-265, `listTicket` wrapper at 266-276 and the totals version after it, `list(_ totals:title:)` around 319-354); `Sharing/ShareComposer.swift` (`@State listTotals`, `ListTotalsKey`, `listTotalsKey` and `updateListTotals()` at 88-106; content at 187; `.onChange(of: listTotalsKey, initial: true)` at 278; `card()` at 455-457); `RailMapTests/App/JourneyPosterTests.swift` line 11.
- **Before:** in the share sheet’s list scope, every preview pass recounted rides, stops, distance, duration, operators, dates and the accent colour from all trains, twice: once for the poster preview (`list(_ trains:)`) and once for the ticket (`listTicket(_ trains:)`).
- **After:** `listTotals(_:)` computes one `ListTotals` value. `ShareComposer` stores it in `@State` and recomputes it only when `ListTotalsKey` changes (prepared routes in list scope, the statistics publish generation, the language). Both `list(_:title:)` and `listTicket(_:...)` take the totals. The old `listTicket(_ trains:)` stays as a thin wrapper for existing callers. The poster test now builds totals first.
- **Logic:** two renderers of one set of numbers should read one value, not each recompute it.

### 7. Statistics line coverage

- **Files:** `Statistics/MileageStatisticsStore.swift` (`lineCoverageCache` at 115-119, `lineCoverage(_:)` at 909-924); `Statistics/StatisticsDashboardContent.swift` `lineDetails` at 957.
- **Before:** the line details section grouped and sorted every line’s coverage by category inside `body`.
- **After:** the store computes the grouped sections once per `publishGeneration`. The view maps them to `CategoryDetail`.
- **Logic:** the store already publishes a new generation whenever line totals or the view mode change, so that generation is the exact cache key. The grouping now sits next to the data it groups.

### 8. Ride detail timeline intervals

- **File:** `Journeys/RideDetailView.swift` (`ExpansionKey` at 205-216; `timelineCard` at 559-590).
- **Before:** the detached worker computed timeline visits, but `body` then computed `TripTimelineStyle(...).intervals(...)` from them on the main thread, on every pass.
- **After:** `ExpansionKey` (request, badges, dark mode, region, whether lines are ready) drives `.task(id:)`. The worker returns visits and intervals together in `expansion`, and `body` only reads them.
- **Logic:** the intervals depend only on the same inputs as the visits, so one off-main job produces both. The key makes the job rerun exactly when any input changes, including dark mode, which affects interval colours.

### 9. Editor saved route row

- **File:** `JourneyEditor/EditorRouteSection.swift` `recordRouteRows` at 76-83.
- **Before:** while the saved line sequence was loading, the row built a `RiddenLineSequence(train: model.draft, continuations: nil)` on every `body` pass as a stand-in.
- **After:** the row uses `savedLines` when loaded and an empty string otherwise.
- **Logic:** the stand-in was a second, cruder implementation of the same sequence. Showing nothing briefly is simpler and correct.
- **Visible difference:** the row reads “Saved route” with no line list for the moment it takes the lines to load.

## Deleted interfaces and supporting changes

- **`WorkspaceDerived.rideSummary(_:)` and `rides(_:scopedTo:)`, with their caches** (old `Workspace/WorkspaceDerived.swift` 294-351): removed. A grep of `ios/` and `app/` found no callers, so they were dead memo code.
- **`RailWorkspaceView.otherListMatches(_:in:)`**: removed. Its job moved into the search worker (change 1).
- **The synchronous `JourneyBranding` fallback in `RouteLogoSquare.mark`**: removed (change 4).
- **The per-`body` `RiddenLineSequence` stand-in in `EditorRouteSection`**: removed (change 9).
- **`listDaysCache` cap raised from 4 to 8** (`WorkspaceDerived.swift` 203-205, 226). Change 1 asks `listDays` for the other list as well, so up to twice as many list/day combinations are alive at once. Without the higher cap, the two lists could keep evicting each other’s entries.
- **Test update:** `RailMapTests/App/JourneyPosterTests.swift` line 11 now calls `builder.list(builder.listTotals(rides), title: "Winter")` to match the new signature.
- **Docs:** new `docs/architecture/main-thread-and-interface-review-2026-12.md` (in Chinese) records the principles, the fixes, the deleted interfaces, everything below that was left alone, a feature-to-interface table and the cross-layer data flow. `docs/README.md` line 12 links it.

## Found but not changed

I left these alone because each one touches many files, changes behaviour, or needs a decision about whether to fix or delete. Without a compiler, those are too risky to do blind. They are all recorded in the architecture doc in the PR.

### Open decision: map ride inputs are always empty

`Workspace/RailWorkspaceView.swift` 3408-3409 passes `rides: []` and `pickableRides: []` to `RailMapView`. Those values flow into `RailMapCoordinator.update(rides:)`, `MapRideMarkers`, `TripNotePickOverlay`, `MapTripNoteLayer` and `MetalRailHost`, and `RiddenRouteStore.DrawnRide`/`DrawnSegment` still have full types and tests (`TripNoteGeometryTests`).

- If trip notes are meant to be tappable on the map, this is a real bug, and `pickableRides` should be wired back in.
- If the Metal trip layer has replaced this path, the whole path should be deleted (about 15 files, 55 references).

This one needs your call before anyone touches it.

### Dead or always-empty interfaces

- **`RailNetworkStore`:** `lines`, `stations`, `mapLines` and `mapStations` are never assigned, `ensure`/`release` are empty, and `linePreview` always throws, which makes `RailwayLineCardView` unreachable. These are leftovers of the old drawing pipeline and should go as a group.
- **`detected: [Statistics.TraversedLine]`** parameters in `JourneyBranding` and `JourneyRouteIdentity` are always `[]`. `TraversedLineDetector` no longer exists and `Statistics.traversedLines` has no callers.
- **`JourneyClock` multi-timezone path:** nothing constructs `JourneyClock(stops:...)`, so the `clock:` parameters do nothing.
- **`RegistryIdentityLookup.identity(forRegion:)` and `whenSettled`** have no production callers, and there are two separate “registry ready” notifications.

### Remaining lighter main-thread work

| Where | What runs on every body pass | Suggested fix |
| --- | --- | --- |
| `StatisticsDashboardContent.swift:162` `publishedResult` | `recordTicketContent(trains:)` sorts dates and walks all lines | Memoise in the store, as with `lineCoverage` |
| `RailWorkspaceView.swift:2635` `railCommandRefreshKey` | Copies all dates | Key on the dates array’s generation or count |
| `RailWorkspaceView.swift:3410` | `comparison?.entries.map { $0.train }` builds a new array that the coordinator compares element by element | Store it once when comparison starts |
| `RideDetailView.swift:419` `lineSequence` | Builds a `RiddenLineSequence` twice per pass while the route is pending | Have the prepare task store it |
| `EditorInsertionView.swift:87, 224` | `matchesService` for every candidate | Compute with the candidates in the model |
| `MetalRailHost` `dateMapRect` | Linear search of `tripPack`, O(n²) overall | Build an id-to-index table first |
| `TripHideSheet`, `JourneyGroupTripPicker` | Recompute regions and calendars; catalog loads on the main actor | Move to `WorkspaceDerived` or a background task |

### One feature, several implementations

These break the “one interface, one implementation” rule and should each be reduced to one owner:

- **Service class (limited express, rapid, local):** 5 implementations (`TrainServiceBranding.isLimitedExpress`, `Statistics.serviceGroupOfTrain` with a different Taiwan rule, `usesDetectedLines` express markers, `EditorServiceGuidance.serviceClass`, `EditorTimetableApplication` 250-255).
- **Station name to code:** `Train.stationCode(named:)` is an O(n) second version of the indexed `JourneyDetailSnapshot.stationCode(named:recorded:)`.
- **Operator identity and display name:** 4 sources and 3 display rules (`ShareCardBuilder:84` uses the raw company name; elsewhere it’s the short brand).
- **Statistics line classification:** the app’s `PackStatisticsEngine.classifyMask` guesses from names, while `Core`’s `classifySectionMask` is only reachable through dead code.
- **Per-journey distance and duration:** the dashboard’s daily distance filters differently from `passport.totalKm`, and the share card recomputes minutes for planned journeys.
- **Ridden route compilation:** 5 paths and 3 caches, each recomputing the JSON + SHA-256 fingerprint.
- **Region package:** the same JSON decoded 3 ways (startup headers, station directory, full package).
- **Registry ID upgrade:** 4 places; `BundledRegistry` decodes the same file twice.
- **Statistics scope slicing:** done 3 times (`statisticsScope`, `passportScope`, `MileageStatisticsStore.prepare`).

### Data moved between layers

`[Train]` is copied or filtered at every hop from `ItineraryStore` through `tripHide.scoped` and `WorkspaceDerived` to the map coordinator and the statistics store. `ArrayGeneration` lets caches recognise the same array, but any hop that builds a new array invalidates every cache below it. The fix is to slice the scope once in `WorkspaceDerived` and have everything downstream read that. Compiled routes should be owned by `RailPackStore` alone, with the map, statistics and editor only reading them.

## What is verified and what isn’t

- **Not compiled and not tested.** This machine has no Swift toolchain, and the repo has no CI, so PR #2 shows no checks. Every change was reviewed line by line against the surrounding code instead.
- **Checked by reading the code:** `rideSummary` and `rides(scopedTo:)` have no callers; `tripHide.scoped` is memoised, so the scoped train array keeps a stable buffer and the identity-based keys hit; `AppLocalization` is `@MainActor`, so the endpoint name cache needs no lock; `lineTotals` and the statistics view change only together with `publishGeneration`.
- **To check in Xcode before merging:**
  1. Build the app target and RailKit.
  2. Run `JourneyPosterTests`, `StatisticsLineCoverageTests` and the journey search tests.
  3. Search for a journey that exists only in the other list and confirm the “found in the other list” hint still appears.
  4. Open the share sheet in list scope, change the language, and confirm the totals and ticket update.
  5. Open a ride’s detail, switch dark mode, and confirm the timeline colours follow.
- **Not merged.** PR #2 is open for your review, and I haven’t touched `main` or the other branches.
