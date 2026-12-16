# Phase AC — AI integration: direct control server for the Mac app (2026-12-13)

Any AI/tool on this Mac can now control the running Mac Catalyst **Debug** app
over localhost HTTP — no file polling, no launch env, no URL prompt. Before
this phase the only channels were the `railmap-test://` URL and the
`RAILMAP_APP_CONTROL=1`-gated inbox poller; a normally opened app could not be
driven at all. All of it stays `#if DEBUG` and compiled out of Release.

## Server design

`AppControlHTTPServer.swift` (new, `RailMap/Diagnostics/AppControl/`), owned by
`AppControlHost` and started from `AppControlRegistration.onAppear`:

- **Binding:** `NWListener` pinned to a required local endpoint of
  **127.0.0.1 only** (`NWParameters.requiredLocalEndpoint`); unreachable from
  any other machine or interface.
- **Port:** preferred **28765** (`AppControl.httpDefaultPort`, override
  `RAILMAP_HTTP_CONTROL_PORT`). If the bind fails it retries once on an
  ephemeral port; the actually bound port is recorded in `ready.json`.
- **Token:** a fresh UUID per launch, stored in `ready.json` as `token`
  (beside `port`, `processID`, `storageID`, `root`). Same trust boundary as
  the container files: whoever can read `ready.json` can drive the app.
  Every request must carry `X-RailControl-Token: <token>` (constant-time
  compared); otherwise 401.
- **Lifecycle:** auto-started on every DEBUG launch (Mac Catalyst at minimum;
  the same code runs on iOS/simulator since it is target-independent).
  Opt out with `RAILMAP_NO_HTTP_CONTROL=1`. `ready.json` is rewritten when
  the listener reports ready, so `port`/`token` appear within a tick of
  launch; the existing poller/URL paths rewrite the same marker including
  the HTTP fields when present.
- **Execution:** nothing is reimplemented. `POST /command` lands in the same
  `enqueue` queue the file poller uses (one command at a time on the main
  actor, `running` then final result file) and is awaited through the
  enqueue completion (`AppControlHost.runHTTPRequest`). `AppControlDispatcher`
  parses and applies the **shared-store guard exactly as on the file path**.
  A client id the queue would silently refuse (invalid, queued, finished)
  is uniquified first so the HTTP response always resolves.
- **Wire:** minimal HTTP/1.1, one request per connection, `Content-Length`
  bodies only (curl and urllib both speak this), ~2 MB request cap.

## Endpoints

| Endpoint | Auth | Answers |
|---|---|---|
| `GET /health` | token | `{"ok":true}` |
| `GET /state` (`?trips=true` optional) | token | the `state` command's `AppControlResult` (trips omitted by default) |
| `POST /command` `{"id"?,"command":"…","args":{…}}` | token | the command's `AppControlResult`; HTTP 200 ok / 400 rejected / 500 failed / 504 timeout; 400 `{"error":…}` for a malformed body |
| `GET /screenshot` | token | PNG bytes of the key window (the `screenshot` command's capture, shared code) |

CLI: `app-control.py --transport http` reads port+token from `ready.json`,
POSTs `/command`, maps the result status to the same exit codes as the file
transport (0/2/3/4), and with `--out` also fetches `GET /screenshot`.
`tools/app-control-mcp.py` (new) wraps the server as an MCP stdio server:
`railmap_health`, `railmap_command {command, args}`, `railmap_screenshot`
(image content).

## New introspection commands

Read-only (allowed on the shared store), answered from drawn geometry, not
MapKit annotations. Source 1 is the Metal host's **held `StyleFrame`** — its
`displayMarkers`, the `RenderCoordinator` (alpha, `hitTest`, ribbon cache),
and displaced lane centrelines via `RibbonCenterlines.Cache`. Source 2,
when no frame is held (no Metal device, packs not landed, frame's level
unavailable), is `RailNetworkStore`'s drawn lines/stations (canonical
centrelines; a line's `lanePt` offset is reported but not applied; station
alpha `null`). Every answer carries `source`. Ride segments come from
`RiddenRouteStore` in both paths. The held frame is read through `Mirror`
from the AppControl folder only (the host keeps its frame `private`, and
`MetalRailHost.swift` was under parallel edit during this phase) — any shape
change degrades to the fallback instead of failing to compile.

- **`hitTest lat+lon | x+y [tolerancePt=30] [limit=8]`** — `best` (the
  coordinator's own hit), `stations[]` {id, name, nameEn, centre (icon
  centre lat/lon), distancePt, radiusPt, alpha (by `labelKey`, as the
  renderer reads it), lines}, `lines[]` {id, name, distancePt to the lane
  centreline, halfWidthPt} (closest lane per line), `trips[]` {id,
  segmentIndex, distancePt}, `point`, `camera`, `tileZoom`.
- **`visibleFeatures [limit=200]`** — camera {lat, lon, zoom}; `stations`
  and `lines` intersecting the visible rect in the current layout with full
  counts and capped item lists (`truncated`), plus `markersInRect` on the
  held-frame path.
- **`markers [limit=500]`** — displayed station markers {id, name, nameEn,
  centre, anchor, alpha, radiusPt, key, lines} with `count`, `holdingDots`,
  `truncated`.

Example (Tokyo station, held frame, tolerance 40):

