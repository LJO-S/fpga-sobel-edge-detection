import numpy as np
import pytest
from scripts.model import sobel
import cv2
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from pathlib import Path

# =============================================================================
IMG_PATH = Path(__file__).parent / "imgs" / "lena.png"
LOCAL_DIR = Path(__file__).parent / "local"
DIR = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]


# =============================================================================
def test_gx_gy_match_opencv():
    """
    Test that the Sobel Gx and Gy match OpenCV's implementation
    """
    img = sobel.load_image(IMG_PATH)
    gray = sobel.rgb2gray(img)
    gx, gy = sobel.sobel_2d(gray)
    cv_gx = cv2.Sobel(gray, cv2.CV_64F, 1, 0, ksize=3)
    cv_gy = cv2.Sobel(gray, cv2.CV_64F, 0, 1, ksize=3)
    assert np.allclose(gx[1:-1, 1:-1], cv_gx[1:-1, 1:-1]), "Gx does not match OpenCV"
    assert np.allclose(gy[1:-1, 1:-1], cv_gy[1:-1, 1:-1]), "Gy does not match OpenCV"


# =============================================================================
def dir_of(gx, gy):
    """Sector of a single (gx, gy) pixel via sobel_2d_dir"""
    g = (np.array([[gx]], dtype=np.int32), np.array([[gy]], dtype=np.int32))
    return int(sobel.sobel_2d_dir(g)[0, 0])


# =============================================================================
def test_sector_boundary():
    """
    53/128 boundary: equality is diagonal, one below is axis-aligned
    """
    assert dir_of(128, 53) == 1
    assert dir_of(128, 52) == 0
    assert dir_of(53, 128) == 1
    assert dir_of(52, 128) == 2


# =============================================================================
def test_sector_all_signs():
    """
    One case per sector, plus the all-zero pixel
    """
    cases = {
        (100, 0): 0,
        (100, 100): 1,
        (0, 100): 2,
        (-100, 100): 3,
        (-100, 0): 4,
        (-100, -100): 5,
        (0, -100): 6,
        (100, -100): 7,
        (0, 0): 0,
    }
    for (gx, gy), sector in cases.items():
        assert dir_of(gx, gy) == sector, f"({gx}, {gy}) expected {sector}"


# =============================================================================
def step_image(k, n=11):
    """
    Return a step image of size n x n with edge depending on 'k
    """
    r, c = np.indices((n, n))
    centre = n // 2
    dx, dy = DIR[k]
    d = (c - centre) * dx + (r - centre) * dy
    return np.where(d > 0, 255, 0).astype(np.uint8)


