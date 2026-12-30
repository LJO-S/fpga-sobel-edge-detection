# Live Sobel Demo: Implementation Roadmap

> **For the builder (you):** learning roadmap not code transcript. Each task lists files, interfaces
> neighbouring tasks rely on, tests (name + assertion), proving command, reading, pitfalls.
> You write code. Ask Claude to explain/review/debug any step. Steps use checkboxes (`- [ ]`).

**Goal:** PySide6 app streams screen regions or images as gray frames over UDP to Zybo Z7-10 running
PetaLinux. Board pushes each frame through AXI DMA ↔ AXI-Stream Sobel core in PL and
streams back direction-colored edges for live side-by-side view.

**Architecture:** First bit-exact Python model. Reference for VHDL testbenches, GUI offline backend
and on-hardware verify mode. PS runs userspace C server (sockets, UIO, u-dma-buf) that DMAs whole
frames through single-clock PL pipeline.

**Tech stack:** VHDL + VUnit + Questa, Vivado/Vitis/PetaLinux 2023.2, C (PetaLinux SDK toolchain),
Python 3.10 in `.venv`, numpy, PySide6 (+ pyqtgraph, matplotlib from your `pypkgs.txt`), mss, Pillow, opencv-python-headless (tests only), pytest, iperf3.

**Spec:** `.claude/design.md`

## Global Constraints

- Board XC7Z010-1CLG400 (Zybo Z7-10); board files in `../vivado-boards/new/board_files/zybo-z7-10`.
- Vivado / Vitis / PetaLinux **2023.2**.
- VHDL naming `i_/o_/w_/r_/s_/C_/G_`; AXI-Stream `_tdata/_tvalid/_tready/_tlast`.
- AXI-Stream: 8-bit tdata, 1 pixel/clock, `tlast` = end of frame.
- PL: one clock domain from FCLK_CLK0. 150 MHz not reachable from PS PLLs (Vivado silently gives 142.857).
  **125 MHz decided** (IO/8 exact). Synthesize at 8.000 ns.
- Frame sizes: target 960×540@30 widths ≤ 1280 `G_MAX_WIDTH` = 2048. **Supported minimum 8×8.**
  Smaller frames must not hang. Pixel values unspecified.
- rgb2gray on the PC: 0.299R + 0.587G + 0.114B.
- Output byte: `out_fmt=0` → `[7:3]` strength (5 bit), `[2:0]` direction; `out_fmt=1` → 8-bit strength.
- Config path: AXI writes → staging → (write 1 to self-clearing COMMIT) → pending → core latches → active on first input beat of every frame (always, regardless of valid; valid only drives STATUS.cfg_pending). All config incl. WIDTH/HEIGHT. Commit same cycle as frame start → applies from next frame. Last commit wins. Reads return staging.
- DMA error recovery: PS resets DMA and core (`i_reset`). No abort port.
- Network: PC USB-Ethernet dongle 10.10.0.1/24 (no default route), board 10.10.0.10, UDP, 1440 pixels per packet. See packet budget in Task 8.

### Pinned algorithm values (model, RTL and GUI must agree)

| Item | Value |
|---|---|
| Standard kernels (correlation, no flip; p_rc = row r, col c) | Gx = (p02+2p12+p22) − (p00+2p10+p20); Gy = (p20+2p21+p22) − (p00+2p01+p02) |
| Standard strength | \|Gx\| + \|Gy\| (≤ 2040) |
| 8-dir kernels | Paper's 5×5 G0/G45/G90/G135 as printed (p. 6–7), correlated, no flip (all four antisymmetric under 180° rotation: a flip negates every Gd and shifts sectors by 4). Paper's printed 3×3 kernels are convolution form and Kernel1 has a bottom-row typo; use formula above. |
| 8-dir strength | max \|Gd\| (≤ 3060). Decided 2026-12-17; paper uses max |
| Blur | [1 2 1; 2 4 2; 1 2 1] >> 4 (truncate) |
| Output border (zeroed) | width = r + (1 if blur): std 1 / std+blur 2 / 8dir 2 / 8dir+blur 3 |
| Direction sectors (x right, y down) | 0:+x 1:+x+y 2:+y 3:−x+y 4:−x 5:−x−y 6:−y 7:+x−y |
| Standard → sector | ax=\|Gx\|, ay=\|Gy\|. both 0 → 0; `128·ay < 53·ax` → horizontal (0 or 4 by sign Gx); `128·ax < 53·ay` → vertical (2 or 6 by sign Gy); else diagonal (1/3/5/7 by signs) |
| 8-dir → sector | argmax \|Gd\| in the order G90, G45, G0, G135 (first max wins). G90: +→0, −→4; G45: +→1, −→5; G0: +→2, −→6; G135: +→7, −→3. All Gd = 0 → 0 |
| Post-processing | s = 0 if strength < THRESHOLD; v = s >> GAIN_SHIFT. `out_fmt=0`: byte = 0 if v = 0, else min(v,31)<<3 \| dir. `out_fmt=1`: min(v,255) |
| Register widths | THRESHOLD 16 bit, GAIN_SHIFT 4 bit, WIDTH/HEIGHT 12 bit |
| Preview defaults | THRESHOLD 64, GAIN_SHIFT 4 (8-dir ~2.5× brighter than std at same shift) |

