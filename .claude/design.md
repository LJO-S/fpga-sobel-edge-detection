# Live Sobel Edge Detection Demo on Zybo Z7-10 (design)

## Context

**Mainly a learning project** that should also end up as polished live demo like earlier
audio spectrum analyzer (Hackster write-up + YouTube video). PySide6 app on PC picks screen region
(e.g. YouTube video) or loads image. Zybo Z7-10 runs Sobel edge detection in PL. GUI shows original and
edge view side by side with live filter controls.

**Roles:** user implements nearly everything: RTL, PS/Linux, GUI, model. Claude guides:
explains concepts, reviews designs and code, helps debug, sanity-checks results. Plan after
this design = **milestone roadmap with checkpoints, reading and pitfalls**, not code.

Reference paper: `docs/references/Sobel-on-FPGA-1.pdf` (Ravichandran et al., Sensors 2025, "improved" 8-direction Sobel).

## Goals

- Two sources: **screen region** (live, for YouTube) and **image file** (still).
- **Side-by-side** in GUI: left = original (color, scaled), right = processed.
- Processed view **colored by direction**: hue = gradient direction (8 sectors), brightness = strength.
  GUI can also render same data as gray strength map or binary edges.
- **Both Sobel variants in PL**, switchable live: standard 3×3 (Gx/Gy) and paper's
  8-direction variant (5×5 kernels at 0/45/90/135°, mirrored for other four).
- Live parameters: blur on/off, kernel variant, threshold, strength gain, output format.
- Target: **960×540 at 30 fps** (16:9. two panels side by side fill 1080p width). Resolution = runtime
  setting. 640×480 fallback.
- GUI stats: achieved fps, round-trip latency, lost packets/frames, FPGA core cycles per frame
  (-> µs and theoretical max fps), active config, link throughput.
- Learning targets: AXI-Stream pipeline design, AXI DMA, AXI-Lite registers, **embedded Linux on
  Zynq** (PetaLinux, device tree, UIO, DMA buffers from userspace), UDP streaming.

## Non-goals

Canny/non-max suppression/hysteresis; color (RGB) processing in PL; HDMI in/out; resolutions wider
than 1280 px; reliable (TCP) frame delivery; custom kernel driver (stretch goal only).

## Anti-goals (would count as failure even if it "works")

- Demo stutters or freezes on lost packet. Degrade to stale pixels, never stall.
- GUI hangs when board unplugged or not responding.
- Parameter change silently doesn't take effect or tears frame halfway.
- Project stalls in build-system trouble. PetaLinux bring-up = own early milestone so it fails fast.

## Constraints

- Board: Zybo Z7-10 = XC7Z010-1CLG400: about 270 KB BRAM (60×36 Kb), 17.6k LUTs, 80 DSP, 1 GB DDR3, GbE PHY
  (RTL8211F) on PS MIO -> **Ethernet must go through PS**. Zynq-7000 GEM has no jumbo frames.
