# JTM RailMap · Mac Catalyst 0.2 (9) · Manual test plan

378 cases including 176 combinations and 23 shortcut checks. Each checkbox is for a fresh run. The companion HTML provides filters, result tracking and a Swift locator index.

## Run safely
- Target JTM RailMap 0.2 (9), Mac Catalyst Debug. Record actual build, macOS, locale, time zone, window dimensions and test library ID. Use the isolated launcher. Confirm the developer ball says isolated store. Never switch to Real store.
- Use a fresh disposable clone for imports, deletion, replacement, restore and Undo. Keep an independent copy. Confirm that the profile is still isolated after every relaunch. Do not reset a shared library. Restore appearance, language, map preferences, clipboard and permissions after testing.
- Use Skydive visibly in the foreground. Pause between actions, re-read the current accessibility tree after navigation, compare pointer and keyboard results and inspect state after asynchronous work settles. A click alone never proves success.
- Start with P0 for data loss, wrong geography and core workflows, then P1 for regular regressions and P2 for conditional or uncommon cases. Do not run an operation without its stated setup. Use Blocked for missing resources and N/A for unsupported controls. Never send private data or publish a share.
- For every actionable control try normal activation, disabled and empty state, repeat click, keyboard activation, Escape or Cancel and return. For settings reopen and restore. For writes compare record IDs and counts before, after and after relaunch. For readouts verify value and absence of an unintended action.
- For failures record case ID, first failing step, expected and observed outcome, frequency and a redacted telemetry reference. Repeat on a clean clone. Keep evidence and saved run results on the authorized external JTM Evidence volume only. A missing trace and a wrong UI result are separate defects.

## Fixtures and interpretation
- Mixed library uses past and upcoming rides, a repeated track, two groups with one shared member, an overnight journey, a pending route and one empty day. Use fixtures matching the stated records. 767A is Kumamoto to Kagoshima-Chuo, 1038M is Kansai Airport to Shin-Osaka. Change dates only in disposable copies.
- Fixture S contains three confirmed rides in one reporting period. JP1 is 100 km, JP2 is 200 km, TW1 is 50 km. Group A contains JP1 and TW1. These are example distances. If physical routes differ, substitute independently measured ride lengths and recompute sums. Never edit track coordinates to fit example totals.
- For layer tests separate network labels from journey annotations and Apple Maps base labels. Use a stable zoom with known visible examples first. For region tests record a baseline in each destination. For stats distinguish total mileage, unique coverage and the network denominator.
- Coverage is a manual plan based on current Swift sources and the Dec 19 findings. Earlier means a preceding development build. 9 means a prior observation on build 9. Observations cover only the detail stated. Every case starts Not run for a new session. Tests propose expected behavior where specifications are unclear. Confirm any disputed requirement before filing a defect.
- Locator references are a static index of Swift accessibility declarations and helper arguments, including repeated sites, debug fixtures, readouts and other-platform branches. Patterns use … for runtime values. Resolve expressions from the live tree. File locations are relative to ios. An identifier is not proof of an enabled Mac button.

## Index

- MAC-001 – MAC-013 · Workspace (13)
- KEY-001 – KEY-023 · Mac commands (23)
- LIST-001 – LIST-019 · Journeys & search (19)
- MAP-001 – MAP-018 · Map & railway data (18)
- EDIT-001 – EDIT-024 · Journey editor (24)
- NOTE-001 – NOTE-009 · Notes (9)
- GRP-001 – GRP-009 · Groups (9)
- STAT-001 – STAT-012 · Statistics (12)
- SHARE-001 – SHARE-009 · Share & export (9)
- DATA-001 – DATA-013 · Library & recovery (13)
- IMPORT-001 – IMPORT-012 · Timetable, scan & assisted entry (12)
- PREF-001 – PREF-009 · Settings & accessibility (9)
- DBG-001 – DBG-009 · Debug & telemetry (9)
- REG-001 – REG-024 · Region transitions (24)
- LAY-001 – LAY-016 · Network × journey layers (16)
- CAT-001 – CAT-016 · Ridden categories (16)
- DOT-001 – DOT-008 · Journey markers (8)
- CARD-001 – CARD-036 · Stats × sharing (36)
- LANG-001 – LANG-024 · Locale × appearance × size (24)
- DAY-001 – DAY-016 · Midnight × visibility (16)
- FIND-001 – FIND-016 · Search × date × camera (16)
- EDGE-001 – EDGE-013 · Data boundaries (13)
- FLOW-001 – FLOW-020 · Cross-feature workflows (20)
- STYLE-001 – STYLE-008 · Map style (8)
- DOC-001 – DOC-002 · Availability check (2)

## Workspace

- [ ] **MAC-001 · P0 · Launch & identity**<br>
  Setup — Isolated test library • windowed<br>
  Action — Launch using the isolated profile. Read the debug ball, version and inventory before editing.<br>
  Expected — Build 0.2 (9) or the recorded candidate. Isolated storage ID matches the intended profile. Stop on mismatch.<br>
  Prior observation — 9 · Isolated launch and signature checked

- [ ] **MAC-002 · P0 · Cold restart**<br>
  Setup — Isolated test library • windowed<br>
  Action — Select a synthetic record, relaunch using the same profile and search its ID.<br>
  Expected — Same record once, same notes, no unexpected sample reload.

- [ ] **MAC-003 · P1 · Empty state**<br>
  Setup — Empty disposable profile<br>
  Action — Open Upcoming, History and Stats on a fresh empty profile.<br>
  Expected — Counts are zero. No previous pins, divide-by-zero values or dead end. Add and import remain reachable.

- [ ] **MAC-004 · P1 · Panel size**<br>
  Setup — Isolated test library • windowed<br>
  Action — Cycle collapse, reopen and expand. Drag the divider where available.<br>
  Expected — Map controls remain reachable. Selected row and current tab survive.

- [ ] **MAC-005 · P1 · Tab round trip**<br>
  Setup — Isolated test library • windowed<br>
  Action — Scroll History halfway. Open Stats, Upcoming and History.<br>
  Expected — No duplicate stacks or stale overlays. Scroll position follows the app’s documented restoration rule.

- [ ] **MAC-006 · P0 · Modal return**<br>
  Setup — Isolated test library • windowed<br>
  Action — Open Settings, Data and Legend from a scrolled list in turn. Close each.<br>
  Expected — One dismissal returns to the same tab, query, date and record.

- [ ] **MAC-007 · P1 · Resize**<br>
  Setup — Isolated test library • windowed<br>
  Action — Resize to smallest allowed window, zoom window, enter and exit full screen.<br>
  Expected — Sidebar, bottom row, scale and floating controls remain fully usable.

- [ ] **MAC-008 · P1 · Window focus**<br>
  Setup — Isolated test library • windowed<br>
  Action — Switch away with a draft open. Return via Dock and type into the last focused field.<br>
  Expected — No lost changes, accidental commit or shortcut leakage to the map.

- [ ] **MAC-009 · P1 · File menu**<br>
  Setup — Isolated test library • windowed<br>
  Action — Inspect File in normal and full-screen modes.<br>
  Expected — New journey and window commands present. No unsupported document open, rename or move.<br>
  Prior observation — 9 · New journey and window commands only

- [ ] **MAC-010 · P1 · View menu**<br>
  Setup — Isolated test library • windowed<br>
  Action — Inspect View with debug ball expanded then collapsed.<br>
  Expected — One Zoom In and one Zoom Out. Search has the correct title and enabled state.<br>
  Prior observation — Earlier · one zoom pair

- [ ] **MAC-011 · P1 · Escape**<br>
  Setup — Isolated test library • windowed<br>
  Action — Open nested station search, type, then press Escape one step at a time.<br>
  Expected — Only the frontmost interaction closes. Unsaved changes cannot disappear silently.

- [ ] **MAC-012 · P0 · Close edited window**<br>
  Setup — Isolated test library • windowed<br>
  Action — Change a synthetic draft then request Close. Cancel any discard and reopen the editor.<br>
  Expected — Changes are retained or protected by explicit discard. No accidental save.

- [ ] **MAC-013 · P2 · Repeated activation**<br>
  Setup — Isolated test library • windowed<br>
  Action — Open a sheet, double-click Close, immediately reopen.<br>
  Expected — One sheet at a time. Second click cannot trigger the underlying button.


## Mac commands

- [ ] **KEY-001 · P1 · ⌘, Settings**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘, with the debug ball visible.<br>
  Expected — Settings opens once. Close returns to the prior workspace. Both paths agree.

- [ ] **KEY-002 · P1 · ⌘N New journey**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘N with the debug ball visible.<br>
  Expected — One fresh editor opens. Existing journey is unchanged. Both paths agree.

- [ ] **KEY-003 · P1 · ⌘F Search**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘F with the debug ball visible.<br>
  Expected — Search receives keyboard focus. Typing filters the current list. Both paths agree.

- [ ] **KEY-004 · P1 · ⌘+ Zoom in**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘+ with the debug ball visible.<br>
  Expected — Camera moves closer around the intended focus. Both paths agree.

- [ ] **KEY-005 · P1 · ⌘− Zoom out**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘− with the debug ball visible.<br>
  Expected — Camera pulls back without switching selection. Both paths agree.

- [ ] **KEY-006 · P1 · ⌥⌘S Panel**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⌘S with the debug ball visible.<br>
  Expected — Panel expands or collapses by one state. Both paths agree.

- [ ] **KEY-007 · P1 · ⇧⌘L Network**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⇧⌘L with the debug ball visible.<br>
  Expected — All railway lines visibility flips once. Both paths agree.

- [ ] **KEY-008 · P1 · ⌥⌘← Previous date**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⌘← with the debug ball visible.<br>
  Expected — Moves back one available date. Before the first returns to All. Both paths agree.

