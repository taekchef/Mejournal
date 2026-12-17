#!/bin/bash
# Compile the native, layered icon. Runtime Dock overrides consume rendered
# NSImages, so export the same document's material for the other five designs.
set -euo pipefail
cd "$(dirname "$0")/.."
resources=build/Mejournal.app/Contents/Resources
icons="$resources/AppIcons"
work=build/icons
composer="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
mkdir -p "$work" "$icons"
swiftc -O tools/icon.swift -o build/icontool
for design in mark signature Me Mejournal M mj; do
  document="$work/$design.icon"
  build/icontool "$design" "$document"
  if [ "$design" = mark ]; then
    xcrun actool "$document" --compile "$resources" --platform macosx --target-device mac \
      --minimum-deployment-target 12.0 --optimization space --app-icon mark --output-partial-info-plist "$work/icons.plist" \
      --output-format human-readable-text --warnings --errors
  fi
  for appearance in Default Dark ClearLight ClearDark; do
    "$composer" "$document" --export-image --platform macOS --rendition "$appearance" \
      --width 103 --height 103 --scale 2 --output-file "$work/$design-$appearance.png" >/dev/null
  done
done

# Keep the layered icon intact. Only the Dock overrides need raster PNGs.
swift tools/pack-icons.swift "$work"/*.png
for icon in "$work"/*.png; do
  xcrun pngcrush -q -reduce "$icon" "$icons/$(basename "$icon")"
done
