#!/bin/bash
# usage: tools/snap.sh <state> [extra snapshot arguments...]
# Builds the app and renders one offscreen picture of it to build/shots/<state>.png
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/shots
state="$1"; shift
bash tools/build.sh
build/Mejournal.app/Contents/MacOS/Mejournal --snapshot --state "$state" --out "build/shots/$state.png" --now "2026-12-07T15:00:00+08:00" "$@"
