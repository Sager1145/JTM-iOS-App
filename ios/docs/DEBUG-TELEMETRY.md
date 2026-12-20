# Reading RailMap Debug telemetry

Run the Debug app, then use the existing app-control CLI from the JTM-iOS-App directory.

```sh
python3 -I ios/tools/app-control.py --target mac telemetry
python3 -I ios/tools/app-control.py --target mac --follow telemetry
python3 -I ios/tools/app-control.py --target mac --after 25 telemetry
```

Use `--target sim` for the running simulator. The reader uses the same authenticated loopback listener as app-control. It does not need the inbox poller. The reader is read-only and works for either library. Keep QA writes in an isolated library. A physical phone's loopback is local to the phone. For attached device debugging, use Xcode's console with subsystem `com.JRM.RailMap` and category `telemetry`.

## Interpreting results

- Each launch has its own session UUID and monotonically increasing sequence. The latest 2,048 events stay in memory. `discarded` counts expired events since launch. Compare it with your last sequence to detect a gap. Reset the cursor when the session changes.
- `GET /telemetry?after=N` returns events strictly after N, in sequence order. The endpoint reads a lock-protected snapshot independently of the app's main-thread command queue and does not write result files. The CLI's follow mode reads every half second, emits JSON lines and stops on Ctrl-C. Restart it after a disconnected app.
- Each event identifies the source file, line and enclosing member of the build being tested. Use the matching checkout. `timeMs` is Unix time in milliseconds and `uptimeMs` is monotonic. Compare uptime within a session.
- A Button entry means its action ran. A binding entry means a write was requested. A tap entry is an observed gesture on a system control such as a Menu or Link. System gestures can be consumed by the OS. Keyboard or assistive activation can skip tap events. A share preview or tap does not establish that a recipient received anything.
- Look for navigation, editor state, validation, route picking, import, statistics, sharing, persistence and network events after an action. Command duration measures driver time. Performance samples appear when the existing performance sampler runs. A returned callback does not prove that a background save succeeded.
- A repeated row can share one source location with other rows. This stream omits record IDs, search text, notes, coordinates, filenames supplied by users, request bodies and authentication data. Only app-owned names, safe states, counts, timing and boolean changes belong in event details. Existing app-control state and diagnostic exports are separate and can contain sensitive data.
- Set `RAILMAP_TELEMETRY=0` at launch to disable the ring and its log messages. `RAILMAP_NO_HTTP_CONTROL=1` disables the entire HTTP control server. Release has no telemetry recorder or HTTP endpoint.

## Adding controls

Place `RailTrace.mark("Button")` at the start of an action. For a shared control, trace at the caller or supply a fixed control name. Wrap a writable SwiftUI binding once with `.railTraced("Toggle")` or its control type. Use `.railTraceTap("Menu")` only for system views without an action closure. Add separate DEBUG outcome events at the actual success and failure boundaries. Keep events out of view body evaluation and per-frame draw paths.
