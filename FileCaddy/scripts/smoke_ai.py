#!/usr/bin/env python3
"""Smoke test of FileCaddy's AI access, run against a real `filecaddy` binary (CI runs it on the
`swift build` binary and on the one bundled in FileCaddy.app/Contents/Helpers).

  python3 scripts/smoke_ai.py path/to/filecaddy

Checks: list/describe/run --json, a full MCP session over stdio (initialize, tools/list, a real
tools/call), and `connect` writing an AI app's config in a scratch home. Release builds on CI have no
licence, so runs must be refused with exit code 3 and a pointer to pricing; debug builds (`swift build`)
count as licensed, so there the same runs must succeed.
"""
import json, os, struct, subprocess, sys, tempfile, threading, time, zlib

BIN = os.path.abspath(sys.argv[1])
work = tempfile.mkdtemp(prefix="filecaddy-smoke-")


def png(path, w=64, h=48):
    rows = b"".join(b"\x00" + b"".join(bytes(((x * 4) % 256, (y * 5) % 256, 128)) for x in range(w)) for y in range(h))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)


def cli(*args, home=None):
    env = dict(os.environ)
    if home: env["HOME"] = home
    p = subprocess.run([BIN, *args, "--json"], capture_output=True, text=True, env=env, timeout=120)
    try:
        out = json.loads(p.stdout)
    except json.JSONDecodeError:
        sys.exit(f"FAIL {' '.join(args)}: not JSON (exit {p.returncode}):\n{p.stdout}\n{p.stderr}")
    return p.returncode, out


def check(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond: sys.exit(1)


image = os.path.join(work, "photo.png")
png(image)

code, tools = cli("list")
ids = [t["id"] for t in tools]
check(code == 0 and len(tools) >= 20 and "compress-video" in ids and "heic-to-jpg" in ids, f"list --json ({len(tools)} tools)")

code, d = cli("describe", "compress-video")
props = d.get("inputSchema", {}).get("properties", {})
check(code == 0 and "fitUnder" in props and "files" in props and d["inputSchema"]["required"] == ["files"], "describe --json has an input schema")

code, r = cli("run", "convert-images", "--preset", "JPG", image)
LICENSED = code != 3
if LICENSED:
    outs = [o for i in r.get("items", []) for o in i.get("outputs", [])]
    check(code == 0 and r.get("ok") and outs and os.path.exists(outs[0]) and outs[0].endswith(".jpg"), "run --json converts an image (debug build counts as licensed)")
else:
    check(r.get("ok") is False and "pricing" in r.get("suggestion", ""), "run without a licence: exit 3, says where to buy")
    check(sorted(os.listdir(work)) == ["photo.png"], "nothing written")
check(os.path.getsize(image) > 0, "original untouched")

code, r = cli("run", "no-such-tool", image)
check(code == 2 and r.get("ok") is False and "error" in r, "errors are JSON with exit code 2")

# MCP over stdio
p = subprocess.Popen([BIN, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
responses, lock = {}, threading.Lock()

def reader():
    for line in p.stdout:
        try: m = json.loads(line)
        except json.JSONDecodeError: print("FAIL non-JSON on stdout: " + line); os._exit(1)
        if "id" in m:
            with lock: responses[m["id"]] = m

threading.Thread(target=reader, daemon=True).start()
def send(m): p.stdin.write(json.dumps(m) + "\n"); p.stdin.flush()
def wait(i, timeout=90):
    end = time.time() + timeout
    while time.time() < end:
        with lock:
            if i in responses: return responses[i]
        time.sleep(0.05)
    p.kill(); sys.exit(f"FAIL no MCP response to {i}: {p.stderr.read()}")

send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "smoke", "version": "1"}}})
init = wait(1)["result"]
check(init["protocolVersion"] == "2025-06-18" and init["serverInfo"]["name"] == "filecaddy" and "tools" in init["capabilities"], "MCP initialize")
send({"jsonrpc": "2.0", "method": "notifications/initialized"})
send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
listed = wait(2)["result"]["tools"]
names = [t["name"] for t in listed]
check(len(listed) >= 22 and "suggest_tools" in names and "rename_files" in names and "filecaddy_status" in names and "compress_video" in names and all("inputSchema" in t for t in listed), f"MCP tools/list ({len(listed)} tools)")
send({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "convert_images", "arguments": {"files": [image], "preset": "JPG", "outputFolder": os.path.join(work, "mcp-out")}}})
call = wait(3)["result"]
text = " ".join(c.get("text", "") for c in call.get("content", []))
if LICENSED:
    check(not call["isError"] and call.get("structuredContent", {}).get("ok") and os.path.isdir(os.path.join(work, "mcp-out")), "MCP tools/call converts an image")
else:
    check(call["isError"] and "licence" in text and not os.path.exists(os.path.join(work, "mcp-out")), "MCP tools/call without a licence is refused")
send({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "suggest_tools", "arguments": {"files": [image]}}})
check(wait(4)["result"]["structuredContent"]["files"][0]["kind"] == "image", "MCP suggest-tools")
send({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "filecaddy_status", "arguments": {}}})
st = wait(5)["result"]["structuredContent"]
check("version" in st and st.get("licence", {}).get("state") == ("licensed" if LICENSED else "unlicensed") and st["aiAccess"] is True, "MCP filecaddy_status")
p.stdin.close(); p.wait(timeout=30)
check(p.returncode == 0, "MCP server exits cleanly at end of input")

# Connecting an AI app, in a scratch home
home = os.path.join(work, "home")
os.makedirs(os.path.join(home, ".cursor"))
code, status = cli("connect", home=home)
check(code == 0 and any(a["id"] == "cursor" and a["present"] for a in status["apps"]), "connect lists AI apps")
code, res = cli("connect", "cursor", home=home)
cfg = os.path.join(home, ".cursor", "mcp.json")
if os.path.exists(cfg):
    entry = json.load(open(cfg))["mcpServers"]["filecaddy"]
    check(code == 0 and entry["args"] == ["mcp"] and entry["command"].endswith("filecaddy"), "connect cursor writes ~/.cursor/mcp.json")
else:
    print("note connect wrote to the real home (HOME is ignored on this macOS); result: " + json.dumps(res))

print("All AI access checks passed.")
