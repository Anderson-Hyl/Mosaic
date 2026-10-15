#!/usr/bin/env python3
"""Embed the recorded inventory so index.html also works offline via file://."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--directory", type=Path, default=ROOT / "Design/TaskLoop/2026-10-15")
args = parser.parse_args()
folder = args.directory.resolve()
captures = json.loads((folder / "Snapshots/manifest.json").read_text())
for capture in captures:
    assert (folder / "Snapshots" / capture["file"]).is_file(), capture["file"]
payload = {"captures": captures, "markdown": (folder / "Snapshots/sample.md").read_text()}
(folder / "inventory.js").write_text("window.loopDesign = " + json.dumps(payload, ensure_ascii=False, indent=2) + ";\n")
print(f"Embedded {len(captures)} captures and Markdown sample in {folder / 'inventory.js'}")
