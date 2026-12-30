# TODO

Done: Task 1 (model), Task 2 (`sobel_core` bit-exact in sim, WNS 1.2 ns at 125 MHz)

`[PC]` = only on PC. Rest works on laptop too

### Rebuild (needed in Task 6)
Own terminal, no Vivado settings (`v23`). Always through `~/work/...`, Yocto remembers path.
```bash
source /mnt/tools/PetaLinux/2023.2/tool/settings.sh
cd ~/work/projects/fpga/fpga-sobel-edge-detection/linux
petalinux-config --get-hw-description ../local     # only if XSA changed
petalinux-build
petalinux-package --boot --format BIN --fsbl images/linux/zynq_fsbl.elf --fpga images/linux/system.bit --u-boot --force
petalinux-package --wic --bootfiles "BOOT.BIN boot.scr image.ub" --size 512M,2G
```
- Flash on laptop: gzip `petalinux-sdimage.wic`, copy, gunzip, `sudo dd if=petalinux-sdimage.wic of=/dev/sdX bs=4M conv=fsync status=progress`. Check `lsblk` first, wrong `/dev/sdX` wipes that disk
- JP5 = SD. Console: `picocom -b 115200 /dev/ttyUSB1`. SSH: `ssh petalinux@10.10.0.10`
- Extra package: add `CONFIG_<name>` to `project-spec/meta-user/conf/user-rootfsconfig`, then tick it in `petalinux-config -c rootfs`

### If stuck
- Nothing on console -> JP5, wrong ttyUSB, card not flashed
- Stops in U-Boot -> kernel file missing on first partition
- Kernel panic about root -> root filesystem was not set to EXT4
- `eth0` has no link -> add `ethernet-phy@1` (`reg = <1>`) under `&gem0` in `system-user.dtsi`
- Random resets -> USB power too weak. Use 5 V supply

## Task 3: post-proc, blur, 8-dir (sim only)
Goal: core honours whole `Config` and stays bit-exact.

Done: part 1 `post_processing.vhd`, part 2 tests (config per frame from `frames.txt`, cycle formula `2W + 2 + 11`)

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
- [ ] Task 6: DMA loopback from Linux (PetaLinux rebuild [PC]). First `petalinux-build --sdk` for ARM compiler
- [ ] Task 4: `sobel_ip_top`
- [ ] Tasks 7-10: GUI, UDP server, real core on board, polish
  - Task 8: 1440 pixels per packet (decided). Plan and pitfalls in roadmap
