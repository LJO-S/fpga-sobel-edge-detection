from dataclasses import fields
from pathlib import Path

from scripts.model.config import Config, _bit_width
from scripts.model.regmap import RegMap

PKG_DIR = Path(__file__).resolve().parents[2] / "hdl/src/pkg"


def norm_ws(text):
    # remove dependence on formatters
    return [" ".join(ln.split()) for ln in text.splitlines() if ln.strip()]


def _write_if_changed(path, text):
    """
    Write only if missing or diffed
    """
    path = Path(path)
    if not path.exists() or norm_ws(path.read_text()) != norm_ws(text):
        path.write_text(text)


def write_config_vhdl(path, pkg_name="sobel_config_pkg"):
    """
    Dumps Config class as VHDL pkg
    """
    rec = []
    zeros, defaults = [], []
    for f in fields(Config):
        name = f.name.lower()
        lo, hi = f.metadata["min"], f.metadata["max"]
        dflt = int(f.default)  # class default, no instance
        if (lo, hi) == (0, 1):
            typ, note = "std_logic", ""
            zeros.append(f"{name} => '0'")
            defaults.append(f"{name} => '{dflt}'")
        else:
            w = _bit_width(lo, hi)
            note = f"  -- {'signed' if lo < 0 else 'unsigned'} {lo}..{hi}"
            typ = f"std_logic_vector({w - 1} downto 0)"
            zeros.append(f"{name} => (others => '0')")
            # two's complement bits for negative defaults
            defaults.append(f'{name} => "{dflt & (2**w - 1):0{w}b}"')
        rec.append(f"    {name} : {typ};{note}")
    lines = [
        "-- Generated from scripts/model/gen_pkgs.py (Config). Do not edit.",
        "library ieee;",
        "use ieee.std_logic_1164.all;",
        "",
        f"package {pkg_name} is",
        "  type t_sobel_config is record",
        *rec,
        "  end record t_sobel_config;",
        "",
        "  constant C_EMPTY_SOBEL_CONFIG : t_sobel_config := (",
        *[f"    {z}{',' if i < len(zeros) - 1 else ''}" for i, z in enumerate(zeros)],
        "  );",
        "",
        "  constant C_DEFAULT_SOBEL_CONFIG : t_sobel_config := (",
        *[
            f"    {d}{',' if i < len(defaults) - 1 else ''}"
            for i, d in enumerate(defaults)
        ],
        "  );",
        f"end package {pkg_name};",
        "",
    ]
    _write_if_changed(path, "\n".join(lines))


def write_regs_vhdl(path, pkg_name="sobel_regs_pkg"):
    """
    Dump offsets + field positions + version into VHDL pkg
    """
    rm = RegMap()
    lines = [
        "-- Generated from scripts/model/gen_pkgs.py (RegMap). Do not edit.",
        "library ieee;",
        "use ieee.std_logic_1164.all;",
        "",
        f"package {pkg_name} is",
        f"  constant C_VER_NO_VALUE : "
        f'std_logic_vector(31 downto 0) := x"{rm.VER_NO_VALUE:08X}";',
    ]
    for f in fields(rm):
        lines.append(
            f"  constant C_REG_{f.name} : "
            f'std_logic_vector(31 downto 0) := x"{getattr(rm, f.name).offset:08X}";'
        )
    lines.append("")
    for name, v in rm.consts():
        lines.append(f"  constant C_{name} : natural := {v};")
    lines += [f"end package {pkg_name};", ""]
    _write_if_changed(path, "\n".join(lines))


if __name__ == "__main__":
    # Dump the register map and config record as VHDL packages
    write_regs_vhdl(PKG_DIR / "sobel_regs_pkg.vhd")
    write_config_vhdl(PKG_DIR / "sobel_config_pkg.vhd")
