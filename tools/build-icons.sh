#!/bin/bash
# Compile all six Icon Composer documents once. The picker uses the system ICNS
# previews. The Dock gets a full primary catalog for the chosen design.
set -euo pipefail
cd "$(dirname "$0")/.."
previews=build/Mejournal.app/Contents/Resources/AppIcons
mkdir -p build/icons "$previews"
swiftc -O tools/icon.swift -o build/icontool
for design in mark signature Me Mejournal M mj; do
  document="build/icons/$design.icon"
  output="build/icons/$design"
  mkdir -p "$output"
  build/icontool "$design" "$document"
  xcrun actool "$document" --compile "$output" --platform macosx --target-device mac \
    --minimum-deployment-target 12.0 --optimization space --app-icon "$design" \
    --output-partial-info-plist "$output/Info.plist" --output-format human-readable-text --warnings --errors
  cp "$output/$design.icns" "$previews/"
done
