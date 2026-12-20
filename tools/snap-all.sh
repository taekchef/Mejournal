#!/bin/bash
# usage: tools/snap-all.sh [extra snapshot arguments...]
# Builds once and renders every named state to build/shots/<state>.png
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/shots
bash tools/build.sh
states="${STATES:-first first-calendar first-late first-1 first-124 first-none today hover late calendar calendar-back calendar-preview months months-preview years years-preview search hit date1 date12 date124 none notes card-hover note-hover compose format today-hover today-compose today-note image}"
for state in $states; do
  build/Mejournal.app/Contents/MacOS/Mejournal --snapshot --state "$state" --out "build/shots/$state.png" --now "2026-12-07T15:00:00+08:00" "$@" || echo "snapshot $state failed"
done
ls build/shots | tr '\n' ' '
