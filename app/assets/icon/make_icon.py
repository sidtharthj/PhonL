"""Draws the PhonL icon and writes every size the platforms need, to where each of them looks for it.

Run with Python 3 and Pillow:  python make_icon.py
Everything is drawn here; there is no source artwork. It is the click wheel in the colors of Tuxedo, on a black square
with round corners, with play and pause on its silver button.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
APP = HERE.parent.parent
RES = APP / "android" / "app" / "src" / "main" / "res"

# Tuxedo, as in lib/device/skin.dart, a little lighter where it has to stand out at a small size.
PLATE, PLATE_LOW, EDGE = (0x26, 0x28, 0x2C), (0x12, 0x13, 0x15), (0x56, 0x5B, 0x63)
WHEEL, GROOVE = (0x3A, 0x3D, 0x43), (0x0A, 0x0B, 0x0C)
TICK, NOTCH = (0x8D, 0x93, 0x9C), (0xF1, 0xF3, 0xF5)
SILVER, SIGN = (0xC9, 0xCE, 0xD5), (0x14, 0x17, 0x1A)
WHITE, BLACK = (255, 255, 255), (0, 0, 0)

ROUND = 0.225  # The corners, as a share of the side.


def mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def diagonal(n, a, b):
    """From [a] in the upper left to [b] in the lower right."""
    ramp = Image.linear_gradient("L").resize((n, n))
    both = Image.blend(ramp, ramp.rotate(90), 0.5)
    return Image.composite(Image.new("RGB", (n, n), b), Image.new("RGB", (n, n), a), both).convert("RGBA")


def cut(img, shape):
    """Leaves of [img] what [shape] draws."""
    mask = Image.new("L", img.size, 0)
    shape(ImageDraw.Draw(mask))
    img.putalpha(mask)
    return img


def disc(img, r, a, b=None):
    """A disc in the middle of [img], shaded from [a] to [b]."""
    side = round(r * 2)
    face = cut(diagonal(side, a, b or a), lambda d: d.ellipse((0, 0, side - 1, side - 1), fill=255))
    at = round((img.width - side) / 2)
    img.alpha_composite(face, (at, at))


def turned(img, r, color):
    """A disc of turned metal: its brightness follows the angle."""
    side = round(r * 2)
    lobes = [(0, 0.0), (45, 0.10), (90, 0.0), (135, -0.14), (180, 0.0), (225, 0.20), (270, 0.0), (315, -0.14), (360, 0.0)]
    face = Image.new("RGBA", (side, side), color + (255,))
    d = ImageDraw.Draw(face)
    for a in range(0, 360, 2):
        for (a0, v0), (a1, v1) in zip(lobes, lobes[1:]):
            if a0 <= a < a1:
                v = v0 + (v1 - v0) * (a - a0) / (a1 - a0)
        d.pieslice((-side, -side, side * 2, side * 2), a - 0.5, a + 2.5, fill=mix(color, WHITE if v > 0 else BLACK, abs(v)) + (255,))
    cut(face, lambda d: d.ellipse((0, 0, side - 1, side - 1), fill=255))
    at = round((img.width - side) / 2)
    img.alpha_composite(face, (at, at))


def sign(img, unit, small, color, scale=1.0):
    """Play and pause side by side in the middle, in units of a 240th of the icon."""
    d, c = ImageDraw.Draw(img), img.width / 2
    if small:
        tip, high, bars, wide = (-36, -1), 30, (7, 25), 12
    else:
        tip, high, bars, wide = (-23, 2), 17.5, (8, 20), 7
    k = unit * scale
    d.polygon([(c + tip[0] * k, c - high * k), (c + tip[0] * k, c + high * k), (c + tip[1] * k, c)], fill=color)
    for x in bars:
        d.rounded_rectangle((c + x * k, c - high * k, c + (x + wide) * k, c + high * k), 1.2 * k, fill=color)


def wheel(img, unit, small=False, signed=True):
    """The click wheel in the middle of [img]. [small] is for 16 to 40 px: no ticks, and larger parts."""
    c = img.width / 2
    if small and not signed:
        disc(img, 108 * unit, mix(WHEEL, WHITE, 0.22), mix(WHEEL, WHITE, 0.08))
        disc(img, 86 * unit, GROOVE)
        return disc(img, 80 * unit, mix(SILVER, WHITE, 0.4), SILVER)
    if small:
        disc(img, 96 * unit, mix(WHEEL, WHITE, 0.22), mix(WHEEL, WHITE, 0.08))
        disc(img, 66 * unit, GROOVE)
        disc(img, 60 * unit, mix(SILVER, WHITE, 0.4), SILVER)
        return sign(img, unit, True, SIGN)
    soft = Image.new("RGBA", img.size, BLACK + (0,))
    r = 89 * unit
    ImageDraw.Draw(soft).ellipse((c - r, c - r + 3 * unit, c + r, c + r + 3 * unit), fill=BLACK + (150,))
    img.alpha_composite(soft.filter(ImageFilter.GaussianBlur(4 * unit)))
    disc(img, 90 * unit, GROOVE)
    disc(img, 88 * unit, mix(WHEEL, WHITE, 0.30), mix(WHEEL, BLACK, 0.45))  # A thin rim that catches the light.
    turned(img, 86.6 * unit, WHEEL)
    d = ImageDraw.Draw(img)

    def ray(a, r0, r1, width, fill, ends=False):
        p = [(c + math.cos(a) * r * unit, c + math.sin(a) * r * unit) for r in (r0, r1)]
        d.line(p, fill=fill, width=max(1, round(width * unit)))
        if ends:
            for x, y in p:
                e = width * unit / 2
                d.ellipse((x - e, y - e, x + e, y + e), fill=fill)

    for i in range(60):
        ray(i * math.pi / 30, 75.5, 81, 1.1, TICK)
    ray(math.radians(-50), 60, 72, 5.5, NOTCH, ends=True)
    disc(img, 45.5 * unit, GROOVE)
    disc(img, 42 * unit, mix(SILVER, WHITE, 0.85), mix(SILVER, BLACK, 0.45))
    disc(img, 40.6 * unit, mix(SILVER, WHITE, 0.45), mix(SILVER, BLACK, 0.10))
    sign(img, unit, False, SIGN)


def finer(size):
    return size * (16 if size <= 48 else 8 if size <= 128 else 4 if size <= 512 else 2)


def icon(size, small=False, margin=0.0):
    """The wheel on its square with round corners."""
    n, tiny = finer(size), size <= 16
    m = round(n * margin)
    side = n - 2 * m
    edge = max(1, round(side * (0.008 if not small else 0.02)))
    plate = diagonal(side, mix(EDGE, WHITE, 0.12), mix(EDGE, BLACK, 0.45))  # Seen as a thin edge, also on black.
    cut(plate, lambda d: d.rounded_rectangle((0, 0, side - 1, side - 1), side * ROUND, fill=255))
    front = side - 2 * edge
    plate.alpha_composite(cut(diagonal(front, PLATE, PLATE_LOW),
                              lambda d: d.rounded_rectangle((0, 0, front - 1, front - 1), side * ROUND - edge, fill=255)), (edge, edge))
    wheel(plate, side / 240, small, signed=not tiny)
    out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    out.alpha_composite(plate, (m, m))
    out = out.resize((size, size), Image.LANCZOS)
    if tiny:  # Shrunk, the sign would be a smudge, so it is set dot by dot.
        for y, row in enumerate(["#...#.#", "##..#.#", "###.#.#", "###.#.#", "##..#.#", "#...#.#"]):
            for x, c in enumerate(row):
                if c == "#":
                    out.putpixel((5 + x, 5 + y), SIGN + (255,))
    return out


def menu_bar(size):
    """For the menu bar of a Mac, which colors it by itself: only the outline counts."""
    n = size * 16
    img = Image.new("L", (n, n), 0)
    d, c = ImageDraw.Draw(img), n / 2
    for r, v in ((0.47, 255), (0.395, 0)):
        d.ellipse((c - r * n, c - r * n, c + r * n, c + r * n), fill=v)
    sign(img, n / 240, True, 255, scale=1.45)
    out = Image.new("RGBA", (n, n), BLACK + (255,))
    out.putalpha(img)
    return out.resize((size, size), Image.LANCZOS)


def save(img, path, **how):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True, **how)


def main():
    save(icon(1024), HERE.parent / "icon.png")
    save(icon(32, small=True), HERE.parent / "tray.png")
    save(menu_bar(36), HERE.parent / "tray_mac.png")

    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    images = [icon(s, small=s <= 40) for s in sizes]
    images[-1].save(APP / "windows" / "runner" / "resources" / "app_icon.ico", sizes=[(s, s) for s in sizes], append_images=images[:-1])

    for s in (16, 32, 64, 128, 256, 512, 1024):
        save(icon(s, small=s <= 32, margin=0.0 if s <= 16 else 0.098),
             APP / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset" / f"app_icon_{s}.png")

    # Each launcher cuts these to its own shape. They are 108 units wide; only the middle 66 are always visible.
    save(diagonal(432, PLATE, PLATE_LOW).convert("RGB"), RES / "drawable-nodpi" / "ic_launcher_background.png")
    front = Image.new("RGBA", (432 * 4,) * 2, (0, 0, 0, 0))
    wheel(front, front.width * 0.56 / 180)
    save(front.resize((432, 432), Image.LANCZOS), RES / "drawable-nodpi" / "ic_launcher_foreground.png")
    for name, s in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
        save(icon(s), RES / f"mipmap-{name}" / "ic_launcher.png")


if __name__ == "__main__":
    main()
