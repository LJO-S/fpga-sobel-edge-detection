from dataclasses import dataclass, field
from numbers import Integral


@dataclass(
    frozen=True
)  # frozen forces .replace() to return a new instance instead of modifying the existing one
class Config:
    """
    Configuration for Sobel filter
    """

    BLUR: bool = field(
        default=False,
        metadata={"label": "Apply Blur", "unit": "", "scale": 1},
    )
    KERNEL: int = field(
        default=0,
        metadata={"label": "Kernel Sel", "unit": "", "scale": 1},
    )
    THRESHOLD: int = field(
        default=2**6,
        metadata={"label": "Threshold", "unit": "", "scale": 1},
    )
    GAIN_SHIFT: int = field(
        default=4,
        metadata={"label": "Gain Shift", "unit": "", "scale": 1},
    )
    OUT_FMT: int = field(
        default=0,
        metadata={"label": "Output Format", "unit": "", "scale": 1},
    )

    def __post_init__(self):
        """
        Reject values the hardware registers cannot hold
        """
        limits = {
            "BLUR": 1,
            "KERNEL": 1,  # 0 = std 3x3, 1 = 8-dir 5x5
            "THRESHOLD": 2**16 - 1,  # 16-bit register
            "GAIN_SHIFT": 2**4 - 1,  # 4-bit register
            "OUT_FMT": 1,  # 0 = packed strength/dir, 1 = 8-bit strength
        }
        for name, hi in limits.items():
            v = getattr(self, name)
            if not isinstance(v, Integral) or not 0 <= v <= hi:
                raise ValueError(f"{name}={v!r} not an integer in 0..{hi}")
