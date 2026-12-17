#!/usr/bin/env python3
"""
Run the sobel.py implementation on images.

Run from repo root:
    python -m scripts.model.preview [path-to-img ...]

Without argument every image in imgs/ is used. Output: one window per image +
local/filtered_<name>.png next to this file. Edit THRESHOLD and GAIN_SHIFT by hand and rerun.
"""

import argparse
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
from matplotlib.colors import hsv_to_rgb
from matplotlib.patches import Wedge

from scripts.model.config import Config
from scripts.model.sobel import load_image, process, rgb2gray

HERE = Path(__file__).parent
IMG_DIR = HERE / "imgs"
IMG_SUFFIXES = {".png", ".jpg", ".jpeg", ".bmp"}
OUT_DIR = HERE / "local"
THRESHOLD = 2**7  # raw strength units, 0..65535
GAIN_SHIFT = 4  # 0..15; 2040 >> 4 = 127 -> clips at 31 in the packed byte

# Colour per direction sector (hue), brightness = strength
SECTOR_RGB = np.array([hsv_to_rgb((k / 8, 1.0, 1.0)) for k in range(8)])


# =============================================================================
def colorize(a_byte):
    """
    Packed byte (out_fmt 0): strength in [7:3], sector in [2:0] -> RGB float image
    """
    strength = (a_byte >> 3) / 31.0
    return SECTOR_RGB[a_byte & 7] * strength[..., None]


# =============================================================================
def draw_wheel(a_ax):
    """
    Colour wheel, one wedge per sector. Data y axis is inverted so the wheel has the same
    orientation as the images (x right, y down): sector 1 = down-right
    """
    for k in range(8):
        a_ax.add_patch(
            Wedge((0, 0), 1.0, 45 * k - 22.5, 45 * k + 22.5, color=SECTOR_RGB[k])
        )
        rad = np.deg2rad(45 * k)
        c, s = np.cos(rad), np.sin(rad)
        ha = "left" if c > 0.1 else "right" if c < -0.1 else "center"
        va = "bottom" if s < -0.1 else "top" if s > 0.1 else "center"  # y is inverted
        a_ax.text(
            1.1 * c, 1.1 * s, str(k), ha=ha, va=va, fontsize=16, fontweight="bold"
        )
    a_ax.set_xlim(-1.5, 1.5)
    a_ax.set_ylim(1.5, -1.5)  # inverted: y down
    a_ax.set_aspect("equal")
    a_ax.set_title(f"direction (threshold {THRESHOLD}, gain shift {GAIN_SHIFT})")


# =============================================================================
def make_figure(a_gray):
    """
    Layout: column 0 = original over colour wheel; column 1 = no blur, column 2 = blur;
    row 0 = 2D, row 1 = 8D
    """
    fig, axes = plt.subplots(2, 3, figsize=(15, 10))
    axes[0, 0].imshow(a_gray, cmap="gray", vmin=0, vmax=255)
    axes[0, 0].set_title("original")
    for col, blur in ((1, False), (2, True)):
        for row, (kernel, kname) in enumerate(((0, "2D"), (1, "8D"))):
            cfg = Config(
                BLUR=blur,
                KERNEL=kernel,
                THRESHOLD=THRESHOLD,
                GAIN_SHIFT=GAIN_SHIFT,
                OUT_FMT=0,
            )
            axes[row, col].imshow(colorize(process(a_gray, cfg)))
            axes[row, col].set_title(f"{kname}{' + blur' if blur else ''}")
    draw_wheel(axes[1, 0])
    for ax in axes.ravel():
        ax.axis("off")
    fig.tight_layout()
    return fig


# =============================================================================
def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    parser.add_argument("images", nargs="*", type=Path)
    args = parser.parse_args()

    images = args.images or sorted(
        p for p in IMG_DIR.iterdir() if p.suffix.lower() in IMG_SUFFIXES
    )
    if not images:
        parser.error(f"no images given and none found in {IMG_DIR}")

    OUT_DIR.mkdir(exist_ok=True)
    for path in images:
        fig = make_figure(rgb2gray(load_image(path)))
        fig.canvas.manager.set_window_title(path.name)
        out = OUT_DIR / f"filtered_{path.stem}.png"
        fig.savefig(out, dpi=100)
        print(f"wrote {out}")
    plt.show()


# =============================================================================
if __name__ == "__main__":
    main()
