# RailMap iOS requirements and change record

Updated 2026-12-17. This record covers the JTM requests in this development
thread, including the three handoff briefs. Later corrections take precedence.
A requirement describes intended behavior. Implementation notes identify the
code or evidence behind a change. The verification section records gaps.

## Product and delivery constraints

- Support the iPhone and iPad layouts, including compact, medium, expanded and
  docked presentations. Keep iPhone portrait and the existing Dynamic Type
  range. Skip iPhone Duo testing for this pass. Preserve Mac Catalyst behavior
  when changing native iOS. Compare Trip interactions against the Mac app.
- Keep saved trips, groups, old file readers, public interfaces, CLI flags,
  schemas and platform branches compatible. Preserve error handling, ordering
  and state lifetimes during cleanup. Preserve unrelated working changes.
- Keep system blue, native glass where supported, translucent material on older
  systems, consistent shapes and accessible controls. Avoid unnecessary popups.
  Use [Stringers](https://github.com/komako-workshop/stringers) for SwiftUI
  references. The chosen direction was Flighty.
- Use normal user-facing import. The later desktop-control instruction permits
  built-in ChatGPT Computer Control only. Keep private trips, device identifiers,
  research checkouts, agent scratch files and build products out of GitHub.
- Before cleanup, back up only the iOS project on its own public GitHub branch.
  Use Sager1145 for repository writes. Review the newest PR and distinguish its
  app from earlier builds. Save a runnable Mac app to Downloads, check the icon
  and launch compatibility, and deploy requested iPhone builds over USB with
  devicectl. Verify the installed identity and build number.
- For larger changes, separate analysis, implementation, review and measurement.
  The user requested parallel worktrees, delegated Gemini tasks when available,
  and lead review, integration and testing. Keep other workloads running while
  measuring. The requested 23 simultaneous workers exceeded the available
  three worker slots. Gemini tasks covered tab navigation, HUD input routing
  and UI test proposals. Their scratch reports are excluded from publication.

## Demo import and rail data

**Requested outcome.** Import the 47 selected Transit Demo journeys into
Upcoming, beginning Narita Airport to Kasai, 29 Dec 2026 through 11 Jan 2027.
Use the Jan 3 Plan B and omit the Jan 7 alternatives. Keep the 286 sample
trips separate. The expected total of 333 applies only to that starting count.

1. Check the actual library and duplicates first. Open the JSON through the
   ordinary file importer, document handling, Open With, drag/drop or sharing.
   Reuse preview, validation, conflict handling and confirmation. Choose
   Append (追加), even if Replace All is initially selected. Never inject data,
   silently replace records or use a hidden importer. If manual confirmation
   is necessary, identify the exact remaining action.
2. Match the itinerary against the timetable, station IDs, N02 geometry and the
   app's railway database. Keep train type, number, service name, operator,
   dates, times, known platforms, station calls, physical line IDs and patterns.
   Include only the ridden segment. Leave unavailable facts unknown.
3. Check branches, transitions, direction, detours, legitimate reversals,
   through services, station order and stop/pass status. Keep conventional and
   Shinkansen corridors distinct. Use physical connections and distinguish a
   failed solve from a missing link. Fix confirmed defects in the app database
   as well as the import. Recompile existing sample trips.
4. Record each issue's train, segment, expected and observed route, reproduction,
   cause, proposed and applied fixes and retest. Verify dates, map paths,
   overnight display, counts, duplicates, responsiveness, Stats by region and
   persistence after reopening.

**Evidence boundary.** The supplied preflight reported 47 additions, no
replacements, renames or validation errors, 842 visits (494 stops and 348
passes), 795 sections and 443 of 447 solved checks. Four checks concerned
Hitachi 22 and Kagayaki 501/518. Those numbers describe the preflight.
The original import receipt and final four route results were unavailable in
this pass. Check the external transit-upcoming-20261215 evidence before any
repeat import. This publication made no changes to saved journeys.

## Trip lists, adding, groups and editing

- Keep History concise. Use shared row and date-divider styling in History and
  Upcoming. Allow train titles to wrap to two lines. Match station and time
  colors. Omit repetitive unknown-time text, show レ for a passing station
  even when timed, and show extended overnight hours as local time plus a
  day indicator. Translate English line suffixes as “Line”. Prefer available
  English station names and offer original or translated labels.
- Allow adding and importing into an existing or newly created group.
  Show “No groups” in an empty submenu. Keep group filters, membership,
  preview and editing separate. Put Groups beside Pencil instead of the dead
  Report action or a separate redundant row. Anchor the selector to its
  folder button. Animate the active group indicator and filtering in place.
  AddTripMenu and DataImportView share JourneyGroupDestinationFields and
  validate the destination. RailWorkspaceView uses JourneyDayDivider for
  date sections in the shared journey list.
- Keep the source list, selection and scroll position while opening a trip.
  Edit → Back returns to that Trip menu. Save, cancel, rapid close, deleting
  a trip, returning from notes and group changes must leave valid navigation.
  Keep search text attached to its field during panel drags.
- The iOS panel now retains its source during editing. JourneyListRow separates
  persistent map selection from the blue row highlight, matches the preview
  mask to the row and supplies localization to the preview. JourneyMenuView,
  JourneyGroupPicker, JourneySearchField, RideDetailView and TripTimeline own
  these surfaces. Note picking and English line labels were updated in
  [dd844a0](https://github.com/Sager1145/JTM-iOS-App/commit/dd844a0bae718719416e96c2225b88a317ebabd4).
  See [diagnosis and logging](DEBUG_ARCHITECTURE.md) for the verified missing
  environment crash and the separate navigation-state bug. No iPhone crash
  report established a fatal Edit/Back exception.

## Sharing and Stats

- Allow History only, Upcoming only or one group, plus regional filtering.
  Make all controls visible on tall screens. Keep the controls compact with
  native glass or blur and larger title and parenthetical subtitle fields.
- The selected list poster uses one portrait shape. Earlier alternate shapes,
  framed maps and a separate line table were superseded. Retain the full-bleed
  Apple map, route colors, top gradient, app icon and name, and a slight
  gradient at the ticket boundary. Remove the scale, heavy outlines and side
  gutters. Keep preview and export square-cornered. The original map request
  was 3:4. The final reference fixes the overall shape and preserves the
  ticket ratio. JourneyPoster uses a 540 × 1044 canvas at 4× and derives map
  height from the ticket and its equal insets.
- Draw all selected lines. Use smaller versions of the app's station dots
  and label major or endpoint stations once per name. Always retain start
  and end labels, including a shared origin and destination. Avoid a text
  listing of every trip. Handle missing terminal geometry without inventing
  coordinates.
- Reuse the Stats ticket at its original proportions, without stretching.
  The totals variant defaults to History or Upcoming. The station variant
  defaults to 乘车券, 乘車券, 乗車券 or Passenger Ticket. Keep the original pixel typeface, text size,
  Departure and Arrival captions in their original positions, and a pixel
  arrow between stations. Show rides, stops, distance and time below.
  Allow custom title and parenthetical text in all supported languages.
  For long names try compression, two lines, compressed two lines, then an
  ellipsis. The final square-corner request supersedes slight rounding.
- The reported Stats symptom was a persistent computing screen. Preserve the
  stock ticket and verify loading, regional changes and scrolling to Years.
  ShareCardBuilder and StatisticsDashboardContent use TicketFaceCard for
  consistent typography. ShareComposer, JourneyPoster, PassportCardStyle
  and MileageStatisticsStore
  are the main entry points. The earlier share and RailKit cleanup commit was
  [42a78ba](https://github.com/Sager1145/JTM-iOS-App/commit/42a78ba8bbbaca2eab0a98efcc6b953e389bdc05).
  A successful Stats fixture alone cannot establish the cause of every hang.

## Motion, chrome and hit testing

- A Trip expands from the actual row to the menu edges and shrinks back to
  the current row, including an interrupted close. Keep the list resident.
  Use the real expanded scroll view, actions and timeline behind the mask
  from the start. Avoid white panels, skeletons, timed tap delays, late button
  entrances, font swaps, border jumps and visible handoff frames.
- Early requests explored moving station lines, times and the arrow. The final
  moving elements are the logo, date and train name. Keep stations, times and
  arrow in the real detail layout. Preserve the measured source geometry,
  stable identities, natural fast start and long deceleration in both directions.
  The implemented smooth spring is documented in [motion notes](MOTION_AND_DEBUG_NOTES.md).
  Exact proprietary App Store timing has not been established.
- Use anchored menus, matching preview corners, immediate dismissal, interactive
  return and Reduce Motion. Keep tap targets at least 44 pt. The design brief
  specified 0.965 press scale, 0.16 s spring with 0.12 bounce, subtle highlight,
  selection feedback, sliding segmented capsules and monospaced numeric updates.
  Native controls retain their own feedback. The latest tab requirement forbids
  bounce, flip, lift and page movement, including on repeated switches.
- Preserve a stable hierarchy through opening, reversal and dismissal. From back
  to front it is canvas, content, moving hero, active chrome, dimmer, presented
  surfaces, Debug HUD. Covered chrome must leave hit testing. Present edge menus
  outside clipped rows. Keep invisible decoration and empty HUD areas passive.
  [Layer audit](LAYER_HIERARCHY_AUDIT.md) lists fixes and test evidence.
- Fix bottom clipping in the menu or scroll viewport that owns it. The Trip mask
  and list handoff extend through the home-indicator area together. Keep the
  last control scrollable above obstructions in Trip, Stats, Settings, Edit,
  Add, import, Groups, Share, utility menus, sheets, drawers and diagnostics.
  Respect the iPad dock boundary. Never fill the bottom with a dummy footer.
- **Bottom bar correction.** The floating capsule needs equal clearance from
  the panel sides and bottom on rounded phones. WorkspaceTabs reads the
  container inset and moves only the iOS 26+ fixed capsule down by the excess
  over the side margin. WorkspacePanelPage retains its scroll reservation.
  Earlier system tab bars and Catalyst remain separate. Keep the search field,
  panel detents, card spring and Edit return independent of this correction.

## Diagnostics and performance

- Diagnose with reproduction, crash reports and source locations. Distinguish
  a navigation failure, an endless computation and a crash. Keep structured
  logs for actions, navigation, menus, trips, groups, persistence, network and
  errors. Avoid user data in logs. Provide filtering and export.
- The Debug-only HUD uses a separate non-key window, live FPS, frame gaps,
  CPU and memory, event triggers, slow motion, mode switches, state inspection
  and hit-box outlines. Empty regions pass input through. Keep all debug hooks
  out of Release. [Debug architecture](DEBUG_ARCHITECTURE.md) records the
  FLEX and DebugSwift references, categories and 512-event buffer.
- Target stable 60 fps from the first cold tap and responsive high-refresh
  interaction. Measure launch, selection to spring, actual display-link cadence,
  close, reversal and settling separately. Inspect simulator video, intermediate
  frames and live accessibility trees. Exercise edge menus, tab switching,
  Edit → Back, scrolling and input immediately after dismissal with the HUD.
  If capture fails twice without new evidence, continue static review, builds
  and focused tests and record the visual gap.
- AppShell overlaps rail header loading with the datum probe and prioritizes
  branding. AppLocalization reuses the initial naming preferences. A visible
  JourneySummaryRow owns cancellable serialized preparation. TripCardMotion
  retains that job, including work in progress. RideDetailContent checks record
  identity, stop and section buffers, badge data, appearance, language and pending
  confirmation. It prepares visits, interval styling, overnight boundaries and
  operator labels off the UI thread. StationNameParts skips impossible bracket
  matches after exact lookup.
- [Cold measurements](#cold-trip-opening-2026-12-17)
  show a faster average launch and shorter selection wait. The first mount
  still stutters. Debug simulator timings do not establish Release device FPS.

## Organization, verification and release history

- Inventory folder sizes, dependencies, entry points, build manifests and test
  references before moving files. Separate reversible moves from deduplication.
  Remove unused RailKit implementations and stale build caches only after backup.
  Avoid changing public symbols, concurrency or error semantics to reduce size.
  [c5baef0](https://github.com/Sager1145/JTM-iOS-App/commit/c5baef070)
  is the pre-cleanup snapshot. TripTimeline now owns the timeline helpers.
  Utility menu code was consolidated and the diagnostics project, ownership
  data and source indexes were updated.
- Use focused native tests after changes and Debug and Release builds for
  platform checks. Keep deployment evidence distinct from simulator evidence.
  The earlier Release 0.2 build 7 was installed over USB and verified with
  devicectl. It predates the final bottom-bar correction.
- The requested [PR #2](https://github.com/Sager1145/JTM-iOS-App/pull/2)
  review covered revision 1b4e664 and repeated main-thread scans of journeys,
  names and lines. The PR remains open at publication. This push does not
  merge its branch.
- Both Downloads bundles, RailMap and RailMap - Smooth Motion, reported arm64
  version 0.2 build 3 and passed strict code-signature checks. Those checks
  cannot establish Finder icon or launch behavior on another Mac.
- Open items include an actual device cold-start trace, a sustained 60 fps
  first open, the original import and route receipts, the Mac Downloads
  launch check and exhaustive device, language and nested-menu coverage.
  Existing package timestamp warnings require separate data verification.

## Cold Trip opening, 2026-12-17

Debug, iPhone 18 Pro Max simulator, iOS 27.2. The TripPanelTests
testColdLaunchAndFirstTrip case launches History in a fresh process and
isolated store, filters the train-store sample for Haruka and taps the
first matching fixture. It checks for the real stop table and Edit.
XCTest measures three launches after one discarded iteration. The event
log includes all four first opens, including that first iteration.

| Measurement | Before | After |
| --- | --- | --- |
| Launch, ms | 3116, 2925, 2880 | 2884, 2866, 2878 |
| Selection to spring, ms | 290, 252, 271, 264 | 254, 233, 212, 204 |
| Opening display-link fps | 46, 52, 59, 57 | 48, 54, 58, 58 |
| Worst callback gap per open, ms | 149, 33, 32, 34 | 132, 32, 56, 48 |
| Gaps over 25 ms per open | 4, 1, 2, 3 | 3, 1, 2, 2 |

Selection and opening are separate RailEvents timestamps. The display
link begins at the spring, so its rate excludes the preceding wait.
XCTest waits for the row before tapping, allowing some preparation time.
The measurements exclude profiler runs. System caches were left intact.
Sustained 60 fps and physical-device timings remain unverified.

The focused Swift Testing run passed 25 tests across four suites twice,
including visible-row job ownership and interrupted return. Its separate
four-stop CardScene probe includes the first SwiftUI mount in a roughly
420 ms window. First opens reached 26.67 and 40.00 fps, with longest gaps
of 166.4 and 157.4 ms. The earlier four-stop reference measured 38.15 fps
and 127.3 ms. This probe shows no reliable first-mount improvement.
The optimized iPhone build was installed as RailMap 0.2 (7), confirmed
with devicectl, and left unopened.

## Bottom bar verification

On iOS 27.2, the iPhone 18 Pro Max simulator reported a 440 × 956 pt
window and the same tab frame at (16, 878), size 408 × 62 pt, on Upcoming,
History and Stats. This leaves 16 pt at both sides and below. The frame
remained unchanged at the end of the Stats scroll. Compact and medium
captures showed the same alignment relative to the rounded sheet.

The Debug TripPanelTests passed testTabSwitches, testStatisticsBottom,
testSettingsBottom and testTripMenuAndLastControl. The latter checks the
More menu, dismissal, the bottom control and return. These tests exercise
separate owners for the tab strip, scroll content and covering presentations.

Release 0.2 build 8 contains this correction. The local build used a build
number override, passed strict signature verification and was installed
over USB. The device app inventory confirmed build 8. Visual measurements
above are from the simulator. The app was left unopened on the phone.

## 2026-12-20 Mac 0.2 (9) regression work

- Replacement imports now show the number of affected journeys and require
  confirmation for the current review. A regression test verifies that a stale
  confirmation cannot authorize another replacement and that a 204-journey
  library survives a one-journey replacement followed by recovery.
- Timetable removal preserves subsequent edits. Search, route selection,
  regional packages, group controls, sharing and map updates received targeted
  changes. The scene close confirmation requires Catalyst 27 and Swift 6.4.
- Four selected Mac suites passed 45 tests. Another 21 selected package tests
  passed. The complete legacy native test target still references retired
  display types. The iPhone and iPad simulator zoom checks passed their 150 ms
  limit after the iPad retry. This does not establish sustained 60 or 120 Hz.
- Mac interactive automation, device timing and the complete manual matrix
  remain open. These results are partial and do not clear release.
- Measuring the whole tab surface outside the fixed bottom inset restored
  clearance for the location button at the half stop. The iPhone test also
  checks camera, viewport and geometry publications during sheet drags.
  Final display-link gaps for All Routes, User Trips and selected were
  33 / 88 / 49 ms on iPhone and 131 / 124 / 54 ms on iPad simulators.

### 2026-12-20 · Mac report follow-up and mobile motion retest

- Publish the first completed sample routes promptly, then batch the rest.
  Drop stale selected geometry on removals or route changes. On Catalyst,
  retry a stalled national-to-local fit only while the original camera intent
  and starting map rectangle still apply. An intervening pan takes priority.
- Keep the selected journey when returning from nested settings or a discarded
  edit. Retain the country and issue date for a single-country group poster.
  Show English line and operator labels and singular import error counts.
- The iPad accessibility hierarchy can expose the underlying trip before
  Groups closes. Check that Save disappears after both saves. The first run
  showed the editor still open. A focused repeat passed.
- Scoped Swift Testing runs passed 47 package checks and 48 Catalyst checks.
  Nine pinches per simulator met the existing 150 ms ceiling. Peak gaps in
  network, user and selected modes were 33/23/24 ms on iPhone and 129/71/36 ms
  on iPad. These exceed a 60 Hz frame budget. Interactive Mac automation was
  blocked by system authentication. Physical refresh rate, trackpad input,
  graceful restoration and the full interaction matrix remain unverified.
- A subsequent Mac check reproduced two more ignored fits, including a
  similar-scale pan from Macao to Osaka. Cover disjoint rectangles and
  large changes in either zoom direction. All 12 directed region pairs
  then framed the sampled route within the free area. A Tokyo camera
  command 571 ms into the fit retained control. These were app-control
  checks with substitute routes. The manual scenarios remain open.
- iPhone repeated Groups successfully. Two downward pulls and a background
  tap kept the card open. X returned to the original hittable row.

### 2026-12-20 · Motion and lifecycle review

- On Catalyst use scene closure confirmation where available. Older
  systems prevent closing the dirty window until Save or Cancel. Restore
  an open trip from the same store after a cold single-window launch.
  The isolated Osaka card survived termination and a fresh process.
- Replace the 800 ms jump on large regional fits with an interruptible
  display-link animation. Retarget after resize and stop for new input.
  Keep one muted Apple basemap and reuse covered trip geometry mid-pinch.
- Keep Groups modal to accessibility. The fixed iPhone tab bar registered
  zero drift and no hiding over 616 presentation-layer samples across five
  card cycles. Mask bounds and label scale have bidirectional native tests.
- Show the live card while preparing the share image. Preserve pinch and
  pan through the raster handoff, even for rounded long poster dimensions.
  Square journey exports use a fixed 1080 x 1080 canvas and columns for long
  routes. Dense square text shrinks. Portrait and Story keep a tall timeline.
  Disable interactive dismissal of the zoom cover so an inward pinch at
  minimum zoom cannot close it. Both simulators reached and bounced past
  each limit. Mac native tests passed 53 focused cases including both
  close-guard attachments on the current SDK and bitmap handoff.
- Submitted station-label rectangles had no intersections at the sampled
  checkpoints. Selected frames reported two endpoints and one trip.
  Peak display-link gaps in network / trips / selected mode were
  35.1 / 43.2 / 81.4 ms on iPhone and 100.5 / 122.7 / 107.0 ms on iPad.
  Host load varied substantially. The 150 ms limit is a regression check.
  Physical 60/120 Hz, native trackpad input and every manual case remain open.
- Catalyst pointer automation subsequently passed both cases on the signed
  isolated app. Right-click Journey information, open Sharing, inspect zoom
  bounds and return through both close controls. Cycle the dock through both
  stops twice and switch Stats to Upcoming. Use native menu items, toolbar
  buttons and clicks on Mac. All 12 directed regional camera checks passed
  after the animation change, comparing settled centers and distances with
  individual reference fits and requiring rendered vertices.
- Across focused retests 11 distinct iPhone, 8 iPad and 2 Mac UI cases
  passed. Final shared test changes passed on the iPad dock and both
  mobile Sharing previews. The complete legacy target remains unverified.

### 2026-12-20 · Railway overlay drift on Mac

- Reproduced a 1024 × 768 CAMetalLayer behind a 2048 × 1536 MTKView
  after the window changed from 1× to 2×. Synchronize both pixel sizes,
  use one display link and reject stale drawable sizes before submission.
- Catalyst passed the forced layer mismatch and projected station checks.
  Stats → Upcoming → History → Stats → History passed in Osaka Bay.
  After relaunch the sea point at 34.55, 135.25 hit no journeys and the
  Sakai probe hit three. A double tap on water returned an empty result.
- Before the final backing-layer correction, nine zoom samples per mobile
  simulator had station projection errors under 0.001 pt. iPad needed one
  retry for pacing. Peak gaps were 48.0 ms on iPhone and 102.0 ms on iPad.
  These comparisons check settled coordinates, not every presented pixel.

### 2026-12-20 · Mac motion QA follow-up

- Keep Groups beside Edit, return from editing to the selected trip and
  prevent background Add commands while the trip is open. Preserve recorded
  station names during catalog loading. Discarding a new draft restores the
  previous camera unless the reader moved it.
- Reserve list space in short windows, reposition draft endpoint labels
  before placing stops and apply railway categories to drawing and hit tests.
  Reuse compatible journey previews while a new export crop renders.
- With 201 sample journeys, discarding Taipei → Banqiao restored Osaka at
  the original zoom with unchanged journeys. The Sakai probe returned
  3 → 0 → 3 journeys as private railways were toggled off and on.
  A pointer regression covers Groups, Edit, Cancel, drag and X twice.

### 2026-12-20 — Saved journeys, workspace and map responsiveness

- Edit exposes Add station between the endpoints. With more than two
  recorded stops, choose a numbered gap first. Single-station search uses
  the recorded lines as hints and checks stop order. The per-gap section
  picker remains available for bulk insertion.
- Planned vias and recorded visits share the station action menu, picker
  and order checks. Recorded endpoints can also be replaced, extended or
  removed. Keep at least two visits and preserve clocks on the original
  visits when moving the start or end. Editing a station invalidates the
  old route sections and confirmation.
- Keep the native tab bar mounted. Scroll Stats under the bar and reserve
  clearance at the end. Remove the compact iPad search field from the
  accessibility tree until the panel opens.
- Restart the opening task for each trip motion instance. Bound the initial
  timeline wait to 150 ms so a pending load cannot strand the card.
- Prefetch Metal drawables off the main thread and discard stale sizes.
  Defer partial trip mesh publication while pinching with an existing mesh.
  Measure camera-to-submission delay separately from display link gaps.
- Scoped Catalyst checks covered close/reopen while loading, card return
  and Stats geometry. iPad zoom exceeded the 150 ms limit intermittently.
  Physical-device frame pacing and the full motion matrix remain unverified.
- Open trip cards from the tapped row in Upcoming, History, search,
  group members and the group picker. Capture each row's own date and
  labels even if the same trip appears twice. Statistics records supply
  their bounds. Only direct single-trip map picks keep the bottom slide.
- Keep the overlapping trips list mounted underneath the selected card.
  The card expands from the tapped candidate. Its X returns to the same
  scroll position. Only the chooser's own X returns to the previous panel.
- Keep the collapsed date visible. Move and scale one styled label per
  field in both directions. Stage late timeline results until the opening
  mask settles and retain the source until the return spring is removed.

### Shared menu glass

Use the same regular Liquid Glass for app-owned sheets, docked panels and
Share. A pushed page inherits its container's backdrop. Grouped forms and
lists use semantic row fills over the glass. Keep native menus and system
pickers system-managed. Respect Reduce Transparency and Increase Contrast.
Keep photo previews, tickets and exported images independent of menu styling.
