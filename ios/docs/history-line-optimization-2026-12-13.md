# History Line Display Optimization & User Trip Database Checkpoint (#43–#56, 2026-12-13)

## Summary

Completed on-device user-trip compilation, appendable user-trip database batching, camera-independent compilation scheduling, legacy stroke-matching suppression, and zoom-level station tiering/deduplication for History line display on the new `RLPK v7` + `TRPK v2.2` (ODT1) + `MetalRailHost` + `TripScene` stack. Verified on **Mac Catalyst Debug** with all 256 Japan sample trips (`train-store`: 201, `new-year-grand-loop`: 39, `tokyo-limited-express-loop`: 16) and All-Lines overlay enabled simultaneously.

## Changes Made

1. **Batched appendable user-trip database (`ios/RailMap/Infrastructure/Persistence/UserTripTileStore.swift`)**
   - Added `UserTripTileStore.BatchEntry` and `appendBatch(_:)` over the existing `JUTP1\0\0\0` framed store.
   - Replaces 256 per-trip `FileHandle` open/truncate/seek/write/`synchronize()` (`fsync`) cycles with **one** file open, **one** write, and **one** `synchronize()` per compile session while preserving per-frame SHA256 checksums, torn-tail recovery, monotonic `seq`, and tombstone semantics.
   - Per-trip SHA256 fingerprints (`packVersion + "|" + input.fingerprint`) remain unchanged: editing 1 trip out of 500 invalidates and recompiles only that 1 trip.

2. **Decoupled camera-independent compilation & async store preload (`ios/RailMap/Map/MetalRailHost.swift`)**
   - Preloads `user-trips.tilepack` off-main inside `loadPacks()` instead of blocking `CADisplayLink.tick` on the main thread during the first frame.
   - Split `scheduleTripCompileIfNeeded()` (keyed only by `(packName, staleSignature)` under `tripCompileEpoch`) from `scheduleTripMesh(...)` (keyed by camera/view under `tripEpoch`).
   - Camera pan/zoom never cancels or restarts `PackTripSolver` solves; if a newer trip set supersedes a compile mid-loop, all already-solved outcomes are still flushed to `compiledCache` and `user-trips.tilepack` via `appendBatch`.
   - Reuses `CompiledTripSource` across pan/zoom rebuilds (`sourceReused=true`) and skips `spriteComposer.update(...)` on every frame when `showsNetwork == false`.

3. **Zoom-level station tiering & spatial deduplication (`ios/RailKit/Sources/TransitCore/TripScene.swift`)**
   - Terminals (`origin`, `destination`) and `dayBreak` markers remain visible at all zoom levels.
   - Intermediate stops (`call`) reveal at regional zoom (`styleZoom >= 9.5`, or `>= 8.0` on the selected trip).
   - Pass-through markers (`pass`) reveal at city/corridor zoom (`styleZoom >= 12.0`, or `>= 10.5` on the selected trip).
   - Added deterministic O(M) priority-ordered screen-space grid culling (selected terminals → selected calls → selected passes → unselected terminals → unselected calls → unselected passes) so major hubs stay crisp while crowded minor stations hide at low zoom and overlapping trips never stack duplicate disc/annulus meshes.

4. **Suppressed redundant legacy stroke matching (`ios/RailMap/Map/RailMapCoordinator.swift`)**
   - Guarded `requestStrokeReferences()` with `!((mapView.superview as? MetalRailHostView)?.ownsRideDrawing ?? false)`, eliminating legacy `StrokeRide.Index` matching (`map.matching.work` + `map.matching.apply`) when Metal owns ride drawing.

5. **Fixed Calculate Statistics hang & pack-native route feed (`ios/RailMap/App/AppShell.swift`, `ios/RailMap/Statistics/MileageStatisticsStore.swift`)**
   - Removed the `AppShell` gate that blocked Stats on legacy `RiddenRouteStore` (`RouteGraph`, which stalled for 4–5+ minutes on 256 Japan trips).
   - Added `PackRouteSegments` inside `MileageStatisticsStore.swift` to resolve canonical WGS84 polylines directly from `user-trips.tilepack` + bundled `.trippack` (`PackTripSolver` fallback) and feed `MileageMatching.match` → `Statistics.buildMileageStatsView` → `PassportStatistics.build`.
   - Fixed zoom-transition mesh bloat in `MetalRailHost.swift` by moving `TripScene.buildMesh` onto a dedicated `.userInteractive` serial queue (`RailMap.metalTripMesh`) and suppressing wildly out-of-scale held meshes (`>1.5` zoom levels away) during fast zoom jumps.

## Verification Evidence (Mac Catalyst Debug)

- **Unit & regression guard tests**: `swift test --package-path ios/RailKit --filter 'RegressionGuardMapLockPerf|PackTripSolverTests|CompiledTripAdapterTests'` → **48/48 tests passed** in 0.653 s.
- **Mac Catalyst build**: `python3 -I ios/tools/app-control.py --target mac build` → `** BUILD SUCCEEDED **`.
- **Live GUI verification (256 Japan sample trips, isolated store `E6DED876-F49D-4898-809C-E400FE81222A`)**:
  - `user-trips.tilepack`: **1.1 MB** persisted in one batch (`appendBatch`) and preloaded off-main on warm restart with zero solves.
  - `map.matching.runs`: **0** (down from **30 runs**, 81–280 ms background + 33–56 ms main thread each).
  - Country zoom (`z = 6.13`): `hitches: 0`, `maxGapMs: 25 ms`, `buildMs: 0`; major terminal hubs visible across Japan with zero pass-station clutter.
  - Kanto regional zoom (`z = 9.83`, All-Lines ON): terminals, day-break diamond, and intermediate stops visible; all user-trip lines align completely with displaced All-Lines lanes; clean zoom jump (`6.13 → 9.83`) with no bloated held mesh.
  - Tokyo city zoom (`z = 12.83`, All-Lines ON): terminals, calls, and pass-through dots visible; pixel-exact alignment with All-Lines lanes.
  - 20-step Kanto pan (256 trips + All-Lines ON): `maxGapMs: 53.5 ms` (down from **225 ms**), `gestureBuilds: 0`, `buildMs: 0`.
  - 20-step zoom (`9.16 → 12.83`, 256 trips + All-Lines ON): `maxGapMs: 49.2 ms`, `frames: 77`, `hitches: 3`, `gestureBuilds: 0`, `buildMs: 0`.
  - **Stats tab (verified live, no stall, zero crashes)**: **Distance: 8,337 KM**, **Ride time: 197 h 9 min**, **Rides: 256**, **Stops: 2,000**, **Coverage: 28 %**, **Operators: 40** (`Dec 31, 2025 – Aug 1, 2026`).

## Open Follow-Ups (Handoff)

1. **Retire legacy `RiddenRouteStore` JSON solve on launch (Problem Register §E1/§E6)**: Now that both Metal History display and Stats resolve directly from `TRPK v2.2` + `UserTripTileStore`, retiring the background legacy `RiddenRouteStore.load(...)` call in `AppShell.swift` (once editor/tap-index migration completes) will drop cold-launch peak memory well below the 300 MB budget.
2. **Device verification**: Measure peak RSS and cold/warm launch on physical iPhone (Catalyst numbers above are Mac host only).
