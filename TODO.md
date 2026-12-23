# TODO

## Wrap up Task 1
- [x] `Config` defaults: THRESHOLD 64, GAIN_SHIFT 4
- [x] Commit model, tests, preview

## Decide
- [ ] PL clock: 125 MHz (exact) or 142.857 MHz

## Task 2: std core in VHDL (sim only)
Scope: kernel 0, no blur, out_fmt 1, threshold 0, gain 0 → byte = min(|Gx|+|Gy|, 255)

Files

src:
- [x] `sobel_pkg`
- [x] `line_buffer`
- [ ] `window_5x5`
- [ ] `sobel_std`
- [ ] `sobel_core`
- [x] `sobel_regs`

Test:
- [ ] `hdl/test/run.py`
- [ ] `scripts/synth_and_test/__init__.py`
- [ ] `sobel_checker.py` (vs `process`)

Project:
- [ ]`scripts/tcl/generate_project.tcl` (from fpga-filters: paths `../../`, clock period + port)


Core

- Ports: `s_axis_*`/`m_axis_*` 8-bit, pending config in, `i_reset`, `o_frame_done`, `o_busy`, `o_cycles`, `o_err_len`

- Latch all config on first input beat

- Flush after input `tlast`, skid buffer, zero border from latched W/H

Tests (write first)

- [ ] `tb_line_buffer.write_read_wrap`: W ∈ {8, 960, 2048}

- [ ] `std_64x48_no_stalls`

- [ ] `std_random_handshake`: ~30 % gaps, count in == out

- [ ] `std_960x540`

- [ ] `back_to_back_size_change`

- [ ] `tiny_frames_no_hang`: 2×2, 8×8, 64×48

- [ ] `tlast_mismatch_recovers` (early) + `tlast_late_recovers` → `o_err_len`

- [ ] `config_change_mid_frame_ignored`

- [ ] `reset_mid_frame_recovers`

Then

- [ ] Synth: WNS ≥ 0 at PL clock, no unexpected DSP/latches

- [ ] Define WIDTH > 2048 behaviour

Pitfalls: `tvalid` must not depend on `tready`; BRAM read latency; `abs` of most-negative value

## Open (before Task 8)
- UDP bursts, CONFIG reliability, frame-completion timeout, server threading
