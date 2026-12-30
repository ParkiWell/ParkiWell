#!/usr/bin/env python3
"""Pick the most telling pose of each demonstration loop for its tile.

Writes assets/motion/poses/guide-poses.v1.json: for each exercise, 33 x and y
values in thousandths. An arm exercise shows the frame with the highest
hands. The others show the frame farthest from the median pose, which is where
the loop rests. A tile reads this small file instead of a whole loop.

Usage: build-guide-poses.py (from the repository root)
"""

import json
import pathlib
import statistics

SOURCE = pathlib.Path("assets/motion/demonstrations")
TARGET = pathlib.Path("assets/motion/poses/guide-poses.v1.json")
ARMS = {
    "seated_bilateral_lateral_arm_raise",
    "seated_bilateral_forward_reach",
    "seated_bilateral_elbow_flexion",
}


def main() -> None:
    poses = {}
    for path in sorted(SOURCE.glob("*.json")):
        loop = json.loads(path.read_text())
        points = loop["points_xy"]
        frames = [points[i : i + 66] for i in range(0, len(points), 66)]
        if loop["exercise_id"] in ARMS:
            best = min(frames, key=lambda f: f[31] + f[33])
            poses[loop["exercise_id"]] = [round(v * 1000) for v in best]
            continue
        rest = [statistics.median(column) for column in zip(*frames)]
        best = max(
            frames, key=lambda f: sum((a - b) ** 2 for a, b in zip(f, rest))
        )
        poses[loop["exercise_id"]] = [round(v * 1000) for v in best]
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(
        json.dumps(
            {"schema_version": "guide-poses.v1", "poses": poses},
            separators=(",", ":"),
        )
        + "\n"
    )
    print(len(poses), "poses,", TARGET.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