## Review Focus

Failure modes outside happy path that bite in live demo. Each has test in owning task:

1. **Lost, reordered or late packets** (UDP): frame still comes out. Lost packets counted. Nothing stalls → Task 8.
2. **Stale data from caches**: two different images back to back. Second result must match model not first → Task 6.
3. **Odd frame sizes and length mismatch**: 8×8, width change between frames, `tlast` early or late vs WIDTH×HEIGHT → no hang. Output count = input count. Sticky `ERR_LEN` → Tasks 2, 4.
4. **Board absent or unplugged**: GUI stays responsive and shows "no board". Recovers on reconnect → Task 8.
5. **Extreme content**: flat image gives all zeros. Hard step with GAIN_SHIFT=0 saturates (255 not 252) → Task 1 reused in Task 3.

---

## Milestone 1: Bit-exact model

### Task 1: Python model of the whole PL pipeline

**Status 2026-12-17:** done: model, 16 tests, preview; max chosen. Commit pending.

**Files:**
- Modify: `pypkgs.txt` (already has numpy, matplotlib, PySide6, pyqtgraph, vunit_hdl; add pytest, mss, Pillow, opencv-python-headless)
- Create: `scripts/__init__.py`, `scripts/model/__init__.py`, `scripts/model/sobel.py`, `scripts/model/config.py`
- Create: `scripts/model/preview.py` (writes comparison PNGs)
- Test: `scripts/model/test_sobel.py`

**Interfaces (as built):**
- Produces: `Config` frozen dataclass in `scripts/model/config.py`: `BLUR, KERNEL (0 = std, 1 = 8dir), THRESHOLD, GAIN_SHIFT, OUT_FMT`; `__post_init__` rejects values outside register ranges.
- Produces: `process(a_image: np.ndarray[uint8, H×W], a_config: Config) -> np.ndarray[uint8, H×W]` (single function every later task compares against). Import: `from scripts.model.sobel import process`.
- Produces (internals): `blur3x3`, `sobel_2d -> (gx, gy)`, `sobel_8d -> (g0, g45, g90, g135)`, `sobel_2d_magnitude`, `sobel_8d_magnitude`, `sobel_2d_dir`, `sobel_8d_dir`, `postprocess(strength, dir, threshold, gain_shift, out_fmt)`, `border_width(cfg)`, `zero_border(img, w)`.

- [x] **Step 1: Environment.** Add four packages to `pypkgs.txt` then run `python3 -m venv .venv && . .venv/bin/activate && pip install -r pypkgs.txt`. Expected: `python -c "import PySide6, mss, cv2, pytest"` succeeds.
- [x] **Step 2: Implement `scripts/model/sobel.py`** with numpy slicing (no per-pixel Python loops. Task 7 runs this live at 960×540). Use int32 intermediates.
- [x] **Step 3: Write the failing tests** in `test_sobel.py`:
  - `test_flat_image_all_zero`: 32×32 of 128 → `process` output is all 0, for all 8 combinations of kernel × blur × out_fmt.
  - `test_vertical_step_std`: 64×64, left half 0, right half 255, std, no blur, threshold 0. Interior edge pixels: Gx = 1020, Gy = 0, sector 0; with gain_shift 5, out_fmt 0 → byte 248.
  - `test_saturates_not_wraps`: the same image, gain_shift 0, out_fmt 1 → edge pixels == 255.
  - `test_sector_boundary`: `dir_std(128, 53)` == 1 (diagonal, equality is not "less than"); `dir_std(128, 52)` == 0.
  - `test_eight_sectors_std` and `test_eight_sectors_8dir`: synthetic step edges in the 8 directions (build from integer vectors (dx, dy) ∈ {−1,0,1}², bright where dx(x−c)+dy(y−c) > 0; cos/sin splits fail at 90/180/270°) → the center pixel gives sector k under both kernels. Pins sector convention only: near sector boundaries kernels still disagree (10–17 % of edge pixels on lena change color when switching).
  - `test_border_zero_width`: random 40×30 image, threshold 0, gain 0 → the border bands of width 1/2/2/3 are 0 and the interior is not all 0.
  - `test_gx_gy_match_opencv`: on a real image, interior Gx and Gy equal `cv2.Sobel(img, cv2.CV_16S, 1, 0, ksize=3)` and `(…, 0, 1, …)` exactly.
  - `test_blur_close_to_opencv`: interior of `blur3` is within ±1 of `cv2.GaussianBlur(img, (3,3), 0)` (OpenCV rounds, you truncate).
- [x] **Step 4:** Run: `python -m pytest scripts/model -v` (from repo root).

- [x] **Step 5: Decide 8-dir max vs sum.** `preview.py <image>` writes grid: std/8dir × blur colored by direction. Use YouTube still too. Record choice (and default threshold/gain) in spec (done: max, threshold 64, gain 4). `test_8dir_strength_rule` skipped bc `test_magnitudes` + explicit `"max"` in `process` cover it.
- [ ] **Step 6: Commit.**