```json
{"best":{"id":"apple:4106944645045731023","kind":"line"},
 "stations":[{"id":"4208242178265762077","name":"東京","nameEn":"Tokyo",
   "centre":{"lat":35.681058,"lon":139.767428},"distancePt":2.7,"radiusPt":4,
   "alpha":0,"lines":["apple:11735791572871186634","apple:6521984560555130702", …]}],
 "lines":[{"id":"apple:4106944645045731023","name":"特急ひたち・ときわ","distancePt":2.5,"halfWidthPt":0.9},
          {"id":"apple:11735791572871186634","name":"東海道新幹線","distancePt":6.8, …}],
 "trips":[{"id":"journey_DAE47A568594FC62E600A5F695EB7365","segmentIndex":0,"distancePt":0.7}, …],
 "source":"held-frame","tileZoom":11}
```

(Station alpha is 0 in that capture because the animator only ticks while
the network layer is shown; with `setLayer name=network on=true` the same
markers report alpha 1.)

## Auto-start behaviour

- Normal `open` of the Debug Mac app (no env at all): the server starts,
  `ready.json` gains `port`/`token` (shared store, `storageID: null`).
- CLI `launch`: unchanged (isolated UUID store + poller env as before); the
  HTTP server also starts and honours that store — write commands work,
  shared-store reads work on a CLI-less launch.
- `RAILMAP_NO_HTTP_CONTROL=1`: no listener, `ready.json` has no port/token.
- iOS simulator: the listener binds the simulator's loopback, reachable from
  the Mac host (not yet exercised end-to-end). Real device: 127.0.0.1 is the
  phone — use the file transport there, as before.

## Verification (Mac Catalyst Debug, this machine)

Normal open (shared store), then:

```
ready.json: {"processID":10603,"port":28765,"storageID":null,"token":"78FE88BE-…", …}
curl /health without token            → 401
curl /health with token               → {"ok":true}
GET /state                            → 200, full state command result
camera action=set lat=35.6812 lon=139.7671 zoom=14   → ok (roundTripMs 479)
visibleFeatures limit=5               → source held-frame, camera Tokyo,
                                        stations.count 309, lines.count 46,
                                        markersInRect 183, tileZoom 11
hitTest lat=35.681236 lon=139.767125 tolerancePt=40
                                      → station 東京 at 2.7pt, 8 lines with
                                        distances, ride trips at 0.7pt (above)
markers limit=3                       → held-frame, count 414
GET /screenshot                       → PNG 1024×768 (file: PNG image data)
addTrip from=東京 to=新大阪 (shared)  → rejected, CLI exit 2,
                                        "refused: the app is on the real ride store"
```

Isolated CLI launch: `tapMap` over HTTP → ok (answer `empty` at Tokyo
coordinates at the settled zoom), and over the file/poll transport → ok,
unchanged. `markers` after `setLayer network on=true`: 400/400 sampled
markers alpha 1. `RAILMAP_NO_HTTP_CONTROL=1` launch: no port/token in
`ready.json`, connection refused. MCP shim: initialize/tools/list/health/
hitTest round-trip OK.

Unit tests: `swift test --package-path ios/RailKit --filter
AppControlProtocolTests` — 21 passed (incl. new hitTest/visibleFeatures/
markers parse + shared-store tests).

Release: Mac Catalyst Release build succeeds; `check-release-clean.sh`
reports clean and the Release binary contains no HTTP/token strings — the
server is compiled out entirely.

## Files changed

- `ios/RailKit/Sources/RailPresentation/Workspace/AppControlProtocol.swift`
  — `hitTest`/`visibleFeatures`/`markers` commands (parse shared with
  `tapMap`'s point parser), read-only classification, HTTP constants.
  (RailPresentation is the single copy; no TransitCore duplicate exists.)
- `ios/RailKit/Tests/RailPresentationTests/Workspace/AppControlProtocolTests.swift`
  — parse/shared-store tests for the new commands.
- `ios/RailMap/Diagnostics/AppControl/AppControlHTTPServer.swift` (new) —
  NWListener loopback server, token auth, routing.
- `ios/RailMap/Diagnostics/AppControl/AppControlIntrospection.swift` (new)
  — held-frame/fallback hitTest, visibleFeatures, markers.
- `ios/RailMap/Diagnostics/AppControl/AppControlHost.swift` — auto-start,
  `runHTTPRequest` over the existing queue, port/token in `ready.json`,
  shared PNG capture, dispatch cases.
- `ios/tools/app-control.py` — `--transport http`, new commands in help/list.
- `ios/tools/app-control-mcp.py` (new) — MCP stdio shim.
- `.claude/skills/app-control/SKILL.md` + `.agents/skills/app-control/SKILL.md`
  (identical) — HTTP transport, endpoint table, new command rows.
- `ios/docs/ai-control-2026-12-13.md` (this file).

No geometry, pack, or routing code changed; `MetalRailHost.swift` untouched.

## Residuals / suggestions

- **mDNS / LAN discovery** is unnecessary on this Mac (ready.json is the
  discovery mechanism, same trust boundary). If a phone/devices ever need
  it, Bonjour advert + the same token flow would slot in without protocol
  changes.
- The MCP shim is intentionally tiny (3 tools, stdio lines). An MCP host
  that wants typed per-command schemas can generate them from
  `AppControlCommand.names` + the parser's argument rules.
- The held-frame read uses Mirror; if `MetalRailHostView`'s private layout
  changes, introspection silently degrades to the network-store fallback
  (`source` field makes that visible). A future DEBUG-only accessor on the
  host would be cleaner once that file is not under parallel edit.
- HTTP server is single-request-per-connection with `Content-Length` bodies
  — fine for curl/urllib/MCP, not for browsers (no chunked/keep-alive).
