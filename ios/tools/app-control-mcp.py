#!/usr/bin/env python3
"""MCP (stdio) shim over the RailMap DEBUG app's localhost HTTP control server.

Any MCP client (Claude Desktop, an agent harness, ...) can drive the running
Mac Catalyst Debug app without knowing HTTP or the token: this shim reads
port+token from the app's ready.json (override: --ready PATH or
RAILMAP_CONTROL_READY) and forwards tool calls to 127.0.0.1. Stdlib only.

Tools:
  railmap_health()                      GET /health
  railmap_command(command, args?)       POST /command {"id","command","args"}
  railmap_screenshot()                  GET /screenshot -> image content

One JSON-RPC 2.0 message per line on stdin/stdout (MCP stdio transport).
`tools/call` returns the app's AppControlResult as text content, plus the
result's `data` parsed when present.
"""
import argparse, base64, json, os, sys, urllib.error, urllib.request

SERVER = {"name": "railmap-app-control", "version": "1.0"}


def send(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def reply(rid, result):
    send({"jsonrpc": "2.0", "id": rid, "result": result})


def fail(rid, code, message):
    send({"jsonrpc": "2.0", "id": rid, "error": {"code": code, "message": message}})


class Control:
    def __init__(self, ready_path):
        self.ready_path = ready_path

    def endpoint(self):
        with open(self.ready_path, encoding="utf-8") as fh:
            ready = json.load(fh)
        port, token = ready.get("port"), ready.get("token")
        if not port or not token:
            raise RuntimeError(
                "ready.json has no HTTP port/token (is the DEBUG Mac app running, "
                "started without RAILMAP_NO_HTTP_CONTROL=1?)")
        return int(port), token

    def request(self, method, route, body=None):
        port, token = self.endpoint()
        req = urllib.request.Request(
            "http://127.0.0.1:{}{}".format(port, route),
            data=json.dumps(body).encode("utf-8") if body is not None else None,
            headers={"X-RailControl-Token": token, "Content-Type": "application/json"},
            method=method)
        try:
            with urllib.request.urlopen(req, timeout=660) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as e:  # command results ride 400/500 too
            return e.code, e.read()

    def command(self, name, args):
        import time, uuid
        rid = "mcp-{}-{}".format(int(time.time()), uuid.uuid4().hex[:6])
        _, body = self.request("POST", "/command", {"id": rid, "command": name, "args": args or {}})
        return json.loads(body.decode("utf-8"))

    def screenshot_png(self):
        status, body = self.request("GET", "/screenshot")
        if status != 200:
            raise RuntimeError("GET /screenshot -> {}: {}".format(status, body[:200].decode("utf-8", "replace")))
        return body


TOOLS = [
    {"name": "railmap_health", "description": "Is the RailMap Debug app's HTTP control server up? Returns {ok}.",
     "inputSchema": {"type": "object", "properties": {}}},
    {"name": "railmap_command",
     "description": ("Run one app-control command in the RailMap Debug app (state, camera, hitTest, "
                     "visibleFeatures, markers, tapMap, screenshot, addTrip, ...). Returns the "
                     "AppControlResult JSON (status ok/rejected/failed/timeout and data)."),
     "inputSchema": {"type": "object", "required": ["command"], "properties": {
         "command": {"type": "string"},
         "args": {"type": "object", "description": "Command arguments, e.g. {\"lat\": 35.6812, \"lon\": 139.7671} for hitTest."}}}},
    {"name": "railmap_screenshot", "description": "Screenshot of the RailMap app window as a PNG image.",
     "inputSchema": {"type": "object", "properties": {}}},
]


def text_result(payload):
    return {"content": [{"type": "text", "text": json.dumps(payload, ensure_ascii=False)}], "isError": False}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--ready", default=os.environ.get(
        "RAILMAP_CONTROL_READY",
        os.path.expanduser("~/Library/Application Support/RailMapAppControl/ready.json")))
    a = ap.parse_args()
    control = Control(a.ready)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            continue
        method, rid = msg.get("method"), msg.get("id")
        if rid is None:  # notification (e.g. notifications/initialized)
            continue
        try:
            if method == "initialize":
                reply(rid, {"protocolVersion": (msg.get("params") or {}).get("protocolVersion", "2024-11-05"),
                            "capabilities": {"tools": {}}, "serverInfo": SERVER})
            elif method == "ping":
                reply(rid, {})
            elif method == "tools/list":
                reply(rid, {"tools": TOOLS})
            elif method == "tools/call":
                params = msg.get("params") or {}
                name = params.get("name")
                arguments = params.get("arguments") or {}
                if name == "railmap_health":
                    _, body = control.request("GET", "/health")
                    reply(rid, text_result(json.loads(body.decode("utf-8"))))
                elif name == "railmap_screenshot":
                    png = control.screenshot_png()
                    reply(rid, {"content": [{"type": "image",
                                             "data": base64.b64encode(png).decode("ascii"),
                                             "mimeType": "image/png"}], "isError": False})
                elif name == "railmap_command":
                    result = control.command(arguments.get("command", ""), arguments.get("args"))
                    reply(rid, text_result(result))
                else:
                    fail(rid, -32602, "unknown tool {}".format(name))
            else:
                fail(rid, -32601, "method not found: {}".format(method))
        except Exception as e:  # noqa: BLE001 - an MCP shim reports, never dies
            if method == "tools/call":
                reply(rid, {"content": [{"type": "text", "text": "error: {}".format(e)}], "isError": True})
            else:
                fail(rid, -32000, str(e))


if __name__ == "__main__":
    main()
