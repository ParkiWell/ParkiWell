"""Read the campaign design and place its devices in the panorama.

The scene uses one unit for 1000 pixels: x runs right, z runs up, and the
camera looks along y without perspective. The renderer and the compositor share
this module, so a screen has the same corners in both.
"""

import dataclasses
import math
import pathlib
import tomllib

ROOT = pathlib.Path(__file__).resolve().parent
UNIT = 1000

# How far the camera of a turned device is, in device widths. Its far edge
# then looks slightly shorter than its near edge.
LENS = 7.0
CARD_DEPTH = 0.022


class CampaignError(Exception):
    """A problem that the person who runs the command can fix."""


@dataclasses.dataclass(frozen=True)
class Shape:
    """The proportions of a device, as fractions of its width.

    The devices are plain slabs without a camera housing or buttons. Apple
    allows generic devices and no simulated ones in marketing pictures.
    """

    height: float
    depth: float
    radius: float
    border: float


SHAPES = {
    "phone": Shape(height=2.095, depth=0.105, radius=0.172, border=0.034),
    "tablet": Shape(height=1.308, depth=0.030, radius=0.066, border=0.038),
}


class Item:
    """A device or an interface card, in panorama coordinates."""

    def __init__(self, panel: int, shape: Shape | None, spec: dict, canvas: dict):
        needed = {"shot", "at", "width", "depth"} | (set() if shape else {"crop", "radius"})
        if missing := needed - spec.keys():
            raise CampaignError(
                f"A {'device' if shape else 'card'} on panel {panel + 1} lacks "
                f"{', '.join(sorted(missing))} in the design."
            )
        self.shape = shape
        self.shot = spec["shot"]
        self.name = f"{panel + 1}-{self.shot}"
        self.x = panel * canvas["panel_width"] + spec["at"][0]
        self.y = spec["at"][1]
        self.yaw = spec.get("yaw", 0)
        self.depth = spec["depth"]
        self.width = spec["width"]
        # A crop is x, y, width, and height in the raw capture.
        self.crop = spec.get("crop")
        if shape:
            self.height = self.width * shape.height
            border = shape.border * self.width
            self.screen = (self.width - 2 * border, self.height - 2 * border)
            self.radius = shape.radius * self.width - border
            self.front = shape.depth * self.width / 2
        else:
            self.height = self.width * self.crop[3] / self.crop[2]
            self.screen = (self.width, self.height)
            self.radius = spec["radius"]
            self.front = CARD_DEPTH * UNIT / 2

    def turn(self, x: float, y: float, z: float) -> tuple[float, float, float, float]:
        """Turn a point of the device and return it with its perspective factor.

        The point is relative to the middle of the device, in any unit that
        matches `self.width`. A positive y points away from the camera.
        """
        angle = math.radians(self.yaw)
        across = x * math.cos(angle) - y * math.sin(angle)
        away = x * math.sin(angle) + y * math.cos(angle)
        factor = 1 / (1 + away / (LENS * self.width))
        return across * factor, away, z * factor, factor

    def corners(self) -> list[tuple[float, float]]:
        """Return the corners of the screen in pixels, clockwise from top left."""
        half_width, half_height = self.screen[0] / 2, self.screen[1] / 2
        points = []
        for x, z in ((-1, 1), (1, 1), (1, -1), (-1, -1)):
            across, _, up, _ = self.turn(x * half_width, -self.front, z * half_height)
            points.append((self.x + across, self.y - up))
        return points

    def bounds(self) -> tuple[float, float, float, float]:
        """Return the left, top, right, and bottom edge of the screen."""
        across, down = zip(*self.corners())
        return min(across), min(down), max(across), max(down)

    def overlaps(self, other: "Item") -> bool:
        """Return whether two screens share an area of the panorama."""
        ours, theirs = self.bounds(), other.bounds()
        return all(
            ours[axis] < theirs[axis + 2] and theirs[axis] < ours[axis + 2]
            for axis in (0, 1)
        )


class Campaign:
    """The parsed design of one device with everything placed."""

    def __init__(self, name: str):
        self.name = name
        self.design = read_design(ROOT / f"{name}.toml")
        self.canvas = self.design["canvas"]
        self.type = self.design["type"]
        self.scene = self.design["scene"]
        self.panels = self.design["panel"]
        self.width = self.canvas["panel_width"] * len(self.panels)
        self.height = self.canvas["panel_height"]
        shape = SHAPES[self.canvas["device"]]
        self.items = [
            Item(index, form, spec, self.canvas)
            for index, panel in enumerate(self.panels)
            for form, key in ((shape, "device"), (None, "card"))
            for spec in panel.get(key, [])
        ]


def read_design(path: pathlib.Path) -> dict:
    """Read a design. One that extends another names only what differs.

    It names every panel, because no position fits both devices. The order and
    the copy come from the other design. The paths of the silk and the glass
    stretch to the new size.
    """
    if not path.is_file():
        raise CampaignError(f"There is no design at {path}.")
    design = tomllib.loads(path.read_text())
    if "extends" not in design:
        return design
    base = read_design(path.with_name(design["extends"]))
    wider = design["canvas"]["panel_width"] / base["canvas"]["panel_width"]
    taller = design["canvas"]["panel_height"] / base["canvas"]["panel_height"]
    scene = base["scene"] | {
        "hem": [[x * wider, y * taller] for x, y in base["scene"]["hem"]],
        "ribbon": [
            [x * wider, y * taller, depth, width * wider, turn]
            for x, y, depth, width, turn in base["scene"]["ribbon"]
        ],
    }
    changes = {panel["slug"]: panel for panel in design["panel"]}
    if changes.keys() != {panel["slug"] for panel in base["panel"]}:
        raise CampaignError(
            f"{path.name} and {design['extends']} have different panels. "
            "Each panel needs its places in both."
        )
    return {
        "canvas": base["canvas"] | design["canvas"],
        "type": base["type"] | design.get("type", {}),
        "scene": scene | design.get("scene", {}),
        "panel": [panel | changes.get(panel["slug"], {}) for panel in base["panel"]],
    }