- [ ] **KEY-009 · P1 · ⌥⌘→ Next date**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⌘→ with the debug ball visible.<br>
  Expected — From All selects the first date. Last boundary stays valid. Both paths agree.

- [ ] **KEY-010 · P1 · ⇧⌘R Routes**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⇧⌘R with the debug ball visible.<br>
  Expected — Journey routes change visibility independently of the underlying network. Both paths agree.

- [ ] **KEY-011 · P1 · ⇧⌘P Stations**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⇧⌘P with the debug ball visible.<br>
  Expected — Network station dots toggle. Journey stop preferences are unchanged. Both paths agree.

- [ ] **KEY-012 · P1 · ⌥⇧⌘P Station names**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⇧⌘P with the debug ball visible.<br>
  Expected — Network names toggle without changing station-dot selection. Both paths agree.

- [ ] **KEY-013 · P1 · ⌥⌘L Map layers**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⌘L with the debug ball visible.<br>
  Expected — Layer controls open with current values. Both paths agree.

- [ ] **KEY-014 · P1 · ⌘0 North up**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌘0 with the debug ball visible.<br>
  Expected — Bearing returns to north. Zoom and focus stay stable. Both paths agree.

- [ ] **KEY-015 · P1 · ⇧⌘F Fit selection**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⇧⌘F with the debug ball visible.<br>
  Expected — Selected geometry fits the usable viewport. No selection causes no unrelated jump. Both paths agree.

- [ ] **KEY-016 · P1 · ⌥⇧⌘F Fit network**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⇧⌘F with the debug ball visible.<br>
  Expected — Active network fits without including a previously visited region. Both paths agree.

- [ ] **KEY-017 · P1 · ⌃⌘← Pan left**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌃⌘← with the debug ball visible.<br>
  Expected — Map viewpoint moves west without changing dates. Both paths agree.

- [ ] **KEY-018 · P1 · ⌃⌘→ Pan right**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌃⌘→ with the debug ball visible.<br>
  Expected — Map viewpoint moves east without changing dates. Both paths agree.

- [ ] **KEY-019 · P1 · ⌃⌘↑ Pan up**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌃⌘↑ with the debug ball visible.<br>
  Expected — Map viewpoint moves north without changing dates. Both paths agree.

- [ ] **KEY-020 · P1 · ⌃⌘↓ Pan down**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌃⌘↓ with the debug ball visible.<br>
  Expected — Map viewpoint moves south without changing dates. Both paths agree.

- [ ] **KEY-021 · P1 · ⇧⌘D Add date**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⇧⌘D with the debug ball visible.<br>
  Expected — Inspect availability in Upcoming and History. Enabled action starts date entry without inserting a blank ride. Both paths agree.

- [ ] **KEY-022 · P1 · ⌥⌘0 All dates**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⌘0 with the debug ball visible.<br>
  Expected — Date filter clears. Region and text search remain consistent. Both paths agree.

- [ ] **KEY-023 · P1 · ⌥⇧⌘D Selected date only**<br>
  Setup — Frontmost window • use a matching journey or date where needed<br>
  Action — Invoke the menu item, restore baseline, then use ⌥⇧⌘D with the debug ball visible.<br>
  Expected — Date-follow setting flips once and agrees with Layers. Both paths agree.


## Journeys & search

- [ ] **LIST-001 · P0 · Upcoming boundary**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Open Upcoming with one future, one past and one overdue unconfirmed trip.<br>
  Expected — Only eligible rows appear. Overdue state is distinguishable from a confirmed ride.

- [ ] **LIST-002 · P1 · History ordering**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Expand two days and inspect equal times. Repeat after relaunch.<br>
  Expected — Ordering is deterministic and matches the indicated sort. Record direction.

- [ ] **LIST-003 · P1 · Search by number**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Enter 767A, then 1038M.<br>
  Expected — Results switch from Kumamoto–Kagoshima-Chuo to Kansai Airport–Shin-Osaka on the sample fixture.<br>
  Prior observation — 9 · 767A and Haruka 38 names verified

- [ ] **LIST-004 · P1 · Script & suggestion**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Type はやぶさ, select Hayabusa suggestion, remove chip.<br>
  Expected — Matching list follows the active chip. Removal restores the prior query state.

- [ ] **LIST-005 · P1 · Empty result**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Search zzz-no-trip-913. Try Clear, switch lists and New journey in separate runs.<br>
  Expected — No stale matching row. Clear restores results. New editor remains cancellable.

- [ ] **LIST-006 · P0 · Async results**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Type Mishima → 846A → はるか38 quickly while routes load.<br>
  Expected — Last query wins in list and map. No stale selection or spinner.

- [ ] **LIST-007 · P1 · Region filter**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Select Japan, Taiwan, then All regions. Reopen the filter after each.<br>
  Expected — Current choice marked. Date labels localized. Counts match filtered records.

- [ ] **LIST-008 · P1 · Calendar filter**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Select a date with two rides then one with none. Clear date.<br>
  Expected — List, header, selected date and visible ride emphasis agree.

- [ ] **LIST-009 · P1 · Hide scope**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Hide by year, month and region separately. Use Show all after each.<br>
  Expected — Only targeted rides hidden. Show all restores visibility without duplicating records.

- [ ] **LIST-010 · P1 · Overdue action**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Confirm one overdue sample as ridden. Inspect Stats and History.<br>
  Expected — Moves once to History. Totals change once. Other pending trips remain.

- [ ] **LIST-011 · P0 · Detail transition**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Open はるか38号 from a scrolled list. Observe immediately, after drawing and after 30 s.<br>
  Expected — No previous-row bleed. Progress clears when geometry finishes or reports a specific failure.<br>
  Prior observation — Earlier · persistent progress not reproduced, timing open

- [ ] **LIST-012 · P0 · Detail buttons**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Use Edit, Add note and More separately via pointer and accessibility activation.<br>
  Expected — Only intended control responds. No pin, pan or underlying row activation.

- [ ] **LIST-013 · P1 · Stops**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Expand stops, show pass-throughs, inspect first, last and an intermediate station.<br>
  Expected — Correct order and platform. Empty passes explicitly explained. Geometry sections are distinct from station count.

- [ ] **LIST-014 · P1 · Overlapping rides**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Click coincident routes, choose second ride, dismiss chooser and open detail.<br>
  Expected — Correct ID, title and highlighted path. Dismissal does not select the first by default.

- [ ] **LIST-015 · P0 · Duplicate**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Duplicate a named ride. Compare original, selected copy, train number and count.<br>
  Expected — Exactly one new ID. Copy selected or clearly identified. No Copy suffix in service metadata.<br>
  Prior observation — Earlier · unique ID and service confirmed, detail focus needs repeat

- [ ] **LIST-016 · P0 · Delete cancel**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Request Delete on copy, inspect confirmation and cancel.<br>
  Expected — Destructive intent is clear. ID, notes, map and counts unchanged.

- [ ] **LIST-017 · P0 · Delete & Undo**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Delete the copy, press ⌘Z once, then inspect record and order.<br>
  Expected — Original copy ID, service, position, notes and memberships return once. No other record changes.<br>
  Prior observation — Earlier · 292 → 291 → 292 with same copy ID. Membership not checked

- [ ] **LIST-018 · P0 · Cancel edit**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Open 767A, change a field, cancel and discard.<br>
  Expected — Same 767A detail selected. Stored field unchanged.<br>
  Prior observation — Earlier · 767A retained

- [ ] **LIST-019 · P2 · Hidden control**<br>
  Setup — Mixed past and future records • All dates<br>
  Action — Inspect the accessibility tree above the second Upcoming row. Click across that row.<br>
  Expected — No invisible Cancel intercepts clicks. Row activates exactly once.<br>
  Prior observation — 9 · hidden Cancel absent from filtered list tree


## Map & railway data

- [ ] **MAP-001 · P0 · Taiwan overlay regression**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Frame Taipei Bannan Line. Immediately select 西留辺蘂 → 生田原 and fit the route. Wait 30 s, zoom and pan.<br>
  Expected — Hokkaido endpoints align with the base map. No Taiwan HSR, Taichung, Chiayi or old blue geometry reappears.<br>
  Prior observation — Earlier · Taipei to Hokkaido cleared old layer

- [ ] **MAP-002 · P0 · Osaka Loop north**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Trace Osaka → Tenma → Sakuranomiya → Kyobashi and Osaka → Fukushima → Noda. Reverse direction.<br>
  Expected — Each neighboring pair follows the correct JR track. No skipped station, false junction, shortcut or straight gap.<br>
  Prior observation — Earlier · north Osaka data corrected, rerun both directions

- [ ] **MAP-003 · P0 · Osaka interchange**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Inspect Osaka, Umeda and nearby private lines. Request route across unconnected tracks.<br>
  Expected — No inferred physical link from shared names, proximity or transfers. Unresolved sections are explicit.

- [ ] **MAP-004 · P0 · Station identity**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Compare same-name stations on different lines or regions. Open each station card and locate it.<br>
  Expected — Distinct codes and coordinates. Selection cannot jump to the similarly named station.

- [ ] **MAP-005 · P1 · Historical network**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Change era across a known closure. Toggle historical lines in the editor.<br>
  Expected — Current and historical availability follows the selected date. Existing saved stops stay identifiable.

- [ ] **MAP-006 · P0 · Route toggle**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Select 767A, switch off All Railways then Train Routes. Reverse order on restore.<br>
  Expected — Kagoshima-Chuo endpoint and ride labels disappear with the route. No stale dots.

- [ ] **MAP-007 · P1 · Network framing**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Use Show whole network after manually zooming. Disable framing and pan again.<br>
  Expected — Camera follows requested scope once. With framing off manual position is respected.