- Tools: Vivado/Vitis 2023.2 installed (`/mnt/tools/Xilinx_23_2`). **PetaLinux 2023.2 not yet
  installed** (host Ubuntu 22.04, 551 GB free, 16 cores / 15 GB RAM: enough. confirm host
  support in UG1144). VUnit + Questa, Python 3.10, numpy, **PySide6** in `.venv` (user's `pypkgs.txt`, also pyqtgraph, matplotlib). PC
  session is **X11** (screen capture with `mss` works. would not on Wayland).
- PC wired NIC `enp9s0` is 1 Gb/s, currently internet uplink on 192.168.1.0/24. WiFi also up on
  same subnet.
- Bandwidth math (8-bit gray each direction): 960×540@30 ≈ 125 Mbit/s ≈ 10.8k packets/s at 1440 pixels each;
  1280×720@30 ≈ 221 Mbit/s; RGB would be ×3. **Link and A9 packet rate set frame rate
  not PL.** (1 px/clk: 960×540 frame takes 4.1 ms in core at 125 MHz, 3.6 ms at 142.857 MHz.)
- Follow conventions in user's other projects (`../fpga-filters`, `../audio-spectrum-analyzer`):
  VHDL, `i_/o_/w_/r_/s_/C_/G_` naming, `_tdata/_tvalid/_tready/_tlast`; Python model in
  `scripts/model/`, VUnit checker glue in `scripts/synth_and_test/`, testbenches in `hdl/test/` with
  `run.py` (see `../fpga-filters/test/run.py`, `../common_hdl/test/run.py`).

## Approaches considered

1. **Ethernet round trip (chosen).** PC → UDP → PS → DDR → AXI DMA → Sobel AXI-Stream core → AXI DMA →
   DDR → PS → UDP → PC. Everything in one PC window. Image upload trivial. GUI recordable for demo
   video. Cons: Ethernet caps at ~960×540@30. 2-3 frames latency.
   - **PS runs Linux (chosen by user for learning):** PetaLinux 2023.2, userspace C app with
     ordinary sockets, AXI DMA + registers through UIO, frame buffers through `u-dma-buf`. Vs
     bare-metal lwIP: new ground (bare-metal PS already done in spectrum analyzer), industry
     relevance, ssh/scp dev loop, `iperf3` throughput checks free. Board app socket code
     can be developed and tested on PC first. Cost: PetaLinux build and device-tree learning curve
     plus harder-to-debug kernel/userspace/PL boundary.
   - Bare-metal lwIP: earlier pick for demo goal. Set aside for Linux learning value.
2. HDMI in → HDMI out (Zybo HDMI sink + source, PL processes pixel stream live, 720p60, no DDR/DMA).
   Rejected: needs second monitor. PC GUI shrinks to control panel. Recording needs capture card.
   Image upload awkward.

## Design

### Overall data flow

```
PC (PySide6)                      PS (PetaLinux, C app)                   PL (VHDL, 1 clock)
capture/scale ─ rgb2gray ─ UDP ─▶ recvmmsg → pixels into u-dma-buf RX buf
                                  frame complete → sync for device ─────▶ AXI DMA MM2S ─▶ sobel_core
                                                                          AXI DMA S2MM ◀─┘
                                  UIO IRQ / poll → sync for CPU ◀───────
show side-by-side ◀──────── UDP ─ sendmmsg result packets + STATUS packet
config (in pkt header) ──── UDP ─▶ UIO mmap register writes ────────────▶ pending regs → core latches at frame start
```

### Decisions (user)
- Ethernet round trip; polished live demo; direction-colored output; Linux on PS.
- rgb2gray on PC (0.299R + 0.587G + 0.114B); no conversion back.
- Frames in DDR. BRAM only for line buffers. DMA is **per frame** started by PS when frame fully arrived
  not free-running.
- User builds it. Claude guides.
- **8-dir strength = max |Gd|** (2026-12-17). Paper uses max (`G = max(f13..f16)`). Measured on smooth
  circle: brightness spread max ×1.22 vs sum ×1.12. Edge/noise max ~8 % better. Free in HW (argmax
  compares anyway). ≤ 3060.
- **Config latching** (2026-12-17): register file holds *pending* config. Core copies all of it
  (incl. WIDTH/HEIGHT) to *active* config on first input beat of each frame.
  - **Every frame, regardless of valid** (2026-12-19, user leaning yes): core pulses
    `i_pending_cfg_ready` at each frame start and always copies pending. Soft reset needs no
    reload logic. Defaults live only in regs. valid/ready only drives STATUS.cfg_pending.
- **Config commit** (2026-12-17): AXI writes go to *staging*. Write 1 to self-clearing COMMIT register
  (own offset, reads 0) → staging copied to pending. `staging --COMMIT--> pending --frame start--> active`.
  - Commit in same cycle as frame start: that frame keeps old config. New one from next frame.
  - Several commits before a frame start: last wins.
  - Reads return staging. STATUS.cfg_pending set on commit, cleared when core latches.
  - soft_reset clears core only, keeps config. `aresetn` resets everything to defaults.
- **DMA error recovery** (2026-12-17): reset, no separate abort port. PS resets DMA (DMACR.Reset) and
  core (`i_reset`; Claude proposal: driven by soft-reset bit in CTRL).
- **PL clock** (2026-12-19): 125 MHz (IO PLL/8, exact).
- **Backpressure** (2026-12-20): line_buffer has no stall/CE (2 beats in flight). FIFO absorbs
  in-flight beats, probably in sobel_core. No skid buffer. Accept beat (input or flush) only if
  FIFO fill + in-flight < depth.
- **Line buffer depth** (2026-12-20): `G_DATA_DEPTH` 2048 default. `i_line_width` port is
  `ceil(log2(DEPTH+1))` bits so W = DEPTH fits.
- **Preview defaults** (2026-12-17): THRESHOLD 64, GAIN_SHIFT 4 (`scripts/model/preview.py`). 8-dir is
  ~2.5× brighter than std at same shift.
- **Review** (2026-12-24):
  - Blur stage always runs. Bypass = mux center pixel. Constant latency. Flush always 3W+3.
  - WIDTH > 2048: garbage pixels, no hang. SW rejects.
  - Board server: one thread. `poll()` on UDP + UIO. `dma_start()`/`dma_done()`. Poll timeout = frame timeout.
  - PC paces packets (~20 per ms). Raise `rmem_max` on both ends.
  - PetaLinux (Task 5) right after Task 2.
  - Config in every packet header, no CONFIG packet. GUI live, no apply button.
  - PS writes + commits only if config differs from last written. First frame after app start always writes.
- **Packet layout** (2026-12-29): **1440 pixels per packet** instead of one row. Header has packet index.
  Position = index × 1440. Last packet of frame may be shorter. 960×540 = 360 packets.
  - Why: board CPU cost is per packet, not per byte. iperf3 on board: 13.7k packets/s each way without loss.
    One row per packet needs 16.2k at 30 fps, 1440 pixels needs 10.8k. Measured 0 loss both ways
    at that rate (`docs/network.md`).
  - 1440 + 32 B header = 1472 = largest UDP payload at MTU 1500. Header max 32 B.
  - Lost packet = 1.5 rows of stale pixels. Count packets, not rows.
  - Payload size is one constant on both ends, so going back is easy.
  - Not proven yet: CPU time left for copy + DMA in real server. Measure in Task 8.

### Proposals from Claude (yours to accept, change or reject; not decided until you say so)
- **Network:** direct cable PC↔Zybo on own subnet (PC USB-Ethernet dongle static 10.10.0.1/24, board
  10.10.0.10). PC keeps internet on `enp9s0`. Set up and working 2026-12-29. Fallback: board on home router with free static
  192.168.1.x address. UDP one port each way.
- **Protocol:** 1440 pixels per packet (decided, see above). Small
  little-endian header: type, session id, frame_id, packet index, width, height, config. Packet types:
  `PIXELS` (PC→board), `RESULT` (board→PC), `STATUS` (board→PC once per frame: cycles, lost
  packets, frame count). Names and exact byte layout left to builder.
- **Frame handling on PS:** three frame buffers in `u-dma-buf` region (receiving / in DMA / sending).
  Frame processed when all packets arrived *or* when packet of newer frame_id arrives.
  Missing pixels stay at last value. Missing packets count as lost. PL still busy -> board drops frame
  not queue. PC paces frames with timer at target fps.
- **Linux side:** PetaLinux 2023.2 project from Vivado XSA. Device tree: AXI DMA and register
  file as `generic-uio` nodes (with S2MM interrupt), `u-dma-buf` node ~16 MB (6 frame buffers
  at 1280×720 + headroom). Board app is C: `mmap` UIO regions, program AXI DMA **simple mode**
  registers directly (S2MM armed before MM2S), wait on UIO interrupt (or poll DMASR idle), use
  `u-dma-buf` sync calls for cache coherency. Batch packets with `recvmmsg`/`sendmmsg` to keep
  A9 syscall rate down. Boot from SD card (BOOT.BIN with bitstream + kernel/rootfs). Runtime bitstream
  reload through FPGA manager optional for faster PL iteration.
  Stretch: replace UIO with own small kernel driver.
- **PL clocking:** single clock domain from FCLK_CLK0 for DMA, AXI-Lite and core; no clock-domain
  crossings. DMA masters on HP0. **150 MHz not reachable:** FCLK = PS PLL / (div0·div1). Zybo PLLs
  (33.333 MHz × FBDIV 30/40/32): IO 1000, ARM 1333.3, DDR 1066.7 MHz → nearest 142.857 (IO/7, Vivado
  picks it silently), 148.15 (ARM/9), 152.38 (DDR/7). 125 MHz = IO/8 exact. Exact 150 needs MMCM.
  **Decided 125 MHz** (2026-12-19), period 8.000 ns.
- **AXI-Stream:** 8-bit tdata, 1 pixel/clock, `tlast` = end of frame (DMA transfer = whole frame).
  DMA length register must be wide enough for 1280×720 (≥ 20 bits; set 23).
- **Register file (AXI-Lite, hand-written VHDL):** CTRL (blur_en, kernel_sel, out_fmt, soft_reset), WIDTH,
  HEIGHT, THRESHOLD, GAIN_SHIFT, COMMIT, STATUS (busy, err_len sticky W1C, cfg_pending), CYCLES (last frame), FRAME_COUNT,
  VERSION. Holds staging + pending config (COMMIT, user decision). **Core latches pending at frame start** so
  change never tears frame and multi-register updates are atomic.
- **sobel_core pipeline** (AXI-Stream in → out, same pixel count in and out):
  1. Latch all config on first input beat; x/y counters from latched WIDTH/HEIGHT.
  2. Optional 3×3 Gaussian blur `[1 2 1;2 4 2;1 2 1]>>4` (2 line buffers), bypass when off.
  3. 5×5 window generator (4 line buffers, `G_MAX_WIDTH` = 2048). 3×3 kernel uses center.
  4. Standard path: Gx, Gy → strength = |Gx|+|Gy| (no sqrt); direction = 8 sectors from sign(Gx),
     sign(Gy) and |Gy| vs |Gx|·tan22.5° (shift-add ≈ 0.4141), no atan/CORDIC.
  5. 8-direction path: G0, G45, G90, G135 from paper's 5×5 kernels; strength = max |Gd|
     (user decision); direction = argmax d + sign → 8 sectors.
  6. Mux on kernel_sel → threshold (below → 0) → scale `>> GAIN_SHIFT` with saturation → pack:
     `out_fmt=0`: `[7:3]` strength (5 bit), `[2:0]` direction; `out_fmt=1`: 8-bit strength.
  7. Borders: zero band of width b = Sobel radius + blur radius (std 1, std+blur 2, 8dir 2, 8dir+blur 3).
  8. End-of-frame flush: after input `tlast` core pushes padding internally so last lines
     come out; output `tlast` on last pixel. Full `tready` backpressure support.
  9. Cycle counter (first input beat → last output beat) → CYCLES register.
  10. `i_reset` clears all state (counters, window valid, FIFO) for DMA-error recovery; `o_busy` → STATUS.
- **PC app (`host/`, PySide6):** source = `mss` screen region (drag-select overlay) or image file
  (Pillow). Scale to working resolution (letterbox), rgb2gray, send. Rx thread reassembles result
  frames. Rendering uses 256-entry byte→RGB lookup table (HSV: hue=direction, value=strength) via
  numpy indexing. Same data gives gray/binary views. **Backend switch:** `software` (Python model, works without board)
  or `fpga`. **Verify mode:** for still images compare FPGA result with model bit for bit and
  show mismatches.
- **Still images** also scaled to working resolution (≤ 1280 wide) so one code path handles both sources.
- **Repo layout:** `scripts/model/` (bit-exact model: `sobel.py`, `config.py`, `preview.py`, tests; `scripts/__init__.py`
  so `scripts.model` imports from repo root),
  `scripts/synth_and_test/` (VUnit checkers), `hdl/src/`, `hdl/test/` (+ `run.py`), `scripts/tcl/`
  (Vivado project + block design recreate), `linux/` (PetaLinux project config, device-tree
  additions, recipes; not build output), `sw/` (board C app), `host/` (GUI), `docs/` (update `arch`;
  README already points at `docs/architecture.svg`, `docs/background.md`).

### Left to the builder
Exact packet byte layout and register offsets. VHDL entity split. GUI layout details. Test image
set. HSV palette.

## Milestones (each ends in something you can see or measure)

Order agreed 2026-12-14: model, HDL, platform, network and GUI. Core only depends on
model and its interface is fixed so platform can come after. Go straight to platform
once core passes in simulation. PetaLinux = biggest schedule risk.

1. **Bit-exact Python model:** blur, both kernels, direction sectors, threshold/scale/pack, borders,
   one `process(img, cfg)`. Model, 16 tests, preview done 2026-12-17; max chosen.
2. **Sobel core in VHDL (simulation only):** standard core with flush and backpressure, then
   post-processing, blur and 8-dir, then AXI-Lite register file. Bit-exact against model in VUnit.
3. **Platform:** PS-only Vivado design, PetaLinux on SD, `iperf3` throughput, then block design with
   AXI DMA and FIFO loopback driven from Linux (UIO + `u-dma-buf`).
4. **Network and GUI:** PySide6 GUI on model, UDP protocol + C frame server, then real core in
   block design with FPGA backend and verify mode.
5. **Polish:** close timing at chosen PL clock, tune defaults, README/docs, record demo. Stretch: own kernel
   driver instead of UIO.

## Verification

- `cd hdl/test && python run.py`: every VUnit testbench passes. Full-core test streams real images
  with random `tready`/`tvalid` gaps and matches Python model bit for bit for each kernel, blur and
  out_fmt combination.
- `iperf3` and echo app report sustained throughput and loss at target resolution/fps.
- On hardware: GUI `fpga` backend + verify mode shows 0 mismatching pixels on still images; live
  YouTube region runs at target fps; unplugging cable doesn't hang GUI; changing parameters
  mid-stream never tears frame.
- Vivado: timing met at chosen PL clock, utilization report saved.

## Where things live

Design and roadmap (`.claude/roadmap.md`) live in `.claude/` (gitignored). `CLAUDE.md` at repo root (user plans to track it).
