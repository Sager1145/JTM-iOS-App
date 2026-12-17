# RailMap iPhone motion and diagnostics

Baseline on GitHub main before this pass was dd844a0ba. The iPhone panel already
retained the trip while editing and placed Groups beside Edit. Catalyst presents
a docked detail. WorkspaceSheetContent.swift:64 selects the compact iPhone host.
Both paths use the measured TripCardPath and the resident list's inverse mask.
The iPhone edge gesture drives the same geometry as a tap, including the logo,
date and title. Tap open and return use the same 0.44-second smooth spring. Only the closing owner can clear the selected sheet. Reduce Motion
bypasses the expanding mask and uses opacity for control changes.

## Stringers

SwiftUI sources inspected from the motion index, with no demo app included.
The filenames below are slugs with the .swift suffix omitted.

- Trip geometry and layout — shared-element-card-expand, fluid-card-fullscreen-morph,
  grid-to-list-layout-morph
- Interactive return and sheet presentation — split-screen-elastic-sheet,
  multi-detent-spring-sheet, contextual-quick-action-popover
- Native tab hosting and sliding selection — liquid-glass-floating-tabbar,
  morphing-search-filter-pill
- Indicators and tactile feedback — spring-star-rating-micro-pop,
  elastic-quantity-stepper, 3d-isometric-press-grid
- Numeric updates — 3d-drum-balance-pop-in
- Reviewed for timing only — dynamic-pill-toast-notification,
  hold-to-confirm-fill-button, send-paper-plane-micro-flight

JTMMotion and RailMotion share the iPhone timings. Group assignment uses the
folder as an iOS 18 zoom source and a top-trailing fallback on earlier systems.
The system owns context-menu lifts and native toolbar feedback. The iOS 26+
workspace keeps its native tab host with fixed button frames inside one glass
bar. The shared viewport adds its height to the page scroll range. Older systems use the stock
bar. Both retain selection haptics without custom page movement.
The custom segmented controls use a matched capsule. Native glass remains single-layer.

## Diagnosis

- The reproduced Edit → Back failure lost navigation state. The previous
  implementation cleared the sheet and selection before opening the editor.
  RailWorkspaceView.swift:1246 retains the source for an existing card.
  No device crash report or iPhone Edit/Back exception established a crash cause.
- A distinct simulator preview crash was verified before the baseline push.
  SwiftUICore/Environment+Objects.swift:34 trapped because JourneySummaryRow
  required AppLocalization at JourneyComponents.swift:471 outside the list host.
  JourneyListRow.swift:143 supplies it to the preview. Lines 85–90 also decouple
  map selection from the persistent card highlight on iPhone.
- The older Catalyst array trap at EditorRouteSection.swift:563 involved a
  different build. It does not establish an iPhone failure.

## Debug widget

The Debug-only overlay uses an isolated window, inspired by FLEX dac6130
and DebugSwift 9f9e091. No dependency or reference checkout ships in the app.
Open the bug button to see FPS, CPU per core, RSS, hitches and maximum frame
time. Logs filters by area and severity and exports the 512-event buffer as JSON.
RailEvents also emits OSLog entries for actions, navigation, menus, trips,
groups, persistence, networking and errors. Events omit user trip contents.
Triggers covers trips, detents, tabs, groups, reset and synthetic warnings/errors.
Reverse next trip requests close 90 ms into the next row opening. Modes controls
speed, row outlines and hit boxes. Reset leaves stored trips alone.

Each Debug card window records elapsed time, display-link callback count,
cadence over complete display intervals, worst wall-clock gap and gaps above
25 ms including setup and teardown. The live HUD separately counts hitches
against the active refresh period. A simulator callback is not a presented
hardware frame. Screen recording and the host's other jobs affect these numbers.

## Verification on iPhone 18 Pro Max Simulator

Debug and Release built with the existing pack-age and AppIntents warnings.
No debug panel, event or card meter symbols were found by strings in Release.
All seven TripPanelTests passed. Editing still emits an intermittent pre-existing
invalid-frame warning. The recorded five-cycle run saw 58–60 fps opening
and 60 fps closing. A close after editing measured 53 fps. A 99 ms interrupted
open reversed without waiting for expansion. Slow-swipe review confirmed the
title clears the stationary details before crossing them.

Three TripExpansionTests passed with unrelated test files excluded at build time.
The full RailMapTests target has stale references including RailDisplayNetwork
and RiddenRouteStore.routeEntries. The separate 60 Hz display probe recorded
44.10 fps on the first opening, 46.96 settling and 57.50 closing. Both warm
cycles measured 60 throughout. The cold settling gap reached 111 ms.
Sustained 60 fps, physical-device stability and every native menu remain unverified.

See [cold-opening results](REQUIREMENTS_AND_FIXES.md#cold-trip-opening-2026-12-17)
for the launch, mount and spring measurements and their limits.
