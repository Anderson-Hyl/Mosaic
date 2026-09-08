#!/bin/sh
set -eu
# Test actions already run the complete shared scheme. Archive has its own
# test gate because Cloud actions execute in independent environments.
if [ "${CI_XCODEBUILD_ACTION:-}" != "archive" ]; then
  exit 0
fi
cd "${CI_PRIMARY_REPOSITORY_PATH:?Xcode Cloud repository path is required}"
test "$(git rev-parse HEAD)" = "${CI_COMMIT:?Xcode Cloud commit is required}"
exec Scripts/release-tests --derived-data "${CI_DERIVED_DATA_PATH:?}/ReleaseGate" \
  --output .build/ReleaseTests
