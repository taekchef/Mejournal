#!/bin/bash
# Builds Mejournal.app from source: compiles, draws the icon, writes the bundle, signs it.
# usage: tools/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Mejournal.app
rm -rf "$app" build/icons
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

swiftc -Osize -whole-module-optimization -swift-version 5 -parse-as-library -target arm64-apple-macos12.0 Sources/*.swift -o "$app/Contents/MacOS/Mejournal"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>Mejournal</string>
	<key>CFBundleExecutable</key>
	<string>Mejournal</string>
	<key>CFBundleIconFile</key>
	<string>mark</string>
	<key>CFBundleIconName</key>
	<string>mark</string>
	<key>CFBundleIdentifier</key>
	<string>com.changfenhuang.mejournal</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Mejournal</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1.0</string>
	<key>CFBundleVersion</key>
	<string>14</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.lifestyle</string>
	<key>LSMinimumSystemVersion</key>
	<string>12.0</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

cp -R Resources/*.lproj "$app/Contents/Resources/"
cp docs/brand/wordmark.svg "$app/Contents/Resources/"
bash tools/build-icons.sh

codesign --force --sign - --timestamp=none "$app"
echo "built $app"
