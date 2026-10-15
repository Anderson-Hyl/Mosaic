#!/usr/bin/env python3
"""Probe CLI control messages, without sending a user prompt or invoking a model.

Uses the installed CLI and its existing login. Only the newly launched process
group is cleaned up; user sessions and configuration are never edited.
"""
import json
import os
import shutil
import signal
import subprocess
import tempfile


def main():
    executable = shutil.which("agy")
    if not executable:
        raise SystemExit("agy executable not found")
    version = subprocess.check_output([executable, "--version"], text=True, timeout=10).strip()
    reports = []
    for event in ("control_request", "control_response"):
        with tempfile.TemporaryDirectory(prefix="mosaic-agy-control-") as directory:
            process = subprocess.Popen(
                [executable, "--input-format", "stream-json", "--output-format", "stream-json", "--mode", "plan"],
                cwd=directory, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                text=True, start_new_session=True,
            )
            try:
                stdout, _ = process.communicate(json.dumps({"event": event}) + "\n", timeout=20)
            finally:
                if process.poll() is None:
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                process.wait()
            messages = [json.loads(line) for line in stdout.splitlines() if line.startswith("{")]
            result = next((m.get("result", {}) for m in messages if m.get("event") == "result"), {})
            error = result.get("error", "")
            rejected = process.returncode == 2 and result.get("status") == "ERROR" and "control" in error.lower()
            reports.append({"message": event, "exit_code": process.returncode,
                            "control_rejected": rejected, "error": error[:500]})
    print(json.dumps({"adapter": "agy", "version": version, "sent_user_prompt": False,
                      "loop_control_available": False, "probes": reports}, ensure_ascii=False))
    if not all(report["control_rejected"] for report in reports):
        raise SystemExit("Unexpected control protocol result; inspect before enabling any adapter")


if __name__ == "__main__":
    main()