**Read:** paper §2.1–2.2 (pp. 4–7). OpenCV `Sobel` docs (border types. You only compare interior).
**Pitfalls:** uint8 overflow in sums (cast first). `abs` of signed numpy ints. Transposed row/column indices (p_rc = row r, column c). Paper's "G0" detects *horizontal* edges so gradient points along y (sector 2/6).
**Done when:** all tests pass and preview grid looks right on real frame.

---

## Milestone 2: Sobel core in VHDL (simulation only)

### Task 2: Line buffers, window, standard Sobel core with flush and backpressure

**Files:**
- Create: `hdl/src/sobel_pkg.vhd` (types, widths, constants from the pinned table), `hdl/src/line_buffer.vhd` (inferred simple dual-port BRAM, depth `G_MAX_WIDTH`), `hdl/src/window_5x5.vhd`, `hdl/src/sobel_std.vhd` (Gx, Gy, strength, sector), `hdl/src/sobel_core.vhd` (AXI-Stream in/out, x/y counters, border zeroing, end-of-frame flush, output FIFO)
- Create: `hdl/test/run.py` (copy the pattern, including `--synth`, from `../fpga-filters/test/run.py`), `scripts/synth_and_test/__init__.py`, `scripts/synth_and_test/sobel_checker.py` (pre_config writes image + config, post_check compares with `process`)
- Create: `scripts/tcl/generate_project.tcl` (from fpga-filters). From `hdl/test/` fpga-filters' `sys.path.append("../")` and `../scripts/tcl/...` become `../../`. Its `create_clock -period 4.000` on port `clk` (250 MHz) must change to your PL clock period and clock port name.
- Test: `hdl/test/tb_line_buffer.vhd`, `hdl/test/tb_sobel_core.vhd`

**Interfaces:**
- Consumes: `process`, `Config` (Task 1).
- Produces: `sobel_core` ports: clock/reset, AXI-Stream slave `s_axis_*` and master `m_axis_*` (8-bit), config inputs (blur, kernel, threshold, gain_shift, out_fmt, width, height) = *pending* values latched by core on first input beat of each frame. Outputs `o_frame_done`, `o_busy`, `o_cycles`, `o_err_len`. `i_reset` clears all state (DMA-error recovery). This task honours only `kernel=0`, `blur=0`, `out_fmt=1`, threshold 0 and gain 0 so byte = min(|Gx|+|Gy|, 255). Saturation needed already here.

- [ ] **Step 1: Write the failing testbench cases** (VUnit, checker vs model):
  - `tb_line_buffer.write_read_wrap`: write W bytes, read back with the expected 1-cycle latency, W in {8, 960, 2048}.
  - `tb_sobel_core.std_64x48_no_stalls`: random image, bit-exact vs `process`.
  - `tb_sobel_core.std_random_handshake`: the same image with tvalid gaps and tready low on ~30 % of cycles (seeded) → bit-exact, and output count == input count.
  - `tb_sobel_core.std_long_stall_in_flush`: tready low 500 cycles during flush → bit-exact.
  - `tb_sobel_core.std_960x540`: one full-size frame → bit-exact.
  - `tb_sobel_core.back_to_back_size_change`: 64×48 then 40×30 with no idle gap → both bit-exact.
  - `tb_sobel_core.tiny_frames_no_hang`: 2×2, then 8×8, then 64×48 → every frame gets `tlast` with the same count as its input; 8×8 and 64×48 are bit-exact.
  - `tb_sobel_core.tlast_mismatch_recovers`: a frame whose input `tlast` comes one row early, then a normal frame → `o_err_len` = 1 for the first, the second is bit-exact.
  - `tb_sobel_core.tlast_late_recovers`: input `tlast` one row late → `o_err_len` = 1, output count == input count, next frame bit-exact.
  - `tb_sobel_core.config_change_mid_frame_ignored`: change `width`/`height` inputs halfway through a frame → that frame still bit-exact with the old size, the next uses the new.
  - `tb_sobel_core.reset_mid_frame_recovers`: pulse `i_reset` halfway through a frame, then send a normal frame → bit-exact, no hang.
- [ ] **Step 2: Run them:** `cd hdl/test && python run.py`. Expected: FAIL (entities missing).
- [ ] **Step 3: Implement** in order line buffer → window → sobel_std → core. Frame end = input `tlast`. After it core holds `s_axis_tready` low and feeds internal padding until all outputs out.
- [ ] **Step 4: Run them again:** `python run.py`. Expected: all pass.
- [ ] **Step 5: Synthesis sanity:** `python run.py --synth sobel_core --batch` → WNS ≥ 0 at your PL clock and no unexpected DSP or latch inference.
- [ ] **Step 6: Commit.**

**Read:** AMBA AXI4-Stream spec (ARM IHI0051) handshake rules. UG901 RAM-inference templates. Classic "line buffer + shift-register window" pattern.
**Pitfalls:** `tvalid` depending on `tready` (forbidden). Pipeline dropping data when `tready` falls (output FIFO must also gate flush beats). BRAM read latency misaligning window. Most-negative value in `abs`. Borders computed from *latched* width and height. WIDTH is 12 bit (≤ 4095) but `G_MAX_WIDTH` = 2048 -> above that garbage pixels no hang.
**Done when:** every case passes including random handshakes.