- [ ] **MAP-008 · P1 · Date follow**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Select a date with off-date rides. Toggle selected-date-only then dimming.<br>
  Expected — Excluded or dimmed rides follow active settings. Hit targets agree with visible content.

- [ ] **MAP-009 · P1 · Auto focus**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Disable auto-focus and search a single ride. Enable and repeat.<br>
  Expected — Off preserves camera. On fits intended ride without covering endpoints with the control bar.

- [ ] **MAP-010 · P1 · Station card**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Select a network dot. Open line detail, scroll stops, locate, then close.<br>
  Expected — Correct operator and stop order. Back navigation restores the station and map.

- [ ] **MAP-011 · P1 · Line chooser**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Open overlapping lines, choose each in turn, close without selecting.<br>
  Expected — Only picked railway is highlighted. Cancel leaves prior selection intact.

- [ ] **MAP-012 · P1 · Legend & data sources**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Open Legend in smallest and largest window. Scroll to final attribution, then close.<br>
  Expected — Readable categories, accessible links and Close. Panel uses available height.<br>
  Prior observation — 9 · expanded Legend opened

- [ ] **MAP-013 · P1 · Map gestures**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Pan, pinch, rotate, zoom rapidly, then reset north.<br>
  Expected — No tile seams, label ghosts or detached station dots after settling.

- [ ] **MAP-014 · P1 · Dimming**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Switch appearance mid-pan and highlight a route.<br>
  Expected — Dimming covers the viewport under rail graphics without tile bands or a separate flash.

- [ ] **MAP-015 · P0 · In-flight switch**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Select a long trip then a short one before tiles finish. Hide routes and wait.<br>
  Expected — Late completion cannot reinstate old path, banner, camera or labels.

- [ ] **MAP-016 · P2 · Offline**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — With a controlled offline fixture, open a previously viewed area and then a new one.<br>
  Expected — Bundled data remains usable. Missing base tiles or unavailable services do not hang the app.

- [ ] **MAP-017 · P2 · Location**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — With a permission test profile, choose deny, then allow on a separate run.<br>
  Expected — Denial explains recovery. Allowed state locates the test position. No automatic ride edit.

- [ ] **MAP-018 · P2 · External Maps**<br>
  Setup — Known Japan sample • network and routes on<br>
  Action — Inspect Open in Maps and the station share sheet. Cancel before sending.<br>
  Expected — Destination represents the selected station only. App returns to the same card.


## Journey editor

- [ ] **EDIT-001 · P0 · Create and review**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose date, time, stations, high-speed rail, はやぶさ. Compute, review and save once.<br>
  Expected — One ID, exact endpoints, type, service, date and duration. No duplicate on rapid second click.

- [ ] **EDIT-002 · P0 · Date confirmation**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Leave default date unconfirmed, inspect Next, then choose Use selected date.<br>
  Expected — Blocker identifies date confirmation. Only the date blocker clears.

- [ ] **EDIT-003 · P1 · Calendar**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Use previous and next month, select a leap day, enter a short date, press Return.<br>
  Expected — Valid date canonicalized. Invalid date cannot silently become another day.

- [ ] **EDIT-004 · P0 · Arrival Tab**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Enter 9:00 and 10:30. Press Tab, then Shift-Tab.<br>
  Expected — 09:00, 10:30 and 1h 30m. No navigation into Region. Check reverse focus order.<br>
  Prior observation — 9 · forward Tab stayed in editor, 09:00–10:30, 1h 30m

- [ ] **EDIT-005 · P1 · Actual times**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Add actual times, choose a time source, change arrival, then remove actuals.<br>
  Expected — Scheduled values preserved. Duration reflects selected basis and returns correctly.

- [ ] **EDIT-006 · P1 · Region menu**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose Taiwan with Japan endpoints already present, then return to Japan.<br>
  Expected — Incompatible stops cleared or visibly flagged. No mixed-region route saved silently.

- [ ] **EDIT-007 · P1 · Station picker**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Use one search field for 東北新幹線 東京. Try company, line, suggested filters and Clear.<br>
  Expected — Matches satisfy filters and show enough details to distinguish identical names.

- [ ] **EDIT-008 · P1 · Recent stations**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose a station, reopen search, clear recents, then search again.<br>
  Expected — Recent entry removed. Catalog station remains available.

- [ ] **EDIT-009 · P1 · Swap endpoints**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose distinct origin and destination, swap twice.<br>
  Expected — Direction, platforms and route proposals follow endpoints. Original order restored.

- [ ] **EDIT-010 · P1 · Via stops**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Add Ueno and Omiya, reorder, remove one, insert again.<br>
  Expected — Visible order and computed sections agree. No stale shortcut through a removed via.

- [ ] **EDIT-011 · P1 · Calls & passes**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Edit calls, fill passes and inspect automatic stops. Override one stop manually.<br>
  Expected — Manual value survives a compatible recomputation or is flagged before replacement.

- [ ] **EDIT-012 · P0 · Route selection**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Show possible routes, compare alternatives, preview on map, choose one and continue to Review.<br>
  Expected — Same selected path remains highlighted in Review. No unrelated route substitution.<br>
  Prior observation — Earlier · preview retained on Review

- [ ] **EDIT-013 · P1 · Section search**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Narrow one interval, switch corridor or branch and request other paths.<br>
  Expected — Alternatives affect intended interval. Endpoints and unaffected sections remain stable.

- [ ] **EDIT-014 · P0 · Repair**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Open a deliberately unresolved route. Compare Keep, Repair and Skip in separate drafts.<br>
  Expected — No invented link. Unresolved section remains identified. Existing stored ride survives cancellation.

- [ ] **EDIT-015 · P1 · Service suggestions**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Open Tokyo–Sendai suggestions and expand the full list.<br>
  Expected — Komachi, Hayabusa and Yamabiko distinguished from services that skip an endpoint.<br>
  Prior observation — Earlier · three suggestions observed

- [ ] **EDIT-016 · P0 · Round trip service**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose はやぶさ without a number. Save and reopen Edit.<br>
  Expected — Service field retains the name. Train number is separate. Category never displays raw highSpeed.<br>
  Prior observation — Earlier · name-only service reopened

- [ ] **EDIT-017 · P1 · Custom service**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Enter a Unicode name, number and bound-for destination. Change train type and back.<br>
  Expected — Manual fields survive or receive an explicit conflict warning. No duplicated translation.

- [ ] **EDIT-018 · P1 · Through service**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Add a leg, change its start and end, assign a second company and edit a shared stop.<br>
  Expected — Display legs join at intended station. Physical routing remains independently validated.

- [ ] **EDIT-019 · P1 · Line conflict**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Choose incompatible station line and track preference. Inspect conflict, correct and recompute.<br>
  Expected — Conflict points to the offending stop and clears only after a valid change.

- [ ] **EDIT-020 · P1 · Ticket details**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Enter ticket kind, seat class, seat, car, platform, vehicle E5, set, livery and consist length.<br>
  Expected — Reopen saved trip. Values remain in correct fields and leading letters or zeros survive where allowed.

- [ ] **EDIT-021 · P1 · Details by hand**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Open auto-fill, compare preview, switch to manual and edit one field.<br>
  Expected — Unaccepted suggestions do not overwrite manual values.

- [ ] **EDIT-022 · P1 · Advanced details**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Edit English number, section number, notes, visibility and color. Reset color.<br>
  Expected — Default color returns. Unrelated fields stay intact. Hidden data persists.

- [ ] **EDIT-023 · P0 · Ridden status**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Use tomorrow 18:00 in journey region. Inspect default then switch ridden off. Save and reopen.<br>
  Expected — Future trip defaults to unconfirmed and appears in Upcoming. Check stored switch independently.<br>
  Prior observation — Earlier · explicit Upcoming save persisted

- [ ] **EDIT-024 · P0 · Discard**<br>
  Setup — New journey • Japan • synthetic Tokyo → Sendai<br>
  Action — Change service and route, cancel, choose continue editing then discard.<br>
  Expected — First action retains draft. Second leaves original record, group and statistics unchanged.


## Notes

- [ ] **NOTE-001 · P0 · Add at station**<br>
  Setup — Saved test journey with solved route<br>
  Action — Open Add note from detail. Choose a station, category, text and time. Save and reopen.<br>
  Expected — Station anchor and content persist on the intended trip.<br>
  Prior observation — Earlier · station note saved

- [ ] **NOTE-002 · P0 · Place on route**<br>
  Setup — Saved test journey with solved route<br>
  Action — Choose map placement and move to a point between stops. Confirm.<br>
  Expected — Route stays visible and pickable. Anchor is on selected ride. No false route-missing banner.<br>
  Prior observation — Earlier · route placement persisted

- [ ] **NOTE-003 · P1 · Unsolved route**<br>
  Setup — Saved test journey with solved route<br>
  Action — Open note placement on a pending ride and try station fallback.<br>
  Expected — Honest pending state. Station note remains possible. No coordinate borrowed from another ride.

- [ ] **NOTE-004 · P1 · Change place**<br>
  Setup — Saved test journey with solved route<br>
  Action — Replace station anchor with route point. Cancel once, repeat and save.<br>
  Expected — Cancel preserves original. Save changes only this anchor.

- [ ] **NOTE-005 · P1 · Overnight note**<br>
  Setup — Saved test journey with solved route<br>
  Action — Select day 2, enter 00:05, switch No time on and off.<br>
  Expected — Day and time remain distinct. No date shift to day 1.

- [ ] **NOTE-006 · P1 · Text & category**<br>
  Setup — Saved test journey with solved route<br>
  Action — Paste multiline CJK, emoji and punctuation. Choose category suggestion and edit.<br>
  Expected — Text, line breaks and category survive reopen. No truncated editor actions.

