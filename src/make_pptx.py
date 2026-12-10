#!/usr/bin/env python3
"""Build a PowerPoint deck with one image per slide.

Each image is scaled to fit a 16:9 slide without stretching, and centred.

Usage:
    python3 make_pptx.py -o deck.pptx page-1.png page-2.png ...
"""

from __future__ import annotations

import argparse
import io
import sys
from pathlib import Path

from PIL import Image, ImageOps
from pptx import Presentation
from pptx.util import Emu, Inches

SLIDE_WIDTH = Inches(13.333)
SLIDE_HEIGHT = Inches(7.5)
BLANK_LAYOUT = 6  # "Blank" in the default template

# Formats python-pptx can embed as they are. Anything else is re-encoded as PNG.
EMBEDDABLE = {"PNG", "JPEG", "GIF", "BMP", "TIFF"}
EXIF_ORIENTATION = 0x0112


def load_image(path: Path) -> tuple[io.BytesIO | Path, int, int]:
    """Return (image source, width px, height px), upright and embeddable."""
    with Image.open(path) as im:
        rotated = im.getexif().get(EXIF_ORIENTATION, 1) not in (1, None)
        if im.format in EMBEDDABLE and not rotated:
            return path, im.width, im.height

        fixed = ImageOps.exif_transpose(im)
        if fixed.mode not in ("RGB", "RGBA", "L", "LA", "P"):
            fixed = fixed.convert("RGBA")
        buf = io.BytesIO()
        fixed.save(buf, format="PNG")
        buf.seek(0)
        return buf, fixed.width, fixed.height


def fit(img_w: int, img_h: int, box_w: int, box_h: int) -> tuple[int, int, int, int]:
    """Largest (left, top, width, height) that fits the box, centred, same aspect ratio."""
    scale = min(box_w / img_w, box_h / img_h)
    width, height = round(img_w * scale), round(img_h * scale)
    return (box_w - width) // 2, (box_h - height) // 2, width, height


def build_deck(images: list[Path], output: Path) -> int:
    """Write a deck to output with one slide per image. Returns the slide count."""
    if not images:
        raise ValueError("no images given")

    prs = Presentation()
    prs.slide_width = SLIDE_WIDTH
    prs.slide_height = SLIDE_HEIGHT
    layout = prs.slide_layouts[BLANK_LAYOUT]

    for path in images:
        source, w, h = load_image(path)
        left, top, width, height = fit(w, h, prs.slide_width, prs.slide_height)
        slide = prs.slides.add_slide(layout)
        slide.shapes.add_picture(
            source if isinstance(source, io.BytesIO) else str(source),
            Emu(left), Emu(top), Emu(width), Emu(height),
        )

    output.parent.mkdir(parents=True, exist_ok=True)
    prs.save(str(output))
    return len(images)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Make a .pptx with one image per slide.")
    parser.add_argument("-o", "--output", required=True, type=Path, help="the .pptx file to write")
    parser.add_argument("images", nargs="+", type=Path, help="images, in slide order")
    args = parser.parse_args(argv)

    missing = [str(p) for p in args.images if not p.is_file()]
    if missing:
        print(f"error: not found: {', '.join(missing)}", file=sys.stderr)
        return 1

    try:
        count = build_deck(args.images, args.output)
    except Exception as exc:  # report any failure as one clear line
        print(f"error: {exc}", file=sys.stderr)
        return 1

    print(f"Wrote {args.output} ({count} slide{'s' if count != 1 else ''})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
