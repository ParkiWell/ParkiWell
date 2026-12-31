"""Put the raw captures and the type on the rendered scene, and cut the panels."""

import io
import math
import pathlib
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import uharfbuzz as hb
from PIL import Image, ImageCms, ImageDraw, ImageFilter, ImageFont

from layout import ROOT, Campaign, CampaignError, Item

FONTS = ROOT.parents[1] / "assets" / "fonts"
SRGB = ImageCms.createProfile("sRGB")
# The light that is left in a shadow, as linear red, green, and blue. It is blue,
# like the shadows on the silk.
SHADOW = np.array([0.02, 0.10, 0.42], np.float32)
# Type and masks are drawn at this multiple and averaged down.
FINE = 4


def to_linear(values: np.ndarray) -> np.ndarray:
    v = values.astype(np.float32) / 255
    return np.where(v > 0.04045, ((v + 0.055) / 1.055) ** 2.4, v / 12.92)


def to_srgb(values: np.ndarray, noise: np.ndarray | float = 0) -> np.ndarray:
    """Return 8 bit color. `noise` is added before rounding, from -0.5 to 0.5."""
    v = np.clip(values, 0, 1)
    v = np.where(v > 0.0031308, 1.055 * v ** (1 / 2.4) - 0.055, v * 12.92)
    return np.clip(v * 255 + 0.5 + noise, 0, 255).astype(np.uint8)


