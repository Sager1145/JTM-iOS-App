# RailMap iOS diagnostics

## Scope

Native iOS Debug builds compile RailEvents, RailDebugPanel and PanelInspector.
Catalyst retains its existing developer panel. Release has no event calls or widget.
Set RAILMAP_DEVTOOLS=1 to enable the floating button in an isolated UI test.
Tap the button to expand it. The chevron collapses it and stops sampling.

## Events

RailEvents serializes events on the main actor and keeps the last 512 in memory.
Each has a sequence, timestamp, area, level and event. Unified logging uses
subsystem com.JRM.RailMap and category events. Logs shows the newest first.
Choose an area and severity, then share the visible entries as JSON.
Log only operation names, state enums and response codes. Exclude trip data,
tokens, request bodies, user input and error descriptions.

- navigation tracks tab, panel stage and editor state.
- menu tracks presentation, expansion, dismissal and close.
- trip tracks selection, edits, imports, visibility changes and deletion requests.
- group tracks creation, assignment, removal and persistence outcomes.
- persistence tracks load, queued writes, superseded writes and failures.
- network tracks local rail header loading and remote service requests.
- debug tracks widget commands, refusals and synthetic warnings or errors.

## Widget

LiveReadout uses the existing CADisplayLink sampler. FPS counts callbacks,
hitches count gaps over 1.5 display intervals plus 1 ms, and Max ms is the
longest gap in the last sample. CPU is relative to one core. RSS is resident
memory in MiB. The performance history chart separately shows footprint.
Triggers opens or closes a trip, changes tabs and panel heights, resets view
state or emits a test event. Modes outlines rows and controls, changes the
trip spring speed and opens the state inspector. Reset leaves saved trips alone.
Design references were FLEXTool/FLEX dac6130 (window input routing) and
DebugSwift/DebugSwift 9f9e091 (display-link proxy and custom actions).
Neither is linked. Local checkouts stay under /tmp/jtm-debug-refs.

## Diagnosis

The baseline TripPanelTests.testEditReturn failed after cancelling Edit.
RailWorkspaceView.swift originally cleared the sheet at 908 and the selection
at 1141. The editor then had no trip to reveal. The iOS panel now retains
the matching card and list beneath the editor. The original blue outline
came from JourneyListRow.swift:89 passing selectedTrainID to the background
in JourneyComponents.swift:487. Map selection may persist after dismissal.

No iPhone crash was established. Edit and Back reproduced the navigation loss
without terminating the process. No matching device crash report was present.
A Dec 14 Catalyst report attributed an array trap to an older revision of
EditorRouteSection.swift:563. The local corridorRow checks indices at 651
and 666. That report cannot establish a cause for the iPhone symptom.
No speculative crash workaround or persisted format change was applied.

A separate regression appeared while building the custom long-press preview.
The simulator terminated at SwiftUICore/Environment+Objects.swift:34 with
“No Observable object of type AppLocalization found.” The preview hosts
JourneySummaryRow (JourneyComponents.swift:471) outside the list hierarchy.
JourneyListRow.swift:143 now supplies the localization object explicitly.

The earlier workspace passed empty ride arrays to the note picker, even
for trips drawn by Metal. RailWorkspaceView.swift:3512 selects only active
pick or annotated trips. NoteRideGeometry prepares their compiled polylines
off the main actor. Station selection stays available without a route.
