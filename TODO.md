# TODO

Done: Task 1 (model), Task 2 (`sobel_core` bit-exact in sim, WNS 1.2 ns at 125 MHz)

`[PC]` = only on PC. Rest works on laptop too

## Task 5: PetaLinux on Zybo
Goal: board boots Linux from SD. ssh works. Network speed measured.
No Sobel yet. PL stays empty.

Chain: Vivado PS design -> XSA -> PetaLinux -> SD image -> boot

### 1. Prepare
- [x] Pick machine: build on PC (16 GB RAM)
- [ ] Hardware: SD card 8 GB or more, card reader, micro-USB cable, Ethernet cable, USB-Ethernet dongle (gigabit, USB 3 port)
- [ ] [PC] 100 GB free on local disk
- [ ] [PC] Download PetaLinux 2023.2 installer (AMD account needed)
- [ ] [PC] Install host packages from 2023.2 release notes (AR 000035006)
- [ ] [PC] `/bin/sh` -> bash: `sudo dpkg-reconfigure dash` and answer No
- [ ] [PC] Install without sudo: `./petalinux-v2023.2-*-installer.run --dir ~/petalinux/2023.2 --platform "arm"`
- [ ] `sudo apt install iperf3 picocom`

Check: `source ~/petalinux/2023.2/settings.sh` gives no errors

### 2. Vivado: PS only
- [x] Get Zybo Z7-10 board files
- [x] New project + block design with only ZYNQ7 PS. Run block automation with board preset
- [x] Confirm on: ENET0 + MDIO, UART1, SD0
- [x] FCLK0 = 125 MHz. Actual must show 125.000
- [x] Turn off M_AXI_GP0
- [x] HDL wrapper -> bitstream -> export hardware (include bitstream) = XSA
- [x] Export block design to `scripts/tcl/` so project can be rebuilt
- [ ] [PC] Bring `local/zybo_ps/system.xsa` (or rebuild it from script)

Check: `.xsa` exists and validation gives no errors

### 3. PetaLinux project [PC]
Own terminal. Never mix with Vivado settings (`v23`).
- [ ] `petalinux-create --type project --template zynq --name linux` in repo root
- [ ] `cd linux && petalinux-config --get-hw-description <xsa dir>`
  - Ethernet: DHCP off, IP 10.10.0.10, mask 255.255.255.0
  - Image packaging: root filesystem = EXT4
- [ ] `petalinux-config -c rootfs`: add `iperf3`
- [ ] `petalinux-build` (first run is slow and downloads a lot)

Check: `images/linux/` has `zynq_fsbl.elf`, `system.bit`, `u-boot.elf`, `image.ub`, `boot.scr`, `rootfs.tar.gz`

### 4. SD card and first boot
- [ ] [PC] `petalinux-package --boot --format BIN --fsbl images/linux/zynq_fsbl.elf --fpga images/linux/system.bit --u-boot --force`
- [ ] [PC] `petalinux-package --wic --bootfiles "BOOT.BIN boot.scr image.ub"` (syntax: see `--help`)
- [ ] [PC] Find card: `lsblk` before and after inserting it. Wrong `/dev/sdX` wipes that disk
- [ ] [PC] `sudo dd if=images/linux/petalinux-sdimage.wic of=/dev/sdX bs=4M conv=fsync status=progress`
- [ ] Boot jumper JP5 -> SD
- [ ] Console: `picocom -b 115200 /dev/ttyUSB1`
- [ ] Login `petalinux`. First login asks for new password

Check: login prompt, and `ip a` shows `eth0` with 10.10.0.10

### 5. Network
- [ ] Find dongle name: `ip -br link` (often `enx...`)
- [ ] `nmcli con add type ethernet ifname <dongle> con-name zybo ipv4.method manual ipv4.addresses 10.10.0.1/24 ipv4.never-default yes`
- [ ] Cable from dongle to Zybo. Normal internet stays untouched

Check: `ping 10.10.0.10` and `ssh petalinux@10.10.0.10`

### 6. Measure
- [ ] Board: `iperf3 -s`
- [ ] PC: `iperf3 -c 10.10.0.10 -u -b 150M -l 1000`. Repeat with `-R` then `--bidir`
- [ ] Write numbers to `docs/network.md`

Pass: 125 Mbit/s or more each way at same time, loss < 0.5 %

### 7. Save
- [ ] Commit: TCL, `docs/network.md`
- [ ] [PC] Commit: `linux/project-spec`, `linux/config.project`, `linux/.petalinux/metadata`
- [ ] [PC] Not `linux/build`, `linux/images`, `linux/components`. Check generated `.gitignore`

### If stuck
- Nothing on console -> JP5, wrong ttyUSB, card not flashed
- Stops in U-Boot -> kernel file missing on first partition
- Kernel panic about root -> root filesystem was not set to EXT4
- `eth0` has no link -> add `ethernet-phy@1` (`reg = <1>`) under `&gem0` in `system-user.dtsi`
- Random resets -> USB power too weak. Use 5 V supply

## Task 3: post-proc, blur, 8-dir (sim only)
Goal: core honours whole `Config` and stays bit-exact.
Part 1 and 2 now (no PC needed). Part 3-5 after PetaLinux.

### 1. `post_processing.vhd`
- [x] In: strength (12), dir (3), valid + threshold, gain_shift, out_fmt. Out: byte, valid
- [x] `strength < threshold` -> 0. Compare all 16 threshold bits and do it before shift
- [x] `v = strength >> gain_shift`
- [x] `out_fmt=1`: `min(v, 255)`
- [x] `out_fmt=0`: `min(v, 31) << 3 | dir`. Whole byte 0 if `v = 0`
- [x] Wire into core. Replaces clipping in `p_output`. Border zeroing stays there

### 2. Tests
- [x] `frames.txt`: add blur, kernel, threshold, gain_shift, out_fmt per frame
- [x] TB drives them instead of fixed values
- [x] `core_checker` uses config per frame instead of `CFG`
- [x] Cycle formula: `2W + 2 + 11`
- [x] Frames: threshold 100 + gain 3 (both out_fmt), threshold 4096, max pixel 1, gain 8
- [x] Lena with default config, coloured by direction

### 3. Blur
- [ ] 2 line buffers (`line_buffer` with `G_BUFFER_DEPTH` 2) + 3x3 window
- [ ] `[1 2 1; 2 4 2; 1 2 1] >> 4` (truncate)
- [ ] Always runs. Off = center pixel with same latency
- [ ] `w_flush_len` = 3W + 3. Update cycle formula in checker
- [ ] `C_BORDER` -> signal: std 1, 8-dir 2, +1 if blur
- [ ] Beats in flight must stay under 32 (half FIFO)

### 4. `sobel_8d.vhd`
- [ ] Same ports and latency (4 clk) as `sobel_2d`
- [ ] Kernels from model (`K_8DIR`). Gradients 13 bit signed
- [ ] Strength = max |Gd|. Ties: first of G90, G45, G0, G135 wins
- [ ] Mux valid, strength and dir on `kernel` in `p_sobel_mux`
- [ ] `kernel_tb`: pick kernel by generic. `kernel_checker(1)` already exists

### 5. Finish
- [ ] All 8 combos of kernel, blur and out_fmt with 30 % gaps and stalls
- [ ] Synth: WNS >= 0. If tight -> register `w_flush_len`

## Later
- [ ] Task 6: DMA loopback from Linux (PetaLinux rebuild [PC])
- [ ] Task 4: `sobel_ip_top`
- [ ] Tasks 7-10: GUI, UDP server, real core on board, polish