- [ ] **NOTE-007 · P1 · Original stop**<br>
  Setup — Saved test journey with solved route<br>
  Action — Remove an anchored stop from a disposable trip and reopen note.<br>
  Expected — Original reference retained or explicitly unresolved. No silent reassignment.

- [ ] **NOTE-008 · P1 · Share note**<br>
  Setup — Saved test journey with solved route<br>
  Action — Open note share preview. Inspect content then cancel.<br>
  Expected — Only intended trip and note appear. No external transmission.

- [ ] **NOTE-009 · P0 · Delete note**<br>
  Setup — Saved test journey with solved route<br>
  Action — Cancel deletion, then confirm on the test note. Reopen the trip.<br>
  Expected — Only chosen note disappears. Ride, stops and other notes remain.


## Groups

- [ ] **GRP-001 · P1 · Empty name**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Try blank, spaces and line breaks.<br>
  Expected — Create visibly disabled. Return cannot create an empty group.<br>
  Prior observation — 9 · blank disabled Create

- [ ] **GRP-002 · P1 · Names**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Create Sky QA, attempt sky qa and padded duplicate, then a long Unicode name.<br>
  Expected — Normalized duplicate blocked. Limits communicated. Original preserved.

- [ ] **GRP-003 · P1 · Membership**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Add two rides by circles. Remove one and add it again.<br>
  Expected — Counts 0 → 2 → 1 → 2. One membership per selected ID.

- [ ] **GRP-004 · P1 · Filters**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Combine date, time window, station and region. Reset filters.<br>
  Expected — Results match intersection. Reset restores all candidates without editing membership.

- [ ] **GRP-005 · P1 · Map visibility**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Toggle group visibility, Solo, Clear solo and Show all.<br>
  Expected — Map and visibility labels agree. Parent tab preserved. No unexpected record deletion.<br>
  Prior observation — 9 · lines visible from Upcoming

- [ ] **GRP-006 · P1 · Move or remove**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Move one trip to another group. Remove membership there.<br>
  Expected — Membership changes as described. Original ride remains in the library.

- [ ] **GRP-007 · P1 · Group statistics**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Select group of two known rides. Compare total, operator split and stop count.<br>
  Expected — Only members counted. Rounding consistent with unrounded distance.

- [ ] **GRP-008 · P0 · Delete group**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Cancel then confirm deletion of a temporary group with shared members.<br>
  Expected — Group removed only. Other group, journeys and notes survive.

- [ ] **GRP-009 · P1 · Preview**<br>
  Setup — Two test rides in different months • empty test group<br>
  Action — Toggle candidate preview while switching between Groups and Trips.<br>
  Expected — Temporary visibility clears on exit. No persistent changes to unrelated rides.


## Statistics

- [ ] **STAT-001 · P0 · Totals**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Sum known ride distances including repeats. Compare ticket, debug summary and Journey list share.<br>
  Expected — All three use the same scoped total. Repeated track counts per ride.<br>
  Prior observation — Earlier · 288 rides, 19,976 km versus 9,781 unique

- [ ] **STAT-002 · P0 · Unique distance**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Ride one section twice in opposite directions. Compare coverage and total.<br>
  Expected — Total includes both traversals. Unique coverage counts common geometry once.

- [ ] **STAT-003 · P0 · Months**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Open Activity, select July and December, then clear.<br>
  Expected — All 12 months accessible. Headline equals scoped total. Peak month and count labeled separately.<br>
  Prior observation — 9 · total 288, July 200, December 24

- [ ] **STAT-004 · P1 · Year & scale**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Switch year, month and available scales. Change group during loading.<br>
  Expected — Only current group and year contribute. Empty intervals show zero or clear empty states.

- [ ] **STAT-005 · P1 · Calendar**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Use previous, next, day selection and Clear across December–January.<br>
  Expected — Correct year and day. Clear restores previous broader scope.

- [ ] **STAT-006 · P0 · Network totals**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Compare Japan only and All regions. Inspect category definitions and overlaps.<br>
  Expected — Only disjoint categories reconcile by simple sum. Foreign network km never enter Japan-only denominator.<br>
  Prior observation — Earlier · Japan 27,338 vs all 29,455 km

- [ ] **STAT-007 · P0 · Coverage precision**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Use a fixture missing a short known section. Inspect exact numerator and denominator before rounding.<br>
  Expected — A rounded 100% cannot be treated as proof of complete coverage. Missing section remains identifiable.

- [ ] **STAT-008 · P1 · Rankings**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Change metric, expand, inspect row 8 and last row, select Tokyo ↔ Omiya.<br>
  Expected — Labels localized consistently. Last row clickable above tabs. Ties stable.<br>
  Prior observation — 9 · Tokyo and Omiya in English

- [ ] **STAT-009 · P1 · Journey records**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Open shortest, longest and duration records. Return to the panel.<br>
  Expected — Correct contributing journey and units. Prior report and scroll preserved.

- [ ] **STAT-010 · P1 · Pending inclusion**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Toggle Show unconfirmed. Compare pending, ridden and unsolved records.<br>
  Expected — Only allowed records contribute. Missing distance is never invented.

- [ ] **STAT-011 · P1 · Issue date**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Compare all-region ticket to Japan clock, then a region-specific ticket to local service time.<br>
  Expected — Issue date follows statistics reference clock even when device date differs.<br>
  Prior observation — 9 · all-region issue date used Japan time

- [ ] **STAT-012 · P1 · Retry**<br>
  Setup — Known fixture with repeated tracks, two groups and a December trip<br>
  Action — Use a controlled data-load failure. Retry after data becomes available.<br>
  Expected — No previous report labeled as new scope. One successful refresh clears error.


## Share & export

- [ ] **SHARE-001 · P0 · Scope continuity**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Open two-ride group statistics. Switch to Journey list and back.<br>
  Expected — Group title, IDs, count and distance persist. No History-wide substitution.<br>
  Prior observation — Earlier · group retained

- [ ] **SHARE-002 · P1 · Region picker**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Select one region, then All. Compare preview and ticket.<br>
  Expected — Only matching rides drawn. No previous-region label residue.

- [ ] **SHARE-003 · P1 · Ticket options**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Switch Totals and Stations, edit custom title and note, reset if offered.<br>
  Expected — Text fits. Ticket contents follow selected mode. No edits to journey records.

- [ ] **SHARE-004 · P1 · Name mode**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Switch original and translated station names with long CJK names.<br>
  Expected — Only preview labeling changes. No duplicated station or raw IDs.

- [ ] **SHARE-005 · P1 · Network and stops**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Toggle line names, network and stop density one at a time where available.<br>
  Expected — Preview refreshes each layer independently. No accidental global settings change.

- [ ] **SHARE-006 · P0 · Shape persistence**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Choose Square. Close and reopen same composer. Repeat with Portrait and Story.<br>
  Expected — Aspect and selected segment agree after reopen. Square 1080 × 1080 and Story 1080 × 1920 on the build 9 stats fixture.<br>
  Prior observation — 9 · Square persisted, Story restored

- [ ] **SHARE-007 · P1 · Look persistence**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Choose Light, close, reopen, select Dark and repeat.<br>
  Expected — Preview and selected Look agree. Restore initial preference.<br>
  Prior observation — 9 · Light persisted, Dark restored

- [ ] **SHARE-008 · P0 · Export boundary**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Open system share sheet, inspect file type and cancel. In an approved test destination save a synthetic PNG and reopen.<br>
  Expected — Cancel sends nothing. Local image dimensions match preview and is not blank or cropped.

- [ ] **SHARE-009 · P1 · Rapid rendering**<br>
  Setup — Preview only • use fictitious data<br>
  Action — Switch shape, look and region during rendering. Wait for Share image to enable.<br>
  Expected — Only final preview is exported. No stale image or permanent disabled button.


## Library & recovery

- [ ] **DATA-001 · P0 · Export and reopen**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Export synthetic JSON, inspect schema_version and trains, import to another empty isolated profile.<br>
  Expected — IDs, coordinates, service, groups, notes and times round-trip. Report any excluded fields.

- [ ] **DATA-002 · P1 · Copy JSON**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Copy synthetic export, paste into import text, validate and cancel.<br>
  Expected — Text parses. Validation alone writes nothing. Restore test clipboard.

- [ ] **DATA-003 · P1 · File picker cancel**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Choose Import from file, dismiss picker and return to list.<br>
  Expected — No changed totals, selection or recovery backup.

- [ ] **DATA-004 · P0 · Append**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Validate a known new record, review count and commit once.<br>
  Expected — Exactly one new ID. Existing records untouched. Reopen confirms persistence.

- [ ] **DATA-005 · P0 · Replacement**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Cancel Replace, then confirm on throwaway clone. Inspect backup reason, timestamp and count.<br>
  Expected — Cancel does nothing. Confirm leaves only intended content and recoverable previous set.

- [ ] **DATA-006 · P0 · Restore recovery backup**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Restore previous set on clone. Inspect counts, IDs, notes, groups and backup card.<br>
  Expected — Expected records restored once. Consumed backup no longer offered.

- [ ] **DATA-007 · P1 · Discard backup**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Cancel discard first, then discard a throwaway recovery copy.<br>
  Expected — Only backup changes. Active inventory stays identical.

- [ ] **DATA-008 · P1 · Sample add**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Add a sample set twice. Inspect duplicate warning and final IDs.<br>
  Expected — Repeat is prevented or explicitly resolves collisions. No silent loss of user-created test rows.

- [ ] **DATA-009 · P1 · Sample replace and remove**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Replace with sample, create a manual test ride, remove samples.<br>
  Expected — Only intended sample records removed. Manual entry survives.

- [ ] **DATA-010 · P1 · Reload & stop**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Start Reload all, observe progress, stop midway, reopen and retry.<br>
  Expected — No duplicate inventory or lost notes. Incomplete state explained. Retry finishes.

