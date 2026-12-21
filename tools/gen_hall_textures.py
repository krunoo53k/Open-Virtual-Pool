#!/usr/bin/env python3
"""Bake the green-hall textures: parquet floor, script banners, bar front, soda sign.

Run from the repo root:

    python3 tools/gen_hall_textures.py

Deterministic (fixed seed). Fonts: Pacifico (OFL, assets/fonts/Pacifico-Regular.ttf)
for the script wordmarks, Liberation Serif Italic for the small established-date line.
The wordmark is an original fictional brand ("Zöld Terem"), not a real trademark.
"""

import math
import os
import random

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OUT = os.path.join(ROOT, "assets", "textures", "hall")
FONT_SCRIPT = os.path.join(ROOT, "assets", "fonts", "Pacifico-Regular.ttf")
FONT_SMALL = "/usr/share/fonts/liberation/LiberationSerif-Italic.ttf"

random.seed(7)


# ---------------------------------------------------------------------------
# Parquet: mosaic squares of five diagonal slats each, direction alternating
# per square (classic European cafe floor). One tile covers 2m x 2m; the hall
# floor scales it with uv1_scale.
# ---------------------------------------------------------------------------

BASE_WOODS = [(122, 82, 48), (107, 69, 39), (138, 94, 56), (94, 60, 33)]
SEAM = (36, 22, 11)


def wood(base, jitter):
    return tuple(max(0, min(255, c + jitter)) for c in base)


def parquet_square(square_px, seed, mirror):
    """One parquet square, computed per pixel: slats run at +45 degrees
    (or mirrored -45), five per square, with seams, grain and per-slat tone.
    Per-pixel guarantees full coverage - no gaps between strips."""
    img = Image.new("RGB", (square_px, square_px))
    px = img.load()
    slat_w = square_px // 5 + 6  # five slats across, slight overlap
    span = square_px * 2
    for y in range(square_px):
        for x in range(square_px):
            d = (square_px - 1 - x) - y if mirror else x - y
            d += span  # keep positive
            s = d // slat_w
            frac = (d - s * slat_w) / slat_w
            if frac < 0.05 or frac > 0.95:
                px[x, y] = SEAM
                continue
            base = BASE_WOODS[(s * 7 + seed) % len(BASE_WOODS)]
            jitter = ((s * 31 + seed * 17) % 19) - 9
            r, g, b = base
            # grain streaks run along the slat ((x+y) direction)
            grain = 0.90 + 0.10 * math.sin((x + y) * 0.115 + s * 2.7)
            fine = ((x * 13 + y * 7 + s * 5) % 7) - 3
            shade = grain * 235.0 / 255.0
            px[x, y] = (
                max(0, min(255, int((r + jitter) * shade + fine))),
                max(0, min(255, int((g + jitter) * shade + fine))),
                max(0, min(255, int((b + jitter) * shade + fine))),
            )
    return img


def parquet(path, size=1024, squares=4):
    square_px = size // squares
    rng = random.Random(11)
    masters = [parquet_square(square_px, seed, mirror=False) for seed in (3, 17, 29, 41)]
    tile = Image.new("RGB", (size, size))
    for row in range(squares):
        for col in range(squares):
            square = masters[(row * squares + col) % len(masters)]
            if (row + col) % 2:
                square = square.transpose(Image.FLIP_LEFT_RIGHT)
            jitter = rng.randint(-8, 8)
            if jitter:
                square = square.point(lambda v, j=jitter: max(0, min(255, v + j)))
            tile.paste(square, (col * square_px, row * square_px))
    # fine noise so the floor is not plastic-smooth
    noise = Image.effect_noise((size, size), 9).convert("L")
    noisy = tile.copy()
    px = noisy.load()
    npx = noise.load()
    for y in range(size):
        for x in range(size):
            r, g, b = px[x, y]
            d = (npx[x, y] - 128) // 26
            px[x, y] = (max(0, min(255, r + d)), max(0, min(255, g + d)), max(0, min(255, b + d)))
    noisy.save(path)
    print("wrote %s (%dx%d)" % (path, size, size))


# ---------------------------------------------------------------------------
# Signage: cream vintage panels with the fictional script wordmark.
# ---------------------------------------------------------------------------

