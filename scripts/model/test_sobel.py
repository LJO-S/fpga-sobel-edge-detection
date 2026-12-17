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
# Internal tests: one sobel.py building block at a time (kernels, directions,
# blur, borders, magnitudes, post-processing)
# =============================================================================
def test_gx_gy_match_opencv():
    """
    Sobel Gx and Gy match OpenCV
    """
    img = sobel.load_image(IMG_PATH)
    gray = sobel.rgb2gray(img)
    gx, gy = sobel.sobel_2d(gray)
    cv_gx = cv2.Sobel(gray, cv2.CV_64F, 1, 0, ksize=3)
    cv_gy = cv2.Sobel(gray, cv2.CV_64F, 0, 1, ksize=3)
    assert np.allclose(gx[1:-1, 1:-1], cv_gx[1:-1, 1:-1]), "Gx does not match OpenCV"
    assert np.allclose(gy[1:-1, 1:-1], cv_gy[1:-1, 1:-1]), "Gy does not match OpenCV"


# =============================================================================
def _dir_of(gx, gy):
    """Sector of single (gx, gy) pixel via sobel_2d_dir"""
    g = (np.array([[gx]], dtype=np.int32), np.array([[gy]], dtype=np.int32))
    return int(sobel.sobel_2d_dir(g)[0, 0])


# =============================================================================
def test_sector_boundary():
    """
    53/128 boundary. equality = diagonal. one below = axis-aligned
    """
    assert _dir_of(128, 53) == 1
    assert _dir_of(128, 52) == 0
    assert _dir_of(53, 128) == 1
    assert _dir_of(52, 128) == 2


