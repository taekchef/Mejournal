#!/bin/bash
# Subset Liu Jian Mao Cao (SIL Open Font License) for the six-character inscription.
# Keep the --text argument in sync with the thank-you in docs/index.html.
# usage: tools/font.sh      (needs pyftsubset: pip install fonttools brotli)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/fonts
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
source_url=https://raw.githubusercontent.com/google/fonts/0bf38a8a393773912e43d57dfb8b45e7fb868044/ofl/liujianmaocao
curl -fsSL --retry 2 -o "$work/LiuJianMaoCao-Regular.ttf" "$source_url/LiuJianMaoCao-Regular.ttf"
curl -fsSL --retry 2 -o "$work/OFL.txt" "$source_url/OFL.txt"
pyftsubset "$work/LiuJianMaoCao-Regular.ttf" --text="感谢林圣开源" --flavor=woff2 --output-file="$work/liu-jian-mao-cao.woff2" \
  --layout-features="" --no-hinting --name-IDs="0,1,2,3,4,5,6,13,14"
sed 's/[[:blank:]]*$//' "$work/OFL.txt" > "$work/OFL-clean.txt"
mv "$work/OFL-clean.txt" docs/fonts/OFL.txt
mv "$work/liu-jian-mao-cao.woff2" docs/fonts/
