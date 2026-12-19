from dataclasses import dataclass, field, fields
from typing import ClassVar
from numbers import Integral
from pathlib import Path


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

    def write_vhdl_pkg(self, path, pkg_name="sobel_config_pkg"):
        """
        Dumps config class as VHDL pkg
        """
        lines = [
            "-- Generated from scripts/model/config.py Config. Do not edit.",
            "library ieee;",
            "use ieee.std_logic_1164.all;",
            "",
            f"package {pkg_name} is",
            "  type t_sobel_config is record",
        ]
        zeros = []
        for f in fields(self):
            lo, hi = f.metadata["min"], f.metadata["max"]
            if (lo, hi) == (0, 1):
                typ, note = "std_logic", ""
                zeros.append(f"{f.name.lower()} => '0'")
            else:
                if lo < 0:
                    w = max(hi.bit_length(), (-lo - 1).bit_length()) + 1
                    note = f"  -- signed {lo}..{hi}"
                else:
                    w = max(hi.bit_length(), 1)
                    note = f"  -- unsigned {lo}..{hi}"
                typ = f"std_logic_vector({w - 1} downto 0)"
                zeros.append(f"{f.name.lower()} => (others => '0')")
            lines.append(f"    {f.name.lower()} : {typ};{note}")
        lines += [
            "  end record t_sobel_config;",
            "",
            "  constant C_EMPTY_SOBEL_CONFIG : t_sobel_config := (",
            *[
                f"    {z}{',' if i < len(zeros) - 1 else ''}"
                for i, z in enumerate(zeros)
            ],
            "  );",
            f"end package {pkg_name};",
            "",
        ]
        text = "\n".join(lines)

        # only write if content changed
        path = Path(path)
        if not path.exists() or path.read_text() != text:
            path.write_text(text)


@dataclass(frozen=True)
class RegMap:
    """
    Common register map for VHDL and Python.

    AXI4-Lite register byte offsets, 32-bit words.
    """

    # Version number
    VER_NO_VALUE: ClassVar[int] = 1

    # addr offsets
    VER_NO: int = 0x00  # RO
    BLUR: int = 0x04
    KERNEL: int = 0x08
    THRESHOLD: int = 0x0C
    GAIN_SHIFT: int = 0x10
    OUT_FMT: int = 0x14
    COMMIT: int = 0x18
    IMG_HEIGHT: int = 0x1C
    IMG_WIDTH: int = 0x20
    SOFT_RESET: int = 0x24

    def __post_init__(self):
        """
        Reject offsets AXI slave cant decode
        """
        if not 0 <= self.VER_NO_VALUE < 2**32:
            raise ValueError(f"VER_NO_VALUE={self.VER_NO_VALUE!r} not a 32-bit value")
        offsets = {f.name: getattr(self, f.name) for f in fields(self)}
        for name, v in offsets.items():
            if not isinstance(v, Integral) or v < 0 or v % 4:
                raise ValueError(f"{name}={v!r} not a non-negative multiple of 4")
        if len(set(offsets.values())) != len(offsets):
            raise ValueError(f"duplicate offsets in {offsets}")

    def write_vhdl_pkg(self, path, pkg_name="sobel_regs_pkg"):
        """
        Dump offsets and version as VHDL package
        """
        lines = [
            "-- Generated from scripts/model/config.py RegMap. Do not edit.",
            "library ieee;",
            "use ieee.std_logic_1164.all;",
            "",
            f"package {pkg_name} is",
            f"  constant C_VER_NO_VALUE : "
            f'std_logic_vector(31 downto 0) := x"{self.VER_NO_VALUE:08X}";',
        ]
        for f in fields(self):
            lines.append(
                f"  constant C_REG_{f.name} : "
                f'std_logic_vector(31 downto 0) := x"{getattr(self, f.name):08X}";'
            )
        lines += [f"end package {pkg_name};", ""]
        text = "\n".join(lines)

        # only write if content changed
        path = Path(path)
        if not path.exists() or path.read_text() != text:
            path.write_text(text)


if __name__ == "__main__":
    # Dump the register map and config record as VHDL packages
    pkg_dir = Path(__file__).resolve().parents[2] / "hdl/src/pkg"
    RegMap().write_vhdl_pkg(pkg_dir / "sobel_regs_pkg.vhd")
    Config().write_vhdl_pkg(pkg_dir / "sobel_config_pkg.vhd")
