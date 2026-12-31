import numpy as np
from dataclasses import dataclass
from itertools import product
from pathlib import Path

from scripts.model import sobel
from scripts.model.config import Config

N_RANDOM = 1000
N_BINARY = 1000
CFG = Config(THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=1)
LENA = Path(__file__).parents[1] / "model" / "imgs" / "lena.png"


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


@dataclass
class frame:
    """
    Frame sent to core
    """

    w: int
    h: int
    beats: int = None
    gap: int = 0
    stall: int = 0
    hold: int = 0
    abort: int = 0
    hi: int = 42
    img: np.ndarray = None
    cfg: Config = CFG

    def __post_init__(self):
        self.beats = self.beats or self.w * self.h


def image_frame(a_path, a_blur, a_kernel):
    img = sobel.rgb2gray(sobel.load_image(a_path))
    cfg = Config(BLUR=a_blur, KERNEL=a_kernel)
    return frame(img.shape[1], img.shape[0], img=img, cfg=cfg)


# frames to be tested
FRAMES = [
    frame(64, 48),
    frame(64, 48, hi=255, gap=30, stall=30),
    frame(64, 48, hold=500),
    *[frame(40, 9, gap=20, stall=20)] * 4,
    frame(8, 8),
    frame(2, 2),
    frame(16, 12, beats=16 * 11),
    frame(16, 12),
    frame(16, 12, beats=16 * 13),
    frame(16, 12),
    frame(64, 48, beats=777, abort=1),
    frame(16, 12),
    frame(16, 12, abort=2),
    frame(16, 12),
    frame(64, 48, hi=255, cfg=Config(THRESHOLD=100, GAIN_SHIFT=3, OUT_FMT=1)),
    frame(16, 12, hi=255, cfg=Config(THRESHOLD=4096, GAIN_SHIFT=0, OUT_FMT=1)),
    frame(64, 48, hi=1, cfg=Config(THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=0)),
    frame(64, 48, hi=255, cfg=Config(THRESHOLD=0, GAIN_SHIFT=8, OUT_FMT=0)),
    frame(64, 48, hi=255, cfg=Config(BLUR=True, THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=1)),
    frame(8, 8, hi=255, cfg=Config(BLUR=True, THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=1)),
    *[
        frame(
            64,
            48,
            hi=255,
            gap=30,
            stall=30,
            cfg=Config(BLUR=b, KERNEL=k, THRESHOLD=100, GAIN_SHIFT=3, OUT_FMT=o),
        )
        for b, k, o in product((False, True), (0, 1), (0, 1))
    ],
    frame(
        8,
        8,
        hi=255,
        cfg=Config(BLUR=True, KERNEL=1, THRESHOLD=0, GAIN_SHIFT=0, OUT_FMT=1),
    ),
    frame(16, 12),
]
FRAMES_960 = [frame(960, 540)]
FRAMES_LENA = [
    image_frame(LENA, blur, kernel)
    for blur, kernel in ((False, 0), (True, 0), (True, 1))
]

# order fixed by tb_sobel_top
CFG_TOP = [
    Config(BLUR=True, KERNEL=1, THRESHOLD=300, GAIN_SHIFT=3, OUT_FMT=0),
    Config(BLUR=False, KERNEL=0, THRESHOLD=100, GAIN_SHIFT=2, OUT_FMT=1),
]
FRAMES_TOP = [
    frame(64, 48, hi=255, cfg=CFG_TOP[0]),
    frame(40, 30, hi=255, gap=30, stall=30, cfg=CFG_TOP[1]),
    frame(64, 48, hi=255, cfg=CFG_TOP[0]),
    frame(40, 30, hi=255, beats=777, abort=1, cfg=CFG_TOP[1]),
    frame(40, 30, hi=255, cfg=CFG_TOP[1]),
    frame(16, 12, beats=16 * 11),
    frame(16, 12, hold=1),
    frame(64, 48, hi=255, beats=777, abort=1, cfg=CFG_TOP[0]),
    frame(40, 30, hi=255, cfg=CFG_TOP[1]),
]


