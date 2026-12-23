# Live Sobel Edge Detection Demo on Zybo Z7-10 (design)

## Context

**Mainly a learning project** that should also end up as polished live demo like earlier
audio spectrum analyzer (Hackster write-up + YouTube video). In PySide6 app on PC pick screen region
(e.g. YouTube video) or load image. Zybo Z7-10 runs Sobel edge detection in PL. GUI shows original and
edge view side by side with live filter controls.

**Roles:** user implements nearly everything: RTL, PS/Linux, GUI, model. Claude gives expert
guidance: explains concepts, reviews designs and code, helps debug, sanity-checks results. Plan after
this design is a **milestone roadmap with checkpoints, reading and pitfalls**, not code.

Reference paper: `docs/references/Sobel-on-FPGA-1.pdf` (Ravichandran et al., Sensors 2025, "improved" 8-direction Sobel).

## Goals

- Two sources: **screen region** (live, for YouTube) and **image file** (still).
- **Side-by-side** in GUI: left = original (color, scaled), right = processed.
- Processed view **colored by direction**: hue = gradient direction (8 sectors), brightness = strength.
  GUI can also render same data as gray strength map or binary edges.
- **Both Sobel variants in PL**, switchable live: standard 3×3 (Gx/Gy) and paper's
  8-direction variant (5×5 kernels at 0/45/90/135°, mirrored for other four).
- Live parameters: blur on/off, kernel variant, threshold, strength gain, output format.
- Target: **960×540 at 30 fps** (16:9. two panels side by side fill 1080p width). Resolution is runtime
  setting. 640×480 is fallback.
- GUI stats: achieved fps, round-trip latency, lost rows/frames, FPGA core cycles per frame
  (-> µs and theoretical max fps), active config, link throughput.
- Learning targets: AXI-Stream pipeline design, AXI DMA, AXI-Lite registers, **embedded Linux on
  Zynq** (PetaLinux, device tree, UIO, DMA buffers from userspace), UDP streaming.

## Non-goals

Canny/non-max suppression/hysteresis; color (RGB) processing in PL; HDMI in/out; resolutions wider
than 1280 px; reliable (TCP) frame delivery; custom kernel driver (stretch goal only).

## Anti-goals (would count as failure even if it "works")

- Demo stutters or freezes on lost packet. Must degrade to missing row, never stall.
- GUI hangs when board unplugged or not responding.
- Parameter change silently doesn't take effect or tears frame halfway.
- Project stalls in build-system trouble. PetaLinux bring-up gets own early milestone so it fails fast.

## Constraints

- Board: Zybo Z7-10 = XC7Z010-1CLG400: about 270 KB BRAM (60×36 Kb), 17.6k LUTs, 80 DSP, 1 GB DDR3, GbE PHY
  (RTL8211F) on PS MIO -> **Ethernet must go through PS**. Zynq-7000 GEM has no jumbo frames.
