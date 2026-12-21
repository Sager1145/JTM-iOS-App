# Historical RailCore tests

The RailKit snapshot in c5baef0 removed the graph router, topology binary
reader, continuous stroke renderer and baked network pipeline. These sources
and their private fixtures are preserved for reference outside SwiftPM's
active test targets. They do not count as passing tests. The pre-migration
versions of mixed suites are available in 015930b.

For current behavior, use the active tests under Tests.

- Routing/PackTripSolverTests and Routing/CompiledTripAdapterTests exercise
  pack-based route selection and compiled journeys.
- Routing/PhysicalRegistryTests and RegressionGuards/TopologyGapGuardTests
  check surveyed track identities, junction evidence, validity and gaps.
- Rendering/DisplayLiteralSpanTests and StrokeBake/StrokeBakeSupportTests
  cover surviving display metadata, projection, bounds and coordinate conversion.
- RailMetalTests/StationAlignmentTests and ZoomOverlayTests check the rendered
  geometry, station anchors, zoom transitions and Metal output.

The replacements do not reproduce every legacy itinerary or benchmark.
When porting further scenarios, use supported pack inputs and compare visible
behavior without recreating removed algorithms in the test target.
