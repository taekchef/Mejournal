#!/bin/bash
# Subsets 仓耳周珂正大榜书 for the site's inscription. Source and license: https://tsanger.cn/product/194
# Keep the --text argument in sync with the thank-you in docs/index.html.
# usage: tools/font.sh      (needs pyftsubset: pip install fonttools brotli)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/fonts
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 2 -o "$work/bangshu.ttf" \
  'https://tsanger.cn/download/%E4%BB%93%E8%80%B3%E5%91%A8%E7%8F%82%E6%AD%A3%E5%A4%A7%E6%A6%9C%E4%B9%A6.ttf'
pyftsubset "$work/bangshu.ttf" --text="感谢林圣开源" --flavor=woff2 --output-file="$work/zhengda-bangshu.woff2" \
  --layout-features="" --no-hinting --name-IDs="0,1,2,3,4,5,6,13,14"
mv "$work/zhengda-bangshu.woff2" docs/fonts/