### Task 3: Post-processing, blur, 8-direction path

**Files:**
- Create: `hdl/src/post_proc.vhd` (threshold, shift, saturate, pack), `hdl/src/gauss3.vhd`, `hdl/src/sobel_8dir.vhd`
- Modify: `hdl/src/sobel_core.vhd` (blur stage with its own two line buffers, kernel mux, now all config inputs honoured)
- Test: extend `hdl/test/tb_sobel_core.vhd`

**Interfaces:**
- Consumes: the `sobel_core` ports from Task 2 (unchanged).
- Produces: a core that honours the whole `Config`.

- [ ] **Step 1: Write the failing cases:**
  - `all_configs_64x48`: loop over kernel × blur × out_fmt (8 combinations) with threshold 100 and gain_shift 3, under random handshakes → bit-exact.
  - `flat_image_zero` and `step_saturates`: the Task 1 images through the RTL → all 0, and 255 (not 252) at gain 0 with out_fmt 1 (out_fmt 0 gives 248).
  - `eight_sectors_both_kernels`: the Task 1 direction images → same sectors as the model.
- [ ] **Step 2: Run:** `python run.py`. Expected: the new cases FAIL.
- [ ] **Step 3: Implement** post_proc gauss3 and sobel_8dir and wire in. Blur stage always runs. Bypass = mux center pixel (constant latency flush 3W+3).
- [ ] **Step 4: Run again:** `python run.py`. Expected: all pass (Task 2 cases too).
- [ ] **Step 5: Synthesis:** `python run.py --synth sobel_core --batch` → WNS ≥ 0 at your PL clock; note LUT/FF/BRAM in the commit message.
- [ ] **Step 6: Commit.**

**Pitfalls:** 8-dir intermediates need 13 bits signed (G45/G135 reach ±3060). Argmax tie order must match model. Threshold compared *before* shift.
**Done when:** all 8 configurations bit-exact under random handshakes.

### Task 4: AXI-Lite register file and IP top

**Files:**
- Create: `hdl/src/sobel_regs.vhd` (AXI4-Lite slave: CTRL (incl. soft_reset → core `i_reset`; keeps config), COMMIT (self-clearing), WIDTH, HEIGHT, THRESHOLD, GAIN_SHIFT, STATUS, CYCLES, FRAME_COUNT, VERSION; your offsets, documented in `docs/registers.md`), `hdl/src/sobel_ip_top.vhd` (regs + core; AXI-Lite slave, two AXI-Stream ports)
- Test: `hdl/test/tb_sobel_ip_top.vhd` (VUnit AXI-Lite master + AXI-Stream VCs)

**Interfaces:**
- Consumes: `sobel_core` (Tasks 2–3).
- Produces: `sobel_ip_top` with `s_axi_*` (32-bit AXI-Lite), `s_axis_*`, `m_axis_*`, `aclk`, `aresetn`, used as a module reference in Task 9 (keep its entity VHDL-93-clean or add a thin VHDL-93 wrapper: module reference with a VHDL-2008 top was historically unsupported; check UG994 for 2023.2). STATUS bits: `busy`, `err_len` (sticky, write-1-to-clear), `cfg_pending` (set on COMMIT, cleared when core latches).

- [ ] **Step 1: Write the failing cases:**
  - `regs_readback`: write/read every RW register (reads return staging); COMMIT reads 0; VERSION reads its constant.
  - `no_commit_no_effect`: write fields, no COMMIT → next frame uses old config.
  - `commit_mid_frame`: write fields + COMMIT halfway through frame N → N old config, N+1 new; `cfg_pending` = 1 until N+1 starts.
  - `commit_at_frame_start`: COMMIT in the same cycle as the first input beat → that frame old, next new.
  - `two_commits_last_wins`: two commits with different values before a frame start → second applies.
  - `cycles_and_count`: after 3 frames, FRAME_COUNT = 3 and CYCLES == the exact formula you derive (W×H + flush latency, per config) with no backpressure.
  - `err_len_sticky_w1c`: a mismatched frame sets `err_len`; it survives a good frame; writing 1 clears it.
  - `soft_reset_mid_frame`: CTRL.soft_reset halfway through a frame, then a normal frame → bit-exact with the config committed before the reset.
- [ ] **Step 2: Run:** `python run.py`. Expected: FAIL.
- [ ] **Step 3: Implement.** Register file: staging + pending + COMMIT; the core (Task 2) latches pending on the first input beat.
- [ ] **Step 4: Run again:** `python run.py`. Expected: all pass.
- [ ] **Step 5: Commit.**

**Read:** AMBA AXI4-Lite (independent AW/W channels BRESP/RRESP).
**Pitfalls:** assuming AW and W arrive same cycle. Not holding RVALID until RREADY. Commit vs frame start in same cycle (pinned: next frame).
**Done when:** register tests pass and mid-frame change never tears frame.

---

## Milestone 3: Platform: PetaLinux and a DMA loopback

### Task 5: PS-only hardware, PetaLinux on SD, measured throughput

**Do right after Task 2.**

