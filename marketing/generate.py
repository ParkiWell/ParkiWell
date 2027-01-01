#!/usr/bin/env python3
"""Make the App Store screenshots from the captures in marketing/raw.

    python marketing/generate.py                   iPhone and iPad
    python marketing/generate.py iphone            only one of them
    python marketing/generate.py iphone --render   render the 3D scene again

The designs are marketing/campaign/iphone.toml and ipad.toml. The scene renders
by itself when a part of the design changed that it depends on.
"""

import argparse
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "campaign"))

try:
    from PIL import Image
    from PIL.PngImagePlugin import PngInfo

    import checks
    import compose
    import review
    from layout import Campaign, CampaignError
except ImportError as error:
    sys.exit(
        f"{error}. Install the packages first:\n"
        "  pip install -r marketing/campaign/requirements.txt"
    )

ICON = HERE.parent / "images" / "app_icon_full.png"


def scene_key(campaign: Campaign, samples: int) -> str:
    """Return a fingerprint of everything that decides how the scene looks."""
    places = [
        (i.x, i.y, i.width, i.height, i.yaw, i.depth, i.radius) for i in campaign.items
    ]
    size = (campaign.width, campaign.height)
    parts = json.dumps([size, campaign.scene, places, samples])
    code = [(HERE / "campaign" / name).read_text() for name in ("scene.py", "layout.py")]
    return hashlib.sha256("".join([parts, *code]).encode()).hexdigest()


def render_scene(campaign: Campaign, samples: int, force: bool) -> pathlib.Path:
    """Render the scene unless the last render still fits, and return its folder."""
    folder = HERE / "campaign" / "scene" / campaign.name
    note, key = folder / "key.txt", scene_key(campaign, samples)
    if not force and note.is_file() and note.read_text() == key:
        return folder
    print(f"Rendering the {campaign.name} scene. This takes a few minutes.")
    command = [sys.executable, str(HERE / "campaign" / "scene.py"), campaign.name]
    command += ["--out", str(folder), "--samples", str(samples)]
    note.unlink(missing_ok=True)
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode or not (folder / "screens.npz").is_file():
        raise CampaignError(f"The scene did not render:\n{done.stderr[-2000:]}")
    note.write_text(key)
    return folder


def save(file: pathlib.Path, picture: Image.Image) -> None:
    """Write a PNG that is marked as sRGB.

    The mark is the short sRGB chunk. A full profile contains the time, so the
    file would change with every run.
    """
    mark = PngInfo()
    mark.add(b"sRGB", b"\x00")
    picture.save(file, pnginfo=mark, compress_level=9)


def generate(name: str, options: argparse.Namespace) -> list[str]:
    """Make the panels and previews of one device, and return their problems.

    The panels replace the ones for upload only when they have no problems. The
    previews always change, so they show what is wrong.
    """
    campaign = Campaign(name)
    raw, out, previews = (HERE / part / name for part in ("raw", "appstore", "previews"))
    if missing := compose.find_missing(campaign, raw):
        raise CampaignError(
            f"{raw} lacks {', '.join(missing)}. "
            f"Capture the screens with tool/store_shots.sh {name}."
        )
    scene = render_scene(campaign, options.samples, options.render)
    picture = compose.Compositor(campaign, scene, raw)
    picture.add_screens()
    ground = picture.image.copy()
    picture.add_type()

    out.mkdir(parents=True, exist_ok=True)
    previews.mkdir(parents=True, exist_ok=True)
    width = campaign.canvas["panel_width"]
    names = [f"{i + 1:02d}-{panel['slug']}.png" for i, panel in enumerate(campaign.panels)]
    problems = [
        f"{old.relative_to(HERE)} is not a panel of this campaign. Remove it"
        for old in sorted(out.glob("*.png"))
        if old.name not in names
    ]
    with tempfile.TemporaryDirectory() as folder, ThreadPoolExecutor() as pool:
        files = [pathlib.Path(folder, name) for name in names]
        panels = [
            Image.fromarray(picture.image[:, index * width : (index + 1) * width])
            for index in range(len(names))
        ]
        master = previews / "panorama-master.png"
        list(pool.map(save, [*files, master], [*panels, Image.fromarray(picture.image)]))
        review.make_previews(picture.image, panels, previews, ICON)
        problems += [
            *checks.check_files(files, picture.image, campaign.canvas["device"]),
            *checks.check_bands(ground),
            *checks.check_type(campaign, ground, picture.lines),
        ]
        if not problems:
            for file in files:
                shutil.move(file, out / file.name)
    return problems


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("devices", nargs="*", default=["iphone", "ipad"])
    parser.add_argument("--render", action="store_true", help="render the scene again")
    parser.add_argument("--samples", type=int, default=128)
    options = parser.parse_args()

    failed = False
    for name in options.devices:
        problems = generate(name, options)
        for problem in problems:
            print(f"problem: {problem}", file=sys.stderr)
        failed = failed or bool(problems)
        if problems:
            print(f"The {name} panels for upload did not change.", file=sys.stderr)
        else:
            print(f"The {name} panels passed every check. They are in {HERE / 'appstore' / name}.")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    try:
        main()
    except CampaignError as error:
        sys.exit(str(error))
