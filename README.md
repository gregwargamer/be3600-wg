# be3600-wg

**WireGuard two to three times faster on the GL.iNet GL-BE3600 (Slate 7)** travel router, by making better use of its four small ARM cores.

This is what I managed to get on my router: the code, the numbers, and how to try it. **No result is guaranteed.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/speed-dark.svg">
  <img alt="WireGuard speed on the GL-BE3600: 428 to 1227 Mbit/s for downloads and 399 to 1072 for uploads, with four connections" src="assets/speed-light.svg">
</picture>

## What's here

| Part | What it is | State |
|---|---|---|
| [router/be3600.patch](router/be3600.patch) | Faster WireGuard module for the router | Runs on my GL-BE3600, firmware 4.10.3 |
| [router/tools](router/tools) | Load, install and undo it safely | Tested on the router |
| [router/recon.sh](router/recon.sh) | Lists what matters on your router: CPU, interrupts, WireGuard, firewall | Tested on the router |

It still speaks normal WireGuard: same protocol, same encryption. Nothing to change at the other end of the tunnel.

## Router numbers

Measured on the GL-BE3600 on 23 December 2026, in Mbit/s. A Mac on the LAN port, a Linux VM with the stock WireGuard module on the WAN side, both router ports linked at 2.5 Gbit/s. iperf3, 7 to 13 seconds per run, tunnel MTU 1420. Only the router's module and settings change.

| TCP | Original module | FastWG | FastWG + `tune.sh` settings |
|---|---:|---:|---:|
| Download, 4 connections | 428 | **1227** | 1473 |
| Upload, 4 connections | 399 | **1072** | 1069 |
| Download, 1 connection | 430 | **1219** | 1456 |
| Upload, 1 connection | 399 | **890** (676-1117) | 1124 (988-1260) |

Medians of 3 runs, except the last column: average of 2. Without any tunnel, the same path carried 1330 up and 1860 down with one connection.

- **UDP needs `tune.sh`.** With its settings, one 823 Mbit/s stream of large packets passed with 0.01 % lost or less. Without them, one core fills up and a single UDP stream is hardly faster than with the original module.
- These are speeds on a local network. Your Internet line or VPN server may well be the limit.
- An earlier, longer series with a PC gave 1623 down and 1488 up with the tuning. It also covers crashes, faults and boot safety: [router/RESULTS.md](router/RESULTS.md).

## What I learned about the router

Read from a GL-BE3600 on firmware 4.10.3:

| Part | Value |
|---|---|
| CPU | 4 Cortex-A53-class cores, fixed at 1.1 GHz |
| System | OpenWrt 23.05-SNAPSHOT, `ipq53xx/generic`, kernel 5.4.213 with Qualcomm changes |
| WireGuard | `wireguard-linux-compat` 1.0.20220627, already with fast ARM (NEON) encryption |
| Hardware encryption | None usable for WireGuard |
| Network interrupts | Already spread over the four cores |

**What the module does:** it spreads the work over the four cores in batches, uses encryption code written for these cores, and can take a short path between the network driver and WireGuard. Details and settings: [router/DETAILS.md](router/DETAILS.md).

## Try it

### 1. Look at your router

This changes no settings. It only writes a copy of the kernel configuration to `/tmp`, which is in RAM.

```bash
git clone https://github.com/gregwargamer/be3600-wg
cd be3600-wg
ssh root@192.168.8.1 'sh -s' < router/recon.sh > recon-router.txt
```

Private keys are left out, but the file has your public IP, MAC addresses and peers. Don't post it as it is.

### 2. Build the router module

> [!WARNING]
> From here on you can crash the router. The module fits one firmware kernel only, and the router does not check: a module built for another one can load and then corrupt memory.

You need the QSDK 12.5 `linux-5.4` source, configured with your router's own `/proc/config.gz`, and `aarch64-linux-gnu-gcc-12`.

```bash
git clone https://git.zx2c4.com/wireguard-linux-compat
router/build.sh <kernel tree> wireguard-linux-compat
```

Compare the structure offsets with the router's own `wireguard.ko` before you load it. Connect by cable, and keep a settings backup and the firmware for your model from [dl.gl-inet.com](https://dl.gl-inet.com/).

### 3. Load it

The tools log in with an SSH key, and every WireGuard tunnel must be off. First in RAM only, where a reboot brings the original back:

```bash
router/tools/load.sh be3600-build/wireguard.ko outer_dev=eth0   # reboots by itself after 180 s...
router/tools/dms.sh cancel load                                 # ...unless you cancel
```

If it works well, use it at every boot:

```bash
router/tools/install.sh be3600-build/wireguard.ko outer_dev=eth0   # then reboot
router/tools/install.sh --remove                                   # to undo, then reboot
```

The original module file is never replaced. If the router stops within 10 minutes of starting, by a crash **or just by being unplugged**, the next boot uses the original module once. Check with `/etc/init.d/fastwg status` on the router.

Two things to know:

- **`outer_dev=eth0` skips the firewall for encrypted WireGuard data packets** on that port. Handshakes and everything else still go through it. Most of the gain needs it.
- **`tune.sh` keeps running connections away from firewall rules you add later.** It is optional and not set up by `install.sh`.

To apply the `tune.sh` settings by themselves whenever a tunnel comes up:

```bash
scp -O router/tools/fastwg-tune.hotplug root@192.168.8.1:/etc/hotplug.d/iface/99-zzz-fastwg-tune
ssh root@192.168.8.1 chmod 755 /etc/hotplug.d/iface/99-zzz-fastwg-tune
```

## Before you rely on it

This is experimental kernel code, written largely with AI coding agents and without an independent security audit. While it is loaded, you don't get the WireGuard security fixes of GL.iNet's firmware updates.

## Credits and license

Based on:

- [wireguard-linux-compat](https://git.zx2c4.com/wireguard-linux-compat/), by Jason A. Donenfeld and contributors: the version the router uses

It is under the GNU GPL, version 2, and so is everything here: see [LICENSE](LICENSE). A few encryption files keep the "GPL-2.0 OR MIT" notice of the WireGuard code they belong with. The patch shows exactly what was changed.

This is an independent project, not affiliated with or endorsed by GL.iNet or the WireGuard project. "WireGuard" is a registered trademark of Jason A. Donenfeld. Please don't report problems with this version to them.
