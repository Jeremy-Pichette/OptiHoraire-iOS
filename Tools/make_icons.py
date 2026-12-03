"""Draws the OptiHoraire icon and writes every asset catalog the apps need.

Run from the repository root:  python3 Tools/make_icons.py
Requires Pillow. The output is committed, so this only runs when the art changes.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent / "Resources"
SCALE = 4  # supersampling factor for smooth edges

# Three appearances, as iOS 18+ asks for: light, dark, and a grayscale
# "tinted" image the system colours itself.
THEMES = {
    "light": {
        "top": (66, 120, 255), "bottom": (22, 52, 168), "glow": (140, 190, 255),
        "sheet_top": (255, 255, 255), "sheet_bottom": (238, 243, 253),
        "header": (24, 58, 170), "shadow": (6, 18, 70, 120),
        "blocks": [(255, 107, 74), (255, 176, 32), (52, 199, 89), (40, 178, 204)],
    },
    "dark": {
        "top": (34, 42, 62), "bottom": (10, 13, 22), "glow": (70, 96, 160),
        "sheet_top": (50, 56, 72), "sheet_bottom": (36, 41, 54),
        "header": (92, 136, 255), "shadow": (0, 0, 0, 160),
        "blocks": [(255, 125, 95), (255, 190, 60), (75, 215, 110), (70, 200, 225)],
    },
    "tinted": {
        "top": (0, 0, 0), "bottom": (0, 0, 0), "glow": (0, 0, 0),
        "sheet_top": (88, 88, 88), "sheet_bottom": (74, 74, 74),
        "header": (235, 235, 235), "shadow": (0, 0, 0, 0),
        "blocks": [(255, 255, 255), (200, 200, 200), (235, 235, 235), (170, 170, 170)],
    },
}

# A week packed tight: blocks of different lengths fitted together, the way
# the solver fits sessions. (day, first row, last row, colour) on 5 × 8 rows.
LAYOUT = [
    (0, 0, 2, 0), (0, 4, 7, 2),
    (1, 1, 4, 3), (1, 6, 7, 1),
    (2, 0, 1, 1), (2, 3, 6, 0),
    (3, 0, 3, 2), (3, 5, 7, 3),
    (4, 1, 2, 3), (4, 4, 7, 1),
]


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def gradient(width, height, theme="light"):
    """Vertical gradient lit from the top left, like light falling on glass."""
    colours = THEMES[theme]
    image = Image.new("RGB", (width, height))
    pixels = image.load()
    cx, cy = width * 0.25, height * 0.05
    reach = (width ** 2 + height ** 2) ** 0.5 * 0.75
    for y in range(height):
        base = lerp(colours["top"], colours["bottom"], y / max(height - 1, 1))
        for x in range(width):
            d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5 / reach
            glow = max(0.0, 1 - d) ** 2 * 0.35
            pixels[x, y] = lerp(base, colours["glow"], glow)
    return image


def vertical_fill(size, top, bottom):
    w, h = size
    column = Image.new("RGB", (1, h))
    for y in range(h):
        column.putpixel((0, y), lerp(top, bottom, y / max(h - 1, 1)))
    return column.resize((w, h))


def sheet_layer(width, height, box_fraction=0.7, theme="light"):
    """The week sheet with its packed blocks, on transparency."""
    colours = THEMES[theme]
    w, h = width * SCALE, height * SCALE
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    side = min(w, h) * box_fraction
    left, top = (w - side) / 2, (h - side) / 2 + side * 0.01
    radius = side * 0.16
    box = (round(left), round(top), round(left + side), round(top + side))

    if colours["shadow"][3]:
        shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            (box[0], box[1] + side * 0.035, box[2], box[3] + side * 0.035), radius, fill=colours["shadow"]
        )
        layer.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(side * 0.045)))

    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius, fill=255)
    sheet = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fill = vertical_fill((box[2] - box[0], box[3] - box[1]), colours["sheet_top"], colours["sheet_bottom"])
    sheet.paste(fill, box[:2])
    draw = ImageDraw.Draw(sheet)

    header = side * 0.19
    draw.rectangle((box[0], box[1], box[2], box[1] + header), fill=colours["header"])
    layer.alpha_composite(Image.composite(sheet, Image.new("RGBA", (w, h), (0, 0, 0, 0)), mask))

    draw = ImageDraw.Draw(layer)
    pad = side * 0.085
    grid_left, grid_top = left + pad, top + header + pad * 0.75
    grid_w, grid_h = side - 2 * pad, side - header - pad * 1.75
    gap = grid_w * 0.05
    col_w = (grid_w - 4 * gap) / 5
    row_h = (grid_h + gap) / 8
    for day, first, last, colour in LAYOUT:
        x0 = grid_left + day * (col_w + gap)
        y0 = grid_top + first * row_h
        y1 = grid_top + (last + 1) * row_h - gap
        draw.rounded_rectangle((x0, y0, x0 + col_w, y1), col_w * 0.3, fill=colours["blocks"][colour] + (255,))

    return layer.resize((width, height), Image.LANCZOS)


def flat_icon(size, theme="light"):
    image = gradient(size, size, theme).convert("RGBA")
    image.alpha_composite(sheet_layer(size, size, theme=theme))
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
    for name, image in (("Back", gradient(1024, 1024)), ("Front", sheet_layer(1024, 1024, 0.62))):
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
