#!/usr/bin/env python3

# ============================================================
from pathlib import Path
from shutil import rmtree
from vunit import VUnit, VUnitCLI
from vunit.vivado import *
import random

# Seed RNG for reproducibility
random.seed(42)

import sys

# sys.path.append("../")
# sys.path.append(
#     str(
#         (
#             Path(__file__).parent
#             / ".."
#             / ".."
#             / ".."
#             / ".."
#             / ".."
#             / ".."
#             / "src"
#             / "python"
#         ).resolve()
#     )
# )

# Imports
sys.path.insert(0, str((Path(__file__).parent / ".." / "..").resolve()))
from scripts.model.gen_pkgs import PKG_DIR, write_config_vhdl, write_regs_vhdl
from scripts.synth_and_test.sobel_checker import (
    kernel_checker,
    core_checker,
    FRAMES,
    FRAMES_960,
    FRAMES_LENA,
    FRAMES_TOP,
)


# ============================================================
# Helper functions
def encode(config: dict) -> str:
    return ", ".join(["%s:%s" % (key, str(config[key])) for key in config])


# ============================================================
# Setup
cli = VUnitCLI(description="VUnit project with Vivado Synthesis support")
cli.parser.add_argument(
    "--synth",
    type=str,
    default=None,
    help="Run Vivado synthesis on the specified entity",
)
cli.parser.add_argument(
    "--batch",
    action="store_true",
    default=False,
    help="Run in batch mode",
)
args = cli.parse_args()

VU = VUnit.from_args(args=args, compile_builtins=False)
VU.add_vhdl_builtins()

# Enable location preprocessing. Exclude all but check_false to cut bloat
VU.enable_location_preprocessing(
    exclude_subprograms=[
        "debug",
        "info",
        "check",
        "check_failed",
        "check_true",
        "check_implication",
        "check_stable",
        "check_equal",
        "check_not_unknown",
        "check_zero_one_hot",
        "check_one_hot",
        "check_next",
        "check_sequence",
        "check_relation",
    ]
)
VU.enable_check_preprocessing()

# ============================================================
# Directories

# Source directory
src_dir = (Path(__file__).parent / ".." / "src").resolve()

# Testbench directory
tb_dir = (Path(__file__).parent).resolve()

# Waveform .do directory
wave_dir = (Path(__file__).parent / "wave").resolve()

# ============================================================
# Generate VHDL pkgs from Python model before sources added
PKG_DIR.mkdir(parents=True, exist_ok=True)
write_regs_vhdl(PKG_DIR / "sobel_regs_pkg.vhd")
write_config_vhdl(PKG_DIR / "sobel_config_pkg.vhd")

lib = VU.add_library("lib")

# ============================================================
# Add sources
for src_file in src_dir.rglob("*.vhd"):
    # Vivado block design rejects a VHDL-2008 top
    std = "93" if src_file.stem == "sobel_top" else None
    lib.add_source_files(src_file, vhdl_standard=std)

# ============================================================
# Add testbenches
for tb_file in tb_dir.rglob("tb_*"):
    if tb_file.parent.name == "xsim-tests":
        # Vivado XSIM files
        continue
    if tb_file.is_relative_to(tb_dir / "vunit_out"):
        # Skip vunit_out dir
        continue
    if tb_file.is_relative_to(tb_dir / "wave"):
        # Skip .do dir
        continue
    lib.add_source_files(tb_file)

# ============================================================
# Add waves
for tb in lib.get_test_benches():
    wave_do = wave_dir / f"{tb.name}.do"
    if wave_do.is_file():
        print(f"- Found existing .do file at: {wave_do}\r")
        tb.set_sim_option("modelsim.init_file.gui", "launch.tcl")
        tb.set_sim_option(
            "modelsim.vsim_flags.gui",
            [
                "-t 1ps",
                "-fsmdebug",
                '-voptargs="+acc"',
                "-coverage",
                "-debugDB",
                "-do",
                f"{{{wave_do.as_posix()}}}",
            ],
        )
    else:
        print(f"- No existing .do file for {tb.name}. Running add_waveforms.tcl\r")
        tb.set_sim_option("modelsim.init_file.gui", "add_waveforms.tcl")
        tb.set_sim_option(
            "modelsim.vsim_flags.gui",
            ["-t 1ps", "-fsmdebug", '-voptargs="+acc"', "-coverage", "-debugDB"],
        )
# ============================================================
# Add test configs

# -----------------
# Line Buffer
# -----------------
for _depth in (2, 4):
    lib.test_bench("line_buffer_tb").add_config(
        name=f"depth{_depth}", generics=dict(G_BUFFER_DEPTH=_depth)
    )

# -----------------
# Kernel
# -----------------
for _kernel, _name in enumerate(("sobel_2d", "sobel_8d")):
    _checker = kernel_checker(_kernel)
    lib.test_bench("kernel_tb").add_config(
        name=_name,
        generics=dict(G_KERNEL=_kernel),
        pre_config=_checker.pre_config,
        post_check=_checker.post_check,
    )

# -----------------
# Core
# -----------------
for _name, _frames in (("frames", FRAMES), ("960x540", FRAMES_960)):
    _core = core_checker(_frames)
    lib.test_bench("sobel_core_tb").test("auto").add_config(
        name=_name, pre_config=_core.pre_config, post_check=_core.post_check
    )
_core = core_checker(FRAMES_LENA)
lib.test_bench("sobel_core_tb").test("image").add_config(
    name="lena", pre_config=_core.pre_config, post_check=_core.post_check
)

# -----------------
# Top
# -----------------
_top = core_checker(FRAMES_TOP)
lib.test_bench("sobel_top_tb").add_config(
    name="axi", pre_config=_top.pre_config, post_check=_top.post_check
)

# ============================================================
VU.add_compile_option("modelsim.vcom_flags", ["+acc=npr", '+cover="sbcef'])
# ============================================================

# Synthesize or simulate
if args.synth:
    print(f"--- Starting Vivado Synthesis for entity: {args.synth} ---")
    root = Path(__file__).parent.resolve()
    project_name = "vivado"
    if (root / project_name).exists():
        rmtree(root / project_name)
    tcl_script = (
        Path(__file__).parent / ".." / ".." / "scripts" / "tcl" / "generate_project.tcl"
    )
    try:
        run_vivado(
            tcl_file_name=str(tcl_script),
            tcl_args=[root, project_name, args.synth, src_dir, not (args.batch)],
            vivado_path=None,  # Uses default 'vivado' command
        )
        print("--- Synthesis Complete! ---")
    except Exception as e:
        print(f"Synthesis failed: {e}")
        sys.exit(1)
else:
    VU.main()