- Tools: Vivado/Vitis 2023.2 installed (`/mnt/tools/Xilinx_23_2`). **PetaLinux 2023.2 not yet
  installed** (host Ubuntu 22.04, 551 GB free, 16 cores / 15 GB RAM: enough. confirm host
  support in UG1144). VUnit + Questa, Python 3.10, numpy, **PySide6** in `.venv` (user's `pypkgs.txt`, also pyqtgraph, matplotlib). PC
  session is **X11** (screen capture with `mss` works. would not on Wayland).
- PC wired NIC `enp9s0` is 1 Gb/s, currently internet uplink on 192.168.1.0/24. WiFi also up on
  same subnet.
- Bandwidth math (8-bit gray each direction): 960×540@30 ≈ 125 Mbit/s ≈ 16k row-packets/s;
  1280×720@30 ≈ 221 Mbit/s; RGB would be ×3. **Link and A9 packet rate set frame rate
  not PL.** (1 px/clk: 960×540 frame takes 4.1 ms in core at 125 MHz, 3.6 ms at 142.857 MHz.)
- Follow conventions in user's other projects (`../fpga-filters`, `../audio-spectrum-analyzer`):
  VHDL, `i_/o_/w_/r_/s_/C_/G_` naming, `_tdata/_tvalid/_tready/_tlast`; Python model in
  `scripts/model/`, VUnit checker glue in `scripts/synth_and_test/`, testbenches in `hdl/test/` with
  `run.py` (see `../fpga-filters/test/run.py`, `../common_hdl/test/run.py`).

## Approaches considered

1. **Ethernet round trip (chosen).** PC → UDP → PS → DDR → AXI DMA → Sobel AXI-Stream core → AXI DMA →
   DDR → PS → UDP → PC. Everything in one PC window, image upload trivial, GUI recordable for demo
   video. Cons: Ethernet caps at ~960×540@30. 2-3 frames latency.
   - **PS runs Linux (chosen by user for learning):** PetaLinux 2023.2, userspace C app with
     ordinary sockets, AXI DMA + registers through UIO, frame buffers through `u-dma-buf`. Versus
     bare-metal lwIP: new ground (bare-metal PS already done in spectrum analyzer), industry
     relevance, ssh/scp dev loop, `iperf3` throughput checks free. Board app socket code
     can be developed and tested on PC first. Cost: PetaLinux build and device-tree learning curve
     plus harder-to-debug boundary between kernel, userspace and PL.
   - Bare-metal lwIP: earlier pick for demo goal. Set aside for Linux's
     learning value.
2. HDMI in → HDMI out (Zybo HDMI sink + source, PL processes pixel stream live, 720p60, no DDR/DMA).
   Rejected: needs second monitor, PC GUI shrinks to control panel, recording needs capture card,
   image upload awkward.

## Design

### Overall data flow

```
PC (PySide6)                      PS (PetaLinux, C app)                   PL (VHDL, 1 clock)
capture/scale ─ rgb2gray ─ UDP ─▶ recvmmsg → rows into u-dma-buf RX buf
                                  frame complete → sync for device ─────▶ AXI DMA MM2S ─▶ sobel_core
                                                                          AXI DMA S2MM ◀─┘
                                  UIO IRQ / poll → sync for CPU ◀───────
show side-by-side ◀──────── UDP ─ sendmmsg result rows + STATUS packet
config packet ───────────── UDP ─▶ UIO mmap register writes ────────────▶ pending regs → core latches at frame start
```

### Decisions (user)
- Ethernet round trip; polished live demo; direction-colored output; Linux on PS.
- rgb2gray on PC (0.299R + 0.587G + 0.114B); no conversion back.
- Frames in DDR. BRAM only for line buffers. DMA is **per frame** started by PS when frame fully arrived
  not free-running.
- User builds it. Claude guides.
- **8-dir strength = max |Gd|** (2026-12-17). Paper uses max (`G = max(f13..f16)`). Measured on smooth
  circle: brightness spread max ×1.22 vs sum ×1.12; edge/noise max ~8 % better; free in HW (argmax
  compares anyway). ≤ 3060.
- **Config latching** (2026-12-17): register file holds *pending* config. Core copies all of it
  (incl. WIDTH/HEIGHT) into *active* config on first input beat of each frame.
  - **Every frame, regardless of valid** (2026-12-19, user leaning yes): core pulses
    `i_pending_cfg_ready` at each frame start and always copies pending. Soft reset needs no
    reload logic; defaults live only in regs. valid/ready only drives STATUS.cfg_pending.
- **Config commit** (2026-12-17): AXI writes go to *staging*. Write 1 to self-clearing COMMIT register
  (own offset, reads 0) → staging copied to pending. `staging --COMMIT--> pending --frame start--> active`.
  - Commit in same cycle as frame start: that frame keeps old config, new one from next frame.
  - Several commits before a frame start: last wins.
  - Reads return staging. STATUS.cfg_pending set on commit, cleared when core latches.
  - soft_reset clears core only, keeps config. `aresetn` resets everything to defaults.
- **DMA error recovery** (2026-12-17): reset, no separate abort port. PS resets DMA (DMACR.Reset) and
  core (`i_reset`; Claude proposal: driven by soft-reset bit in CTRL).
- **PL clock** (2026-12-19): 125 MHz (IO PLL/8, exact).
- **Backpressure** (2026-12-20): line_buffer has no stall/CE (2 beats in flight). FIFO absorbs
  in-flight beats, probably in sobel_core.
- **Line buffer depth** (2026-12-20): `G_DATA_DEPTH` 2048 default. `i_line_width` port is
  `ceil(log2(DEPTH+1))` bits so W = DEPTH fits.
- **Preview defaults** (2026-12-17): THRESHOLD 64, GAIN_SHIFT 4 (`scripts/model/preview.py`). 8-dir is
  ~2.5× brighter than std at same shift.

### Open decisions (user)
- **UDP bursts:** unpaced 540-row frame = ~4.5 ms burst (~120k pkt/s). Default rmem ~160–210 KB ≈
  70–100 datagrams. Raise rmem_max/SO_RCVBUF (≥ 2–4 MB) on both ends and/or pace rows over frame period.
- **CONFIG reliability:** lost CONFIG = change silently ignored (anti-goal). Options: config or config
  seq number in every frame header, resend, STATUS echoes applied config.
- **Frame-completion timeout:** "complete when newer frame_id arrives" never returns last/still frame
  if a row is lost, and every lost row adds a frame of latency. Add timeout.
- **Server threading:** blocking `process_frame` in one loop stalls rx during DMA + syncs + send.
  rx thread + worker, or split dma_start()/dma_done(). Triple buffering + drop-if-busy may be premature.

### Proposals from Claude (yours to accept, change or reject; not decided until you say so)
- **Network:** direct cable PC↔Zybo on own subnet (PC `enp9s0` static 10.10.0.1/24, board
  10.10.0.10). PC keeps internet over WiFi. Fallback: board on home router with free static
  192.168.1.x address. UDP one port each way.
- **Protocol:** one image row per UDP packet (widths ≤ 1280 fit one 1500-byte MTU packet). Small
  little-endian header: type, frame_id, row, width, height. Packet types: `CONFIG` (PC→board),
  `ROW` (PC→board), `RESULT_ROW` (board→PC), `STATUS` (board→PC once per frame: cycles, lost
  rows, frame count). Exact byte layout left to builder.
- **Frame handling on PS:** three frame buffers in `u-dma-buf` region (receiving / in DMA / sending).
  Frame processed when all rows arrived *or* when row of newer frame_id arrives.
  Missing rows stay at last value and count as lost. If PL still busy board drops frame rather than
  queueing more. PC paces frames with timer at target fps.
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
  VERSION. Holds staging + pending config (COMMIT, user decision); **core latches pending at frame start** so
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
  10. `i_reset` clears all state (counters, window valid, skid buffer) for DMA-error recovery; `o_busy` → STATUS.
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
Exact packet byte layout and register offsets; VHDL entity split; GUI layout details; test image
set; HSV palette; whether blur bypass keeps constant latency; UIO interrupt vs polling.

## Milestones (each ends in something you can see or measure)

Order agreed 2026-12-14: model, then HDL, then platform, then network and GUI. Core only depends on
model and its interface is fixed so platform can come after. Go straight to platform
once core passes in simulation. PetaLinux is biggest schedule risk.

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

This design and roadmap (`.claude/roadmap.md`) live in `.claude/`, which is gitignored. `CLAUDE.md` sits at repo root (user plans to track it).
