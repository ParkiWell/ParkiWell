#!/usr/bin/env python3
"""Bake the ParkiWell mark into the distance map that shaders/logo3d.frag reads.

The map is a square RGB image. Red and blue hold the high and low byte of the
signed distance to the outline, positive inside a stroke. Green holds how far
along the strokes a point is from the base of the mark, which lets the shader
draw the mark from the bottom up.

Usage: build-logo-field.py images/logo.png images/logo_field.png
Requires numpy, scipy, scikit-image, and Pillow.
"""

import sys

import numpy as np
from PIL import Image
from scipy import ndimage
from skimage.graph import MCP_Geometric

SIZE = 384
# Distances outside this range, as a fraction of the image width, saturate.
RANGE = 0.12


def main(source: str, target: str) -> None:
    alpha = np.asarray(Image.open(source).convert("RGBA"))[..., 3] / 255.0
    mask = alpha > 0.5
    rows, cols = np.where(mask)
    # Center the mark in a square with a margin for the glow and shadow.
    span = max(rows.ptp() if hasattr(rows, "ptp") else np.ptp(rows), np.ptp(cols))
    half = int(span * 0.62)
    cy, cx = (rows.min() + rows.max()) // 2, (cols.min() + cols.max()) // 2
    padded = np.pad(mask, half)
    cy, cx = cy + half, cx + half
    mask = padded[cy - half : cy + half, cx - half : cx + half]
    width = mask.shape[0]

    inside = ndimage.distance_transform_edt(mask)
    outside = ndimage.distance_transform_edt(~mask)
    distance = (inside - outside) / width
    print("stroke half width:", round(float(np.percentile(inside[mask], 97)) / width, 4))

    # Walk along the strokes from the base. A part that does not touch the
    # base is reached by a slow walk across the gap.
    labels, count = ndimage.label(mask)
    print("separate parts:", count)
    base_row = np.where(mask)[0].max()
    seeds = [(base_row, int(np.mean(np.where(mask[base_row])[0])))]
    cost = np.where(mask, 1.0, 6.0)
    walk, _ = MCP_Geometric(cost).find_costs(seeds)
    nearest = ndimage.distance_transform_edt(
        ~mask, return_distances=False, return_indices=True
    )
    walk = np.where(mask, walk, 0)[tuple(nearest)]
    walk = ndimage.gaussian_filter(walk / walk.max(), 1.5)

    def resize(field: np.ndarray) -> np.ndarray:
        image = Image.fromarray(field.astype(np.float32), mode="F")
        return np.asarray(image.resize((SIZE, SIZE), Image.Resampling.BOX))

    coded = np.clip(resize(distance) / (2 * RANGE) + 0.5, 0, 1) * 65535
    coded = coded.astype(np.uint16)
    rgb = np.stack(
        [coded >> 8, (np.clip(resize(walk), 0, 1) * 255), coded & 255], axis=-1
    ).astype(np.uint8)
    Image.fromarray(rgb, "RGB").save(target, optimize=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
