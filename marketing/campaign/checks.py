"""Check the finished panels against the rules of the App Store and our own."""

import pathlib
import struct

import numpy as np
from PIL import Image

from compose import to_linear
from layout import Campaign

# Portrait sizes that App Store Connect accepts for the large iPhone with a
# Dynamic Island and for the 13 inch iPad. Source: Apple, "Screenshot
# specifications", read on December 30, 2026.
ACCEPTED = {
    "phone": {(1320, 2868), (1290, 2796), (1260, 2736)},
    "tablet": {(2064, 2752), (2048, 2732)},
}
LIMIT = 10
# The corner that the store cuts from a panel, as a fraction of its width.
CORNER = 0.128


def luminance(values: np.ndarray) -> np.ndarray:
    return to_linear(values) @ np.array([0.2126, 0.7152, 0.0722], np.float32)


def check_files(
    files: list[pathlib.Path], master: np.ndarray, device: str
) -> list[str]:
    """Return the problems of the written files."""
    problems = []
    if not 1 <= len(files) <= LIMIT:
        problems.append(f"{len(files)} screenshots, and the store takes 1 to {LIMIT}")
    left = 0
    for file in files:
        # Pillow opens a 16 bit picture as 8 bit, so read the header itself.
        width, height, depth, color = struct.unpack(">IIBB", file.read_bytes()[16:26])
        if (width, height) not in ACCEPTED[device]:
            problems.append(f"{file.name} is {width} x {height}")
        if (depth, color) != (8, 2):
            problems.append(f"{file.name} is not an 8 bit RGB picture without alpha")
        with Image.open(file) as picture:
            if "srgb" not in picture.info:
                problems.append(f"{file.name} is not marked as sRGB")
            if not np.array_equal(np.asarray(picture), master[:, left : left + width]):
                problems.append(f"{file.name} differs from its part of the panorama")
        left += width
    if left != master.shape[1]:
        problems.append("the panels do not cover the panorama")
    return problems


def check_bands(ground: np.ndarray) -> list[str]:
    """Look for visible steps in the soft gradients.

    A band is a step of one level between two long runs of equal values. The
    fine noise of the renderer breaks such runs.
    """
    worst = max(_band_rate(ground[::9, :, 1]), _band_rate(ground[:, ::9, 1].T))
    return [f"the gradients show bands ({worst:.2f} in 1000 pixels)"] if worst > 0.05 else []


def _band_rate(lines: np.ndarray) -> float:
    """Return how many of 1000 pixels are a step between two runs of 24 pixels."""
    change = np.diff(lines.astype(np.int16), axis=1)
    total = np.cumsum(np.pad(change == 0, ((0, 0), (1, 0))), axis=1, dtype=np.int32)
    reach = 24
    middle = np.s_[:, reach : change.shape[1] - reach]
    before = total[middle] - total[:, : -2 * reach - 1]
    after = total[:, 2 * reach + 1 :] - total[:, reach + 1 : -reach]
    step = np.abs(change[middle]) == 1
    return 1000 * (step & (before == reach) & (after == reach)).sum() / lines.size


def check_type(campaign: Campaign, ground: np.ndarray, lines: list) -> list[str]:
    """Check the contrast behind each line, and its distance from the edges."""
    problems = []
    width, height = campaign.canvas["panel_width"], campaign.height
    corner = CORNER * width
    for panel, text, color, (left, top, right, bottom) in lines:
        name = f'"{text}" on panel {panel + 1}'
        x0, x1 = left - panel * width, right - panel * width
        if min(x0, width - x1, top, height - bottom) < 60:
            problems.append(f"{name} is closer than 60 pixels to the edge")
            continue
        for x in (x0, x1):
            for y in (top, bottom):
                over = max(corner - x, x - (width - corner), 0)
                up = max(corner - y, y - (height - corner), 0)
                if over and up and np.hypot(over, up) > corner:
                    problems.append(f"{name} touches the round corner of the store")
        behind = luminance(ground[top:bottom, left:right]).ravel()
        ink = luminance(np.array([[color]], np.uint8))[0, 0]
        # The 1st and 99th percentile leave out single bright pixels.
        worst = min(
            (max(ink, level) + 0.05) / (min(ink, level) + 0.05)
            for level in np.percentile(behind, (1, 99))
        )
        if worst < 4.5:
            problems.append(f"{name} has a contrast of {worst:.1f}, below 4.5")
    return problems
