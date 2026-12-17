# RailMap iOS layer audit

Paths below are relative to ios/RailMap. Design/RailLayer.swift:5 defines local SwiftUI
sibling order. An overlay owns its own layout, native presentations escape
their originating scroll views, and a UIWindow has an independent level.

| Top to bottom | Owner and interaction |
| --- | --- |
| Debug HUD | Separate Debug window above app alerts. Only the visible panel or ball receives touches. |
| Presentations | Native sheets, context menus, alerts and popovers own dismissal. In-panel Edit, Details and Notes cover their parent. |
| Scrim | UIKit owns modal dimming and outside taps. Nonmodal map sheets keep the map available. |
| Chrome | The current host owns its header, pinned actions and tab bar. Covered list chrome stays behind the hero. |
| Hero | The same measured card owns both animation directions and the entire interactive return. |
| Content | Lists, group cards, reports, editor pages and scrollable timelines. |
| Canvas | MapKit, its full-viewport dimmer, noninteractive Metal routes and background decoration. |

## Findings and changes

- Workspace/WorkspaceTabs.swift:22–32. The glass bar inherited the full bottom
  safe area after moving into an inset. Move just the capsule by the excess
  over its side margin. Keep the menu scroll clearance and hero masks separate.
  See [measured frames](REQUIREMENTS_AND_FIXES.md#bottom-bar-verification).

- Journeys/RideSheet.swift:737,815,823 and Journeys/RideCard.swift:769.
  The inverse list mask reached the phone edge while the hero and its scroll
  mask stopped at the home-indicator inset. A 34-point strip clipped the body.
  Extend both sides of the handoff over the same area and keep native last-row
  clearance. The rounded iPad dock still bounds its own content.
- Journeys/RideSheet.swift:380,558,836 and Journeys/RideDetailView.swift:268.
  Press scaling changed the source frame, and the temporary layout was replaced
  at rest. Measure the unscaled row, mount the live page, wait for its visible
  timeline and reveal stationary content under the moving logo, date and title.
- Workspace/WorkspaceTabs.swift:19,103. Custom arrivals moved the whole page
  and the glass lens lifted icons. Keep the native page host, fix button frames
  on the iOS 26+ panel and remove covered buttons from accessibility while
  retaining their layout space.
- Workspace/WorkspacePanelPage.swift:55 and Workspace/BottomChrome.swift:68.
  TabView consumed the outer inset. Stats could stop with the last label
  under the bar. Include the shared strip height in the scroll range of
  the tab pages only. The expanded Trip is a sibling of the tab host.
- Journeys/JourneyGroupTripPicker.swift:240. The filter list reserved an extra
  compact tab band. Use the existing iOS host clearance.
- Journeys/RideSheet.swift:486 and JourneyComponents.swift:490. The return mask
  and overdue fill used a different radius from the pressed card and preview.
  All use the same continuous card corner on iPhone.
- Journeys/RideSheet.swift:647–727 and Workspace/RailWorkspaceView.swift:1153–1190.
  A mask alone left controls and the outer drag eligible during collapse.
  Gate hits and accessibility, exclude nested screens from drag initiation,
  clamp reversed swipes and maintain the hero tier until completion. The
  resident list already had an inverse mask. Keep it mounted and inert.
- Workspace/WorkspacePanelPage.swift:25,225–260 and Journeys/JourneyListRow.swift:121.
  An inverse mask hid History visually but its row still reported a hit behind
  the expanded trip. Propagate coverage into the native tabs and their rows.
- Journeys/RideSheet.swift:74–84 and JourneyEditor/AddTripMenu.swift:37.
  Edit could still be reached under its editor and Add Trip's container ID
  replaced the Cancel button ID. Contain the two accessibility subtrees.
- Journeys/JourneyGroupsPanel.swift:98–105, JourneyMenuView.swift:199,
  TripNotesCard.swift:326 and Workspace/RailWorkspaceView.swift:2254–2257.
  Transitioning peers had implicit order. Give detail and menu hosts stable
  priority and constrain offscreen group hits to the viewport.
- Workspace/BottomChrome.swift:329 and Design/RailLayer.swift:25.
  History and Groups titles drew together at two heights. Retire the entire
  outgoing heading and page together while animating the incoming content.
- Workspace/WorkspaceMapChrome.swift:44–83 and WorkspacePanelPage.swift:17–56 and RailWorkspaceView.swift:3627.
  Implicit sibling order let scrolling content compete with chrome. Keep floating controls and headers above their own canvas and scrolling
  peers. Measure the system bar only where it supplies the clearance.
- Design/GlassStyle.swift:58,78–82, DockedCard.swift:48, JourneyEditor/JourneyEditorView.swift:356
  and Statistics/StatisticsScopePicker.swift:155. Render masks and page slides
  could leave hit areas outside their visible bounds. Match the viewport or
  rounded dock and elevate pinned controls.
- Workspace/RailWorkspaceView.swift:322,1180,2984. Keyboard-only buttons had
  transparent frames in the touch tree. Retain shortcuts without pointer hits.
- Design/GlassStyle.swift:146, RouteLogoSquare.swift:183, Statistics/PassportCardStyle.swift:241,
  Sharing/ShareComposer.swift:201,425 and Import/DataManagerView.swift:94.
  Contrast strokes, borders, a backdrop and a busy indicator now pass taps through.
- Diagnostics/DevTools/DevToolsController.swift:126–156,193–215,267–296 and
  RailDebugPanel.swift:40–41. The rectangular HUD could intercept transparent
  corners and return focus to the wrong window. Restore the prior key window,
  use the drawn shape, preserve presented controls and apply scene insets once.
  A test caught a stale 46-point inset inside the 46-point ball during resizing.

## Preserved behavior

Workspace/BottomChrome.swift:533–538 disables the suspended sheet. Its
glass tab bar intentionally floats above scrolling rows. Journeys/JourneyListRow.swift:144–155
uses a system-hosted preview. RideSheet.swift:255–279 keeps badges passive.
Map/TripNoteAnnotationViews.swift:80 sets a MapKit-local priority only.
Catalyst ordering, existing matched IDs and trip persistence remain unchanged.

## December 17 simulator checks

- iPhone 18 Pro Max, iOS 27.2. In the expanded card capture, the white strip
  below the service panel went from 102 pixels to zero. The final disclosure
  was fully visible after scrolling. Tapping its screen center exposed Train ID.
  The last Stats label ended at 823 points, 37 points above the tab strip.
- Inspected opening, interruption, swipe return, tab changes, Edit and return,
  More, edge context menu, Groups, Add, Settings, Share and the Debug panel.
  The Groups check taps the displayed center and requires the assignment sheet.
  This avoids XCTest scrolling before the tap.
- iPad Pro 11-inch (M5). The title wrapped over two lines. Edit and Groups
  occupied adjacent 44-point controls. The stops table and return passed.
- The final focused run passed 25 tests across four suites. In the four-stop
  fixture the 60 Hz display-link probe measured 38.15 fps on first mount
  (127.3 ms maximum gap), 60 fps on two repeated opens and 60 fps on all three
  returns. This measures callback delivery including preparation.
  These checks do not establish a hardware frame rate or cover
  every presentation, locale, device or orientation. Duo was excluded.

## Earlier verification

iPhone 18 Pro Max simulator, iOS 27.2, portrait, seeded local journeys.
Debug and Release builds passed. Warning text matched prior builds (four
rail package timestamp warnings and skipped AppIntents metadata). Release
binary string inspection found none of the tested Debug HUD markers.

The focused run passed 4 unit tests and 8 UI tests. The unit run selected
LayerHitTests and TripExpansionTests with their sample fixture, excluding
unrelated test sources. A 60 Hz simulator measured 44 fps on first open,
55–56 fps on subsequent opens and 57–60 fps on close in the card fixture.
Those are display-link samples, not a guarantee of sustained 60 fps.

Reviewed XCUI trees and simulator captures for all tabs, expanded and
interrupted cards, Edit, Add Trip, edge context menu, group assignment,
group library, Share, Filter, utilities and HUD bounds. Mounted controls
can appear in raw snapshots. Tests require the covered row and Edit button
to be non-hittable and restored after dismissal. Reopening the non-key HUD
used a screen-coordinate tap and a visible panel assertion. Both HUD shapes
passed direct center, edge and transparent corner tests. The opening reversed
after 96 ms with neighboring cards behind the moving surface.

Scope excludes physical devices, a full unit suite and exhaustive interaction
with every possible data, alert and nested menu state.

Second pass on the same source passed all four repeated UI tests covering
interruption and edge menus, Edit return, header actions and Add Trip,
and expanded or collapsed HUD touch routing.
