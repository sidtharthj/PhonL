"""Puts the README's pictures together from what `flutter test test/stereo/store_shots_test.dart test/stereo/store_clips_test.dart` drew. Needs Pillow."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SHOTS, DOCS = ROOT / "app/build/shots", ROOT / "docs"
BACK, EDGE = (229, 226, 216), 28
POCKET = (300, 469)


def device(img, height, logical=POCKET):
    """The player cut out along its rounded body, [height] high."""
    img = img.convert("RGB")
    k = 4
    w, h = img.size
    r = (12 + min(28, max(12, min(logical) * 0.04))) * w / logical[0]
    mask = Image.new("L", (w * k // 2, h * k // 2), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), r * k / 2, fill=255)
    out = img.convert("RGBA")
    out.putalpha(mask.resize((w, h), Image.LANCZOS))
    return out.resize((round(w * height / h), height), Image.LANCZOS)


def card(size):
    big = Image.new("L", (size[0] * 3, size[1] * 3), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), EDGE * 3, fill=255)
    out = Image.new("RGBA", size, BACK + (0,))
    out.paste(BACK + (255,), (0, 0), big.resize(size, Image.LANCZOS))
    return out


def put(canvas, img, x, y, shadow=16):
    dark = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    dark.paste((32, 28, 20, 120), (x + shadow // 3, y + shadow), img.getchannel("A"))
    canvas.alpha_composite(dark.filter(ImageFilter.GaussianBlur(shadow)))
    canvas.alpha_composite(img, (x, y))


def save(img, path):
    """In full color: the soft shadows would show steps otherwise."""
    img.save(path, optimize=True)


def shot(name):
    return Image.open(SHOTS / f"store_{name}.png")


# Three players, the one with the tape in front.
hero = card((1400, 840))
side, front = 600, 710
left, right, mid = device(shot("song"), side), device(shot("search"), side), device(shot("tape"), front)
put(hero, left, 700 - mid.width // 2 - left.width - 26, 132)
put(hero, right, 700 + mid.width // 2 + 26, 132)
put(hero, mid, 700 - mid.width // 2, 60, 22)
save(hero, DOCS / "device.png")

save(shot("stereo_song").convert("RGB").resize((1536, 864), Image.LANCZOS), DOCS / "stereo_song.png")

# Pages side by side, for each part of the README.
for name, pages in {
    "songs": ("menu", "queue", "kept"),
    "lists": ("bring", "found", "sync"),
    "yours": ("downloads", "sounds", "vibration", "sleep"),
}.items():
    high, step = (570, 440) if len(pages) == 3 else (490, 335)
    row = card((1400, high + 110))
    for i, page in enumerate(pages):
        d = device(shot(page), high)
        put(row, d, round(700 + (i - (len(pages) - 1) / 2) * step - d.width / 2), 48)
    save(row, DOCS / f"{name}.png")

# Every label, the cassettes cut out of the black they were drawn on.
labels, tapes = card((1400, 580)), shot("labels").convert("RGB")
seen = tapes.convert("L").point(lambda v: 255 if v > 0 else 0)
tapes = tapes.convert("RGBA")
tapes.putalpha(seen)
tapes = tapes.crop(seen.getbbox())
put(labels, tapes, (1400 - tapes.width) // 2, (580 - tapes.height) // 2, 8)
save(labels, DOCS / "labels.png")

# Tuxedo first, as the app starts in it. Seven above, the others below them in the gaps.
colors, many, top = card((1400, 620)), len(list(SHOTS.glob("store_color_*.png"))), 7
order = [4] + [i for i in range(many) if i != 4]
for i, skin in enumerate(order):
    d, below = device(shot(f"color_{skin}"), 262), i >= top
    step = (1280 - d.width) / (top - 1)
    put(colors, d, round(60 + (i - top + 0.5 if below else i) * step), 318 if below else 32, 10)
save(colors, DOCS / "colors.png")

# What moves, filmed by test/stereo/store_clips_test.dart. One palette for all of a clip, or the colors would flicker.
def clip(name, scene, colors):
    frames = [scene(Image.open(f)).convert("RGB") for f in sorted((SHOTS / f"clip_{name}").glob("*.png"))]
    w, h = frames[0].size
    strip = Image.new("RGB", (w * 6, h))
    for i in range(6):
        strip.paste(frames[i * (len(frames) - 1) // 5], (w * i, 0))
    palette = strip.quantize(colors, method=Image.Quantize.MEDIANCUT)
    frames = [f.quantize(palette=palette, dither=Image.Dither.NONE) for f in frames]
    # The last picture stays a moment before it starts again.
    frames[0].save(DOCS / f"{name}.gif", save_all=True, append_images=frames[1:],
                   duration=[70] * (len(frames) - 1) + [900], loop=0, optimize=True)


def on_card(img):
    c = Image.new("RGBA", (400, 560), BACK + (255,))
    d = device(img, 500)
    put(c, d, (400 - d.width) // 2, 24, 12)
    return c


clip("player", on_card, 160)
clip("tape", on_card, 160)
clip("stereo", lambda img: img.convert("RGB").resize((960, 540), Image.LANCZOS), 128)

for f in sorted(DOCS.glob("*.png")) + sorted(DOCS.glob("*.gif")):
    print(f.name, Image.open(f).size, f.stat().st_size // 1024, "KB")
