#!/usr/bin/env python3
"""Package the existing release build. Only the DMG packaging step uses dmgbuild."""

import plistlib
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

from dmgbuild import build_dmg

root = Path(__file__).resolve().parent.parent
build = root / "build"
app = build / "Mejournal.app"
run(["codesign", "--verify", "--deep", "--strict", app], check=True)

primary = plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleIconName"]
run(["xcrun", "swiftc", root / "tools/dmg-guide.swift", "-o", build / "dmg-guide"], check=True)
for folder in sorted((app / "Contents/Resources").glob("*.lproj")):
    strings = root / "tools/guides" / (folder.stem + ".strings")
    suffix = "" if folder.stem == "zh-Hans" else "-" + folder.stem
    out = build / f"Mejournal-macOS{suffix}.dmg"
    with TemporaryDirectory(dir=build) as temp:
        guide = Path(temp) / "guide.tiff"
        run([build / "dmg-guide", strings], cwd=temp, check=True)
        run(["tiffutil", "-cathidpicheck", "guide-1.tiff", "guide-2.tiff", "-out", guide],
            cwd=temp, check=True)
        image = Path(temp) / out.name
        build_dmg(str(image), "Mejournal", settings={
            "files": [str(app)],
            "symlinks": {"Applications": "/Applications"},
            "icon": str(app / "Contents/Resources" / f"{primary}.icns"),
            "background": str(guide),
            "window_rect": ((195, 124), (600, 378)),
            "icon_locations": {"Mejournal.app": (180, 74), "Applications": (420, 74)},
            "icon_size": 88,
            "text_size": 13,
            "format": "ULMO",
        }, lookForHiDPI=False)
        run(["hdiutil", "verify", "-quiet", image], check=True)
        image.replace(out)

    print(f"{out.name} · {out.stat().st_size:,} bytes")
