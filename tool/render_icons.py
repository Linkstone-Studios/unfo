#!/usr/bin/env python3
"""Build Unfo icons and the macOS disk-image background.

The stamp artwork keeps its punched perforations. They sit on the brand paper,
and the whole icon is opaque. A transparent icon is what macOS shrinks onto
the generic silver tile.

The disk-image layout matches tool/package_macos_dmg.sh. Regenerate both
files together if those positions change.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
STAMP = ROOT / "assets/brand/stamp_red.png"
FRAUNCES = ROOT / "assets/fonts/Fraunces-SemiBold.ttf"
OUTFIT = ROOT / "assets/fonts/Outfit-Regular.ttf"

PAPER = (0xF7, 0xF1, 0xE4, 255)
INK = (0x24, 0x30, 0x42, 255)
MUTED = (0x40, 0x57, 0x77, 255)
RED = (0xCE, 0x61, 0x59, 255)
SAGE = (0x90, 0xA3, 0x66)
COAST = (0x5C, 0x80, 0x99)

# Largest scale whose corner perforations stay inside the dock squircle.
STAMP_SCALE = 0.84

# Points. The shell script opens the disk image at this size.
# Finder places the icons at y=180, which lines up with the arrow drawn here.
WINDOW = (680, 400)
ARROW = (268, 412, 196)


def compose(stamp: Image.Image, size: int = 1024) -> Image.Image:
    side = round(size * STAMP_SCALE)
    mark = stamp.resize((side, side), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size, size), PAPER)
    offset = (size - side) // 2
    canvas.alpha_composite(mark, (offset, offset))
    return canvas.convert("RGB")


def resize(image: Image.Image, size: int) -> Image.Image:
    if image.size[0] == size:
        return image
    return image.resize((size, size), Image.Resampling.LANCZOS)


def save_png(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, "PNG")


def wash(base: Image.Image, cx: float, cy: float, radius: float, rgb: tuple[int, int, int], peak: float) -> Image.Image:
    overlay = Image.new("RGBA", base.size, (0, 0, 0, 0))
    pixels = overlay.load()
    width, height = base.size
    x0 = max(0, int(cx - radius))
    x1 = min(width, int(cx + radius) + 1)
    y0 = max(0, int(cy - radius))
    y1 = min(height, int(cy + radius) + 1)
    for y in range(y0, y1):
        dy = y - cy
        for x in range(x0, x1):
            distance = math.hypot(x - cx, dy) / radius
            if distance >= 1:
                continue
            alpha = int(peak * 255 * (1 - distance) ** 1.6)
            if alpha:
                pixels[x, y] = (*rgb, alpha)
    return Image.alpha_composite(base, overlay)


def arrow(draw: ImageDraw.ImageDraw, scale: int, color: tuple[int, int, int, int]) -> None:
    x1, x2, y = (value * scale for value in ARROW)
    weight = 3 * scale
    head = 14 * scale
    draw.line((x1, y, x2 - head * 0.45, y), fill=color, width=weight)
    draw.polygon(
        [
            (x2 - head, y - head * 0.62),
            (x2, y),
            (x2 - head, y + head * 0.62),
        ],
        fill=color,
    )


def background(scale: int) -> Image.Image:
    width, height = WINDOW[0] * scale, WINDOW[1] * scale
    image = Image.new("RGBA", (width, height), PAPER)
    long_side = float(width)
    image = wash(image, 0.92 * width, 0.08 * height, 0.42 * long_side, RED[:3], 0.22)
    image = wash(image, 0.04 * width, 0.42 * height, 0.40 * long_side, SAGE, 0.20)
    image = wash(image, 0.72 * width, 1.00 * height, 0.42 * long_side, COAST, 0.22)

    draw = ImageDraw.Draw(image)
    title_font = ImageFont.truetype(str(FRAUNCES), 26 * scale)
    caption_font = ImageFont.truetype(str(OUTFIT), 14 * scale)
    title = "Drag Unfo to Applications"
    caption = "Eject this disk after Unfo is in Applications."
    title_width = draw.textlength(title, font=title_font)
    caption_width = draw.textlength(caption, font=caption_font)
    limit = (WINDOW[0] - 64) * scale
    if title_width > limit or caption_width > limit:
        raise SystemExit(f"disk image text is wider than the window ({title_width}, {caption_width})")
    draw.text(((width - title_width) / 2, 46 * scale), title, font=title_font, fill=INK)
    draw.text(((width - caption_width) / 2, 336 * scale), caption, font=caption_font, fill=MUTED)
    arrow(draw, scale, INK)
    return image.convert("RGB")


def main() -> None:
    stamp = Image.open(STAMP).convert("RGBA")
    master = compose(stamp)

    iconset = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for size in (16, 32, 64, 128, 256, 512, 1024):
        save_png(resize(master, size), iconset / f"app_icon_{size}.png")

    ico_sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [resize(master, size) for size in ico_sizes]
    ico_path = ROOT / "windows/runner/resources/app_icon.ico"
    frames[0].save(
        ico_path,
        format="ICO",
        sizes=[(size, size) for size in ico_sizes],
        append_images=frames[1:],
    )

    linux_dir = ROOT / "linux/runner/resources"
    for size in (48, 128, 256):
        save_png(resize(master, size), linux_dir / f"unfo_{size}.png")
    save_png(resize(master, 256), linux_dir / "unfo.png")

    packaging = ROOT / "packaging"
    save_png(background(1), packaging / "dmg-background.png")
    save_png(background(2), packaging / "dmg-background@2x.png")

    corner = master.getpixel((2, 2))
    if corner[:3] != PAPER[:3]:
        raise SystemExit(f"icon corner is not the brand paper: {corner}")
    print("wrote icons", master.size, "and disk image background", WINDOW)


if __name__ == "__main__":
    main()
