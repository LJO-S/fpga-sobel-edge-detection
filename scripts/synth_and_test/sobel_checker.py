import numpy as np
from pathlib import Path

from scripts.model import sobel

N_RANDOM = 1000
N_BINARY = 1000


class kernel_checker:
    """
    Checker for 2D and 8D Sobel kernels
    """

    def __init__(self, a_kernel):
        self.n_windows = N_RANDOM + N_BINARY + 1
        if a_kernel == 0:
            self.grad, self.mag, self.dir = (
                sobel.sobel_2d,
                sobel.sobel_2d_magnitude,
                sobel.sobel_2d_dir,
            )
        else:
            self.grad, self.mag, self.dir = (
                sobel.sobel_8d,
                sobel.sobel_8d_magnitude,
                sobel.sobel_8d_dir,
            )

    def windows(self):
        rng = np.random.default_rng(42)
        rand = rng.integers(0, 256, (N_RANDOM, 5, 5))
        binary = rng.integers(0, 2, (N_BINARY, 5, 5)) * 255
        edge = np.zeros((1, 5, 5), dtype=int)
        edge[0, 2, 3] = 128
        edge[0, 3, 2] = 53
        return np.concatenate([rand, binary, edge]).astype(np.uint8)

    def expected(self, a_windows):
        img = a_windows.transpose(1, 0, 2).reshape(5, -1)
        g = self.grad(img)
        return self.mag(g)[2, 2::5], self.dir(g)[2, 2::5]

    def pre_config(self, output_path):
        out = Path(output_path)
        out.mkdir(parents=True, exist_ok=True)
        w = self.windows().reshape(-1, 25)
        np.savetxt(out / "input_data.txt", w, fmt="%d")
        return True

    def post_check(self, output_path):
        w = self.windows()
        mag, d = self.expected(w)
        mag, d = np.tile(mag, 2), np.tile(d, 2)
        text = (Path(output_path) / "output_data.txt").read_text()
        got = np.array(text.split(), dtype=int).reshape(-1, 2)
        if len(got) != len(mag):
            print(f"Line count mismatch: actual={len(got)} vs expected={len(mag)}")
            return False
        bad = (got[:, 0] != mag) | ((mag > 0) & (got[:, 1] != d))
        if bad.any():
            i = int(np.flatnonzero(bad)[0])
            print(f"{int(bad.sum())} mismatches. First: line {i}, window {i % len(w)}")
            print(f"got ({got[i, 0]}, {got[i, 1]}), expected ({mag[i]}, {d[i]})")
            return False
        return True
