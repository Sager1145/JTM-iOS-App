# TripScene endpoint-intelligence transplant (2026-12-12)

Port of the demo `TripScene` endpoint intelligence
(`/Users/sager/GitHub/transit-style-test-app/Sources/RailCore/TripScene.swift`,
1142 lines, read-only reference — untouched) into JTM TransitCore
(`ios/RailKit/Sources/TransitCore/TripScene.swift`, was 924 lines).

Method: full read of both files, signature-level diff of every function,
then transplant of the demo-only pieces. Demo bodies were copied verbatim
except for the `TripPack` → `any TripDataSource` seam (already the JTM
shape for `bestLiveMarker`/`liveSeparateDotPoint`/`levelStationNodePoint`)
and the strictness adaptations listed below. Nothing else was edited:
`TripDataSource.swift` and `CompiledTripSource.swift` needed no changes
(see "Protocol additions"), and `MetalRailHost.swift` was not touched
(host defaults already matched; see "Host-default verdict").

Preserved JTM divergences (style-transfer audit §2 / static-compare
D08/D09, intentional-product):

- strict `frameCtx == nil` fallbacks: era endpoints, era slices, gaps,
  and the aligned-polyline terminal fallback draw only with no view
  present; in-view they return `nil`/`[]` (see "Deferred" rows below for
  the exact seams where demo fallbacks were not reintroduced);
- `inspectCenterline` hook (parameter + both call sites in the batch and
  selected-trip stroke loops);
- `stopPoint` stroke-cut reuse for stop markers, including the
  `sliceRefInterval(…, endpointCm:)` filter that exists only for it;
- `guard let cp/slot else nil/continue` in `resolveEndpointMp` /
  `sliceRefInterval` (demo clamps to the nearest piece / coalesces
  `slot = resolvedSlot ?? rawLine`).

## Method-by-method mapping (demo → JTM)

JTM line numbers are post-transplant.

| Demo member (demo line) | JTM status | JTM line |
|---|---|---|
| `FrameAlignContext.link` / `resolvedSlot` / `linkRibbon` | already-present, identical | 53–68 |
| `bestLiveMarker` (demo:73) | already-present | 74 |
| `liveMarkerPoint` (demo:105) | **ported identical**, `pack: TripPack` → `pack: any TripDataSource` | 106 |
| `liveMarkerCandidatePoint` (demo:124) | **ported identical** (idem) | 125 |
| `liveSeparateDotPoint` (demo:137) | already-present | 138 |
| `levelStationNodePoint` (demo:150) | already-present | 151 |
| `lod` (demo:195) | already-present, identical | 196 |
| `liveMarkerNearGateMp` / `liveMarkerPassesNearGate` (demo:202) | already-present, identical | 203 / 211 |
| `markerServesTripLine` (demo:224) | already-present, identical | 225 |
| `mayLiveMarkerOverrideRibbon` (demo:239) | **ported identical** | 240 |
| `clampedEndpointGateMp` (demo:250) | already-present, identical | 251 |
| `shouldProjectReferenceInsteadOfEndpointSnap` (demo:259) | already-present, identical | 260 |
| `EndpointCandidate` (demo:268) | **ported identical** | 269 |
| `endpointCandidateSlackMp` (demo:272) | **ported identical** | 273 |
| `endpointCandidatePreference` (demo:282) | **ported identical** | 283 |
| `intersects` (demo:309) | already-present, identical | 310 |
| `laneProjection` (demo:354) | already-present, identical | 356 |
| `crossSectionPoint` (demo:374) | already-present, identical | 376 |
| `smoothAttachEndpoints` (demo:402) | **ported identical** | 404 |
| `buildTripPreferredLines` (demo:441) | already-present, identical | 443 |
| `resolveEndpointMp` (demo:495) | **ported, adapted**: demo distance competition (marker vs lane vs reference-projection, adjacent-piece projections, link-missing and unscored gated competitions) transplanted verbatim; JTM strict terminal fallbacks kept (era `frameCtx == nil ? fallback : nil`, `guard let cp/slot`, terminal `frameCtx == nil ? alignedPoint : nil`, final no-section `guard frameCtx == nil`) | 500 |
| `sliceRefInterval` (demo:625) | **ported, adapted**: demo cut-at-lane-points + `smoothAttachEndpoints(…, 2.5·mpp)` at both slice sites replaces JTM's direct `sepStart ?? q0` cut endpoints; JTM `endpointCm` filter, slot guard and `frameCtx == nil` fallbacks kept | 620 |
| `appendStitched` (demo:745) | **ported identical** (soft-stitch ≤2 pt junction ramp; `stitchTol2` added beside `stationSnapMaxMp`) | 741 |
| `dedupSlotKey` (demo:798) | already-present, identical | 794 |
| `refInRect`, `kind`, `rgbKey`, `linear` | already-present, identical | 811 |
| `gapLines` (demo:829) | already-present; JTM strict `guard frameCtx == nil` kept (demo unconditional) | 825 |
| batch/stroke loops, `drawArrows` (demo:876/1059), `subtractIntervals`/`insertInterval` (demo:1108) | already-present, identical (JTM `inspectCenterline` calls retained) | 874 / 1076 / 1125 |
| stop-marker loop (demo:1034) | **deferred — see below**: JTM `stopPoint` reuse (audit D09) retained instead of demo's direct `resolveEndpointMp` per leg | 978 (`stopPoint` at 1038) |

