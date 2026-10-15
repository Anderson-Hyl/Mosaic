#!/usr/bin/env python3
"""Exercise the built app's MCP helper during a long check; no GUI or model."""
import argparse
import json
import os
import socketserver
import subprocess
import tempfile
import threading
import time
import uuid


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--executable", required=True)
    args = parser.parse_args()
    identity = {key: str(uuid.uuid4()) for key in ("source_tile_id", "launch_id", "instance_id")}
    heartbeats = []
    check_started = threading.Event()

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            for line in self.rfile:
                message = json.loads(line)
                method = message.get("method")
                if method == "initialize":
                    result = {"protocolVersion": "2024-11-05", "capabilities": {"tools": {}}, "serverInfo": {"name": "probe", "version": "1"}}
                elif method == "tools/list":
                    result = {"tools": [{"name": "mosaic_loop_run_check", "description": "Transport probe", "inputSchema": {"type": "object"}}]}
                elif method == "tools/call":
                    params = message["params"]
                    arguments = params["arguments"]
                    assert all(arguments.get(key) == value for key, value in identity.items())
                    assert arguments.get("bridge_id")
                    if params["name"] == "mosaic_loop_run_check":
                        check_started.set()
                        time.sleep(9)  # Exceeds the old 8-second socket deadline.
                    elif arguments.get("state") == "heartbeat" and check_started.is_set():
                        heartbeats.append(time.monotonic())
                    result = {"content": [{"type": "text", "text": "{}"}], "structuredContent": {"transport_probe": True}}
                else:
                    result = {}
                if "id" in message:
                    self.wfile.write((json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}) + "\n").encode())
                    self.wfile.flush()

    class Host(socketserver.ThreadingUnixStreamServer):
        daemon_threads = True

    with tempfile.TemporaryDirectory(prefix="mosaic-check-transport-", dir="/tmp") as directory:
        endpoint = directory + "/mcp.sock"
        host = Host(endpoint, Handler)
        threading.Thread(target=host.serve_forever, daemon=True).start()
        env = dict(os.environ, MOSAIC_LOOP_TILE_ID=identity["source_tile_id"],
                   MOSAIC_LOOP_LAUNCH_ID=identity["launch_id"], MOSAIC_LOOP_INSTANCE_ID=identity["instance_id"],
                   MOSAIC_LOOP_VARIANT="Mosaic Debug")
        requests = [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
            {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "mosaic_loop_run_check", "arguments": {}}},
        ]
        try:
            completed = subprocess.run([args.executable, "--mosaic-loop-mcp", endpoint],
                input="".join(json.dumps(value) + "\n" for value in requests), env=env,
                capture_output=True, text=True, timeout=20, check=True)
            replies = [json.loads(line) for line in completed.stdout.splitlines()]
            assert [reply["id"] for reply in replies] == [1, 2, 3], "Helper lost a response during the long check"
            assert replies[1]["result"]["tools"][0]["name"] == "mosaic_loop_run_check"
            assert replies[2]["result"]["structuredContent"]["transport_probe"]
            assert len(heartbeats) >= 3, "Connection lease must stay alive while a check waits"
            print("PASS: built MCP helper lists run_check, preserves identity, waits beyond 8 seconds and keeps heartbeats alive")
        finally:
            host.shutdown()
            host.server_close()


if __name__ == "__main__":
    main()