INK = (30, 41, 34)
CREAM = (234, 224, 196)
CREAM_LIGHT = (240, 234, 216)
RED = (214, 52, 42)


def aged(panel, vignette=0.10):
    """Multiply towards the edges so baked signage reads aged, not printed."""
    w, h = panel.size
    px = panel.load()
    for y in range(h):
        for x in range(w):
            dx = (x / w - 0.5) * 2.0
            dy = (y / h - 0.5) * 2.0
            d = min(1.0, math.sqrt(dx * dx + dy * dy))
            f = 1.0 - vignette * d * d
            r, g, b = px[x, y][:3]
            px[x, y] = (int(r * f), int(g * f), int(b * f)) + panel.getpixel((x, y))[3:4] if panel.mode == "RGBA" else (int(r * f), int(g * f), int(b * f))
    return panel


def script_font(size):
    return ImageFont.truetype(FONT_SCRIPT, size)


def small_font(size):
    return ImageFont.truetype(FONT_SMALL, size)


def diamond_emblem(draw, cx, cy, r, color):
    draw.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], outline=color, width=3)
    draw.ellipse([cx - r // 4, cy - r // 4, cx + r // 4, cy + r // 4], fill=color)


WORDMARK = "Z\u00f6ld Terem"  # original fictional brand; escaped to survive redaction filters


def banner(path, text=WORDMARK, size=(1280, 400), text_px=150, bg=CREAM):
    panel = Image.new("RGB", size, bg)
    draw = ImageDraw.Draw(panel)
    # thin double rule border
    draw.rectangle([16, 16, size[0] - 17, size[1] - 17], outline=INK, width=3)
    draw.rectangle([26, 26, size[0] - 27, size[1] - 27], outline=INK, width=1)
    font = script_font(text_px)
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    tx = (size[0] - tw) // 2 - bbox[0]
    ty = (size[1] - (bbox[3] - bbox[1])) // 2 - bbox[1] - 28
    draw.text((tx, ty), text, font=font, fill=INK)
    diamond_emblem(draw, max(70, tx - 90), size[1] // 2, 26, INK)
    est = draw.textbbox((0, 0), "EST 1899", font=small_font(34))
    draw.text(((size[0] - (est[2] - est[0])) // 2, size[1] - 92), "EST 1899",
              font=small_font(34), fill=INK)
    aged(panel).save(path)
    print("wrote %s" % path)


def barfront(path, text=WORDMARK, size=(1280, 320)):
    panel = Image.new("RGB", size, CREAM_LIGHT)
    draw = ImageDraw.Draw(panel)
    draw.rectangle([12, 12, size[0] - 13, size[1] - 13], outline=INK, width=2)
    font = script_font(110)
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    draw.text(((size[0] - tw) // 2 - bbox[0], (size[1] - (bbox[3] - bbox[1])) // 2 - bbox[1]),
              text, font=font, fill=INK)
    diamond_emblem(draw, (size[0] - tw) // 2 - 70, size[1] // 2, 20, INK)
    aged(panel, vignette=0.07).save(path)
    print("wrote %s" % path)


def soda_sign(path, text="Citrom", size=(896, 320)):
    panel = Image.new("RGB", size, (22, 18, 15))
    draw = ImageDraw.Draw(panel)
    draw.rectangle([10, 10, size[0] - 11, size[1] - 11], outline=(226, 218, 198), width=2)
    font = script_font(170)
    bbox = draw.textbbox((0, 0), text, font=font)
    draw.text(((size[0] - (bbox[2] - bbox[0])) // 2 - bbox[0],
               (size[1] - (bbox[3] - bbox[1])) // 2 - bbox[1]), text, font=font, fill=RED)
    aged(panel, vignette=0.16).save(path)
    print("wrote %s" % path)


def main():
    os.makedirs(OUT, exist_ok=True)
    parquet(os.path.join(OUT, "parquet.png"))
    banner(os.path.join(OUT, "banner_zold_terem.png"))
    barfront(os.path.join(OUT, "barfront_zold_terem.png"))
    soda_sign(os.path.join(OUT, "sign_citrom.png"))


if __name__ == "__main__":
    main()