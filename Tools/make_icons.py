"""Draws the OptiHoraire icon and writes every asset catalog the apps need.

Run from the repository root:  python3 Tools/make_icons.py
Requires Pillow. The output is committed, so this only runs when the art changes.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent / "Resources"
SCALE = 4  # supersampling factor for smooth edges

# The mark: the letter O built from a timetable. Five columns, Monday to
# Friday. Monday and Friday are full days, cut short at the ends to round
# off the letter; Tuesday to Thursday hold a morning and an afternoon class,
# and the free middle of the week is the counter of the O. One class, the
# last on Friday, is red. Flat colour on a strict grid, in the Swiss
# tradition: paper, ink, signal red.
#
# Three appearances, as iOS 18+ asks for: light, dark, and a grayscale
# "tinted" image the system colours itself.
THEMES = {
    "light": {"paper": (242, 239, 232), "ink": (17, 17, 17), "red": (226, 35, 26)},
    "dark": {"paper": (17, 17, 17), "ink": (242, 239, 232), "red": (226, 35, 26)},
    "tinted": {"paper": (0, 0, 0), "ink": (255, 255, 255), "red": (150, 150, 150)},
}

UNITS = 8  # the day, in eight steps
# Per column: (first step, last step, colour).
COLUMNS = [
    [(1, 7, "ink")],
    [(0, 2, "ink"), (6, 8, "ink")],
    [(0, 2, "ink"), (6, 8, "ink")],
    [(0, 2, "ink"), (6, 8, "ink")],
    [(1, 5, "ink"), (5, 7, "red")],
]
GUTTER = 0.0429  # of the mark's side, between columns and between blocks


def background(width, height, theme="light"):
    """Flat paper. No gradient, no glow."""
    return Image.new("RGB", (width, height), THEMES[theme]["paper"])


def mark_layer(width, height, fraction=0.7, theme="light"):
    """The O, centred, on transparency. `fraction` is its side relative to
    the shorter edge of the canvas."""
    colours = THEMES[theme]
    w, h = width * SCALE, height * SCALE
    side = min(w, h) * fraction
    left, top = (w - side) / 2, (h - side) / 2
    gutter = side * GUTTER
    column = (side - 4 * gutter) / 5
    step = side / UNITS
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    for index, blocks in enumerate(COLUMNS):
        x0 = left + index * (column + gutter)
        for first, last, key in blocks:
            y0 = top + first * step + (gutter / 2 if first > 0 else 0)
            y1 = top + last * step - (gutter / 2 if last < UNITS else 0)
            draw.rectangle((round(x0), round(y0), round(x0 + column) - 1, round(y1) - 1), fill=colours[key] + (255,))
    return layer.resize((width, height), Image.LANCZOS)


def flat_icon(size, theme="light"):
    image = background(size, size, theme).convert("RGBA")
    image.alpha_composite(mark_layer(size, size, theme=theme))
    return image.convert("RGB")


def write_json(folder, payload):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps(payload, indent=2) + "\n")


INFO = {"author": "xcode", "version": 1}


def catalog(name):
    folder = ROOT / f"{name}.xcassets"
    write_json(folder, {"info": INFO})
    return folder


def accent_colour(folder):
    def colour(r, g, b):
        return {"color-space": "srgb", "components": {"red": f"{r / 255:.3f}", "green": f"{g / 255:.3f}", "blue": f"{b / 255:.3f}", "alpha": "1.000"}}

    write_json(folder / "AccentColor.colorset", {
        "colors": [
            {"idiom": "universal", "color": colour(17, 17, 17)},
            {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": colour(242, 239, 232)},
        ],
        "info": INFO,
    })


def single_icon(folder, platform, appearances=False):
    target = folder / "AppIcon.appiconset"
    target.mkdir(parents=True, exist_ok=True)
    flat_icon(1024).save(target / "icon-1024.png")
    images = [{"filename": "icon-1024.png", "idiom": "universal", "platform": platform, "size": "1024x1024"}]
    if appearances:
        for theme in ("dark", "tinted"):
            flat_icon(1024, theme).save(target / f"icon-1024-{theme}.png")
            images.append({
                "appearances": [{"appearance": "luminosity", "value": theme}],
                "filename": f"icon-1024-{theme}.png",
                "idiom": "universal",
                "platform": platform,
                "size": "1024x1024",
            })
    write_json(target, {"images": images, "info": INFO})


def mac_icon(folder):
    target = folder / "AppIcon.appiconset"
    target.mkdir(parents=True, exist_ok=True)
    images = []
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = points * scale
            name = f"icon-{points}@{scale}x.png"
            # macOS icons sit inside a rounded square with a margin, unlike iOS.
            canvas = Image.new("RGBA", (pixels, pixels), (0, 0, 0, 0))
            inner = round(pixels * 0.805)
            tile = flat_icon(inner).convert("RGBA")
            mask = Image.new("L", (inner * SCALE, inner * SCALE), 0)
            ImageDraw.Draw(mask).rounded_rectangle((0, 0, inner * SCALE - 1, inner * SCALE - 1), inner * SCALE * 0.225, fill=255)
            tile.putalpha(mask.resize((inner, inner), Image.LANCZOS))
            offset = (pixels - inner) // 2
            canvas.alpha_composite(tile, (offset, offset))
            canvas.save(target / name)
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{points}x{points}"})
    write_json(target, {"images": images, "info": INFO})


def layer_set(folder, name, images):
    """An image stack layer: one image set per scale."""
    layer = folder / f"{name}.imagestacklayer"
    write_json(layer, {"info": INFO})
    content = layer / "Content.imageset"
    content.mkdir(parents=True, exist_ok=True)
    entries = []
    for scale, image in images:
        filename = f"{name.lower()}@{scale}x.png"
        image.save(content / filename)
        entry = {"filename": filename, "idiom": "universal", "scale": f"{scale}x"}
        entries.append(entry)
    write_json(content, {"images": entries, "info": INFO})


def vision_icon(folder):
    stack = folder / "AppIconVision.solidimagestack"
    write_json(stack, {"info": INFO, "layers": [{"filename": "Front.solidimagestacklayer"}, {"filename": "Back.solidimagestacklayer"}]})
    for name, image in (("Back", background(1024, 1024)), ("Front", mark_layer(1024, 1024, 0.62))):
        layer = stack / f"{name}.solidimagestacklayer"
        write_json(layer, {"info": INFO})
        content = layer / "Content.imageset"
        content.mkdir(parents=True, exist_ok=True)
        image.save(content / f"{name.lower()}.png")
        write_json(content, {"images": [{"filename": f"{name.lower()}.png", "idiom": "vision", "scale": "2x"}], "info": INFO})


def tv_assets(folder):
    brand = folder / "App Icon & Top Shelf Image.brandassets"
    assets = [
        ("App Icon - App Store", "primary-app-icon", "1280x768", [(1, (1280, 768))]),
        ("App Icon", "primary-app-icon", "400x240", [(1, (400, 240)), (2, (800, 480))]),
    ]
    entries = []
    for name, role, size, scales in assets:
        stack = brand / f"{name}.imagestack"
        write_json(stack, {"info": INFO, "layers": [{"filename": "Front.imagestacklayer"}, {"filename": "Back.imagestacklayer"}]})
        layer_set(stack, "Back", [(s, background(*px)) for s, px in scales])
        layer_set(stack, "Front", [(s, mark_layer(*px, 0.66)) for s, px in scales])
        entries.append({"filename": f"{name}.imagestack", "idiom": "tv-marketing" if "Store" in name else "tv", "role": role, "size": size})

    for name, size, scales in (
        ("Top Shelf Image", "1920x720", [(1, (1920, 720)), (2, (3840, 1440))]),
        ("Top Shelf Image Wide", "2320x720", [(1, (2320, 720)), (2, (4640, 1440))]),
    ):
        imageset = brand / f"{name}.imageset"
        imageset.mkdir(parents=True, exist_ok=True)
        images = []
        for scale, (w, h) in scales:
            art = background(w, h).convert("RGBA")
            art.alpha_composite(mark_layer(w, h, 0.62))
            filename = f"top-shelf@{scale}x.png"
            art.convert("RGB").save(imageset / filename)
            images.append({"filename": filename, "idiom": "tv", "scale": f"{scale}x"})
        write_json(imageset, {"images": images, "info": INFO})
        role = "top-shelf-image-wide" if "Wide" in name else "top-shelf-image"
        entries.append({"filename": f"{name}.imageset", "idiom": "tv", "role": role, "size": size})

    write_json(brand, {"assets": entries, "info": INFO})


def main():
    ios = catalog("iOS")
    single_icon(ios, "ios", appearances=True)
    vision_icon(ios)
    accent_colour(ios)

    mac = catalog("Mac")
    mac_icon(mac)
    accent_colour(mac)

    watch = catalog("Watch")
    single_icon(watch, "watchos")
    accent_colour(watch)

    tv = catalog("TV")
    tv_assets(tv)
    accent_colour(tv)

    widgets = catalog("Widgets")
    accent_colour(widgets)
    write_json(widgets / "WidgetBackground.colorset", {
        "colors": [{"idiom": "universal"}],
        "info": INFO,
    })


if __name__ == "__main__":
    main()
