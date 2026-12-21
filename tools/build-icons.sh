#!/bin/bash
# Compile the same layered artwork and native .icns for all six designs.
set -euo pipefail
cd "$(dirname "$0")/.."
resources=build/Mejournal.app/Contents/Resources
primary=${1:-mark}
work=build/icons
mkdir -p "$work"
swiftc -O tools/icon.swift -o build/icontool
for design in mark signature Me Mejournal M mj; do
  document="$work/$design.icon"
  build/icontool "$design" "$document"
  if [ "$design" = "$primary" ]; then
    output="$resources"
    info="$work/icons.plist"
  else
    output="$resources/AppIcons/$design/Resources"
    info="$resources/AppIcons/$design/Info.plist"
    mkdir -p "$output"
  fi
  xcrun actool "$document" --compile "$output" --platform macosx --target-device mac \
    --minimum-deployment-target 12.0 --optimization space --app-icon "$design" \
    --output-partial-info-plist "$info" --output-format human-readable-text --warnings --errors
done
for key in CFBundleIconFile CFBundleIconName; do
  value=$(plutil -extract "$key" raw "$work/icons.plist")
  plutil -replace "$key" -string "$value" build/Mejournal.app/Contents/Info.plist
done
