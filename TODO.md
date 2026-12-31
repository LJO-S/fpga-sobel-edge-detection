# TODO

Done:
- Task 1: model
- Task 2: `sobel_core` bit-exact in sim
- Task 3: post-proc, blur, 8-dir. Core honours whole `Config`, all 8 combos of kernel, blur and out_fmt bit-exact. Cycles = `beats + 3W + 3 + 15`. WNS 1.96 ns at 125 MHz
- Task 4: `sobel_top` (regs + core), tested over AXI-Lite and AXI-Stream. Must stay VHDL-93, Vivado block design rejects 2008 top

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

## Later
- [ ] Task 6: DMA loopback from Linux (PetaLinux rebuild [PC]). First `petalinux-build --sdk` for ARM compiler
- [ ] Tasks 7-10: GUI, UDP server, real core on board, polish
  - Task 8: 1440 pixels per packet (decided). Plan and pitfalls in roadmap
