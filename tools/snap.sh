#!/bin/bash
# usage: tools/snap.sh <state> [extra snapshot arguments...]
# Builds the app and renders one offscreen picture of it to build/shots/<state>.png
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/shots
state="$1"; shift
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos12.0 Sources/*.swift -o build/Mejournal 2>&1 | grep -E "error" -A4 || true
[ -x build/Mejournal ] || { echo "build failed"; exit 1; }
build/Mejournal --snapshot --state "$state" --out "build/shots/$state.png" --now "2026-12-07T15:00:00+08:00" "$@"