**Files:**
- Create: `scripts/tcl/create_project.tcl` (Zybo Z7-10 board preset, PS7 only: ENET0 + MDIO, UART1, SD0; FCLK0 at your PL clock. The preset enables M_AXI_GP0: disable it or connect FCLK_CLK0 to M_AXI_GP0_ACLK, else validation fails), `scripts/tcl/build.tcl` (synth/impl/bitstream, `write_hw_platform -include_bit`)
- Create: `linux/` (version `project-spec/`, `.petalinux/metadata` and generated `.gitignore` + `.Xil/`, `*.log.old`. 2023.2 has no `config.project`)
- Create: `docs/network.md` (PC setup + measured numbers)

- [ ] **Step 1: Vivado.** Point `board.repoPaths` at `../vivado-boards/new/board_files` (see `../vivado-boards/utility/Vivado_init.tcl`), write `create_project.tcl` and `build.tcl`, then produce the XSA. Done when `vivado -mode batch -source scripts/tcl/build.tcl` exits 0 and writes `*.xsa`.
- [ ] **Step 2: Install PetaLinux 2023.2** (not root. local disk). Check host requirements in UG1144 first. Installer lists missing packages.
- [ ] **Step 3: Create and configure the project:** `petalinux-create -t project --template zynq -n linux`, `petalinux-config --get-hw-description=<xsa dir>`. In the menu: static IP 10.10.0.10/24, root filesystem on SD ext4 (so files you `scp` survive reboots). Add `iperf3` via `project-spec/meta-user/conf/user-rootfsconfig` + `petalinux-config -c rootfs`.
- [ ] **Step 4: Build and boot:** run `petalinux-build`, then `petalinux-package --boot --fsbl --fpga --u-boot`. Partition the SD card (FAT32 boot + ext4 root), copy the files over, and watch the UART console (115200 8N1). Expected: a login prompt and an `eth0` link up. Also run `petalinux-build --sdk` and install `sdk.sh`: Task 6 needs the cross gcc.
- [ ] **Step 5: PC side:** `nmcli con add type ethernet ifname <dongle> con-name zybo ipv4.method manual ipv4.addresses 10.10.0.1/24 ipv4.never-default yes`. Cable from USB-Ethernet dongle to Zybo; `enp9s0` stays on router. Expected: `ping 10.10.0.10` and `ssh` work. PetaLinux ≥ 2022.1 default login is user `petalinux` with a forced password change; root needs debug-tweaks / ADD_EXTRA_USERS (verify for 2023.2). UIO and udmabuf need root.
- [ ] **Step 6: Measure.** Board: `iperf3 -s`. PC: `iperf3 -c 10.10.0.10 -u -b 150M -l 1000`, then the same with `-R`, then with `--bidir`. Record throughput and loss in `docs/network.md`. **Pass:** ≥ 125 Mbit/s each way at the same time with < 0.5 % loss at 1000-byte datagrams. `-b` paces packets, so this doesn't show burst loss (see Task 8).
  - **Result (2026-12-29): just missed.** 110 Mbit/s each way at 0 % loss, 117 at 6 %. One direction alone: 150 at 0 %. Board CPU is limit: ~14k packets/s each way whatever the size. Larger socket buffers don't help here (steady overload), but bursts in Task 8 need them. 640×480 barely helps with one row per packet (14.4k packets/s). Fix = fewer packets → Task 8. 1472 B packets at 30 fps rate: 0 loss both ways.
- [ ] **Step 7: Commit** the TCL, `linux/project-spec`, and `docs/network.md`.

**Read:** UG1144 (PetaLinux) chapters on project creation, configuration, packaging and SD boot; UG585 ch. 16 (GEM) for background; Zybo Z7 reference manual (Ethernet, boot mode jumper JP5).
**Pitfalls:** boot-mode jumper still on JTAG. No `eth0` link usually means device tree needs explicit `ethernet-phy` node under `&gem0` with PHY's MDIO address (see Zybo Z7 reference manual or Digilent's PetaLinux BSP `system-user.dtsi`). PetaLinux build on NFS or too little disk. PC grabbing DHCP address on dongle instead of static one. Entering `linux/` through `/mnt/tools/...` when it was built through `~/work/...` (Yocto: "TMPDIR has changed location").
**Done when:** `docs/network.md` has real numbers and ssh works.

### Task 6: Block design with DMA loopback, driven from Linux