- [ ] **DATA-011 · P0 · Delete all**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Expand Danger zone, cancel once, then confirm Delete all on disposable clone. Relaunch and restore.<br>
  Expected — Zero rides persists after relaunch. No sample auto-reload. Recovery restores expected data.

- [ ] **DATA-012 · P1 · Unreadable records**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — Use a prepared invalid record among valid rows. Inspect unreadable recovery and cancel deletion before confirming.<br>
  Expected — Only stated affected records removed. Valid records still load.

- [ ] **DATA-013 · P2 · Saved-store removal**<br>
  Setup — DISPOSABLE throwaway clone only • export and count first<br>
  Action — If offered, compare Delete saved rides with Delete all on separate clones.<br>
  Expected — Remaining-source behavior follows confirmation. Record absent control as unavailable.


## Timetable, scan & assisted entry

- [ ] **IMPORT-001 · P1 · Timetable**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Choose Japan, search by date, service and number. Open details and inspect symbols and every stop.<br>
  Expected — Date, company, bound-for station and stop times match fixture.

- [ ] **IMPORT-002 · P1 · Timetable filters**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Apply company, line and historic service filters. Enter impossible combination then clear.<br>
  Expected — No false match. Clear restores available services.

- [ ] **IMPORT-003 · P0 · Use timetable**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Apply result to draft, change one call, then remove timetable.<br>
  Expected — No silent overwrite of manual edits. Auto-filled stops marked. No duplicate calls.

- [ ] **IMPORT-004 · P1 · Out of scope**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Switch from Japan to Taiwan during matching.<br>
  Expected — Japan-only limitation explained. Stale Japan results cannot overwrite draft.

- [ ] **IMPORT-005 · P1 · Offline research**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Start lookup in controlled offline mode. Cancel sign-in if offered.<br>
  Expected — Recoverable state. No credential required for manual entry. No fabricated train.

- [ ] **IMPORT-006 · P1 · Ticket file**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Choose a synthetic legible ticket image. Compare OCR text and edit a wrong digit before accepting.<br>
  Expected — Fields match corrected input. No save until confirmation.

- [ ] **IMPORT-007 · P1 · Scan permission**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Open Camera on unsupported or denied test profile, then choose Photos and cancel.<br>
  Expected — Disabled or absent camera documented. No crash or private images opened.

- [ ] **IMPORT-008 · P1 · Transfer guide**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Use a synthetic multi-leg screenshot via file and photos separately.<br>
  Expected — Legs in order. Review highlights uncertain times and station mapping.

- [ ] **IMPORT-009 · P1 · Save retry**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Use a controlled failed save after review. Retry once after restoring write access.<br>
  Expected — Draft retained. One committed record per accepted leg.

- [ ] **IMPORT-010 · P1 · AI response**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Paste a prepared fictitious completion, preview Keep remarks on and off, then apply to draft.<br>
  Expected — Preview matches applied fields. No hidden overwrite or external request.

- [ ] **IMPORT-011 · P1 · AI malformed**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — Use a truncated answer with inconsistent times. Cancel sign-in or extraction.<br>
  Expected — Invalid content identified. Existing manual draft unchanged.

- [ ] **IMPORT-012 · P2 · Live services**<br>
  Setup — Synthetic fixture • no private tickets or external submission<br>
  Action — With a dedicated authorized test account only, compare a known online train with a fixed reference.<br>
  Expected — Date and stop sequence match. Record offline or authentication blocks separately.


## Settings & accessibility

- [ ] **PREF-001 · P0 · System theme**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — On dark macOS select Light then System without closing Settings.<br>
  Expected — Open sheet and workspace both turn dark. Reopen retains System.<br>
  Prior observation — 9 · open sheet returned to dark

- [ ] **PREF-002 · P1 · Translations**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Toggle Show translations for はやぶさ. Inspect list, editor and share.<br>
  Expected — Readable translation without changing original stored number.

- [ ] **PREF-003 · P1 · Reading options**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Toggle kana, romaji, Chinese names and country codes independently.<br>
  Expected — Correct secondary text. No clipped station codes or duplicate names.

- [ ] **PREF-004 · P1 · Map style reset**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Record custom style, choose Reset, cancel, then confirm in a controlled profile.<br>
  Expected — Cancel preserves settings. Confirm restores documented display defaults only. Language, theme and journeys survive.

- [ ] **PREF-005 · P1 · Diagnostics**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Open Diagnostics, read renderer and version, return to Settings.<br>
  Expected — Build corresponds to tested binary. No navigation reset or library mutation.

- [ ] **PREF-006 · P1 · Keyboard only**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Tab and reverse through search, filters, editor and modal Close. Use Space or Return on focused controls.<br>
  Expected — Visible focus, predictable order, no focus trap or unexpected navigation.

- [ ] **PREF-007 · P1 · VoiceOver**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Navigate a journey, map toggle, note, filter and disabled Save by accessible name.<br>
  Expected — Each actionable target has a meaningful role, name, value and state. No duplicate hidden hit areas.

- [ ] **PREF-008 · P1 · Reduce Motion**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Turn on Reduce Motion in dedicated test session. Navigate map, editor and stats.<br>
  Expected — Essential status remains legible without large transition effects.

- [ ] **PREF-009 · P1 · Typography**<br>
  Setup — Snapshot global preferences before changing them<br>
  Action — Inspect supported xSmall and xLarge in smallest window including long station names.<br>
  Expected — Text remains usable. Last row scrolls above floating bar. Debug panels obey same size limits.


## Debug & telemetry

- [ ] **DBG-001 · P0 · Ball focus**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Expand and collapse developer ball. Refocus main window and invoke ⌘F.<br>
  Expected — Ball handles its own click. Main window regains shortcuts. Underlying map untouched.

- [ ] **DBG-002 · P1 · Storage banner**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Compare displayed isolated marker and direct state storage ID before and after relaunch.<br>
  Expected — Same isolated ID. No real-library switch.

- [ ] **DBG-003 · P0 · Action trace**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — For each primary control compare timestamp, screen, action identifier, before and after state with visible result.<br>
  Expected — One logical action correlated with correct screen and record. Record missing or duplicate telemetry separately.

- [ ] **DBG-004 · P1 · Disabled trace**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Attempt disabled Save and empty-group Create. Inspect trace and inventory.<br>
  Expected — No success event or write. Any blocked-action trace reflects rejection.

- [ ] **DBG-005 · P1 · Debug levels**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Use Test warning and Test error. Filter by area and level. Clear filters.<br>
  Expected — Only matching entries shown. Original ordering and severity preserved.

- [ ] **DBG-006 · P1 · Inspector**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Open Inspect app state, navigate Back to modes and reset temporary modes.<br>
  Expected — Reported screen and selection match UI. No ride edits.

- [ ] **DBG-007 · P1 · Console**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Using synthetic data only, inspect local JSON export, cancel, clear temporary console.<br>
  Expected — Clear affects console only. No raw personal text or credentials in output.

- [ ] **DBG-008 · P2 · Signposts**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Start a known navigation, inspect timings, reset signposts.<br>
  Expected — Measurements reset independently of library and preferences.

- [ ] **DBG-009 · P2 · Release boundary**<br>
  Setup — Debug build only • isolated profile • never select Real store<br>
  Action — Compare with a Release build when available.<br>
  Expected — Debug ball, test triggers and debug-only control channel unavailable.


## Region transitions

- [ ] **REG-001 · P0 · Japan → Fast · Taiwan**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-002 · P0 · Japan → Warm · Taiwan**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-003 · P0 · Japan → Fast · Hong Kong**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-004 · P0 · Japan → Warm · Hong Kong**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-005 · P0 · Japan → Fast · Macao**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-006 · P0 · Japan → Warm · Macao**<br>
  Setup — Start Japan · Hokkaido / 西留辺蘂 → 生田原. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Japan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-007 · P0 · Taiwan → Fast · Japan**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-008 · P0 · Taiwan → Warm · Japan**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-009 · P0 · Taiwan → Fast · Hong Kong**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-010 · P0 · Taiwan → Warm · Hong Kong**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-011 · P0 · Taiwan → Fast · Macao**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-012 · P0 · Taiwan → Warm · Macao**<br>
  Setup — Start Taiwan · Taipei / Bannan Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Taiwan fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-013 · P0 · Hong Kong → Fast · Japan**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-014 · P0 · Hong Kong → Warm · Japan**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-015 · P0 · Hong Kong → Fast · Taiwan**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-016 · P0 · Hong Kong → Warm · Taiwan**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-017 · P0 · Hong Kong → Fast · Macao**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-018 · P0 · Hong Kong → Warm · Macao**<br>
  Setup — Start Hong Kong · MTR / Island Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Macao · LRT / Taipa Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Hong Kong fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-019 · P0 · Macao → Fast · Japan**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-020 · P0 · Macao → Warm · Japan**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Japan · Hokkaido / 西留辺蘂 → 生田原. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-021 · P0 · Macao → Fast · Taiwan**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-022 · P0 · Macao → Warm · Taiwan**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Taiwan · Taipei / Bannan Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-023 · P0 · Macao → Fast · Hong Kong**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — While tiles are loading, immediately select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.

- [ ] **REG-024 · P0 · Macao → Warm · Hong Kong**<br>
  Setup — Start Macao · LRT / Taipa Line. Use isolated records for both regions. Hide unrelated rides.<br>
  Action — After labels settle, zoom in twice, then select Hong Kong · MTR / Island Line. Fit, pan and wait 30 s.<br>
  Expected — Only destination geometry and names at destination coordinates. No Macao fragments after redraw. Active route, card and hit test agree.


## Network × journey layers

