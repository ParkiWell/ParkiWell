"""Make the pictures that a person reviews before an upload."""

import pathlib

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from compose import FONTS

# Layout of the store on a 402 point wide iPhone. The search values and the
# corner of 12.8 percent were measured on apps.apple.com. The width of a tile on
# the product page is an estimate.
PAGE_WIDTH = 402
TILE_WIDTH = 236
TILE_GAP = 10
TILE_RADIUS = 30
SEARCH_WIDTH = 114
SEARCH_GAP = 8
SEARCH_RADIUS = 16
SURFACES = {"light": ("#FFFFFF", "#000000", "#D6D6DA"), "dark": ("#000000", "#FFFFFF", "#3A3A3C")}


def tile(panel: Image.Image, width: int, radius: float, edge: str) -> Image.Image:
    """Return a panel with round corners and the thin edge the store draws."""
    height = round(panel.height * width / panel.width)
    picture = panel.resize((width, height), Image.Resampling.LANCZOS).convert("RGBA")
    box = (width * 4, height * 4)
    mask = Image.new("L", box, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, box[0] - 1, box[1] - 1), radius * 4, fill=255
    )
    picture.putalpha(mask.resize((width, height), Image.Resampling.LANCZOS))
    line = Image.new("RGBA", box, (0, 0, 0, 0))
    ImageDraw.Draw(line).rounded_rectangle(
        (0, 0, box[0] - 1, box[1] - 1), radius * 4, outline=edge, width=4
    )
    picture.alpha_composite(line.resize((width, height), Image.Resampling.LANCZOS))
    return picture


def strip(
    panels: list[Image.Image], surface: str, width: int, gap: int, radius: float
) -> Image.Image:
    """Place panels side by side on the light or dark surface of the store."""
    ground, _, edge = SURFACES[surface]
    tiles = [tile(panel, width, radius, edge) for panel in panels]
    margin = gap * 2
    sheet = Image.new(
        "RGB",
        (2 * margin + len(tiles) * (width + gap) - gap, tiles[0].height + 2 * margin),
        ground,
    )
    for index, picture in enumerate(tiles):
        sheet.paste(picture, (margin + index * (width + gap), margin), picture)
    return sheet


def search_result(panels: list[Image.Image], surface: str, icon: pathlib.Path):
    """Draw the first three panels as a search result, at three pixels a point."""
    unit = 3
    ground, ink, edge = SURFACES[surface]
    first = [
        tile(panel, SEARCH_WIDTH * unit, SEARCH_RADIUS * unit, edge)
        for panel in panels[:3]
    ]
    height = 96 * unit + first[0].height
    page = Image.new("RGB", (PAGE_WIDTH * unit, height), ground)
    draw = ImageDraw.Draw(page)
    mark = tile(Image.open(icon).convert("RGB"), 60 * unit, 14 * unit, edge)
    page.paste(mark, (20 * unit, 12 * unit), mark)
    name = ImageFont.truetype(str(FONTS / "NunitoSans-SemiBold.ttf"), 17 * unit)
    small = ImageFont.truetype(str(FONTS / "NunitoSans-Regular.ttf"), 13 * unit)
    draw.text((92 * unit, 20 * unit), "ParkiWell", ink, name)
    draw.text((92 * unit, 43 * unit), "Medical", "#8A8A8E", small)
    left = (PAGE_WIDTH - 3 * SEARCH_WIDTH - 2 * SEARCH_GAP) * unit // 2
    for index, picture in enumerate(first):
        x = left + index * (SEARCH_WIDTH + SEARCH_GAP) * unit
        page.paste(picture, (x, 84 * unit), picture)
    return page


def make_previews(
    master: np.ndarray, panels: list[Image.Image], out: pathlib.Path, icon: pathlib.Path
) -> None:
    out.mkdir(parents=True, exist_ok=True)
    whole = Image.fromarray(master)
    small = (4000, round(4000 * whole.height / whole.width))
    whole.resize(small, Image.Resampling.LANCZOS).save(
        out / "panorama.jpg", quality=92, subsampling=0
    )
    for surface in SURFACES:
        strip(panels, surface, TILE_WIDTH * 2, TILE_GAP * 2, TILE_RADIUS * 2).save(
            out / f"product-page-{surface}.jpg", quality=92, subsampling=0
        )
        search_result(panels, surface, icon).save(out / f"search-{surface}.png")
    strip(panels, "light", 200, 12, 14).save(out / "thumbnails.png")
