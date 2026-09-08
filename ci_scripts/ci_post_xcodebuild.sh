#!/bin/sh
set -eu
# This hook also runs after a failure; never turn a failed action into a release.
if [ "${CI_XCODEBUILD_EXIT_CODE:-1}" != "0" ]; then
  exit 1
fi
if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ]; then
  printf 'Archive validation finished for commit %s.\n' "${CI_COMMIT:?}"
  printf 'Download the native Xcode Cloud archive artifact; then run Scripts/release --archive-input <archive>.\n'
  printf 'DMG notarization and website publication run through the local gated release entrypoint.\n'
fi
