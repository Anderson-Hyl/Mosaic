"""Opt-in real Grok/plugin/Mosaic bridge smoke test, with no model invocation.

python3 Scripts/tests/test_loop_grok_transport.py --executable /path/to/Mosaic
Uses an isolated GROK_HOME and a fake local MCP host. The existing Grok auth
file is linked only for session creation, never read or copied by this test.
The hook blocks the test prompt before inference. No GUI is launched.
"""
import argparse
import json
import os
from pathlib import Path
import selectors
import shlex
import socketserver
import subprocess
import tempfile
import threading
import time
import uuid


TOOLS = ["mosaic_loop_status", "mosaic_loop_begin", "mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_check"]


def run(executable):
    with tempfile.TemporaryDirectory(prefix="mosaic-loop-", dir="/tmp") as directory:
        root = Path(directory)
        home, project, plugin = root / "home", root / "project", root / "home/plugins/mosaic-transport-probe"
        for path in (home, project, plugin / "hooks"):
            path.mkdir(parents=True, exist_ok=True)
        auth = Path.home() / ".grok/auth.json"
        if not auth.exists():
            raise RuntimeError("Grok must already be signed in; this test does not authenticate.")
        (home / "auth.json").symlink_to(auth)
        (home / "config.toml").write_text("\n".join(
            f"[compat.{vendor}]\n" + "\n".join(f"{key} = false" for key in ("skills", "rules", "agents", "mcps", "hooks"))
            for vendor in ("claude", "cursor")
        ) + "\n[marketplace]\ndefault_skills_installs_purged = true\n")
        endpoint = str(root / "mcp.sock")
        identity = {key: str(uuid.uuid4()) for key in ("source_tile_id", "launch_id", "instance_id")}
        identity["protocol_version"] = 3
        events, failures = [], []
        condition = threading.Condition()

        class Handler(socketserver.StreamRequestHandler):
            def handle(self):
                for line in self.rfile:
                    request = json.loads(line)
                    method = request.get("method")
                    result = {}
                    if method == "initialize":
                        result = {"protocolVersion": "2024-11-05", "capabilities": {"tools": {}}, "serverInfo": {"name": "smoke", "version": "1"}}
                    elif method == "tools/list":
                        result = {"tools": [{"name": name, "description": "Smoke test tool", "inputSchema": {"type": "object", "properties": {}}} for name in TOOLS]}
                    elif method == "tools/call":
                        name, args = request["params"]["name"], request["params"].get("arguments", {})
                        if any(args.get(key) != value for key, value in identity.items()):
                            failures.append("Bridge supplied a wrong launch identity")
                        payload = {}
                        if name == "mosaic_loop_event" and args["event"].get("hookEventName") == "user_prompt_submit":
                            payload = {"decision": "block", "reason": "Mosaic transport probe: blocked before inference."}
                        result = {"content": [{"type": "text", "text": json.dumps(payload)}], "structuredContent": payload}
                        with condition:
                            events.append((name, args))
                            condition.notify_all()
                    if "id" in request:
                        self.wfile.write((json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}) + "\n").encode())
                        self.wfile.flush()

        class Server(socketserver.ThreadingUnixStreamServer):
            daemon_threads = True

        server = Server(endpoint, Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        command = f"{shlex.quote(executable)} --mosaic-loop-hook {shlex.quote(endpoint)}"
        (plugin / "plugin.json").write_text(json.dumps({"name": "mosaic-transport-probe", "version": "0.3.0"}))
        (plugin / "hooks/hooks.json").write_text(json.dumps({"hooks": {
            event: [{"hooks": [{"type": "command", "command": command, "timeout": 15}]}]
            for event in ("SessionStart", "UserPromptSubmit", "Stop", "StopCancelled", "SessionEnd")
        }}))
        (plugin / ".mcp.json").write_text(json.dumps({"mcpServers": {"mosaic-transport-probe": {
            "command": executable, "args": ["--mosaic-loop-mcp", endpoint]
        }}}))
        env = dict(os.environ, GROK_HOME=str(home), MOSAIC_LOOP_VARIANT="Mosaic Debug",
                   MOSAIC_LOOP_TILE_ID=identity["source_tile_id"], MOSAIC_LOOP_LAUNCH_ID=identity["launch_id"],
                   MOSAIC_LOOP_INSTANCE_ID=identity["instance_id"])
        process = None
        try:
            (plugin / "probe.txt").write_text("first")
            installed_result = subprocess.run(["grok", "plugin", "install", str(plugin), "--trust"], env=env, cwd=project,
                               capture_output=True, text=True, timeout=20)
            if installed_result.returncode:
                raise RuntimeError(f"Plugin registration failed: {installed_result.stdout} {installed_result.stderr}")
            inventory = json.loads(subprocess.check_output(["grok", "plugin", "list", "--json"], env=env, cwd=project, timeout=20))
            entry = next(item for item in inventory if item["name"] == "mosaic-transport-probe")
            assert Path(entry["source"]).resolve() == plugin.resolve()
            # Grok 1.0.52 copies local installs; update reports "already live"
            # without copying. Mosaic must refresh its own registered files.
            (plugin / "probe.txt").write_text("updated")
            assert (Path(entry["path"]) / "probe.txt").read_text() == "first"
            with (root / "stderr.log").open("w") as log:
                process = subprocess.Popen(["grok", "agent", "--no-leader", "stdio"], env=env, cwd=project,
                                           stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log)
                selector = selectors.DefaultSelector()
                selector.register(process.stdout, selectors.EVENT_READ)
                buffer = b""

                def rpc(number, method, params):
                    nonlocal buffer
                    process.stdin.write((json.dumps({"jsonrpc": "2.0", "id": number, "method": method, "params": params}) + "\n").encode())
                    process.stdin.flush()
                    deadline = time.monotonic() + 30
                    while time.monotonic() < deadline:
                        while b"\n" in buffer:
                            line, buffer = buffer.split(b"\n", 1)
                            item = json.loads(line)
                            if item.get("id") == number:
                                return item
                            if "id" in item and "method" in item:
                                raise AssertionError("Unexpected agent request before inference")
                        if selector.select(0.5):
                            chunk = os.read(process.stdout.fileno(), 65536)
                            if not chunk:
                                raise AssertionError("Agent exited during handshake")
                            buffer += chunk
                    raise TimeoutError(method)

                response = rpc(1, "initialize", {"protocolVersion": 1, "clientCapabilities": {}, "clientInfo": {"name": "mosaic-probe", "version": "1"}})
                assert "result" in response, "ACP initialize failed"
                response = rpc(2, "session/new", {"cwd": str(project), "mcpServers": []})
                assert "result" in response, "ACP session creation failed"
                session = response["result"]["sessionId"]

                def has(name, key, value):
                    return any(n == name and (a.get("event", {}) if name == "mosaic_loop_event" else a).get(key) == value for n, a in events)

                with condition:
                    assert condition.wait_for(lambda: has("mosaic_loop_event", "hookEventName", "session_start") and
                                              has("mosaic_loop_transport", "state", "heartbeat"), timeout=15), "Plugin hook and MCP did not both load"
                prompt = "Mosaic transport probe; this prompt must be blocked before inference."
                response = rpc(3, "session/prompt", {"sessionId": session, "prompt": [{"type": "text", "text": prompt}]})
                submitted = [a["event"] for n, a in events if n == "mosaic_loop_event" and a["event"].get("hookEventName") == "user_prompt_submit"]
                assert len(submitted) == 1 and submitted[0].get("prompt") == prompt
                assert submitted[0]["sessionId"] == session and submitted[0].get("promptId")
                assert "error" in response or response.get("result", {}).get("stopReason") in ("end_turn", "cancelled"), "Unexpected blocked prompt result"
                assert not failures, failures
                print("PASS: real plugin registration, ACP session, hook identity, MCP listing/heartbeat, ordinary prompt blocked before inference")
                selector.close()
        finally:
            if process is not None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)
            server.shutdown()
            server.server_close()
            (home / "auth.json").unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--executable", required=True, type=lambda value: str(Path(value).resolve()))
    run(parser.parse_args().executable)
