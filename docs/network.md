# Network

PC <-> Zybo over direct cable. UDP.

| | PC | Zybo |
|---|---|---|
| Port | USB-Ethernet dongle (AX88179B, USB 3) | `eth0` |
| IP | 10.10.0.1/24 | 10.10.0.10/24 |
| Link | 1000 Mbit/s | 1000 Mbit/s, full duplex |

PC setup, once:
```bash
nmcli con add type ethernet ifname <dongle> con-name zybo \
  ipv4.method manual ipv4.addresses 10.10.0.1/24 ipv4.never-default yes \
  connection.autoconnect-priority 10
nmcli con up zybo
```

## Throughput

Measured 2026-12-29. Board: `iperf3 -s`. PC: `iperf3 -c 10.10.0.10 -u -l 1000 -b <rate>`, plus `-R` or `--bidir`.

| Direction | Asked, Mbit/s | Got, Mbit/s | Packets/s | Loss |
|---|---|---|---|---|
| PC -> board | 150 | 150 | 18.8k | 0 % |
| PC -> board, max (core 1) | 300 | 300 | 37.5k | 0 % |
| board -> PC | 150 | 150 | 18.8k | 0 % |
| board -> PC, max (core 1) | 300 | 162 | 20.2k | 0 % |
| Both at once | 110 each | 110 each | 13.7k each | 0 % |
| Both at once | 125 each | 117 each | 14.6k each | 6 % |
| Both at once | 150 each | 116 each | 14.6k each | 22 % |
| **Both at once, 1472 B packets** | 127 each | 127 each | 10.8k each | **0 %** |
| Both at once, 1400 B packets | 250 each | 154 each | 13.7k each | 38 % |
| Both at once, core 0 | 125 each | 75 each | 9.4k each | 40 % |

Loss is only PC -> board. Board -> PC lost nothing.

## What it means

- Limit = board CPU, not link. iperf3 fills one core.
- Cost is mostly per packet, not per byte. Both ways at once: 13.7k packets/s without loss.
- Core 1 is much faster than core 0.
- 960x540 at 30 fps, one row per packet = 16.2k packets/s each way. Too many. About 25 fps without loss.
- 1440 pixels + 32 B header per packet = 10.8k packets/s. Works at 30 fps with 0 loss.
- iperf3 only moves packets at even pace. Real server also copies pixels, runs DMA and gets bursts. Measure again there.
