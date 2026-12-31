#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow>=11"]
# ///
"""Cut the pictures of the Motion Coach tutorial from the arm raise video.

The tutorial moves the instructor by the height of the arms, not by time, so
it needs pictures that a finger or the guide can step through in both
directions. This takes one raise, from rest to the highest point, and picks
frames that are evenly spaced by the height of the wrists. The pictures go into
one sheet, and the joints of each picture come from the clip track.

Writes assets/motion/tutorial/arm_raise.webp and arm_raise.json.

Usage: uv run scripts/build-tutorial-frames.py
Requires ffmpeg on the PATH.
"""

import json
import pathlib
import subprocess
import tempfile

from PIL import Image

REPO = pathlib.Path(__file__).resolve().parent.parent
EXERCISE = "seated_bilateral_lateral_arm_raise"
VIDEO = REPO / f"assets/motion/videos/{EXERCISE}.demo.mp4"
# From scripts/build-clip-tracks.py.
TRACK = REPO / f"scripts/data/{EXERCISE}.clip-track.v1.json"
OUTPUT = REPO / "assets/motion/tutorial"

# The third raise of the clip, in seconds. The instructor faces the camera for
# all of it.
START, END = 14.0, 18.4
FRAMES, COLUMNS = 30, 6

# The part of the 648 by 480 picture that holds both hands at full height.
LEFT, WIDTH, HEIGHT = 50, 560, 480
# The size of one picture in the sheet. A larger sheet would exceed the texture
# limit of older phones.
CELL = (504, 432)
LEFT_WRIST, RIGHT_WRIST = 15, 16


def main() -> None:
    track = json.loads(TRACK.read_text())
    joints, points = track["joints"], track["points"]
    stride, step = len(joints) * 2, track["frame_interval_ms"] / 1000

    def body(seconds: float) -> list[float]:
        """The joints at a time, blended between two rows of the track."""
        row = seconds / step
        first = int(row)
        mix = row - first
        return [
            points[first * stride + i] * (1 - mix)
            + points[(first + 1) * stride + i] * mix
            for i in range(stride)
        ]

    def wrists(seconds: float) -> float:
        pose = body(seconds)
        return sum(
            pose[joints.index(joint) * 2 + 1] for joint in (LEFT_WRIST, RIGHT_WRIST)
        )

    # Video frames that go strictly up, so the height never repeats.
    rest, top = wrists(START), wrists(END)
    rising: list[tuple[float, float]] = []
    for number in range(round((END - START) * 30) + 1):
        seconds = START + number / 30
        height = (rest - wrists(seconds)) / (rest - top)
        if not rising or height > rising[-1][1]:
            rising.append((seconds, height))
    chosen = [
        min(rising, key=lambda frame: abs(frame[1] - i / (FRAMES - 1)))
        for i in range(FRAMES)
    ]

    sheet = Image.new(
        "RGB", (CELL[0] * COLUMNS, CELL[1] * -(-FRAMES // COLUMNS))
    )
    with tempfile.TemporaryDirectory() as folder:
        for i, (seconds, _) in enumerate(chosen):
            picture = pathlib.Path(folder) / f"{i}.png"
            subprocess.run(
                ["ffmpeg", "-v", "error", "-ss", f"{seconds:.3f}", "-i", VIDEO]
                + ["-frames:v", "1", "-vf", f"crop={WIDTH}:{HEIGHT}:{LEFT}:0"]
                + [picture],
                check=True,
            )
            sheet.paste(
                Image.open(picture).resize(CELL, Image.Resampling.LANCZOS),
                (i % COLUMNS * CELL[0], i // COLUMNS * CELL[1]),
            )

    # Joints as thousandths of one picture, so they need no knowledge of the
    # crop.
    def placed(seconds: float) -> list[int]:
        pose = body(seconds)
        return [
            round(
                (pose[i] / 10000 * track["width"] - LEFT) / WIDTH * 1000
                if i % 2 == 0
                else pose[i] / 10
            )
            for i in range(stride)
        ]

    OUTPUT.mkdir(exist_ok=True)
    sheet.save(OUTPUT / "arm_raise.webp", quality=78, method=6)
    (OUTPUT / "arm_raise.json").write_text(
        json.dumps(
            {
                "schema_version": "tutorial-frames.v1",
                "columns": COLUMNS,
                "cell_width": CELL[0],
                "cell_height": CELL[1],
                "joints": joints,
                "heights": [round(height, 4) for _, height in chosen],
                "points": [placed(seconds) for seconds, _ in chosen],
            },
            separators=(",", ":"),
        )
        + "\n"
    )


if __name__ == "__main__":
    main()
