#!/bin/bash
# Builds Mejournal.app from source: compiles, draws the icon, writes the bundle, signs it.
# usage: tools/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Mejournal.app
iconset=build/Mejournal.iconset
rm -rf "$app" "$iconset" build/Mejournal.icns
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"

swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos12.0 Sources/*.swift -o "$app/Contents/MacOS/Mejournal"
swiftc -O tools/icon.swift -o build/icontool

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>Mejournal</string>
	<key>CFBundleExecutable</key>
	<string>Mejournal</string>
	<key>CFBundleIconFile</key>
	<string>Mejournal</string>
	<key>CFBundleIdentifier</key>
	<string>com.changfenhuang.mejournal</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Mejournal</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.lifestyle</string>
	<key>LSMinimumSystemVersion</key>
	<string>12.0</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

# Every size the system asks for, in each appearance it can show the Dock in.
for appearance in light dark tinted; do
  suffix=""
  [ "$appearance" != light ] && suffix="-$appearance"
  for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 \
              256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512 1024:icon_512x512@2x; do
    build/icontool "${spec%%:*}" "$appearance" "$iconset/${spec#*:}$suffix.png"
  done
done
iconutil --convert icns "$iconset" --output "$app/Contents/Resources/Mejournal.icns"

codesign --force --sign - --timestamp=none "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "built $app"