- [ ] **LAY-001 · P1 · network OFF · routes OFF · network dots OFF · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes OFF · network dots OFF · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. No ride geometry or orphan ride labels.

- [ ] **LAY-002 · P1 · network ON · routes OFF · network dots OFF · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes OFF · network dots OFF · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots absent. No network names. No ride geometry or orphan ride labels.

- [ ] **LAY-003 · P1 · network OFF · routes ON · network dots OFF · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes ON · network dots OFF · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. Journey geometry visible.

- [ ] **LAY-004 · P1 · network ON · routes ON · network dots OFF · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes ON · network dots OFF · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots absent. No network names. Journey geometry visible.

- [ ] **LAY-005 · P1 · network OFF · routes OFF · network dots ON · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes OFF · network dots ON · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. No ride geometry or orphan ride labels.

- [ ] **LAY-006 · P1 · network ON · routes OFF · network dots ON · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes OFF · network dots ON · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots visible. No network names. No ride geometry or orphan ride labels.

- [ ] **LAY-007 · P1 · network OFF · routes ON · network dots ON · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes ON · network dots ON · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. Journey geometry visible.

- [ ] **LAY-008 · P1 · network ON · routes ON · network dots ON · network names OFF**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes ON · network dots ON · network names OFF. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots visible. No network names. Journey geometry visible.

- [ ] **LAY-009 · P1 · network OFF · routes OFF · network dots OFF · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes OFF · network dots OFF · network names ON. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. No ride geometry or orphan ride labels.

- [ ] **LAY-010 · P1 · network ON · routes OFF · network dots OFF · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes OFF · network dots OFF · network names ON. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots absent. Names eligible where zoom and collision rules permit. No ride geometry or orphan ride labels.

- [ ] **LAY-011 · P1 · network OFF · routes ON · network dots OFF · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes ON · network dots OFF · network names ON. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. Journey geometry visible.

- [ ] **LAY-012 · P1 · network ON · routes ON · network dots OFF · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes ON · network dots OFF · network names ON. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots absent. Names eligible where zoom and collision rules permit. Journey geometry visible.

- [ ] **LAY-013 · P1 · network OFF · routes OFF · network dots ON · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes OFF · network dots ON · network names ON. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. No ride geometry or orphan ride labels.

- [ ] **LAY-014 · P1 · network ON · routes OFF · network dots ON · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes OFF · network dots ON · network names ON. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots visible. Names eligible where zoom and collision rules permit. No ride geometry or orphan ride labels.

- [ ] **LAY-015 · P1 · network OFF · routes ON · network dots ON · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network OFF · routes ON · network dots ON · network names ON. Zoom one level and reopen Layers.<br>
  Expected — No network lines, dots or names even if suboptions remain checked. Journey geometry visible.

- [ ] **LAY-016 · P1 · network ON · routes ON · network dots ON · network names ON**<br>
  Setup — One selected 767A, all categories enabled. Set network children before hiding parent. Inspect away from ride stops.<br>
  Action — Set network ON · routes ON · network dots ON · network names ON. Zoom one level and reopen Layers.<br>
  Expected — Network lines visible. Dots visible. Names eligible where zoom and collision rules permit. Journey geometry visible.


## Ridden categories

- [ ] **CAT-001 · P1 · Categories · none**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional OFF · Subway OFF · Private / other OFF. Switch to another tab and back.<br>
  Expected — No categorized journey geometry remains. Library and mileage unchanged.

- [ ] **CAT-002 · P1 · Categories · Shinkansen**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional OFF · Subway OFF · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen. Library and mileage unchanged.

- [ ] **CAT-003 · P1 · Categories · JR conventional**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional ON · Subway OFF · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: JR conventional. Library and mileage unchanged.

- [ ] **CAT-004 · P1 · Categories · Shinkansen + JR conventional**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional ON · Subway OFF · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, JR conventional. Library and mileage unchanged.

- [ ] **CAT-005 · P1 · Categories · Subway**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional OFF · Subway ON · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Subway. Library and mileage unchanged.

- [ ] **CAT-006 · P1 · Categories · Shinkansen + Subway**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional OFF · Subway ON · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, Subway. Library and mileage unchanged.

- [ ] **CAT-007 · P1 · Categories · JR conventional + Subway**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional ON · Subway ON · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: JR conventional, Subway. Library and mileage unchanged.

- [ ] **CAT-008 · P1 · Categories · Shinkansen + JR conventional + Subway**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional ON · Subway ON · Private / other OFF. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, JR conventional, Subway. Library and mileage unchanged.

- [ ] **CAT-009 · P1 · Categories · Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional OFF · Subway OFF · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Private / other. Library and mileage unchanged.

- [ ] **CAT-010 · P1 · Categories · Shinkansen + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional OFF · Subway OFF · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, Private / other. Library and mileage unchanged.

- [ ] **CAT-011 · P1 · Categories · JR conventional + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional ON · Subway OFF · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: JR conventional, Private / other. Library and mileage unchanged.

- [ ] **CAT-012 · P1 · Categories · Shinkansen + JR conventional + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional ON · Subway OFF · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, JR conventional, Private / other. Library and mileage unchanged.

- [ ] **CAT-013 · P1 · Categories · Subway + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional OFF · Subway ON · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Subway, Private / other. Library and mileage unchanged.

- [ ] **CAT-014 · P1 · Categories · Shinkansen + Subway + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional OFF · Subway ON · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, Subway, Private / other. Library and mileage unchanged.

- [ ] **CAT-015 · P1 · Categories · JR conventional + Subway + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen OFF · JR conventional ON · Subway ON · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: JR conventional, Subway, Private / other. Library and mileage unchanged.

- [ ] **CAT-016 · P1 · Categories · Shinkansen + JR conventional + Subway + Private / other**<br>
  Setup — Japan • one distinct solved single-category ride per switch • network off, routes on<br>
  Action — Set Shinkansen ON · JR conventional ON · Subway ON · Private / other ON. Switch to another tab and back.<br>
  Expected — Only these isolated ride categories appear: Shinkansen, JR conventional, Subway, Private / other. Library and mileage unchanged.


## Journey markers

- [ ] **DOT-001 · P1 · Stops off · terminals off · passes off**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate OFF · terminals OFF · passes OFF. Fit, then zoom in.<br>
  Expected — No call markers. No endpoint markers. No pass markers. Route line intact.

- [ ] **DOT-002 · P1 · Stops on · terminals off · passes off**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate ON · terminals OFF · passes OFF. Fit, then zoom in.<br>
  Expected — Call markers visible. No endpoint markers. No pass markers. Route line intact.

- [ ] **DOT-003 · P1 · Stops off · terminals on · passes off**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate OFF · terminals ON · passes OFF. Fit, then zoom in.<br>
  Expected — No call markers. Endpoints visible. No pass markers. Route line intact.

- [ ] **DOT-004 · P1 · Stops on · terminals on · passes off**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate ON · terminals ON · passes OFF. Fit, then zoom in.<br>
  Expected — Call markers visible. Endpoints visible. No pass markers. Route line intact.

- [ ] **DOT-005 · P1 · Stops off · terminals off · passes on**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate OFF · terminals OFF · passes ON. Fit, then zoom in.<br>
  Expected — No call markers. No endpoint markers. Pass markers visible. Route line intact.

- [ ] **DOT-006 · P1 · Stops on · terminals off · passes on**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate ON · terminals OFF · passes ON. Fit, then zoom in.<br>
  Expected — Call markers visible. No endpoint markers. Pass markers visible. Route line intact.

- [ ] **DOT-007 · P1 · Stops off · terminals on · passes on**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate OFF · terminals ON · passes ON. Fit, then zoom in.<br>
  Expected — No call markers. Endpoints visible. Pass markers visible. Route line intact.

- [ ] **DOT-008 · P1 · Stops on · terminals on · passes on**<br>
  Setup — Train Routes on • known intermediate calls and nonstopping stations • network off<br>
  Action — Set intermediate ON · terminals ON · passes ON. Fit, then zoom in.<br>
  Expected — Call markers visible. Endpoints visible. Pass markers visible. Route line intact.


## Stats × sharing

- [ ] **CARD-001 · P1 · Story · Light · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-002 · P1 · Story · Dark · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-003 · P1 · Portrait · Light · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-004 · P1 · Portrait · Dark · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-005 · P1 · Square · Light · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-006 · P1 · Square · Dark · All rides · All regions**<br>
  Setup — Fixture S • All rides ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 + TW1 only. 3 rides, 350 km. Width equals height. Dark look. Scope never widens.

- [ ] **CARD-007 · P1 · Story · Light · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-008 · P1 · Story · Dark · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-009 · P1 · Portrait · Light · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-010 · P1 · Portrait · Dark · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-011 · P1 · Square · Light · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-012 · P1 · Square · Dark · All rides · Japan**<br>
  Setup — Fixture S • All rides ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + JP2 only. 2 rides, 300 km. Width equals height. Dark look. Scope never widens.

- [ ] **CARD-013 · P1 · Story · Light · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-014 · P1 · Story · Dark · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-015 · P1 · Portrait · Light · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-016 · P1 · Portrait · Dark · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-017 · P1 · Square · Light · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-018 · P1 · Square · Dark · All rides · Taiwan**<br>
  Setup — Fixture S • All rides ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Width equals height. Dark look. Scope never widens.

- [ ] **CARD-019 · P1 · Story · Light · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-020 · P1 · Story · Dark · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-021 · P1 · Portrait · Light · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-022 · P1 · Portrait · Dark · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-023 · P1 · Square · Light · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-024 · P1 · Square · Dark · Group A · All regions**<br>
  Setup — Fixture S • Group A ∩ All regions. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 + TW1 only. 2 rides, 150 km. Width equals height. Dark look. Scope never widens.

