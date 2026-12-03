#!/usr/bin/env python3
import json, os, subprocess, threading
import http.server

def resolve_foxmcp():
    probes = [
        "command -v foxmcp",
        "python3 -c 'import json; print(json.load(open(" + chr(34) + "/home/keewai/.claude.json" + chr(34) + "))[" + chr(34) + "mcpServers" + chr(34) + "][" + chr(34) + "foxmcp" + chr(34) + "][" + chr(34) + "command" + chr(34) + "])'",
    ]
    for probe in probes:
        r = subprocess.run(["ssh", "-o", "BatchMode=yes", "citrus", probe], capture_output=True, timeout=30)
        out = r.stdout.decode().strip().splitlines()
        if r.returncode == 0 and out and "foxmcp" in out[0]:
            return out[0]
    raise SystemExit("foxmcp not found on citrus via PATH or ~/.claude.json")

SSH_CMD = ["ssh", "-o", "BatchMode=yes", "-o", "ServerAliveInterval=15", "citrus",
           resolve_foxmcp(), "--stdio", "--single-instance"]

proc = subprocess.Popen(SSH_CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                        stderr=open("/tmp/foxmcp-stderr.log", "ab"), bufsize=0)

pending = {}
pending_lock = threading.Lock()
next_id = [1]
tools_cache = {"tools": None}
state = {"initialized": False, "error": None}

def send(obj):
    proc.stdin.write((json.dumps(obj) + "\n").encode())
    proc.stdin.flush()

def request(method, params=None, timeout=240):
    with pending_lock:
        mid = next_id[0]; next_id[0] += 1
        entry = {"event": threading.Event(), "result": None, "error": None}
        pending[mid] = entry
    send({"jsonrpc": "2.0", "id": mid, "method": method, "params": params or {}})
    ok = entry["event"].wait(timeout)
    with pending_lock:
        pending.pop(mid, None)
    if not ok:
        return {"error": "timeout waiting for " + method}
    if entry["error"] is not None:
        return {"error": entry["error"]}
    return {"result": entry["result"]}

def handle(raw):
    try:
        msg = json.loads(raw)
    except Exception:
        return
    mid = msg.get("id")
    if mid is not None and ("result" in msg or "error" in msg):
        with pending_lock:
            entry = pending.get(mid)
        if entry:
            entry["result"] = msg.get("result")
            entry["error"] = msg.get("error")
            entry["event"].set()

def reader():
    buf = b""
    while True:
        chunk = proc.stdout.read(1)
        if not chunk:
            state["error"] = "foxmcp stdout closed (ssh exit " + str(proc.poll()) + ")"
            break
        buf += chunk
        if buf.startswith(b"Content-Length:"):
            if b"\r\n\r\n" in buf:
                head, rest = buf.split(b"\r\n\r\n", 1)
                n = int(head.split(b":")[1].strip())
                if len(rest) >= n:
                    handle(rest[:n])
                    buf = rest[n:]
        elif b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            if line.strip():
                handle(line)

threading.Thread(target=reader, daemon=True).start()

def initialize():
    r = request("initialize", {
        "protocolVersion": "2025-06-18",
        "capabilities": {},
        "clientInfo": {"name": "orange-foxmcp-bridge", "version": "1.0"},
    }, timeout=40)
    if r.get("error") and not r.get("result"):
        state["error"] = "initialize failed: " + json.dumps(r["error"])[:400]
        return
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    tl = request("tools/list", {}, timeout=40)
    tools_cache["tools"] = [
        {"name": t.get("name"), "description": (t.get("description") or "")[:100]}
        for t in ((tl.get("result") or {}).get("tools") or [])
    ]
    state["initialized"] = True

initialize()

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def _json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        if self.path == "/status":
            self._json(200, {
                "initialized": state["initialized"],
                "alive": proc.poll() is None,
                "error": state["error"],
                "tool_count": len(tools_cache["tools"] or []),
                "tools": tools_cache["tools"],
            })
        else:
            self._json(404, {"error": "not found"})
    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            return self._json(400, {"error": "bad json"})
        if self.path == "/call":
            if proc.poll() is not None:
                return self._json(502, {"error": "foxmcp process exited", "detail": state["error"]})
            r = request("tools/call", {"name": body.get("tool"), "arguments": body.get("args") or {}}, timeout=body.get("timeout", 240))
            return self._json(200, r)
        if self.path == "/shutdown":
            self._json(200, {"ok": True})
            def stop():
                try: proc.terminate()
                except Exception: pass
                os._exit(0)
            threading.Timer(0.3, stop).start()
            return
        self._json(404, {"error": "not found"})

http.server.ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