## Protocol additions

**None.** Every `pack.*` lookup the transplanted demo bodies use was
already a `TripDataSource` member: `stationRecords`, `stationRecordHasLine`,
`alignedPoint`, `chainPieces`, `resolveDrawnLine`, `stationAnchor`,
`hasSection`, `sectionBounds`, `alignedSubPolyline`, `eraBounds`,
`eraSubPolyline`, `tripBounds`, `trips`, `refs`, `refs/stops/passes/gaps(of:)`.
`RibbonCenterlines.markerMapPoint` in JTM TransitCore already carries both
`guardSingleVisibleFallbackAgainstHiddenLine` and
`preferRibbonPointBeyondCapsuleSpan` (RibbonCenterlines.swift:407-411), so
the ported `liveMarkerPoint`/`liveMarkerCandidatePoint` bodies type-check
unchanged. `CompiledTripSource.swift` is therefore untouched (parse-verified
below for completeness).

## Host-default verdict

Both JTM call sites already match the demo defaults for the non-itinerary
mode; **no edit made**:

- `MetalRailHost.swift:741-742` (`buildTripMesh`): `middleStations: true,
  directionArrows: false, canonicalItinerary: false`
- `MetalRailHost.swift:809-810` (`buildTripMeshBatch`): same.

Demo `TripLayerModel.swift:31-32,87`: `middleStations = itineraryDir == nil`
(true without `--itinerary`), `directionArrows = false`,
`canonicalItinerary = itineraryDir != nil` (false without `--itinerary`).
The only divergence is the itinerary mode itself, which has no JTM host
equivalent (intentional-product, static-compare P14); `buildMesh` keeps the
`canonicalItinerary` parameter and its existing semantics
(`frameCtx = nil`, `transferSplitDist = 0`, strict fallback path).

## Verification (static stage; no simulator/CUA)

Pre-build `pgrep -x swift` / `pgrep -x swiftc`: no compiler running.
Demo sources untouched (`git status` clean for demo `TripScene.swift`).

```
$ swift build --package-path ios/RailKit --target TransitCore
Building for debugging...
[2/6] TransitCore
[4/8] TransitCore
Build complete! (1.71 sec)

$ xcrun swiftc -parse ios/RailMap/Map/CompiledTripSource.swift
PARSE-OK

$ swift test --package-path ios/RailKit --filter 'CompiledTripAdapterTests|PackTripSolverTests'
✔ Suite CompiledTripAdapterTests passed after 0.042 seconds.
✔ Suite PackTripSolverTests passed after 0.050 seconds.
✔ Test run with 34 tests in 2 suites passed after 0.050 seconds.
```

JTM diff for this transplant: `TripScene.swift` only (+249/−14 per
`git diff --numstat`; `TripDataSource.swift`, `CompiledTripSource.swift`
unchanged; `MetalRailHost.swift` modifications in the tree predate this
task and belong to the flicker agent).

## Remaining demo-only TripScene features not ported (with reasons)

1. **In-view pack-polyline fallbacks** (demo `resolveEndpointMp` era
   branch, per-piece link-missing `alignedSubPolyline` in
   `sliceRefInterval`, terminal `alignedPoint` in-view, final
   no-section in-view gated marker/node/station-anchor chain, era/gap
   geometry in-view): deferred by design — JTM's strict
   `frameCtx == nil` fallbacks are intentional-product (audit §2, D08)
   and were preserved per task instruction. Consequence: `liveMarkerPoint`
   is ported as a function but its one demo call site (final no-section
   path, demo:617) is not reintroduced in-view; in JTM that path still
   returns `nil` with a view present. The ported candidate competition
   covers all in-view marker placement that has a live lane, node, or
   gated marker candidate.
2. **Demo stop-marker leg placement** (direct `resolveEndpointMp` for
   `legInRef`/`legOutRef`, demo:1034-1039): not ported over JTM's
   `stopPoint`, which reuses the exact stroke cut (audit D09,
   intentional). The transplanted `resolveEndpointMp` now serves passes
   and the `stopPoint`-miss fallback; slice endpoints it reuses are
   themselves smooth-attached, so dots still land on the stroke ends.
3. **Chosen-piece clamping / slot coalescing** (demo:508-511, 519):
   JTM `guard let cp/slot else nil` retained (D08). `chosenIdx` is now
   tracked so adjacent-piece reference projections work whenever a
   containing piece exists.
4. **Canonical-itinerary host wiring**: no JTM equivalent of demo's
   `--itinerary` launch mode; parameter and in-`buildMesh` semantics
   preserved, host passes `false` (see host verdict).

## Interaction note for the flicker agent (not acted on here)

`MetalRailHost` tick/schedule and the trip-mesh key were not touched.
Expect small vertex-position changes at slice termini (smooth attach,
≤2.5·mpp snap) and piece seams (soft stitch, ≤2 pt steps), and marker
positions may now resolve to the live marker or a neighbouring lane's
reference projection within the 2 pt slack — i.e. mesh content hashes /
vertex counts for the same inputs will differ from the pre-transplant
baseline. Any key quantization they choose should tolerate that the
mesh itself changed, not just re-notice it.