- [ ] **CARD-025 · P1 · Story · Light · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-026 · P1 · Story · Dark · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-027 · P1 · Portrait · Light · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-028 · P1 · Portrait · Dark · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-029 · P1 · Square · Light · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-030 · P1 · Square · Dark · Group A · Japan**<br>
  Setup — Fixture S • Group A ∩ Japan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — JP1 only. 1 rides, 100 km. Width equals height. Dark look. Scope never widens.

- [ ] **CARD-031 · P1 · Story · Light · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. 9:16 preview. Light look. Scope never widens.

- [ ] **CARD-032 · P1 · Story · Dark · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Story and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. 9:16 preview. Dark look. Scope never widens.

- [ ] **CARD-033 · P1 · Portrait · Light · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Portrait taller than wide, distinct from Story. Light look. Scope never widens.

- [ ] **CARD-034 · P1 · Portrait · Dark · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Portrait and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Portrait taller than wide, distinct from Story. Dark look. Scope never widens.

- [ ] **CARD-035 · P1 · Square · Light · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Light. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Width equals height. Light look. Scope never widens.

- [ ] **CARD-036 · P1 · Square · Dark · Group A · Taiwan**<br>
  Setup — Fixture S • Group A ∩ Taiwan. Use corresponding real sum if lengths differ.<br>
  Action — Set scope in Stats. Open Share, set Square and Dark. Switch to Journey list and back. Inspect each supported preview.<br>
  Expected — TW1 only. 1 rides, 50 km. Width equals height. Dark look. Scope never widens.


## Locale × appearance × size

- [ ] **LANG-001 · P1 · English · Light · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-002 · P1 · English · Light · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-003 · P1 · English · Dark · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-004 · P1 · English · Dark · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-005 · P1 · English · System · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-006 · P1 · English · System · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match English. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-007 · P1 · 日本語 · Light · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-008 · P1 · 日本語 · Light · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-009 · P1 · 日本語 · Dark · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-010 · P1 · 日本語 · Dark · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-011 · P1 · 日本語 · System · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-012 · P1 · 日本語 · System · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 日本語. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-013 · P1 · 简体中文 · Light · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-014 · P1 · 简体中文 · Light · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-015 · P1 · 简体中文 · Dark · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-016 · P1 · 简体中文 · Dark · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-017 · P1 · 简体中文 · System · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-018 · P1 · 简体中文 · System · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 简体中文. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-019 · P1 · 繁體中文 · Light · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-020 · P1 · 繁體中文 · Light · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Light contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-021 · P1 · 繁體中文 · Dark · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-022 · P1 · 繁體中文 · Dark · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Dark contrast on sheet and workspace. Last item accessible.

- [ ] **LANG-023 · P1 · 繁體中文 · System · minimum window**<br>
  Setup — minimum window • xLarge type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.

- [ ] **LANG-024 · P1 · 繁體中文 · System · full screen**<br>
  Setup — full screen • default type • record original preferences<br>
  Action — Select language and theme while Settings stays open. Inspect menus now and after closing. Open 767A, then Stats ranking and New journey.<br>
  Expected — Supported labels and date formats match 繁體中文. No raw highSpeed, translation key or clipped action. Sheet and workspace match OS. Last item accessible.


## Midnight × visibility

- [ ] **DAY-001 · P1 · 23:50 → 00:15 · same day · full 1 · follow 1**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only ON<br>
  Action — Set arrival on same day. Inspect duration. Try Next, correct arrival date and retry.<br>
  Expected — Before-departure blocker. No negative duration, no write. Next-day date clears ordering error.

- [ ] **DAY-002 · P1 · 23:50 → 00:15 · same day · full 1 · follow 0**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only OFF<br>
  Action — Set arrival on same day. Inspect duration. Try Next, correct arrival date and retry.<br>
  Expected — Before-departure blocker. No negative duration, no write. Next-day date clears ordering error.

- [ ] **DAY-003 · P1 · 23:50 → 00:15 · same day · full 0 · follow 1**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only ON<br>
  Action — Set arrival on same day. Inspect duration. Try Next, correct arrival date and retry.<br>
  Expected — Before-departure blocker. No negative duration, no write. Next-day date clears ordering error.

- [ ] **DAY-004 · P1 · 23:50 → 00:15 · same day · full 0 · follow 0**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only OFF<br>
  Action — Set arrival on same day. Inspect duration. Try Next, correct arrival date and retry.<br>
  Expected — Before-departure blocker. No negative duration, no write. Next-day date clears ordering error.

- [ ] **DAY-005 · P1 · 23:50 → 00:15 · next day · full 1 · follow 1**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only ON<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 25m duration. Full run shown. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-006 · P1 · 23:50 → 00:15 · next day · full 1 · follow 0**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only OFF<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 25m duration. Full run shown. No newly applied date restriction.

- [ ] **DAY-007 · P1 · 23:50 → 00:15 · next day · full 0 · follow 1**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only ON<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 25m duration. Off-day portion dashed. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-008 · P1 · 23:50 → 00:15 · next day · full 0 · follow 0**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only OFF<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 25m duration. Off-day portion dashed. No newly applied date restriction.

- [ ] **DAY-009 · P1 · 00:05 → 00:15 · same day · full 1 · follow 1**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only ON<br>
  Action — Set arrival on same day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 10m duration. No false overnight split. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-010 · P1 · 00:05 → 00:15 · same day · full 1 · follow 0**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only OFF<br>
  Action — Set arrival on same day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 10m duration. No false overnight split. No newly applied date restriction.

- [ ] **DAY-011 · P1 · 00:05 → 00:15 · same day · full 0 · follow 1**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only ON<br>
  Action — Set arrival on same day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 10m duration. No false overnight split. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-012 · P1 · 00:05 → 00:15 · same day · full 0 · follow 0**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only OFF<br>
  Action — Set arrival on same day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 10m duration. No false overnight split. No newly applied date restriction.

- [ ] **DAY-013 · P1 · 00:05 → 00:15 · next day · full 1 · follow 1**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only ON<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 24h 10m duration. Full run shown. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-014 · P1 · 00:05 → 00:15 · next day · full 1 · follow 0**<br>
  Setup — Japan • same route • full cross-day ON • selected-date-only OFF<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 24h 10m duration. Full run shown. No newly applied date restriction.

- [ ] **DAY-015 · P1 · 00:05 → 00:15 · next day · full 0 · follow 1**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only ON<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 24h 10m duration. Off-day portion dashed. Unrelated days filtered or dimmed per policy.

- [ ] **DAY-016 · P1 · 00:05 → 00:15 · next day · full 0 · follow 0**<br>
  Setup — Japan • same route • full cross-day OFF • selected-date-only OFF<br>
  Action — Set arrival on next day. Inspect duration. Save on clone, select departure day, then arrival day.<br>
  Expected — 24h 10m duration. Off-day portion dashed. No newly applied date restriction.


## Search × date × camera

- [ ] **FIND-001 · P1 · 767A · All · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search 767A, then wait for drawing to settle.<br>
  Expected — List 767A. Single result framed. Check map scope separately from background network.

- [ ] **FIND-002 · P1 · 1038M · All · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search 1038M, then wait for drawing to settle.<br>
  Expected — List 1038M. Single result framed. Check map scope separately from background network.

- [ ] **FIND-003 · P1 · no-trip-xyz · All · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search no-trip-xyz, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-004 · P1 · empty · All · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, clear text, then wait for drawing to settle.<br>
  Expected — List 767A + 1038M. No unrelated camera jump. Check map scope separately from background network.

- [ ] **FIND-005 · P1 · 767A · Jul 21 only · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search 767A, then wait for drawing to settle.<br>
  Expected — List 767A. Single result framed. Check map scope separately from background network.

- [ ] **FIND-006 · P1 · 1038M · Jul 21 only · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search 1038M, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-007 · P1 · no-trip-xyz · Jul 21 only · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, search no-trip-xyz, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-008 · P1 · empty · Jul 21 only · auto 1**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus ON<br>
  Action — Set date, clear text, then wait for drawing to settle.<br>
  Expected — List 767A. Single result framed. Check map scope separately from background network.

- [ ] **FIND-009 · P1 · 767A · All · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search 767A, then wait for drawing to settle.<br>
  Expected — List 767A. No unrelated camera jump. Check map scope separately from background network.

- [ ] **FIND-010 · P1 · 1038M · All · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search 1038M, then wait for drawing to settle.<br>
  Expected — List 1038M. No unrelated camera jump. Check map scope separately from background network.

- [ ] **FIND-011 · P1 · no-trip-xyz · All · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search no-trip-xyz, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-012 · P1 · empty · All · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, clear text, then wait for drawing to settle.<br>
  Expected — List 767A + 1038M. No unrelated camera jump. Check map scope separately from background network.

- [ ] **FIND-013 · P1 · 767A · Jul 21 only · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search 767A, then wait for drawing to settle.<br>
  Expected — List 767A. No unrelated camera jump. Check map scope separately from background network.

- [ ] **FIND-014 · P1 · 1038M · Jul 21 only · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search 1038M, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-015 · P1 · no-trip-xyz · Jul 21 only · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, search no-trip-xyz, then wait for drawing to settle.<br>
  Expected — List empty. No stale selected ride or misleading highlight. Check map scope separately from background network.

