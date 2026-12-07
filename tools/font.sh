#!/bin/bash
# Cuts the six characters the site's thank-you line needs out of Ma Shan Zheng (马善政毛笔楷书,
# SIL Open Font License), so the site ships a few kilobytes instead of six megabytes.
# Keep the --text argument in sync with the thank-you in docs/index.html.
# usage: tools/font.sh      (needs pyftsubset: pip install fonttools brotli)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/fonts
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/MaShanZheng-Regular.ttf" https://github.com/google/fonts/raw/main/ofl/mashanzheng/MaShanZheng-Regular.ttf
curl -fsSL -o "$work/OFL.txt" https://github.com/google/fonts/raw/main/ofl/mashanzheng/OFL.txt
pyftsubset "$work/MaShanZheng-Regular.ttf" --text="感谢林圣开源" --flavor=woff2 --output-file=docs/fonts/thanks.woff2 \
  --layout-features="" --no-hinting --name-IDs="0,1,2,3,4,5,6,13,14"
sed 's/[[:blank:]]*$//' "$work/OFL.txt" > docs/fonts/OFL.txt
ls -la docs/fonts
