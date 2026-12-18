#!/bin/bash
# Run from the repository root with the exact ZIP to be published.
set -euo pipefail
test "$#" -eq 1 || { echo "Usage: tools/sign-update.sh Mejournal-macOS.zip" >&2; exit 1; }
mkdir -p build
swiftc -parse-as-library -swift-version 5 Sources/Localization.swift Sources/UpdateManifest.swift tools/sign-update.swift -o build/sign-update
if [ "$1" = --initialize ]; then
    exec build/sign-update --initialize
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ditto -x -k "$1" "$tmp"
codesign --verify --strict --deep "$tmp/Mejournal.app"
build/sign-update "$1" "$tmp/Mejournal.app/Contents/Info.plist"
