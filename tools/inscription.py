"""Render the site's Jinglong inscription from a local copy of 云峰静龙行书 v1.000."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("font", type=Path, help="Path to the original TTF")
    args = parser.parse_args()

    pairs = ("感谢", "林圣", "开源")
    size = 48 * 6
    font = ImageFont.truetype(str(args.font), size)
    phrase = "".join(pairs)
    _, top, _, bottom = font.getbbox(phrase)
    line = Image.new("L", (round(font.getlength(phrase)), size))
    ImageDraw.Draw(line).text((0, (size - top - bottom) / 2), phrase, font=font, fill=255)

    # Cut the printed line after each pair's last stroke, including the overhang of 圣.
    alpha = Image.new("L", (3 * size, len(pairs) * size))
    left = 0
    for row, pair in enumerate(pairs):
        origin = row * 2 * size
        right = origin + font.getbbox(pair)[2]
        strip = line.crop((left, 0, right, size))
        alpha.paste(strip, (size // 2 + left - origin, row * size))
        left = right

    artwork = Image.new("LA", alpha.size, (255, 0))
    artwork.putalpha(alpha)
    output = Path(__file__).resolve().parents[1] / "docs" / "thanks-jinglong.png"
    artwork.save(output, optimize=True)


if __name__ == "__main__":
    main()
