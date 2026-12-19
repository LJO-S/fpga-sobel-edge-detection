from dataclasses import dataclass, field, fields
from numbers import Integral


def _bit_width(lo, hi):
    """
    Bits needed for lo..hi, two's complement when lo < 0
    """
    if lo < 0:
        return max(hi.bit_length(), (-lo - 1).bit_length()) + 1
    return max(hi.bit_length(), 1)


@dataclass(
    frozen=True
)  # frozen forces .replace() to return a new instance instead of modifying the existing one
class Config:
    """
    Configuration for Sobel filter
    """

    BLUR: bool = field(
        default=False,
        metadata={"label": "Apply Blur", "min": 0, "max": 1},
    )
    KERNEL: int = field(
        default=0,
        metadata={
            "label": "Kernel Sel",
            "min": 0,
            "max": 1,
        },  # 0 = std 3x3, 1 = 8-dir 5x5
    )
    THRESHOLD: int = field(
        default=2**6,
        metadata={"label": "Threshold", "min": 0, "max": 2**16 - 1},
    )
    GAIN_SHIFT: int = field(
        default=4,
        metadata={"label": "Gain Shift", "min": 0, "max": 2**4 - 1},
    )
    OUT_FMT: int = field(
        default=0,
        metadata={
            "label": "Output Format",
            "min": 0,
            "max": 1,
        },  # 0 = packed strength/dir, 1 = 8-bit strength
    )
    IMG_HEIGHT: int = field(
        default=0,
        metadata={
            "label": "Image Px Height",
            "min": 0,
            "max": 2**12 - 1,
        },
    )
    IMG_WIDTH: int = field(
        default=0,
        metadata={
            "label": "Image Px Width",
            "min": 0,
            "max": 2**12 - 1,
        },
    )

    def __post_init__(self):
        """
        Reject values the hardware registers cannot hold
        """
        for f in fields(self):
            lo, hi = f.metadata["min"], f.metadata["max"]
            v = getattr(self, f.name)
            if not isinstance(v, Integral) or not lo <= v <= hi:
                raise ValueError(f"{f.name}={v!r} not an integer in {lo}..{hi}")
