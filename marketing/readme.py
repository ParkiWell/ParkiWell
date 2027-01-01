#!/usr/bin/env python3
"""Make the pictures of the main README.

    python marketing/readme.py

Two of them join the finished App Store panels, so run generate.py first when that
design changed. The other two show captures from marketing/raw on a ground in the
colors of the silk.
"""

import math
import pathlib

from PIL import Image, ImageColor, ImageDraw, ImageFilter

HERE = pathlib.Path(__file__).resolve().parent
RAW = HERE / "raw"
OUT = HERE / "readme"

# GitHub shows a README at most about 1,000 pixels wide, so this stays sharp on a
# display with two pixels per point.
WIDTH, HEIGHT = 2400, 1304
CORNER = 56

PANELS = sorted((HERE / "appstore" / "iphone").glob("*.png"))

# The ground changes from the first color at the top left to the last one at the
# bottom right.
BANNERS = {
    "motion-coach": {
        "ground": ["#070D1C", "#0A1A48", "#0E2C7C", "#1B4BC0", "#4F8FFB"],
        "screens": [
            "readme/exercise.jpg",
            "readme/routine.jpg",
            "readme/report.jpg",
            "readme/comparison.jpg",
        ],
    },
    "setup": {
        "ground": ["#F3F7FF", "#EBF2FF", "#C3DDFF", "#8FC6FF", "#4F8FFB"],
        "screens": [
            "readme/welcome.jpg",
            "readme/focus.jpg",
            "readme/home-large-text.jpg",
            "readme/home-dark.jpg",
        ],
    },
}


def rounded(size: tuple[int, int], radius: int) -> Image.Image:
    """Return a mask with smooth round corners."""
    mask = Image.new("L", (size[0] * 4, size[1] * 4))
    box = (0, 0, size[0] * 4 - 1, size[1] * 4 - 1)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius * 4, fill=255)
    return mask.resize(size, Image.LANCZOS)


def join(panels: list[pathlib.Path]) -> Image.Image:
    """Put neighboring panels back together."""
    pictures = [Image.open(panel).convert("RGB") for panel in panels]
    width, height = pictures[0].size
    joined = Image.new("RGB", (width * len(pictures), height))
    for index, picture in enumerate(pictures):
        joined.paste(picture, (index * width, 0))
    return joined


def phone(capture: pathlib.Path, width: int) -> Image.Image:
    """Return a capture with a thin dark frame."""
    edge, radius = 11, round(width * 0.145)
    screen = Image.open(capture).convert("RGB")
    size = (width - 2 * edge, round((width - 2 * edge) * screen.height / screen.width))
    body = Image.new("RGBA", (width, size[1] + 2 * edge), "#0B1222")
    screen = screen.resize(size, Image.LANCZOS)
    body.paste(screen, (edge, edge), rounded(size, radius - edge))
    body.putalpha(rounded(body.size, radius))
    return body


def silk(colors: list[str]) -> Image.Image:
    """Return a soft gradient that bends like the silk of the panorama."""
    stops = [ImageColor.getrgb(color) for color in colors]
    small = Image.new("RGB", (WIDTH // 8, HEIGHT // 8))
    for y in range(small.height):
        for x in range(small.width):
            across, down = x / small.width, y / small.height
            bend = 0.10 * math.sin(across * 5.2 + 0.6) * (1 - 0.4 * down)
            place = min(max(0.55 * across + 0.45 * down + bend, 0), 0.9999)
            index, part = divmod(place * (len(stops) - 1), 1)
            first, second = stops[int(index)], stops[int(index) + 1]
            color = (round(a + (b - a) * part) for a, b in zip(first, second))
            small.putpixel((x, y), tuple(color))
    return small.resize((WIDTH, HEIGHT), Image.BICUBIC).filter(
        ImageFilter.GaussianBlur(24)
    )


def banner(colors: list[str], screens: list[str]) -> Image.Image:
    """Show captures side by side, each second one a little lower."""
    picture = silk(colors).convert("RGBA")
    width, gap = 486, 62
    start = (WIDTH - len(screens) * width - (len(screens) - 1) * gap) // 2
    for index, name in enumerate(screens):
        device = phone(RAW / name, width)
        margin = (HEIGHT - device.height) // 2
        place = (start + index * (width + gap), margin + (34 if index % 2 else -34))
        shadow = Image.new("RGBA", picture.size)
        shade = Image.new("RGBA", device.size, (6, 16, 48, 105))
        shadow.paste(shade, (place[0], place[1] + 24), device.getchannel("A"))
        picture.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(32)))
        picture.alpha_composite(device, place)
    return picture.convert("RGB")


def save(name: str, picture: Image.Image) -> None:
    """Write a picture with round corners, which suit light and dark pages."""
    size = (WIDTH, round(WIDTH * picture.height / picture.width))
    picture = picture.resize(size, Image.LANCZOS)
    picture.putalpha(rounded(size, CORNER))
    picture.save(OUT / f"{name}.webp", quality=88, method=6)


def mark() -> Image.Image:
    """Return the logo of the welcome screen in the shape of an app icon."""
    screen = Image.open(RAW / "readme" / "welcome.jpg").convert("RGB")
    icon = screen.crop((165, 202, 635, 672)).resize((288, 288), Image.LANCZOS)
    icon.putalpha(rounded(icon.size, 66))
    return icon


def main() -> None:
    OUT.mkdir(exist_ok=True)
    mark().save(OUT / "mark.webp", quality=92, method=6)
    panorama = join(PANELS)
    middle = panorama.width // 2
    save("overview", panorama.crop((0, 0, middle, panorama.height)))
    save("records", panorama.crop((middle, 0, panorama.width, panorama.height)))
    for name, parts in BANNERS.items():
        save(name, banner(parts["ground"], parts["screens"]))


if __name__ == "__main__":
    main()
