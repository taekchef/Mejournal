#!/bin/bash
# Run tools/build.sh first. Optional arguments select the languages to render.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "$PWD/build/site.XXXXXX")
trap 'rm -rf "$work"' EXIT
bundle="$work/Mejournal.app/Contents"
mkdir -p "$bundle/MacOS"
cp -R build/Mejournal.app/Contents/{Resources,Info.plist} "$bundle/"
swiftc -D SITE_SHOTS -swift-version 5 -whole-module-optimization -parse-as-library \
    -target arm64-apple-macos12.0 Sources/*.swift tools/site-shots.swift -o "$bundle/MacOS/Mejournal"
for resource in "$bundle"/Resources/*.lproj; do
    code=$(basename "$resource" .lproj)
    if [[ "$#" -gt 0 && " $* " != *" $code "* ]]; then continue; fi
    region=$(python3 -c 'import json,sys; print(json.load(open("tools/samples.json"))[sys.argv[1]]["region"])' "$code")
    HOME="$work" CFFIXED_USER_HOME="$work" MEJOURNAL_BACKGROUND=1 \
        "$bundle/MacOS/Mejournal" "$code" -AppleLanguages "($code)" -AppleLocale "$region"
done
