#!/usr/bin/env python3
"""Puts a picture of the prototype and a shot of the app next to each other.

    python3 test/support/side_by_side.py Library [shot name, or a path]

Looks for prototype/screens/Library.png and build/shots/Library-light.png, or -dark.png when there is no light one, and
writes build/shots/side/Library.png. Both are brought to the same width; the third panel shows where they differ.
"""
import sys
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    name = sys.argv[1]
    shots = ROOT / "build/shots"
    given = sys.argv[2] if len(sys.argv) > 2 else name
    tries = [Path(given), shots / f"{given}.png", shots / f"{given}-light.png", shots / f"{given}-dark.png"]
    shot = next((p for p in tries if p.is_file()), None)
    if shot is None:
        print(f"no shot of {given} in {shots}")
        return 1
    a = Image.open(ROOT / f"prototype/screens/{name}.png").convert("RGB")
    b = Image.open(shot).convert("RGB")
    width = min(a.width, b.width)
    a, b = (i.resize((width, round(i.height * width / i.width)), Image.LANCZOS) for i in (a, b))
    height = max(a.height, b.height)
    panels = [Image.new("RGB", (width, height), "white") for _ in range(2)]
    panels[0].paste(a)
    panels[1].paste(b)
    panels.append(ImageChops.invert(ImageChops.difference(*panels)))
    gap = 16
    out = Image.new("RGB", (3 * width + 2 * gap, height), "#888888")
    for n, p in enumerate(panels):
        out.paste(p, (n * (width + gap), 0))
    to = shots / "side" / f"{name}.png"
    to.parent.mkdir(parents=True, exist_ok=True)
    out.save(to)
    print(to)
    return 0


if __name__ == "__main__":
    sys.exit(main())
