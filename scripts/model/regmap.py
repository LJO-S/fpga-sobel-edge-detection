from dataclasses import dataclass, fields
from typing import ClassVar
from numbers import Integral

from scripts.model.config import Config, _bit_width

# Access is checked by Python only
# RW  = read/write
# R = read-only
# W = write-only
# W1C = set by HW and write 1 to clear
_ACCESS = ("RW", "R", "W", "W1C")


@dataclass(frozen=True)
class RegField:
    """
    Bit field inside a 32-bit register.
    """

    name: str
    pos: int = 0
    width: int = 1
    access: str = "RW"

    def __post_init__(self):
        if self.pos < 0 or self.width < 1 or self.pos + self.width > 32:
            raise ValueError(
                f"{self.name}: pos={self.pos} width={self.width} not in 32 bits"
            )
        if self.access not in _ACCESS:
            raise ValueError(f"{self.name}: access={self.access!r} not in {_ACCESS}")

    @property
    def mask(self):
        return (2**self.width - 1) << self.pos


@dataclass(frozen=True)
class Reg:
    """
    AXI4-Lite register (byte offset + bit fields)
    """

    offset: int
    fields: tuple = ()

    def __post_init__(self):
        if not isinstance(self.offset, Integral) or self.offset < 0 or self.offset % 4:
            raise ValueError(f"offset={self.offset!r} not a non-negative multiple of 4")
        names = [f.name for f in self.fields]
        if len(set(names)) != len(names):
            raise ValueError(f"duplicate field names in {names}")
        used = 0
        for f in self.fields:
            if used & f.mask:
                raise ValueError(f"field {f.name} overlaps another field")
            used |= f.mask

    def __getattr__(self, name):
        # only called when normal lookup fails. __dict__ guard avoids recursion during copy
        for f in self.__dict__.get("fields", ()):
            if f.name == name:
                return f
        raise AttributeError(name)


def _cfg_reg(offset, name):
    """
    Register backing Config field
    """
    m = next(f for f in fields(Config) if f.name == name).metadata
    return Reg(offset, (RegField("VALUE", 0, _bit_width(m["min"], m["max"])),))


def _word(offset, access):
    """
    32-bit register
    """
    return Reg(offset, (RegField("VALUE", 0, 32, access),))


@dataclass(frozen=True)
class RegMap:
    """
    Common register map for VHDL and Python.

    AXI4-Lite registers, 32-bit words, byte offsets.
    """

    # VERSION
    VER_NO_VALUE: ClassVar[int] = 1

    # REGISTERS
    VER_NO: Reg = _word(0x00, "R")
    BLUR: Reg = _cfg_reg(0x04, "BLUR")
    KERNEL: Reg = _cfg_reg(0x08, "KERNEL")
    THRESHOLD: Reg = _cfg_reg(0x0C, "THRESHOLD")
    GAIN_SHIFT: Reg = _cfg_reg(0x10, "GAIN_SHIFT")
    OUT_FMT: Reg = _cfg_reg(0x14, "OUT_FMT")
    COMMIT: Reg = Reg(0x18, (RegField("", 0, 1, "W"),))
    IMG_HEIGHT: Reg = _cfg_reg(0x1C, "IMG_HEIGHT")
    IMG_WIDTH: Reg = _cfg_reg(0x20, "IMG_WIDTH")
    SOFT_RESET: Reg = Reg(0x24, (RegField("", 0, 1, "W"),))
    STATUS: Reg = Reg(
        0x28,
        (
            RegField("BUSY", 0, 1, "R"),
            RegField("ERR_LEN", 1, 1, "W1C"),  # sticky
            RegField("CFG_PENDING", 2, 1, "R"),
        ),
    )
    CYCLE_COUNT: Reg = _word(0x2C, "R")
    FRAME_COUNT: Reg = _word(0x30, "R")

    # Functions
    def consts(self):
        """
        (name, value) of every field constant, e.g. ("STATUS_BUSY_POS", 0)
        """
        out = []
        for r in fields(self):
            for f in getattr(self, r.name).fields:
                if f.name == "VALUE":
                    continue
                base = f"{r.name}_{f.name}" if f.name else r.name
                out.append((f"{base}_POS", f.pos))
                if f.width > 1:
                    out.append((f"{base}_W", f.width))
        return out

    def __post_init__(self):
        """
        Reject maps AXI slave cant decode or VHDL pkg cant express
        """
        if not 0 <= self.VER_NO_VALUE < 2**32:
            raise ValueError(f"VER_NO_VALUE={self.VER_NO_VALUE!r} not a 32-bit value")
        offsets = {f.name: getattr(self, f.name).offset for f in fields(self)}
        if len(set(offsets.values())) != len(offsets):
            raise ValueError(f"duplicate offsets in {offsets}")
        names = ["VER_NO_VALUE"] + [f"REG_{n}" for n in offsets]
        names += [n for n, _ in self.consts()]
        if len({n.upper() for n in names}) != len(names):  # VHDL is case-insensitive
            raise ValueError(f"duplicate VHDL constant names in {names}")