def grade(picture: np.ndarray) -> np.ndarray:
    """Return the scene with the colors of `_grade`, made in strips.

    The whole panorama at once would need several gigabytes.
    """
    strips = np.array_split(picture, max(len(picture) // 128, 1))
    with ThreadPoolExecutor(4) as pool:
        return np.concatenate(list(pool.map(_grade, strips)))


def _grade(picture: np.ndarray) -> np.ndarray:
    """Keep the rendered scene inside the blues of the brand.

    White light over cobalt glass turns violet, and a shadow on pale silk turns
    grey. The first step limits the hue. The second maps neutral tones to the
    color that the silk has at that brightness, except near black.
    """
    v = picture.astype(np.float32) / 255
    red, green, blue = v[..., 0], v[..., 1], v[..., 2]
    chroma = np.maximum(blue - np.minimum(red, green), 0)
    v[..., 1] = np.maximum(green, blue - 0.70 * chroma)

    tone = v @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    spread = v.max(-1) - v.min(-1)
    levels = [0.08, 0.25, 0.45, 0.60, 0.75, 0.88, 0.97, 1.0]
    tones = ["#0C1F55", "#2C55B4", "#5F93F2", "#8DB6FB", "#B7D2FF", "#DAE8FF", "#F3F8FF", "#FFFFFF"]
    stops = np.array([[int(t[i : i + 2], 16) / 255 for i in (1, 3, 5)] for t in tones])
    silk = np.stack([np.interp(tone, levels, stops[:, i]) for i in range(3)], -1)
    pale = np.clip((tone - 0.08) / 0.14, 0, 1) * np.clip((0.42 - spread) / 0.22, 0, 1)
    v += (silk.astype(np.float32) - v) * (0.85 * pale)[..., None]
    return (np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8)


def find_missing(campaign: Campaign, raw: pathlib.Path) -> list[str]:
    """Return the file names of the captures that the design needs and lacks."""
    names = sorted({f"{item.shot}.png" for item in campaign.items})
    return [name for name in names if not (raw / name).is_file()]


def load_screen(item: Item, raw: pathlib.Path) -> Image.Image:
    """Open a capture as sRGB, and cut out the part that the design shows."""
    picture = Image.open(raw / f"{item.shot}.png")
    profile = picture.info.get("icc_profile")
    picture = picture.convert("RGB")
    if profile:
        source = ImageCms.ImageCmsProfile(io.BytesIO(profile))
        picture = ImageCms.profileToProfile(picture, source, SRGB)
    if item.crop:
        left, top, width, height = item.crop
        if left + width > picture.width or top + height > picture.height:
            raise CampaignError(
                f"The crop of {item.shot} is outside the {picture.width} x "
                f"{picture.height} capture. Change it in the design file."
            )
        return picture.crop((left, top, left + width, top + height))
    return picture


class Compositor:
    """Holds the scene pictures and the panorama that is being composed."""

    def __init__(self, campaign: Campaign, scene: pathlib.Path, raw: pathlib.Path):
        for name in ("scene.png", "screens.npz"):
            if not (scene / name).is_file():
                raise CampaignError(
                    f"{scene / name} is missing. Render the scene first: "
                    "python marketing/generate.py --render"
                )
        self.campaign = campaign
        self.raw = raw
        self.image = grade(np.asarray(Image.open(scene / "scene.png").convert("RGB")))
        screens = np.load(scene / "screens.npz")
        self.layers = {name: screens[name] for name in screens.files}
        self.scale = self.image.shape[1] / campaign.width
        # Each line of type with its panel, color, and box, for the checks.
        self.lines: list[tuple] = []

    def add_screens(self) -> None:
        """Add every capture where the scene shows its screen."""
        self._ground_cards()
        glow = np.zeros(self.image.shape, np.float32)
        shaded = np.zeros(self.image.shape[:2], bool)
        for index, item in enumerate(self.campaign.items):
            region = self._reach(index)
            layer = {
                name: values[region].astype(np.float32) / 65535
                for name, values in self.layers.items()
            }
            share, direct = (layer[name][..., index % 3] for name in ("share", "direct"))
            straight, view = self._straight_view(item, region, share.shape)
            light = self._shade(item, region)
            shaded[region] |= light.min(-1) < 1
            view = view * light
            glow[region] += view * direct[..., None]
            glass = np.maximum(share - direct, 0)
            if glass.max() < 0.02:
                continue
            # Remove the direct views from the average point, then smooth the
            # grain of the renderer. The point changes slowly inside the glass.
            points = [
                np.maximum(layer[name][..., index % 3] - direct * place, 0)
                for name, place in zip(("across", "down"), straight)
            ]
            soft = soften(glass)
            points = [soften(point) / np.maximum(soft, 1e-4) for point in points]
            tint = layer["tint"] / np.maximum(layer["share"].sum(-1, keepdims=True), 1e-4)
            bent = self._through_glass(item, *points)
            inside = np.where(glass > 0, np.minimum(soft, glass * 1.5 + 0.02), 0)
            glow[region] += bent * tint * inside[..., None]
        lit = glow.max(-1) > 0
        # A soft shadow on a flat screen has no grain, so rounding alone would
        # leave visible steps in it.
        noise = np.random.default_rng(0).random((lit.sum(), 3), np.float32) - 0.5
        noise *= shaded[lit][:, None]
        self.image[lit] = to_srgb(to_linear(self.image[lit]) + glow[lit], noise)

    def _ground_cards(self) -> None:
        """Draw the shadow of each card on the silk and the glass behind it.

        The light of the scene is too soft for a thin card to leave one.
        """
        for item in self.campaign.items:
            if item.shape:
                continue
            x, y = np.array(item.corners()).T * self.scale
            pad = 260 * self.scale
            region = (
                slice(max(int(y.min() - pad), 0), int(y.max() + pad)),
                slice(max(int(x.min() - pad), 0), int(x.max() + pad)),
            )
            under = self.image[region]
            corner = (region[1].start, region[0].start)
            light = self._shadow(item, under.shape[:2], corner)
            self.image[region] = to_srgb(to_linear(under) * light)

    def _shade(self, item: Item, region) -> np.ndarray:
        """Return how much light reaches a screen past the devices before it.

        The renderer draws screens black, so it cannot show a shadow on them.
        """
        shape = tuple(part.stop - part.start for part in region)
        corner = (region[1].start, region[0].start)
        light = np.ones((*shape, 3), np.float32)
        for other in self.campaign.items:
            if other.depth > item.depth and other.overlaps(item):
                light *= self._shadow(other, shape, corner)
        return light

    def _shadow(self, item: Item, shape, corner) -> np.ndarray:
        """Return the light that is left behind an item, from 0 to 1.

        The shadow has a tight part along the edge and a wide part below it.
        """
        light = np.ones((*shape, 3), np.float32)
        for offset, blur, strength in ((14, 16, 0.22), (46, 70, 0.34)):
            mask = Image.new("L", (shape[1], shape[0]), 0)
            outline = [
                (
                    (x + offset * 0.5) * self.scale - corner[0],
                    (y + offset) * self.scale - corner[1],
                )
                for x, y in item.corners()
            ]
            ImageDraw.Draw(mask).polygon(outline, fill=255)
            mask = mask.filter(ImageFilter.GaussianBlur(blur * self.scale))
            cover = np.asarray(mask, np.float32)[..., None] / 255
            light *= 1 - strength * cover * (1 - SHADOW)
        return light

    def _reach(self, index: int):
        """Return the area where a screen appears, directly or through glass.

        The glass can carry a screen far along the ribbon. The area ends halfway
        to the next screen that uses the same channel.
        """
        x = np.array(self.campaign.items[index].corners())[:, 0]
        left, right = 0, self.campaign.width
        for other, item in enumerate(self.campaign.items):
            if other == index or other % 3 != index % 3:
                continue
            near = np.array(item.corners())[:, 0]
            if near.mean() > x.mean():
                right = min(right, (x.max() + near.min()) / 2)
            else:
                left = max(left, (x.min() + near.max()) / 2)
        start, stop = int(left * self.scale), int(right * self.scale)
        used = self.layers["share"][:, start:stop, index % 3] > 0
        rows, columns = np.flatnonzero(used.any(1)), np.flatnonzero(used.any(0))
        return (
            slice(rows[0], rows[-1] + 1),
            slice(start + columns[0], start + columns[-1] + 1),
        )

    def _size(self, item: Item) -> tuple[int, int]:
        """Return the size of a screen in the panorama, in pixels."""
        corners = [(x * self.scale, y * self.scale) for x, y in item.corners()]
        return (
            max(round(math.dist(corners[0], corners[1])), 2),
            max(round(math.dist(corners[0], corners[3])), 2),
        )

    def _straight_view(self, item: Item, region, shape):
        """Return the point of the screen at each pixel, and its light.

        The capture is resampled once for its size and once for its turn, which
        keeps small text sharp.
        """
        picture = load_screen(item, self.raw)
        top, left = region[0].start, region[1].start
        height, width = shape
        corners = [
            (x * self.scale - left, y * self.scale - top) for x, y in item.corners()
        ]
        a = perspective(corners, [(0, 0), (1, 0), (1, 1), (0, 1)])
        rows, columns = np.mgrid[0:height, 0:width].astype(np.float32) + 0.5
        below = a[6] * columns + a[7] * rows + 1
        across = np.clip((a[0] * columns + a[1] * rows + a[2]) / below, 0, 1)
        down = np.clip((a[3] * columns + a[4] * rows + a[5]) / below, 0, 1)

        size = self._size(item)
        fine = picture.resize((size[0] * 2, size[1] * 2), Image.Resampling.LANCZOS)
        full = [(8, 8), (fine.width + 8, 8)]
        full += [(fine.width + 8, fine.height + 8), (8, fine.height + 8)]
        # Repeat the outer pixels, so the soft rim of the screen has a color.
        fine = Image.fromarray(np.pad(fine, ((8, 8), (8, 8), (0, 0)), "edge"))
        view = fine.transform(
            (width * 2, height * 2),
            Image.Transform.PERSPECTIVE,
            perspective([(x * 2, y * 2) for x, y in corners], full),
            Image.Resampling.BICUBIC,
        ).resize((width, height), Image.Resampling.LANCZOS)
        return (across, down), to_linear(np.asarray(view))

    def _through_glass(self, item: Item, u: np.ndarray, v: np.ndarray) -> np.ndarray:
        """Return the capture as the glass bends it.

        Where the glass squeezes a large part of the screen into a few pixels,
        the view comes from a smaller copy of the capture. A full-size copy
        would show single pixels at random there.
        """
        picture, size = load_screen(item, self.raw), self._size(item)
        rate = np.zeros(u.shape, np.float32)
        for field, extent in ((u, size[0]), (v, size[1])):
            for axis in (0, 1):
                rate = np.maximum(rate, np.abs(np.gradient(field * extent, axis=axis)))
        level = np.clip(np.log2(np.maximum(rate, 1)), 0, 6)
        shown = np.zeros((*u.shape, 3), np.float32)
        for step in range(7):
            weight = np.clip(1 - np.abs(level - step), 0, 1)
            here = weight > 0
            if not here.any():
                continue
            part = (max(size[0] >> step, 2), max(size[1] >> step, 2))
            copy = to_linear(np.asarray(picture.resize(part, Image.Resampling.LANCZOS)))
            seen = sample(copy, u[here] * part[0], v[here] * part[1])
            shown[here] += seen * weight[here][:, None]
        return shown

    def add_type(self) -> None:
        for index, panel in enumerate(self.campaign.panels):
            self._add_panel_type(index, panel)

    def _add_panel_type(self, index: int, panel: dict) -> None:
        style = self.campaign.type
        light = panel.get("light_text", False)
        x = index * self.campaign.canvas["panel_width"] + panel["at"][0]
        y = panel["at"][1]
        blocks = [
            (
                panel["headline"],
                style["headline_font"],
                style["headline_size"],
                style["headline_leading"],
                style["headline_tracking"],
                style["paper"] if light else style["ink"],
            )
        ]
        if "support" in panel:
            blocks.append(
                (
                    panel["support"],
                    style["support_font"],
                    style["support_size"],
                    style["support_leading"],
                    0,
                    style["paper_support"] if light else style["ink_support"],
                )
            )
        for lines, font, size, leading, tracking, color in blocks:
            for line in lines:
                self._draw_line(line, (x, y), font, size, tracking, color)
                y += size * leading
            y += style["support_gap"]
        if "note" in panel:
            left = index * self.campaign.canvas["panel_width"] + panel["note_at"][0]
            self._draw_line(
                panel["note"],
                (left, panel["note_at"][1]),
                style["note_font"],
                style["note_size"],
                0,
                style["paper_support"] if light else style["ink_support"],
            )

    def _draw_line(self, text, at, font, size, tracking, color) -> None:
        """Draw one line with its top left corner at `at`."""
        shaped = shape(text, font, size, tracking)
        length = shaped[-1][1] - tracking * size
        pixels = size * self.scale * FINE
        face = ImageFont.truetype(str(FONTS / font), pixels)
        ascent = face.getmetrics()[0]
        # Start at the ink of the first letter, so the lines align by eye.
        margin = face.getbbox(shaped[0][0], anchor="ls")[0] / FINE
        pad = round(pixels * 0.2)
        mask = Image.new(
            "L",
            (
                round(length * self.scale * FINE) + 2 * pad,
                round(pixels * 1.5) + 2 * pad,
            ),
            0,
        )
        draw = ImageDraw.Draw(mask)
        for letter, x in shaped[:-1]:
            draw.text(
                (pad + x * self.scale * FINE, pad + ascent),
                letter,
                255,
                font=face,
                anchor="ls",
            )
        # Keep the fraction of a pixel, so lines keep their exact position.
        left = at[0] * self.scale - pad / FINE - margin
        top = at[1] * self.scale - pad / FINE
        column, row = int(left // 1), int(top // 1)
        box = (mask.width // FINE + 2, mask.height // FINE + 2)
        moved = Image.new("L", (box[0] * FINE, box[1] * FINE), 0)
        moved.paste(mask, (round((left - column) * FINE), round((top - row) * FINE)))
        cover = np.asarray(moved.resize(box, Image.Resampling.BOX), np.float32) / 255
        region = np.s_[row : row + box[1], column : column + box[0]]
        under = self.image[region].astype(np.float32)
        ink = np.array(Image.new("RGB", (1, 1), color))[0, 0].astype(np.float32)
        cover = cover[: under.shape[0], : under.shape[1], None]
        self.image[region] = (under + (ink - under) * cover + 0.5).astype(np.uint8)
        box = [at[0], at[1] + size * 0.2, at[0] + length, at[1] + size * 1.25]
        self.lines.append(
            (
                int(at[0] // self.campaign.canvas["panel_width"]),
                text,
                tuple(int(v) for v in ink),
                tuple(round(v * self.scale) for v in box),
            )
        )


def perspective(source: list, target: list) -> list[float]:
    """Return the 8 numbers that map four source points to the target points."""
    rows, values = [], []
    for (x, y), (u, v) in zip(source, target):
        rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        rows.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        values += [u, v]
    return np.linalg.solve(np.array(rows, float), np.array(values, float)).tolist()


def soften(field: np.ndarray, passes: int = 6) -> np.ndarray:
    """Average each value with its neighbors, with weights of 1, 2, and 1.

    Six passes remove the grain that makes text in the glass jagged. Many more
    would carry light over the edge of the glass.
    """
    for _ in range(passes):
        wide = np.pad(field, 1, "edge")
        rows = (wide[:-2] + 2 * wide[1:-1] + wide[2:]) / 4
        field = (rows[:, :-2] + 2 * rows[:, 1:-1] + rows[:, 2:]) / 4
    return field


def sample(picture: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    """Read a picture between its pixels, with linear interpolation."""
    height, width = picture.shape[:2]
    x, y = np.clip(x - 0.5, 0, width - 1.001), np.clip(y - 0.5, 0, height - 1.001)
    column, row = x.astype(int), y.astype(int)
    a, b = (x - column)[:, None], (y - row)[:, None]
    upper = picture[row, column] * (1 - a) + picture[row, column + 1] * a
    lower = picture[row + 1, column] * (1 - a) + picture[row + 1, column + 1] * a
    return upper * (1 - b) + lower * b


_faces: dict[str, hb.Font] = {}


def shape(text: str, font: str, size: float, tracking: float) -> list:
    """Return each letter with its position, then the end of the line.

    HarfBuzz supplies the kerning. Pillow applies it only when it was built
    with Raqm, which its macOS packages are not.
    """
    if font not in _faces:
        blob = hb.Blob.from_file_path(str(FONTS / font))
        _faces[font] = hb.Font(hb.Face(blob))
    face = _faces[font]
    buffer = hb.Buffer()
    buffer.add_str(text)
    buffer.guess_segment_properties()
    hb.shape(face, buffer, {"kern": True, "liga": False})
    unit = size / face.face.upem
    x, letters = 0.0, []
    for info, place in zip(buffer.glyph_infos, buffer.glyph_positions):
        letters.append((text[info.cluster], x + place.x_offset * unit))
        x += place.x_advance * unit + tracking * size
    return letters + [("", x)]
