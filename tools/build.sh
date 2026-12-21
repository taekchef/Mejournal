#!/bin/bash
# Builds Mejournal.app from source: compiles, draws the icon, writes the bundle, signs it.
# usage: tools/build.sh [mark|signature|Me|Mejournal|M|mj]
set -euo pipefail
cd "$(dirname "$0")/.."

primary=${1:-mark}
case "$primary" in
  mark|signature|Me|Mejournal|M|mj) ;;
  *) echo "Unknown app icon: $primary" >&2; exit 1 ;;
esac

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
	<key>CFBundleIdentifier</key>
	<string>com.changfenhuang.mejournal</string>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key>
			<string>com.changfenhuang.mejournal.widget</string>
			<key>CFBundleURLSchemes</key>
			<array><string>mejournal</string></array>
			<key>CFBundleTypeRole</key>
			<string>Viewer</string>
		</dict>
	</array>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Mejournal</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.2.4</string>
	<key>CFBundleVersion</key>
	<string>20</string>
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

widget="$app/Contents/PlugIns/MejournalWidgets.appex"
mkdir -p "$widget/Contents/MacOS" "$widget/Contents/Resources"
# Bootstrap the extension before WidgetKit calls the Swift WidgetBundle entry point.
swiftc -Osize -whole-module-optimization -swift-version 5 -parse-as-library -target arm64-apple-macos12.0 \
    -application-extension -Xlinker -e -Xlinker _NSExtensionMain -module-name MejournalWidgets \
    Sources/{Dates,Localization,Theme,WidgetData}.swift Widgets/*.swift -o "$widget/Contents/MacOS/MejournalWidgets"
cp Widgets/Info.plist "$widget/Contents/"
for key in CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion; do
    value=$(plutil -extract "$key" raw "$app/Contents/Info.plist")
    plutil -insert "$key" -string "$value" "$widget/Contents/Info.plist"
done
cp -R Resources/*.lproj "$widget/Contents/Resources/"
cp docs/brand/mark.svg "$widget/Contents/Resources/"
codesign --force --sign - --timestamp=none --entitlements Widgets/Widgets.entitlements "$widget"

swift tools/package-icons.swift "$primary"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
echo "built $app"
