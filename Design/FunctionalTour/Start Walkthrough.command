#!/bin/bash
# Double-click in Finder, then start your own screen recording during the countdown.
set -euo pipefail
walkthrough_root="$(cd "$(dirname "$0")/../.." && pwd)"
exec /usr/bin/env python3 "$walkthrough_root/Scripts/walkthrough" "$@"
