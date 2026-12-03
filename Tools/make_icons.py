"""Draws the OptiHoraire icon and writes every asset catalog the apps need.

Run from the repository root:  python3 Tools/make_icons.py
Requires Pillow. The output is committed, so this only runs when the art changes.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent / "Resources"
SCALE = 4  # supersampling factor for smooth edges

TOP = (61, 102, 245)
BOTTOM = (28, 52, 160)
SHEET = (255, 255, 255)
BLOCKS = [(255, 149, 0), (52, 199, 89), (255, 55, 95), (48, 176, 199), (175, 82, 222)]

# (day, first slot, last slot, colour) on a 5 × 10 sheet
LAYOUT = [
    (0, 1, 3, 0), (0, 5, 7, 1),
    (1, 0, 2, 2), (1, 4, 8, 3),
    (2, 2, 4, 0), (2, 6, 7, 4),
    (3, 1, 2, 1), (3, 4, 6, 2),
    (4, 0, 3, 3), (4, 5, 7, 0),
]


def gradient(width, height):
    image = Image.new("RGB", (width, height))
    pixels = image.load()
    for y in range(height):
        t = y / max(height - 1, 1)
        colour = tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM))
        for x in range(width):
            pixels[x, y] = colour
    return image


def sheet_layer(width, height, box_fraction=0.62):
    """The white schedule sheet with its coloured blocks, on transparency."""
    w, h = width * SCALE, height * SCALE
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    side = min(w, h) * box_fraction
    left, top = (w - side) / 2, (h - side) / 2
    radius = side * 0.11

    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (left, top + side * 0.03, left + side, top + side * 1.03), radius, fill=(8, 20, 70, 110)
    )
    layer.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(side * 0.035)))

    draw = ImageDraw.Draw(layer)
    draw.rounded_rectangle((left, top, left + side, top + side), radius, fill=SHEET + (255,))

    header = side * 0.16
    draw.rounded_rectangle((left, top, left + side, top + header + radius), radius, fill=(236, 240, 252, 255))
    draw.rectangle((left, top + header, left + side, top + header + radius), fill=SHEET + (255,))

    pad = side * 0.08
    grid_left, grid_top = left + pad, top + header + pad * 0.6
    grid_w, grid_h = side - 2 * pad, side - header - pad * 1.6
    gap = grid_w * 0.035
    col_w = (grid_w - 4 * gap) / 5
    row_h = grid_h / 10
    for day, first, last, colour in LAYOUT:
        x0 = grid_left + day * (col_w + gap)
        y0 = grid_top + first * row_h + gap / 2
        y1 = grid_top + (last + 1) * row_h - gap / 2
        draw.rounded_rectangle((x0, y0, x0 + col_w, y1), col_w * 0.22, fill=BLOCKS[colour] + (255,))

    return layer.resize((width, height), Image.LANCZOS)


def flat_icon(size):
    image = gradient(size, size).convert("RGBA")
    image.alpha_composite(sheet_layer(size, size))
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
            {"idiom": "universal", "color": colour(43, 89, 230)},
            {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": colour(100, 140, 255)},
        ],
        "info": INFO,
    })


def single_icon(folder, platform):
    target = folder / "AppIcon.appiconset"
    target.mkdir(parents=True, exist_ok=True)
    flat_icon(1024).save(target / "icon-1024.png")
    write_json(target, {
        "images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": platform, "size": "1024x1024"}],
        "info": INFO,
    })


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
    for name, image in (("Back", gradient(1024, 1024)), ("Front", sheet_layer(1024, 1024, 0.6))):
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
        layer_set(stack, "Back", [(s, gradient(*px)) for s, px in scales])
        layer_set(stack, "Front", [(s, sheet_layer(*px, 0.7)) for s, px in scales])
        entries.append({"filename": f"{name}.imagestack", "idiom": "tv-marketing" if "Store" in name else "tv", "role": role, "size": size})

    for name, size, scales in (
        ("Top Shelf Image", "1920x720", [(1, (1920, 720)), (2, (3840, 1440))]),
        ("Top Shelf Image Wide", "2320x720", [(1, (2320, 720)), (2, (4640, 1440))]),
    ):
        imageset = brand / f"{name}.imageset"
        imageset.mkdir(parents=True, exist_ok=True)
        images = []
        for scale, (w, h) in scales:
            art = gradient(w, h).convert("RGBA")
            art.alpha_composite(sheet_layer(w, h, 0.7))
            filename = f"top-shelf@{scale}x.png"
            art.convert("RGB").save(imageset / filename)
            images.append({"filename": filename, "idiom": "tv", "scale": f"{scale}x"})
        write_json(imageset, {"images": images, "info": INFO})
        role = "top-shelf-image-wide" if "Wide" in name else "top-shelf-image"
        entries.append({"filename": f"{name}.imageset", "idiom": "tv", "role": role, "size": size})

    write_json(brand, {"assets": entries, "info": INFO})


def main():
    ios = catalog("iOS")
    single_icon(ios, "ios")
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