- [ ] **FIND-016 · P1 · empty · Jul 21 only · auto 0**<br>
  Setup — Only 767A on Jul 21 and 1038M on Jul 3 • date follow ON • auto-focus OFF<br>
  Action — Set date, clear text, then wait for drawing to settle.<br>
  Expected — List 767A. No unrelated camera jump. Check map scope separately from background network.


## Data boundaries

- [ ] **EDGE-001 · P0 · Fare empty**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Leave fare blank. Reopen after save.<br>
  Expected — Placeholder 0 is not recorded as paid fare.

- [ ] **EDGE-002 · P1 · Fare zero**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Type 0 explicitly. Inspect validation, save if allowed and reopen.<br>
  Expected — No sign conversion. Zero follows documented free-fare rule, distinct from missing where supported.

- [ ] **EDGE-003 · P1 · Fare valid**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Type 210, change to 211 and reopen saved ticket.<br>
  Expected — Exact amount and correct regional currency.

- [ ] **EDGE-004 · P0 · Fare negative**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Paste -500abc and try to continue.<br>
  Expected — Invalid input blocked. Never silently becomes 500.<br>
  Prior observation — Earlier · rejected

- [ ] **EDGE-005 · P0 · Fare overflow**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Paste 1234567890, then 999999999999999999999.<br>
  Expected — Validation blocks oversized amount without overflow or truncation.<br>
  Prior observation — Earlier · ten digits rejected

- [ ] **EDGE-006 · P1 · Time invalid**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Try 23:60, 12:99, -1:00 and text. Correct to 23:59.<br>
  Expected — Each rejected value gets an actionable error. Correcting clears blocker.

- [ ] **EDGE-007 · P1 · Leap year**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Compare 2028-02-29 with 2027-02-29.<br>
  Expected — Only real date accepted. No automatic rollover.

- [ ] **EDGE-008 · P0 · Bad JSON**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Try empty input, truncated JSON, wrong root type and unsupported schema separately.<br>
  Expected — Specific error. No commit or changed inventory.

- [ ] **EDGE-009 · P1 · Smart quotes**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Compare a smart-quoted copy with valid JSON containing literal typographic punctuation.<br>
  Expected — If normalized, preserve text content. Otherwise show parse error. No silent text mutation.

- [ ] **EDGE-010 · P0 · Duplicate ID**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Import a second synthetic record with the same ID and different service. Reopen both.<br>
  Expected — Original untouched on append. Conflict identified or new unique ID assigned.<br>
  Prior observation — Earlier · duplicate renamed

- [ ] **EDGE-011 · P0 · Missing station code**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Validate a Tokyo–Ueno ride without stable stop codes. Inspect any pending record.<br>
  Expected — Localized warning or pending route. No invented track based on names.<br>
  Prior observation — Earlier · error localized

- [ ] **EDGE-012 · P1 · Cross-region payload**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Validate mixed JP and TW stops in one ride versus two independent rides.<br>
  Expected — Conflict flagged for incompatible route. Valid separate records keep their own region.

- [ ] **EDGE-013 · P1 · Long input**<br>
  Setup — Synthetic draft • start from known valid input<br>
  Action — Paste a long multiline note with emoji and combining marks. Save and reopen.<br>
  Expected — No broken characters or hidden Save button. Enforced limits explained.


## Cross-feature workflows

- [ ] **FLOW-001 · P0 · Unsaved note × group deletion**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Edit a note in Group A. Attempt group navigation before saving. If modal, cancel safely, then delete A and reopen the ride.<br>
  Expected — Modal blocks unrelated actions or protects draft. Ride survives. Group B never leaks into A scope.

- [ ] **FLOW-002 · P1 · Empty search × import**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Search an impossible term, import one nonmatching record by JSON and return. Clear search.<br>
  Expected — If query retained it still shows zero. Clearing reveals new record exactly once.

- [ ] **FLOW-003 · P1 · Undo × note share**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Edit note text, use ⌘Z while typing, save reverted text and open share preview.<br>
  Expected — Only reverted text appears. Text undo cannot restore a deleted ride.

- [ ] **FLOW-004 · P1 · Resize × overlapping routes**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Choose second overlapping trip, open its share preview, shrink to minimum then expand.<br>
  Expected — Selected ID and preview stable. Share and Close remain clickable.

- [ ] **FLOW-005 · P0 · Backup × filters**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Back up two grouped trips. Remove one on clone, restore, reopen group statistics and share.<br>
  Expected — Both original IDs back once. Membership and totals match pre-delete snapshot.

- [ ] **FLOW-006 · P1 · Cancellation × permission**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Dismiss ticket image picker with partially entered fare and service. Go to Review.<br>
  Expected — Entered fields preserved. No invented scan results.

- [ ] **FLOW-007 · P0 · Note anchor × stop removal**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Place an anchor on a via, remove via, reopen note, change place and check map.<br>
  Expected — Orphan explained. Only replacement anchor visible after save.

- [ ] **FLOW-008 · P1 · Mixed script × group share**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Create a group named 北海道 🚆 مرحبا 12 within allowed length. Add records and share group.<br>
  Expected — Name readable in picker and preview. Text direction does not obscure buttons.

- [ ] **FLOW-009 · P1 · Focus × preview refresh**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Share a note, cancel, switch apps, return, edit and open preview again.<br>
  Expected — New content shown once. No stale first preview.

- [ ] **FLOW-010 · P0 · Duplicate import × theme**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Append a duplicate fixture, filter group, open explicit Dark preview and change system theme.<br>
  Expected — No overwrite. Preview respects chosen look and scope. Controls readable.

- [ ] **FLOW-011 · P0 · Undo × replacement**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Delete a ride in a disposable clone. Replace library with another synthetic dataset. Inspect Undo availability.<br>
  Expected — A stale Undo cannot inject the old ride into the new dataset.

- [ ] **FLOW-012 · P1 · Filters × region swap**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Filter Japan by date, select Taiwan ride via another scope and clear date. Search Tokyo.<br>
  Expected — Region and search agree. No Taiwan labels projected over Japan.

- [ ] **FLOW-013 · P0 · Service × import × export**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Save a name-only service with a note and an overnight arrival. Export then import into empty clone.<br>
  Expected — Service name, separate number, anchor, day offset and totals preserved.

- [ ] **FLOW-014 · P1 · Rapid cancel × route search**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Start alternate-route search, discard and open a different journey immediately.<br>
  Expected — No old route completion in new editor. Neither original changed.

- [ ] **FLOW-015 · P0 · Direction × saved note**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Duplicate ride, swap endpoints on copy and inspect note references on both.<br>
  Expected — Original unchanged. Copy never points to a different trip by accident.

- [ ] **FLOW-016 · P1 · Stats × hidden rides**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Hide one repeated ride on map, inspect counts and unhide.<br>
  Expected — Map-only visibility does not delete history or silently change statistical scope.

- [ ] **FLOW-017 · P1 · Language × permission error**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Change language after denied scan and retry manual entry.<br>
  Expected — No stale error language or lost draft. Manual completion available.

- [ ] **FLOW-018 · P1 · Full screen × debug ball**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Expand debug ball, enter full screen, open Layers by keyboard then exit full screen.<br>
  Expected — No orphan window. Layer controls remain reachable. Main shortcuts recover.

- [ ] **FLOW-019 · P0 · Offline × route repair**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — Load a known local Japan trip offline, repair one unresolved section and cancel.<br>
  Expected — No unrelated geometry substitution. Local data still usable.

- [ ] **FLOW-020 · P0 · Concurrent shortcuts**<br>
  Setup — Throwaway data only • compare IDs and counts before and after<br>
  Action — With an unsaved draft press ⌘N, ⌘F, ⌥⌘→ in turn.<br>
  Expected — No second draft or unexpected date change underneath a modal. Input and selection safe.


## Map style

- [ ] **STYLE-001 · P1 · Route line width**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for route line width. Reopen settings, zoom and restore.<br>
  Expected — Route line width follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-002 · P1 · Ridden segment opacity**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for ridden segment opacity. Reopen settings, zoom and restore.<br>
  Expected — Ridden segment opacity follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-003 · P1 · Origin and destination size**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for origin and destination size. Reopen settings, zoom and restore.<br>
  Expected — Origin and destination size follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-004 · P1 · Stop center-dot size**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for stop center-dot size. Reopen settings, zoom and restore.<br>
  Expected — Stop center-dot size follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-005 · P1 · Stop and pass-through outer size**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for stop and pass-through outer size. Reopen settings, zoom and restore.<br>
  Expected — Stop and pass-through outer size follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-006 · P1 · Marker border width**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for marker border width. Reopen settings, zoom and restore.<br>
  Expected — Marker border width follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-007 · P1 · Selection zoom boost**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for selection zoom boost. Reopen settings, zoom and restore.<br>
  Expected — Selection zoom boost follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.

- [ ] **STYLE-008 · P1 · Off-date dimming**<br>
  Setup — Selected journey, off-date ride and intermediate stops • record defaults<br>
  Action — Set minimum, middle and maximum for off-date dimming. Reopen settings, zoom and restore.<br>
  Expected — Off-date dimming follows control at each step, stays within slider bounds, persists on reopen and leaves unrelated settings unchanged.


## Availability check

- [ ] **DOC-001 · P2 · Playback**<br>
  Setup — Older user guide only • no confirmed Mac entry point<br>
  Action — Look for a playback action in journey detail and menus. If present check previous, next, pause, resume, speed, stop and final overview.<br>
  Expected — If absent, mark N/A and log guide mismatch. If exposed, controls follow selected journey and stop cleanly.

- [ ] **DOC-002 · P2 · Video**<br>
  Setup — Older user guide only • no confirmed Mac entry point<br>
  Action — Only if a video action exists, inspect quality, format, bitrate and cancel with synthetic data.<br>
  Expected — If absent, mark N/A. If present, cancellation and partial-file handling match the displayed contract.
