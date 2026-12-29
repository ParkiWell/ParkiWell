#!/usr/bin/env python3
"""Track the people in the demonstration clips for on-screen overlays.

Each output file holds normalized image positions of the main joints at 15
frames per second, stored as integers in ten-thousandths of the frame. The
positions are lightly smoothed for display. The motion engine does not read
them.

Usage: build-clip-tracks.py MODEL OUTPUT_DIR CLIP...
Requires mediapipe, opencv-python, and numpy.
"""

import json
import pathlib
import sys

import cv2
import mediapipe as mp
import numpy as np

STEP = 2  # Every second frame of a 30 fps clip.
JOINTS = [0, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28, 31, 32]


def track(model: str, clip: pathlib.Path) -> dict:
    vision = mp.tasks.vision
    options = vision.PoseLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=model),
        running_mode=vision.RunningMode.VIDEO,
    )
    video = cv2.VideoCapture(str(clip))
    fps = video.get(cv2.CAP_PROP_FPS)
    size = (
        int(video.get(cv2.CAP_PROP_FRAME_WIDTH)),
        int(video.get(cv2.CAP_PROP_FRAME_HEIGHT)),
    )
    frames = []
    with vision.PoseLandmarker.create_from_options(options) as landmarker:
        index = 0
        while True:
            ok, image = video.read()
            if not ok:
                break
            if index % STEP == 0:
                rgb = cv2.cvtColor(image, cv2.COLOR_BGR2RGB)
                result = landmarker.detect_for_video(
                    mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb),
                    int(index * 1000 / fps),
                )
                if result.pose_landmarks:
                    pose = [(p.x, p.y) for p in result.pose_landmarks[0]]
                elif frames:
                    pose = frames[-1]
                else:
                    pose = [(0.5, 0.5)] * 33
                frames.append(pose)
            index += 1
    points = np.array(frames)
    padded = np.pad(points, ((2, 2), (0, 0), (0, 0)), mode="edge")
    weights = np.array([1, 3, 4, 3, 1]) / 12
    smooth = sum(w * padded[i : i + len(points)] for i, w in enumerate(weights))
    return {
        "schema_version": "clip-track.v1",
        "exercise_id": clip.name.split(".")[0],
        "width": size[0],
        "height": size[1],
        "frame_interval_ms": round(1000 * STEP / fps, 3),
        "joints": JOINTS,
        "points": np.round(smooth[:, JOINTS] * 10000).astype(int).flatten().tolist(),
    }


if __name__ == "__main__":
    for name in sys.argv[3:]:
        clip = pathlib.Path(name)
        document = track(sys.argv[1], clip)
        target = pathlib.Path(sys.argv[2]) / f"{document['exercise_id']}.clip-track.v1.json"
        target.write_text(json.dumps(document, separators=(",", ":")) + "\n")
        print(target.name, len(document["points"]) // (2 * len(JOINTS)), target.stat().st_size)