class core_checker:
    """
    Checker for sobel_core
    """

    def __init__(self, a_frames):
        self.frames = a_frames

    def images(self):
        rng = np.random.default_rng(42)
        return [
            (
                f.img
                if f.img is not None
                else rng.integers(0, f.hi + 1, (f.h, f.w)).astype(np.uint8)
            )
            for f in self.frames
        ]

    def pre_config(self, output_path):
        out = Path(output_path)
        out.mkdir(parents=True, exist_ok=True)
        pix = [
            np.resize(i.reshape(-1), f.beats)
            for i, f in zip(self.images(), self.frames)
        ]
        rows = [
            f"{f.w} {f.h} {f.beats} {f.gap} {f.stall} {f.hold} {f.abort} "
            f"{int(f.cfg.BLUR)} {f.cfg.KERNEL} {f.cfg.THRESHOLD} "
            f"{f.cfg.GAIN_SHIFT} {f.cfg.OUT_FMT}"
            for f in self.frames
        ]
        (out / "frames.txt").write_text("\n".join(rows) + "\n")
        pixels = np.concatenate(pix).tolist()
        (out / "input_data.txt").write_text("\n".join(map(str, pixels)) + "\n")
        return True

    def check_frame(self, a_frame, a_img, a_px, a_tlast, a_end):
        f = a_frame
        want = 2 if f.abort else 1
        if a_end[0] != want:
            return [f"end kind: actual={a_end[0]} vs expected={want}"]
        if f.abort:
            return []
        msgs = []
        full = f.beats == f.w * f.h
        err = int(not full)
        if len(a_px) != f.beats:
            return [f"pixel count: actual={len(a_px)} vs expected={f.beats}"]
        if a_tlast.sum() != 1 or a_tlast[-1] != 1:
            msgs.append(
                f"tlast count {a_tlast.sum()}, last {a_tlast[-1]}) expected=(1, 1)"
            )
        if full and min(f.w, f.h) >= 8:
            exp = sobel.process(a_img, f.cfg).reshape(-1)
            bad = np.flatnonzero(a_px != exp)
            if len(bad):
                i = int(bad[0])
                y, x = divmod(i, f.w)
                msgs.append(
                    f"{len(bad)} pixels wrong, first x={x} y={y} "
                    f"actual={a_px[i]} vs expected={exp[i]}"
                )
        if a_end[1] != err:
            msgs.append(f"err count actual={a_end[1]} vs expected={err}")
        if not (f.gap or f.stall or f.hold):
            # latency through entire pipeline
            cycles = f.beats + 3 * f.w + 3 + 15
            if a_end[2] != cycles:
                msgs.append(f"cycles actual={a_end[2]} vs expected={cycles}")
        return msgs

    def post_check(self, output_path):
        out = Path(output_path)
        text = (out / "output_data.txt").read_text()
        ev = np.array(text.split(), dtype=np.int64)
        if len(ev) % 3 or (text and not text.endswith("\n")):
            print("Output file cut off")
            return False
        ev = ev.reshape(-1, 3)
        ends = np.flatnonzero(ev[:, 0] != 0)
        if len(ends) != len(self.frames):
            print(
                f"Frame count mismatch: actual={len(ends)} "
                f"vs expected={len(self.frames)}"
            )
            return False
        ok = True
        if ends[-1] != len(ev) - 1:
            print(f"{len(ev) - 1 - ends[-1]} lines after last frame end")
            ok = False
        start = 0
        for n, (f, img, end) in enumerate(zip(self.frames, self.images(), ends), 1):
            seg = ev[start:end]
            start = end + 1
            msgs = self.check_frame(f, img, seg[:, 1], seg[:, 2], ev[end])
            if f.img is not None and len(seg) == f.w * f.h:
                name = "sobel_core" + "_blur" * f.cfg.BLUR + "_8d" * f.cfg.KERNEL
                self.save(out / f"{name}.png", img, seg[:, 1].reshape(f.h, f.w))
            for m in msgs:
                print(f"Frame {n} {f.w}x{f.h}: {m}")
            ok = ok and not msgs
        return ok

    def save(self, a_path, a_in, a_px):
        from PIL import Image

        from scripts.model.preview import colorize

        color = (colorize(a_px) * 255).astype(np.uint8)
        grey = np.repeat(a_in[..., None], 3, axis=2)
        Image.fromarray(np.hstack([grey, color])).save(a_path)
