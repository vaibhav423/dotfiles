#!/usr/bin/env python3
"""Simple grid collage generator using Pillow."""

import argparse
import math
import os
import sys
from PIL import Image, ImageOps

# Easily editable defaults
DEFAULTS = {
    "cols": 0,          # 0 = auto (ceil(sqrt(n)))
    "cell_width": 800,
    "cell_height": 600,
    "gap": 8,
    "bg": "#1e1e1e",
    "mode": "stretch",  # "stretch" (fill cell) | "contain" (keep aspect ratio)
}


def load_image(path: str) -> Image.Image:
    img = Image.open(path)
    img = ImageOps.exif_transpose(img)
    return img.convert("RGBA")


def fit_image(img: Image.Image, target_w: int, target_h: int, mode: str, bg_color: str) -> Image.Image:
    if mode == "contain":
        contained = ImageOps.contain(img, (target_w, target_h), Image.Resampling.LANCZOS)
        cell = Image.new("RGBA", (target_w, target_h), bg_color)
        x = (target_w - contained.width) // 2
        y = (target_h - contained.height) // 2
        cell.paste(contained, (x, y), contained)
        return cell
    return img.resize((target_w, target_h), Image.Resampling.LANCZOS)


def make_collage(
    paths: list[str],
    out_path: str,
    cols: int = DEFAULTS["cols"],
    cell_width: int = DEFAULTS["cell_width"],
    cell_height: int = DEFAULTS["cell_height"],
    gap: int = DEFAULTS["gap"],
    bg: str = DEFAULTS["bg"],
    mode: str = DEFAULTS["mode"],
) -> None:
    n = len(paths)
    if n < 2:
        raise ValueError("Need at least 2 images to make a collage")

    images = [load_image(p) for p in paths]

    if cols <= 0:
        cols = math.ceil(math.sqrt(n))
    cols = max(1, min(cols, n))
    rows = math.ceil(n / cols)

    canvas_w = gap + cols * cell_width + (cols - 1) * gap + gap
    canvas_h = gap + rows * cell_height + (rows - 1) * gap + gap

    canvas = Image.new("RGBA", (canvas_w, canvas_h), bg)
    inner_w = canvas_w - 2 * gap

    idx = 0
    for r in range(rows):
        row_imgs = images[idx : idx + cols]
        idx += len(row_imgs)
        k = len(row_imgs)

        # Divide full row width equally among images in this row so no blank spaces remain
        w_each = (inner_w - (k - 1) * gap) // k
        remainder = (inner_w - (k - 1) * gap) % k

        y = gap + r * (cell_height + gap)
        x = gap
        for c, img in enumerate(row_imgs):
            w = w_each + (1 if c < remainder else 0)
            tile = fit_image(img, w, cell_height, mode, bg)
            canvas.paste(tile, (x, y), tile)
            x += w + gap

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    ext = os.path.splitext(out_path)[1].lower()
    if ext in (".jpg", ".jpeg"):
        canvas.convert("RGB").save(out_path, quality=92)
    else:
        canvas.save(out_path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Create a grid collage from images.")
    parser.add_argument("--out", required=True, help="Output collage file path")
    parser.add_argument("--cols", type=int, default=DEFAULTS["cols"])
    parser.add_argument("--cell-width", type=int, default=DEFAULTS["cell_width"])
    parser.add_argument("--cell-height", type=int, default=DEFAULTS["cell_height"])
    parser.add_argument("--gap", type=int, default=DEFAULTS["gap"])
    parser.add_argument("--bg", default=DEFAULTS["bg"])
    parser.add_argument("--mode", choices=["stretch", "contain"], default=DEFAULTS["mode"])
    parser.add_argument("images", nargs="+", help="Input image paths")
    args = parser.parse_args()

    try:
        make_collage(
            paths=args.images,
            out_path=args.out,
            cols=args.cols,
            cell_width=args.cell_width,
            cell_height=args.cell_height,
            gap=args.gap,
            bg=args.bg,
            mode=args.mode,
        )
    except Exception as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