# =============================================================================
def test_eight_dirs_2d():
    """
    Test that the 2-directional Sobel gradients match the expected directions
    """
    N = 11
    for k in range(8):
        img = step_image(k, n=N)
        g = sobel.sobel_2d(img)
        dir = sobel.sobel_2d_dir(g)
        assert dir[N // 2, N // 2] == k, f"Direction mismatch for k={k}"


# =============================================================================
def test_eight_dirs_8d():
    """
    Test that the 8-directional Sobel gradients match the expected directions
    """
    N = 11
    for k in range(8):
        img = step_image(k, n=N)
        g = sobel.sobel_8d(img)
        dir = sobel.sobel_8d_dir(g)
        assert dir[N // 2, N // 2] == k, f"Direction mismatch for k={k}"


# =============================================================================
def half_plane(a_theta_deg, n=11):
    """
    n x n image, bright side where (c-m)*cos(theta) + (r-m)*sin(theta) > 0 (x right, y down).
    Edge is anti-aliased (1 px linear ramp): a hard 0/255 edge gives the 3x3 kernel only a
    handful of distinct patterns, so std could not resolve angles between the axes.
    """
    r, c = np.indices((n, n))
    m = n // 2
    t = np.deg2rad(a_theta_deg)
    d = (c - m) * np.cos(t) + (r - m) * np.sin(t)
    return np.round(255 * np.clip(d + 0.5, 0, 1)).astype(np.uint8)


# =============================================================================
def test_sector_vs_angle_sweep():
    """
    Sweep the edge angle 0..359 deg, plot centre sector for both kernels to local/.
    Both must match round(theta/45) except within 3 deg of a sector boundary.
    """
    n = 11
    m = n // 2
    thetas = np.arange(0, 360)
    std = np.zeros(len(thetas), dtype=int)
    d8 = np.zeros(len(thetas), dtype=int)
    for i, t in enumerate(thetas):
        img = half_plane(t, n)
        std[i] = sobel.sobel_2d_dir(sobel.sobel_2d(img))[m, m]
        d8[i] = sobel.sobel_8d_dir(sobel.sobel_8d(img))[m, m]
    ideal = np.round(thetas / 45).astype(int) % 8

    LOCAL_DIR.mkdir(exist_ok=True)
    fig, ax = plt.subplots(figsize=(10, 5))
    ax.step(thetas, ideal, where="post", color="0.7", lw=4, label="ideal (round(θ/45))")
    ax.step(thetas, std, where="post", lw=1.5, label="std (53/128)")
    ax.step(thetas, d8, where="post", lw=1.5, ls="--", label="8-dir (argmax)")
    for b in np.arange(22.5, 360, 45):
        ax.axvline(b, color="0.85", lw=0.8, zorder=0)
    ax.set_xticks(np.arange(0, 361, 45))
    ax.set_yticks(range(8))
    ax.set_xlabel("edge direction θ [deg] (x right, y down)")
    ax.set_ylabel("sector at centre pixel")
    ax.set_title("Sector vs edge angle")
    ax.legend(loc="upper left")
    fig.tight_layout()
    fig.savefig(LOCAL_DIR / "sector_sweep.png", dpi=120)
    plt.close(fig)

    dist = np.abs(((thetas + 22.5) % 45) - 22.5)  # deg to nearest axis/diagonal centre
    near_boundary = (45 / 2 - dist) < 3
    for name, got in (("std", std), ("8dir", d8)):
        bad = (got != ideal) & ~near_boundary
        assert not bad.any(), f"{name} off ideal at {thetas[bad]} deg"


# =============================================================================
def test_8dir_ties_first_wins():
    """
    Equal |Gd| must resolve in the order G90, G45, G0, G135 (VHDL must do the same).
    Arguments of sobel_8d_dir are (g0, g45, g90, g135).
    """

    def px(v):
        return np.array([[v]], dtype=np.int32)

    z = px(0)
    cases = [
        # (g0, g45, g90, g135) -> sector; winner is the first of the tied gradients
        ((z, px(50), px(50), z), 0),  # G90 = G45, + -> G90 wins, sector 0
        ((z, px(-50), px(50), z), 0),  # sign of G45 must not matter
        ((z, px(50), px(-50), z), 4),  # G90 negative -> 4
        ((z, px(-50), px(-50), z), 4),
        ((px(50), px(50), z, z), 1),  # G45 = G0 -> G45 wins
        ((px(-50), px(-50), z, z), 5),
        ((px(50), z, z, px(50)), 2),  # G0 = G135 -> G0 wins
        ((px(-50), z, z, px(50)), 6),
        ((px(50), px(50), px(50), px(50)), 0),  # all tied -> G90
        ((px(-50), px(-50), px(-50), px(-50)), 4),
    ]
    for g, expected in cases:
        got = int(sobel.sobel_8d_dir(g)[0, 0])
        assert got == expected, f"{[int(x[0, 0]) for x in g]}: got {got}, expected {expected}"


# =============================================================================
def test_blur_matches_opencv():
    """
    blur3x3 truncates (>> 4). Exact against filter2D floor-divided by 16,
    within +-1 of GaussianBlur (which rounds).
    """
    gray = sobel.rgb2gray(sobel.load_image(IMG_PATH))
    ours = sobel.blur3x3(gray)[1:-1, 1:-1]
    k = sobel.Gaussian3x3.astype(np.float32)
    # cv2.filter2D correlates, borders reflected (ignored: interior only)
    acc = cv2.filter2D(gray, cv2.CV_32F, k)[1:-1, 1:-1]
    assert np.array_equal(ours, np.floor(acc / 16).astype(np.int32))
    cv_blur = cv2.GaussianBlur(gray, (3, 3), 0)[1:-1, 1:-1].astype(np.int32)
    assert np.abs(ours - cv_blur).max() <= 1


# =============================================================================
def test_correlate_border_width():
    """
    correlate leaves exactly k//2 zero rows/columns on each side; interior is filled.
    """
    rng = np.random.default_rng(0)
    img = rng.integers(1, 256, size=(20, 17), dtype=np.uint8)
    for size in (3, 5):
        h = size // 2
        out = sobel.correlate(img, np.ones((size, size), dtype=np.int32))
        assert np.all(out[:h] == 0) and np.all(out[-h:] == 0), f"rows, size {size}"
        assert np.all(out[:, :h] == 0) and np.all(out[:, -h:] == 0), f"cols, size {size}"
        # all-ones kernel on a positive image: every interior pixel is non-zero
        assert np.all(out[h:-h, h:-h] > 0), f"interior, size {size}"


# =============================================================================
def test_magnitudes():
    """
    |Gx|+|Gy|, 8-dir sum and max; invalid mode raises
    """

    def px(v):
        return np.array([[v]], dtype=np.int32)

    assert sobel.sobel_2d_magnitude((px(-30), px(12)))[0, 0] == 42
    g = (px(-1), px(2), px(-3), px(4))
    assert sobel.sobel_8d_magnitude(g, "sum")[0, 0] == 10
    assert sobel.sobel_8d_magnitude(g, "max")[0, 0] == 4
    assert sobel.sobel_8d_magnitude(g)[0, 0] == 10  # default is sum
    with pytest.raises(ValueError):
        sobel.sobel_8d_magnitude(g, "avg")


# =============================================================================
def test_rgb2gray_accepts_gray():
    """
    A 2-D image passes through unchanged (GUI file loading).
    """
    g = np.arange(12, dtype=np.uint8).reshape(3, 4)
    assert np.array_equal(sobel.rgb2gray(g), g)


# =============================================================================

if __name__ == "__main__":
    print("Testing Sobel functions...")
    test_gx_gy_match_opencv()
    test_sector_boundary()
    test_sector_all_signs()
    test_eight_dirs_2d()
    test_eight_dirs_8d()
    test_sector_vs_angle_sweep()
    test_8dir_ties_first_wins()
    test_blur_matches_opencv()
    test_correlate_border_width()
    test_magnitudes()
    test_rgb2gray_accepts_gray()
    print("All tests passed!")