# =============================================================================
def test_sector_all_signs():
    """
    One case per sector plus all-zero pixel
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
        assert _dir_of(gx, gy) == sector, f"({gx}, {gy}) expected {sector}"


# =============================================================================
def _step_image(k, n=11):
    """
    Step image n x n with edge depending on 'k
    """
    r, c = np.indices((n, n))
    centre = n // 2
    dx, dy = DIR[k]
    d = (c - centre) * dx + (r - centre) * dy
    return np.where(d > 0, 255, 0).astype(np.uint8)


# =============================================================================
def test_eight_dirs_2d():
    """
    2-directional Sobel gradients match expected directions
    """
    N = 11
    for k in range(8):
        img = _step_image(k, n=N)
        g = sobel.sobel_2d(img)
        dir = sobel.sobel_2d_dir(g)
        assert dir[N // 2, N // 2] == k, f"Direction mismatch for k={k}"


# =============================================================================
def test_eight_dirs_8d():
    """
    8-directional Sobel gradients match expected directions
    """
    N = 11
    for k in range(8):
        img = _step_image(k, n=N)
        g = sobel.sobel_8d(img)
        dir = sobel.sobel_8d_dir(g)
        assert dir[N // 2, N // 2] == k, f"Direction mismatch for k={k}"


# =============================================================================
def _half_plane(a_theta_deg, n=11):
    """
    n x n image. bright side where (c-m)*cos(theta) + (r-m)*sin(theta) > 0 (x right, y down).
    Edge anti-aliased (1 px linear ramp) bc hard 0/255 edge gives 3x3 kernel only
    few distinct patterns so std cannot resolve angles between axes.
    """
    r, c = np.indices((n, n))
    m = n // 2
    t = np.deg2rad(a_theta_deg)
    d = (c - m) * np.cos(t) + (r - m) * np.sin(t)
    return np.round(255 * np.clip(d + 0.5, 0, 1)).astype(np.uint8)


# =============================================================================
def test_sector_vs_angle_sweep():
    """
    Sweep edge angle 0..359 deg. plot centre sector for both kernels to local/.
    Both must match round(theta/45) except within 3 deg of sector boundary.
    """
    n = 11
    m = n // 2
    thetas = np.arange(0, 360)
    std = np.zeros(len(thetas), dtype=int)
    d8 = np.zeros(len(thetas), dtype=int)
    for i, t in enumerate(thetas):
        img = _half_plane(t, n)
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
def _px(a_v):
    """1 x 1 int32 array"""
    return np.array([[a_v]], dtype=np.int32)


# =============================================================================
def test_8dir_ties_first_wins():
    """
    Equal |Gd| resolve in order G90, G45, G0, G135 (VHDL must match).
    sobel_8d_dir args: (g0, g45, g90, g135).
    """

    z = _px(0)
    cases = [
        # (g0, g45, g90, g135) -> sector. winner = first of tied gradients
        ((z, _px(50), _px(50), z), 0),  # G90 = G45, + -> G90 wins, sector 0
        ((z, _px(-50), _px(50), z), 0),  # sign of G45 must not matter
        ((z, _px(50), _px(-50), z), 4),  # G90 negative -> 4
        ((z, _px(-50), _px(-50), z), 4),
        ((_px(50), _px(50), z, z), 1),  # G45 = G0 -> G45 wins
        ((_px(-50), _px(-50), z, z), 5),
        ((_px(50), z, z, _px(50)), 2),  # G0 = G135 -> G0 wins
        ((_px(-50), z, z, _px(50)), 6),
        ((_px(50), _px(50), _px(50), _px(50)), 0),  # all tied -> G90
        ((_px(-50), _px(-50), _px(-50), _px(-50)), 4),
    ]
    for g, expected in cases:
        got = int(sobel.sobel_8d_dir(g)[0, 0])
        assert (
            got == expected
        ), f"{[int(x[0, 0]) for x in g]}: got {got}, expected {expected}"


# =============================================================================
def test_blur_matches_opencv():
    """
    blur3x3 truncates (>> 4). Exact vs filter2D floor-divided by 16.
    Within +-1 of GaussianBlur (rounds).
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
    correlate leaves exactly k//2 zero rows/columns each side. interior filled.
    """
    rng = np.random.default_rng(0)
    img = rng.integers(1, 256, size=(20, 17), dtype=np.uint8)
    for size in (3, 5):
        h = size // 2
        out = sobel.correlate(img, np.ones((size, size), dtype=np.int32))
        assert np.all(out[:h] == 0) and np.all(out[-h:] == 0), f"rows, size {size}"
        assert np.all(out[:, :h] == 0) and np.all(
            out[:, -h:] == 0
        ), f"cols, size {size}"
        # all-ones kernel on positive image -> every interior pixel non-zero
        assert np.all(out[h:-h, h:-h] > 0), f"interior, size {size}"


# =============================================================================
def test_magnitudes():
    """
    |Gx|+|Gy|, 8-dir sum and max; invalid mode raises
    """

    assert sobel.sobel_2d_magnitude((_px(-30), _px(12)))[0, 0] == 42
    g = (_px(-1), _px(2), _px(-3), _px(4))
    assert sobel.sobel_8d_magnitude(g, "sum")[0, 0] == 10
    assert sobel.sobel_8d_magnitude(g, "max")[0, 0] == 4
    assert sobel.sobel_8d_magnitude(g)[0, 0] == 4  # default is max
    with pytest.raises(ValueError):
        sobel.sobel_8d_magnitude(g, "avg")


# =============================================================================
def test_rgb2gray_accepts_gray():
    """
    2-D image passes through unchanged (GUI file loading).
    """
    g = np.arange(12, dtype=np.uint8).reshape(3, 4)
    assert np.array_equal(sobel.rgb2gray(g), g)


# =============================================================================
def _pp(a_strength, a_dir, a_thr, a_gs, a_fmt):
    """postprocess on 1 x N arrays. returns plain list of ints"""
    s = np.array([a_strength], dtype=np.int32)
    d = np.array([a_dir], dtype=np.uint8)
    out = sobel.postprocess(s, d, a_thr, a_gs, a_fmt)
    assert out.dtype == np.uint8 and out.shape == s.shape  # 6. output type and shape
    return out[0].tolist()


# =============================================================================
def test_postprocess():
    """
    threshold, gain, saturation and byte packing of postprocess
    """
    # 1. Threshold boundary. strength == threshold kept (zeroed only below)
    assert _pp([99, 100, 101], [0, 0, 0], 100, 0, 1) == [0, 100, 101]
    assert _pp([99, 100, 101], [0, 0, 0], 100, 0, 0) == [0, 31 << 3, 31 << 3]

    # 2. Threshold before shift. raw strength compared. 100 >> 5 = 3 still kept
    assert _pp([100], [0], 100, 5, 1) == [3]
    assert _pp([99], [0], 100, 5, 1) == [0]

    # 3. Saturation. 1020 gives 255 (not 252 = 1020 & 255). 5-bit part clips to 31
    assert _pp([1020, 2040], [0, 0], 0, 0, 1) == [255, 255]
    assert _pp([1020, 3000], [0, 0], 0, 0, 0) == [248, 248]

    # 4. Packed byte: strength (5 bit) in [7:3], direction in [2:0]
    assert _pp([1020], [0], 0, 5, 0) == [248]  # 1020 >> 5 = 31
    assert _pp([1020], [5], 0, 5, 0) == [248 | 5]
    assert _pp([100], [5], 0, 5, 0) == [(3 << 3) | 5]
    for k in range(8):
        assert _pp([8], [k], 0, 0, 0) == [(8 << 3) | k]

    # 5. Zero strength zeros whole byte
    assert _pp([0, 50, 31], [7, 7, 7], 100, 0, 0) == [0, 0, 0]
    assert _pp([0], [7], 0, 0, 0) == [0]
    assert _pp([31], [7], 0, 5, 0) == [0]  # 31 >> 5 = 0

    # 6. Direction ignored if out_fmt=1
    assert _pp([200, 200], [0, 7], 0, 0, 1) == [200, 200]

    # 7. Wider dir dtype must not widen the result
    out = sobel.postprocess(
        np.array([[1020]], dtype=np.int32), np.array([[5]], dtype=np.int64), 0, 5, 0
    )
    assert out.dtype == np.uint8 and out[0, 0] == 253


# =============================================================================
def test_load_image_modes(tmp_path):
    """
    Palette, gray+alpha and 16-bit gray files all load as H x W x 3 uint8
    """
    from PIL import Image

    gray = np.arange(12, dtype=np.uint8).reshape(3, 4) * 20
    modes = {
        "p": Image.fromarray(gray).convert("P"),
        "la": Image.fromarray(gray).convert("LA"),
        "g16": Image.fromarray(gray.astype(np.uint16) * 256),
    }
    for name, im in modes.items():
        f = tmp_path / f"{name}.png"
        im.save(f)
        out = sobel.load_image(f)
        assert out.shape == (3, 4, 3) and out.dtype == np.uint8, name


# =============================================================================
def test_process_border_width():
    """
    Through process only: zero band of 1 / 2 / 2 / 3 for std / std+blur / 8dir / 8dir+blur
    (exactly that wide: the ring just inside is non-zero), and a flat image stays all zero.
    """
    from scripts.model.config import Config

    rng = np.random.default_rng(0)
    img = rng.integers(0, 256, size=(24, 31), dtype=np.uint8)  # non-square
    flat = np.full((24, 31), 100, dtype=np.uint8)
    for kernel, blur, w in ((0, False, 1), (0, True, 2), (1, False, 2), (1, True, 3)):
        name = f"kernel {kernel} blur {blur}"
        cfg = Config(BLUR=blur, KERNEL=kernel, THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=1)
        out = sobel.process(img, cfg)
        assert out.shape == img.shape and out.dtype == np.uint8, name
        # band is zero on all four sides
        assert not out[:w].any() and not out[-w:].any(), f"rows, {name}"
        assert not out[:, :w].any() and not out[:, -w:].any(), f"cols, {name}"
        # ring just inside the band is not zero, so the band is not wider than w
        assert out[w, w:-w].any() and out[-w - 1, w:-w].any(), f"inner rows, {name}"
        assert out[w:-w, w].any() and out[w:-w, -w - 1].any(), f"inner cols, {name}"

        # flat image: blur ring must not leak into the gradient
        for fmt in (0, 1):
            cfg = Config(BLUR=blur, KERNEL=kernel, OUT_FMT=fmt)
            assert not sobel.process(flat, cfg).any(), f"flat, fmt {fmt}, {name}"


# =============================================================================
def test_config_ranges():
    """
    Register limits: BLUR/KERNEL/OUT_FMT 0..1, THRESHOLD 16 bit, GAIN_SHIFT 4 bit.
    Integers only; replace() validates too.
    """
    import dataclasses
    from scripts.model.config import Config

    Config(BLUR=True, KERNEL=1, THRESHOLD=2**16 - 1, GAIN_SHIFT=15, OUT_FMT=1)
    Config(GAIN_SHIFT=np.int64(3))  # numpy ints from GUI widgets accepted
    bad = [
        {"BLUR": 2},
        {"KERNEL": 2},
        {"KERNEL": -1},
        {"THRESHOLD": 2**16},
        {"THRESHOLD": -1},
        {"GAIN_SHIFT": 16},
        {"OUT_FMT": 2},
        {"GAIN_SHIFT": 3.0},
        {"OUT_FMT": "1"},
    ]
    for kw in bad:
        with pytest.raises(ValueError):
            Config(**kw)
    with pytest.raises(ValueError):
        dataclasses.replace(Config(), THRESHOLD=2**16)


# =============================================================================
def test_out_fmt_same_zero_pixels():
    """
    out_fmt 0 and 1 zero exactly the same pixels (byte 0 iff shifted strength 0)
    """
    import dataclasses
    from scripts.model.config import Config

    gray = sobel.rgb2gray(sobel.load_image(IMG_PATH))
    for kernel in (0, 1):
        for blur in (False, True):
            cfg = Config(BLUR=blur, KERNEL=kernel, THRESHOLD=100, GAIN_SHIFT=4)
            packed = sobel.process(gray, cfg)  # OUT_FMT=0 default
            plain = sobel.process(gray, dataclasses.replace(cfg, OUT_FMT=1))
            assert np.array_equal(packed == 0, plain == 0), f"kernel {kernel} blur {blur}"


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
    test_postprocess()
    test_process_border_width()
    test_config_ranges()
    test_out_fmt_same_zero_pixels()
    # test_load_image_modes needs pytest's tmp_path: run via pytest
    print("All tests passed!")
