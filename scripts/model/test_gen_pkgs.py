"""
Committed VHDL pkgs match what gen_pkgs generates from the Python source
"""

import pytest
from scripts.model import gen_pkgs

# =============================================================================
PKGS = [
    pytest.param(gen_pkgs.write_config_vhdl, "sobel_config_pkg.vhd", id="config"),
    pytest.param(gen_pkgs.write_regs_vhdl, "sobel_regs_pkg.vhd", id="regs"),
]


# =============================================================================
@pytest.mark.parametrize("writer, filename", PKGS)
def test_pkg_up_to_date(writer, filename, tmp_path):
    """
    Committed pkg equals freshly generated pkg, whitespace ignored (formatter allowed)
    """
    out = tmp_path / filename
    writer(out)
    committed = (gen_pkgs.PKG_DIR / filename).read_text()
    assert gen_pkgs.norm_ws(out.read_text()) == gen_pkgs.norm_ws(
        committed
    ), f"{filename} stale, run: python -m scripts.model.gen_pkgs"
