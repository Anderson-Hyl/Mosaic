#!/bin/sh
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:?Xcode Cloud repository path is required}"
if ! command -v xcodegen >/dev/null 2>&1; then
  brew install xcodegen
fi
xcodegen --version
xcodegen generate
