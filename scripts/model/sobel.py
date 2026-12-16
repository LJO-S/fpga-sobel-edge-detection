#!/usr/bin/env python3

import numpy as np

# =============================================================================
# Gaussian and Sobel kernels
Gaussian3x3 = np.array([[1, 2, 1], [2, 4, 2], [1, 2, 1]], dtype=np.int32)
Gx = np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], dtype=np.int32)
Gy = np.array([[-1, -2, -1], [0, 0, 0], [1, 2, 1]], dtype=np.int32)
G0 = np.array(
    [
        [0, 0, 0, 0, 0],
        [-1, -2, -4, -2, -1],
        [0, 0, 0, 0, 0],
        [1, 2, 4, 2, 1],
        [0, 0, 0, 0, 0],
    ],
    dtype=np.int32,
)
G45 = np.array(
    [
        [0, 0, 0, -1, 0],
        [0, -2, -4, 0, 1],
        [0, -4, 0, 4, 0],
        [-1, 0, 4, 2, 0],
        [0, 1, 0, 0, 0],
    ],
    dtype=np.int32,
)
G90 = np.array(
    [
        [0, -1, 0, 1, 0],
        [0, -2, 0, 2, 0],
        [0, -4, 0, 4, 0],
        [0, -2, 0, 2, 0],
        [0, -1, 0, 1, 0],
    ],
    dtype=np.int32,
)
G135 = np.array(
    [
        [0, 1, 0, 0, 0],
        [-1, 0, 4, 2, 0],
        [0, -4, 0, 4, 0],
        [0, -2, -4, 0, 1],
        [0, 0, 0, -1, 0],
    ],
    dtype=np.int32,
)
K_8DIR = (G0, G45, G90, G135)


# =============================================================================
def load_image(a_path):
    """
    Load an image from a file path and return as a numpy array
    """
    from PIL import Image

    img = Image.open(a_path)
    return np.array(img)


# =============================================================================
def correlate(a_image, a_kernel):
    """
    Correlate an image with a kernel
    """
    kernel_height, kernel_width = a_kernel.shape
    image_height, image_width = a_image.shape
    x = a_image.astype(np.int32)
    out = np.zeros((image_height, image_width), dtype=np.int32)

    # core is part of output that corresponds to input image excluding the borders
    core = out[
        kernel_height // 2 : image_height - kernel_height // 2,
        kernel_width // 2 : image_width - kernel_width // 2,
    ]

    for r in range(kernel_height):
        for c in range(kernel_width):
            if a_kernel[r, c]:
                core += (
                    int(a_kernel[r, c])
                    * x[
                        r : r + image_height - kernel_height + 1,
                        c : c + image_width - kernel_width + 1,
                    ]
                )

    return out


# =============================================================================


def rgb2gray(a_rgb):
    """
    Convert RGB image to grayscale using luminance method.

    Return 2D array of uint8 values
    """
    if a_rgb.ndim == 2:  # already grayscale
        return a_rgb.astype(np.uint8)
    return np.round(np.dot(a_rgb[..., :3], [0.2989, 0.5870, 0.1140])).astype(np.uint8)


# =============================================================================


def blur3x3(a_image):
    """
    Apply a 3x3 Gaussian blur to image
    """
    return correlate(a_image, Gaussian3x3) >> 4  # divide by 16


# =============================================================================
def sobel_2d(a_image):
    """
    Apply Sobel filter to image
    """
    return tuple(correlate(a_image, k) for k in [Gx, Gy])


# =============================================================================
def sobel_8d(a_image):
    """
    Apply improved 8-directional Sobel filter to image.

    Due to the symmetry of these kernels and the use of absolute gradient values,
    only four directions (0◦, 45◦, 90◦, and 135◦) are required for calculation, with the other four
    being their mirror counterparts.

    Reference: docs/references/Sobel-on-FPGA-1.pdf
    """
    return tuple(correlate(a_image, k) for k in K_8DIR)


# =============================================================================
def sobel_2d_magnitude(a_g):
    """
    Return |Gx| + |Gy| for the (gx, gy) tuple from sobel_2d.
    """
    gx, gy = a_g
    return np.abs(gx) + np.abs(gy)  # sum of absolute values


# =============================================================================
def sobel_8d_magnitude(a_g, a_mode="sum"):
    """
    Return the 8-direction strength from the (g0, g45, g90, g135) tuple of sobel_8d.

    a_mode "sum" = sum of |Gd|, "max" = max of |Gd|.
    """
    a = np.abs(np.stack(a_g))
    if a_mode not in ["sum", "max"]:
        raise ValueError(f"Invalid mode: {a_mode}. Must be 'sum' or 'max'.")
    return a.sum(axis=0) if a_mode == "sum" else np.max(a, axis=0)


# =============================================================================
def sobel_2d_dir(a_g):
    """
    Return the direction of the standard 2-directional Sobel gradients.
    # Use 53/128 rule: 53/128 = 0.414 ~= tan(22.5 degrees)
    # ... each sector is 45 degrees wide
    """
    gx, gy = a_g
    ax = np.abs(gx)
    ay = np.abs(gy)
    horiz = 128 * ay < 53 * ax
    vert = 128 * ax < 53 * ay
    diag = ~(horiz | vert)
    sector = np.zeros_like(gx, dtype=np.uint8)
    sector[horiz] = np.where(gx[horiz] > 0, 0, 4)
    sector[vert] = np.where(gy[vert] > 0, 2, 6)
    sector[diag] = np.where(
        gy[diag] > 0, np.where(gx[diag] > 0, 1, 3), np.where(gx[diag] > 0, 7, 5)
    )
    sector[(ax == 0) & (ay == 0)] = 0
    return sector


# =============================================================================
def sobel_8d_dir(a_g):
    """
    Return the direction of the improved 8-directional Sobel gradients.
    """
    G0, G45, G90, G135 = a_g
    # Order G90, G45, G0, G135: argmax picks the first maximum on ties
    g = np.stack([G90, G45, G0, G135])
    win = np.argmax(np.abs(g), axis=0)
    val = np.take_along_axis(g, win[None], axis=0)[0]  # signed winning Gd
    pos = np.array([0, 1, 2, 7], dtype=np.uint8)
    neg = np.array([4, 5, 6, 3], dtype=np.uint8)
    sector = np.where(val > 0, pos[win], neg[win])
    sector[val == 0] = 0  # all Gd zero
    return sector


# =============================================================================
def process():
    pass


# =============================================================================


if __name__ == "__main__":
    print("Hello world!")