**Files:**
- Modify: `scripts/tcl/create_project.tcl`. Block design: PS7 (HP0, GP0, IRQ_F2P, FCLK0 at your PL clock); AXI DMA (no scatter-gather, MM2S + S2MM, stream width 8, **buffer length register width 23**); SmartConnect to HP0; AXI-Lite to the DMA. **An AXI4-Stream Data FIFO sits where the core will go**; Task 9 swaps in `sobel_ip_top`.
- Modify: `linux/project-spec/meta-user/recipes-bsp/device-tree/files/system-user.dtsi`: the DMA node as `generic-uio`; a `u-dma-buf` node of 16 MiB; bootargs: a custom string replaces the generated one, so keep `console=ttyPS0,115200 earlycon root=/dev/mmcblk0p2 rw rootwait` and append `uio_pdrv_genirq.of_id=generic-uio cma=64M`
- Create: `linux/project-spec/meta-user/recipes-modules/u-dma-buf/` (an out-of-tree module from ikwzm/udmabuf; add `KERNEL_MODULE_AUTOLOAD` or `/dev/udmabuf0` won't exist)
- Create: `sw/sobel_server/dma.c/.h` (UIO mmap, simple-mode MM2S/S2MM, UIO interrupt). Find UIO devices by `/sys/class/uio/uioN/name`, not a fixed `uio0` (numbering shifts when Task 9 adds a node). Cross-compile with the SDK from Task 5.

**Interfaces:**
- Consumes: the TCL scripts and PetaLinux project from Task 5.
- Produces: `dma_start(const uint8_t *in, uint8_t *out, int w, int h)` in `dma.c`: sync_for_device (in: TO_DEVICE, out: FROM_DEVICE) → arm S2MM → start MM2S → return. `dma_done()` when UIO fd is readable: check DMASR → sync_for_cpu → re-arm IRQ. Config and cycles arrive in Task 9 (no register file yet). `in`/`out` must point into the u-dma-buf mapping. The network server (Task 8) calls both.

- [ ] **Step 1: Build** the loopback bitstream + XSA, then rebuild PetaLinux. Expected on the board: `/dev/uio0` (the DMA) and `/dev/udmabuf0` exist, and `/sys/class/u-dma-buf/udmabuf0/phys_addr` is readable.
- [ ] **Step 2: Write the failing on-board test** `sw/sobel_server/test_dma_loopback.c`: DMA a 960×540 random frame → output == input; then **two different frames back to back** → the second output == the second input (the stale-cache check); repeat 1000×, no timeouts. L2 is 512 KB ≈ one 960×540 frame, so also run a 64×64 case where the CPU reads the out buffer between DMAs, and prefill the out buffer from the CPU before each DMA (catches missing syncs).
- [ ] **Step 3: Implement** `dma.c` against PG021's direct register mode. Arm S2MM before MM2S; check `DMASR` error bits; on error reset the DMA (DMACR.Reset), and from Task 9 the core too.
- [ ] **Step 4: Run the test** (scp it and run it on the board). Expected: PASS.
- [ ] **Step 5: Commit.**

**Read:** PG021 (AXI DMA): direct register mode, register map, error bits; the u-dma-buf README (sync_for_cpu/sync_for_device, phys_addr); Linux UIO HOWTO; UG1144 device-tree customization.
**Pitfalls:** default 14-bit length register (16 KB max) truncates frames silently; PetaLinux auto-binds DMA to `xilinx_dma` so `system-user.dtsi` must override `compatible`; too little CMA for 16 MiB buffer; forgetting sync calls; opening udmabuf with O_SYNC (uncached: syncs moot, CPU slow); buffers not aligned to a 32 B cache line (use page alignment); wrong register order: PG021 direct mode = DMACR.RS = 1, then SA/DA, then LENGTH last (the LENGTH write starts the transfer); UIO takes IRQ index 0 only: wire only `s2mm_introut` or override `interrupts`, re-arm by clearing DMASR.IOC_Irq (W1C) then writing 1 to `/dev/uioN`.
**Done when:** 1000 back-to-back frames loop through the PL with no mismatch.

---

## Milestone 4: Network and GUI

### Task 7: PySide6 side-by-side app running on the model

**Files:**
- Create: `host/__init__.py`, `host/app.py` (main window), `host/capture.py` (screen/image source, letterbox, rgb2gray), `host/render.py` (byte→RGB LUTs), `host/backend.py` (backend interface + `SoftwareBackend`)
- Test: `host/test_render.py`, `host/test_capture.py`, `host/test_backend.py`

**Interfaces:**
- Consumes: `process`, `Config` (Task 1).
- Produces: `Backend` interface used by Task 8: `submit(frame_id: int, gray: np.ndarray, cfg: Config) -> None` (never blocks), and Qt signals `result(frame_id: int, out: np.ndarray, stats: dict)` and `link(state: str)` ("ok" / "no board"). `stats` keys: `fps`, `latency_ms`, `lost_packets`, `lost_frames`, `mbps`, `cycles` (None in software), `err_flags`, `config` (active).
- Produces: `render.lut(mode: str, out_fmt: int) -> np.ndarray[256, 3] uint8`, modes `"color" | "gray" | "binary"`; color = HSV(hue = dir·45°, sat = 1, value = s/31) (same idea as `colorize` in `scripts/model/preview.py`).
- Produces: `capture.to_working(rgb: np.ndarray, size: tuple[int, int]) -> (rgb_scaled, gray)` (letterbox, black bars). `size` is (w, h), unlike numpy's (h, w).

- [ ] **Step 1: Write the failing tests:**
  - `test_lut_color`: `lut("color", 0)[(31<<3)|2]` == pure hue 90° at full value (0.5·255 = 127.5: pick rounding, pin the exact uint8 tuple); `lut(..)[0]` == black; every byte with strength 0 is black.
  - `test_lut_gray_binary`: `out_fmt=1` gray is the identity; binary is 255 for byte > 0.
  - `test_letterbox`: a 1920×1080 input → exactly 960×540, no bars; a 1000×1000 input → 960×540 output with a 540×540 image centered and black columns.
  - `test_software_backend_nonblocking`: `submit` returns in < 5 ms and a `result` with the right shape arrives (use `QSignalSpy` or a short event-loop wait).
- [ ] **Step 2: Run them:** `python -m pytest host -v`. Expected: FAIL.
- [ ] **Step 3: Implement** capture (`mss` region + Pillow file loading), render, `SoftwareBackend` (model in a worker `QThread`), and the window: left/right panels, a drag-to-select region overlay, controls for every `Config` field + resolution + display mode, a stats line, and a timer at the target fps.
- [ ] **Step 4: Run the tests again** with `python -m pytest host -v`. Expected: PASS.
- [ ] **Step 5: Manual check:** run `python -m host.app`, select a YouTube region, and confirm that every control changes the right panel and the stats show fps.
- [ ] **Step 6: Commit.**

**Read:** PySide6 `QThread`/`Signal`; `QImage` from numpy (`bytesPerLine`, `Format_RGB888`); mss docs.
**Pitfalls:** create `mss` object in thread that uses it. `QImage` must reference C-contiguous array you keep alive. Never run model or capture on GUI thread. `opencv-python` (non-headless) bundles own Qt and clashes with PySide6. System apt PyQt5 unrelated so don't mix both in one process.
**Done when:** live YouTube region shows side by side at whatever fps model manages with honest stats.

### Task 8: Wire protocol, C frame server (echo), UDP backend

**Files:**
- Create: `docs/protocol.md` (the byte layout: your call, see spec; include 2–3 golden packets as hex)
- Create: `host/protocol.py`; test `host/test_protocol.py`
- Create: `sw/sobel_server/` with `protocol.h`, `net.c/.h` (sockets, `recvmmsg`/`sendmmsg`, reassembly), `main.c`, `process_stub.c`, `Makefile` (host `gcc` + stub by default; `CROSS=` for the PetaLinux SDK toolchain + `dma.c`); test `sw/sobel_server/test_protocol.c`
- Create: `host/udp_backend.py` (`UdpBackend` implements `Backend`); test `host/test_udp_backend.py`

**Interfaces:**
- Consumes: `Backend` (Task 7).
- Produces: packet types `PIXELS` (header carries config), `RESULT`, `STATUS` (spec. Names yours). `STATUS` carries at least `frame_id`, `lost_packets`, `cycles`, `err_flags`, `frames_dropped`.
- Consumes: `dma_start`/`dma_done` from Task 6 (`dma.c`). The host build links `process_stub.c` (a `memcpy`) instead, so every test runs on localhost.

**Packet budget** (measured in Task 5, `docs/network.md`). iperf3 on board: 13.7k packets/s each way without loss, ~14.6k with. Cost is mostly per packet, not per byte. At 960×540@30:

| Layout | Packets/s each way | Result |
|---|---|---|
| One row per packet (960 B) | 16.2k | too many. ~25 fps clean |
| 1440 pixels per packet (1.5 rows) | 10.8k | 0 loss both ways, 10 s |

**Decided: 1440 pixels per packet** (2026-12-29).
- Payload size = one constant on both ends. Header has packet index. Position = index × 1440. Setting constant to 960 gives one row per packet at width 960, so easy to go back.
- 1440 + 32 B header = 1472 = largest UDP payload without splitting. Pad header to 32 B.
- 960×540 = 360 packets. Other sizes: last packet is shorter.
- Lost packet = 1.5 rows keep old pixels. Count lost packets, not rows.

**Order: simplest first**
1. Plain version. `recvmmsg` + `sendmsg`/`sendmmsg`. Send max 32 packets, then empty receive queue, repeat. Server on core 1 (`sched_setaffinity`). PC sends ~20 packets per ms.
2. Measure server CPU time per frame on board (`getrusage`, user + system) with real DMA, both ways at 30 fps. Estimate: 23-30 ms of 33.3 ms.
3. Over 25 ms or steady loss → send with `UDP_SEGMENT` (kernel splits one big send into many packets). Sending is expensive half: ~50 µs per packet, receiving ~26 µs. Fairly likely needed.
4. Still over → `UDP_GRO` for receive, then 720×405.

If payload 960 also stays under 25 ms without loss, one row per packet is enough and easier to debug.

**Must handle**
- App restart: frame_id starts at 0 again, so every packet looks old and board ignores them forever. Session id in header, or accept any id after idle timeout.
- frame_id wrap: u32, compare with signed difference.
- Check before copy: width, height, frame fits buffer, index < packet count, exact length (last packet = remainder). Drop packets whose size or config differs from first one in frame.
- Duplicates: mark received packets in bitmap. Plain counter would finish frame too early.
- Socket buffers: one frame can queue (~0.8 MB) while board sends. PC limit `net.core.rmem_max` is only 212 KB now. Read `SO_RCVBUF` back after setting.
- u-dma-buf: open without `O_SYNC` (cached) + sync calls.

- [ ] **Step 1: Write the failing tests:**
  - `test_protocol_golden` (Python) and `test_protocol.c` (C) both check that the golden packets in `docs/protocol.md` encode and decode to the same fields.
  - `test_echo_complete_frame`: start the server on localhost and send a 960×540 frame → the same frame comes back, `lost_packets == 0`.
  - `test_lost_packets_dont_stall`: send a frame with 5 % of the packets dropped and 10 packets swapped in order, then the next frame → both frames come back within 200 ms, the first with `lost_packets` == the drop count.
  - `test_late_packet_ignored`: after frame N+1 has started, send a packet of frame N → it is ignored and counted, and frame N+1 still comes back intact.
  - `test_paced_frame`: send a full 960×540 frame at ~20 packets per ms → `lost_packets == 0`.
  - `test_client_restart`: stop client, start new one with frame_id 0 → results flow again within 1 s.
  - `test_bad_packet`: index or length out of range → dropped, nothing written outside frame buffer.
  - `test_no_board_no_hang`: a `UdpBackend` pointed at a port nobody listens on → `submit` returns immediately and a "no board" status is emitted within 1 s; once the server starts, results flow again. On localhost a closed port returns ICMP, so a connect()ed UDP socket raises ConnectionRefusedError; a real unplug is silence. Handle both.
- [ ] **Step 2: Run them:** `python -m pytest host -v` and `make -C sw/sobel_server test`. Expected: FAIL.
- [ ] **Step 3: Implement** the protocol on both sides, the server's frame-completion rule (all packets arrived, or a packet of a newer frame_id, or poll timeout; missing pixels keep their last value; drop the frame if busy), one-thread `poll()` loop on UDP + UIO, and `UdpBackend` (rx thread, timeout, paced packets). Set `SO_RCVBUF` ≥ 2–4 MB (and `net.core.rmem_max`) on both ends.
- [ ] **Step 4: Run the tests again** (same commands). Expected: PASS on the PC (localhost).
- [ ] **Step 5: On the board** (the Task 6 loopback bitstream still loaded, so the PL FIFO echoes): cross-compile, `scp` the binary, run it, and point the GUI's `UdpBackend` at 10.10.0.10. Expected (gray view: the color LUT garbles echoed gray): left == right at 960×540@30 and low loss in the stats.
- [ ] **Step 6: Commit.**

**Read:** `man recvmmsg`, `man 7 udp` (SO_RCVBUF), PetaLinux SDK (`petalinux-build --sdk`, `sdk.sh`).
**Pitfalls:** host endianness vs documented byte order (explicit pack/unpack not struct casts). frame_id wraparound. PC sending faster than board can echo (pace with GUI timer). Unpaced frame = ~4.5 ms burst at ~120k pkt/s -> overflows default ~200 KB socket buffers (pace packets, ~20 per ms).
**Done when:** GUI shows board-echoed video at target rate and loss tests pass.

### Task 9: Real core, FPGA backend, verify mode

**Files:**
- Modify: `scripts/tcl/create_project.tcl` (`sobel_ip_top` replaces the FIFO)
- Modify: `linux/project-spec/.../system-user.dtsi` (add the `sobel_ip_top` node as `generic-uio`)
- Create: `sw/sobel_server/regs.c/.h` (UIO mmap of the register file, offsets from `docs/registers.md`)
- Modify: `sw/sobel_server/main.c` (packet header config changed → write fields, COMMIT; then `dma_start`; STATUS ← CYCLES/FRAME_COUNT/err; `dma_start` gains `cfg`, `dma_done` gains `cycles`)
- Modify: `host/app.py`, `host/udp_backend.py` (an FPGA mode; a verify checkbox runs `process` on the same gray frame and shows the mismatch count and a diff image)

**Interfaces:**
- Consumes: `sobel_ip_top` (Task 4), `dma_start`/`dma_done` (Task 6), `UdpBackend` (Task 8), `process` (Task 1).

- [ ] **Step 1: Write the failing check** `host/test_verify.py::test_verify_counts_mismatches`: feed the verify function a model output with 3 flipped pixels → it reports 3. Run: `python -m pytest host -v`. Expected: FAIL.
- [ ] **Step 2: Implement** verify, config/STATUS handling and the new bitstream. Run the test again → PASS.
- [ ] **Step 3: On hardware:** in verify mode, test 3 still images × all 8 configurations → **0 mismatching pixels** each. Count only frames with `lost_packets` = 0 in both directions (a lost packet also causes mismatches).
- [ ] **Step 4: Live:** play a YouTube region at 960×540 and check: target fps; switching kernel or blur mid-stream never tears a frame; pulling the cable shows "no board" and recovers when you plug it back in.
- [ ] **Step 5: Commit.**

**Done when:** verify shows 0 mismatches everywhere and live demo runs.

---

## Milestone 5: Polish

### Task 10: Timing, defaults, docs, demo

- [ ] Full design `report_timing_summary`: WNS ≥ 0 at your PL clock. Save utilization and timing reports under `docs/reports/`.
- [ ] Set default threshold gain and resolution from what looked best and from `docs/network.md`.
- [ ] README: fill in "Build & run" and "Simulate"; replace `docs/arch` with `docs/architecture.svg`; write `docs/background.md` (Sobel, 8-dir, why no sqrt or atan).
- [ ] Record the demo video from the GUI.
- [ ] Stretch: a small kernel driver replacing UIO for the DMA.

**Done when:** fresh clone builds from README and demo is recorded.
