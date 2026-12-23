# FastWG for the GL.iNet GL-BE3600

A WireGuard module for this router (IPQ5312, four Cortex-A53 at 1.1 GHz, QSDK
kernel 5.4.213), written as a patch against wireguard-linux-compat
1.0.20220627. On the wire it is plain WireGuard. Results:
[RESULTS.md](RESULTS.md).

It is built for one router and one firmware. It can be loaded into RAM only, where
a reboot brings the stock module back, or be used at every boot.

## What it changes

- **Work spread over the four cores.** CPUs 0, 1 and 3 do most of the
  cryptography and CPU 2 helps when they lag. Final receive processing runs on
  CPU 3, sending on CPU 2. Large bursts are cut into runs of 8 packets, so that
  one burst does not wait for a single core.
- **Batches.** Crypto workers take up to 16 packets at a time and prefetch the
  next one.
- **Short path** (`outer_dev=eth0`). Encrypted data packets go between the
  network driver and the module without crossing the IP stack. Most of the gain
  needs it. When the device joins a bridge, as in access point mode, the module
  hands it over and takes it back afterwards.
- **Assembly for the Cortex-A53.** ChaCha20 runs four blocks in NEON and a fifth
  in the integer registers at the same time. Poly1305 multiplies 32-bit message
  words by 26-bit key limbs, from 512 bytes up. Other sizes and contexts
  where NEON is not usable take the original code.
- **The events of GL.iNet's own module** (`hotplug.c`). The firmware gives a VPN
  client its address and routes when the module announces a handshake. Without
  them, tunnels started from the router's interface never come up.
- **TCP checksum** in 64-bit words for the packets that GRO merges.

## Read this before using it

- **`outer_dev` skips the firewall for encrypted WireGuard data packets** on that
  device. Received ones must belong to a live session and come from the exact
  address already authenticated for that peer; handshakes and everything else
  still meet the firewall. Leave the parameter empty (the default) to turn it off.
- **`tune.sh on` puts the tunnel's flows in a software flowtable.** A firewall
  rule added later does not stop a connection that is already running.
- **The kernel does not check module compatibility** (`CONFIG_MODVERSIONS=n`) and
  reboots on any oops. After a firmware update, do not load a module built for
  the previous one: compare the structure offsets with the stock module again.
- **WireGuard security fixes** in GL.iNet firmware updates do not reach this
  module.
- `setsid` and `nohup` do not exist on the router. A dead-man switch written with
  them does nothing, silently. Use `tools/dms.sh`.

## Build and load

You need the QSDK 12.5 `linux-5.4` tree, configured with the router's own
`/proc/config.gz`, a wireguard-linux-compat checkout containing commit
`18fbcd6`, and `aarch64-linux-gnu-gcc-12`.

```bash
./build.sh <kernel tree> <compat checkout>         # prints the module's path
./build.sh <kernel tree> <compat checkout> debug   # runs the self-tests on load

tools/load.sh be3600-build/wireguard.ko outer_dev=eth0   # RAM only, reboots by
                                                         # itself after 180 s...
tools/dms.sh cancel load                                 # ...unless cancelled
# create the tunnel, then:
tools/tune.sh on <wg interface> eth0
```

To go back to stock, reboot the router.

## Use it at every boot

```bash
tools/install.sh be3600-build/wireguard.ko outer_dev=eth0     # then reboot
/etc/init.d/fastwg status                      # on the router
tools/install.sh --remove                      # then reboot
```

The stock module file is never replaced. The router always loads it first, and
`tools/fastwg.init` swaps it just before the network starts. It stays on stock:

- for one boot, if the previous run ended within 10 minutes, whether by a crash
  or by unplugging the router, which this hardware cannot tell apart;
- for good, after three such runs in a row (`/etc/init.d/fastwg reset` clears it);
- if the kernel, the stock module or FastWG's own file changed, as after a
  firmware update.

`tune.sh` is not part of it: it adds about 20 %, but its flowtable keeps running
connections away from firewall rules added later.

So a module that crashes costs at most one extra reboot at a time, never a loop.

## Parameters

In `/sys/module/wireguard/parameters`, changeable live. The defaults are the
measured best, except `outer_dev`, which is off.

| Parameter | Default | Effect |
|---|---|---|
| `outer_dev` | empty | device on which data packets take the short path |
| `serial_cpu` | 3 | CPU of the final receive processing |
| `tx_serial_cpu` | 2 | CPU that sends |
| `rx_crypt_mask`, `tx_crypt_mask` | 0xb | CPUs that do most of the cryptography |
| `helper_mask` | 0x4 | CPUs woken when those lag |
| `cpu_stride` | 8 | packets given to one CPU before choosing again |
| `tx_chunk` | 8 | packets of one burst encrypted by one CPU |
| `crypt_batch` | 16 | packets a worker takes at a time |
| `napi_weight` | 128 | receive budget, read when a peer is created |
| `coalesce_napi` | Y | does not schedule a receive poll that is already pending |

## Tools

- `tools/dms.sh`: dead-man switch that works on this router.
- `tools/load.sh`, `tools/tune.sh`: load in RAM, network settings.
- `tools/chaos.sh`: random faults on a loaded tunnel (lab only).
- `tools/fastwg.hotplug`: undoes the packet steering the firmware sets up for
  WireGuard, which halves download with this module. `install.sh` installs it.
- `tools/csum-check.c`: compares the checksum with a reference on random input.
