#!/bin/bash
# usage: tools/snap-all.sh [extra snapshot arguments...]
# Builds once and renders every named state to build/shots/<state>.png
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/shots
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos12.0 Sources/*.swift -o build/Mejournal 2>&1 | grep -E "error" -A4 && { echo "build failed"; exit 1; } || true
[ -x build/Mejournal ] || { echo "build failed"; exit 1; }
states="${STATES:-first first-calendar first-late first-1 first-124 first-none today hover late calendar calendar-back calendar-preview months months-preview years years-preview search hit date1 date12 date124 none notes note-hover compose format today-hover today-compose today-note image}"
for state in $states; do
  build/Mejournal --snapshot --state "$state" --out "build/shots/$state.png" --now "2026-12-07T15:00:00+08:00" "$@" || echo "snapshot $state failed"
done
ls build/shots | tr '\n' ' '
