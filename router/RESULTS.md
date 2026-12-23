# FastWG on the GL-BE3600

Measured on 22 December 2026. The module and how to build it:
[DETAILS.md](DETAILS.md).

## Setup

A PC on the router's LAN port and a Debian VM on its WAN side, all links at
2.5 Gbit/s. The router is the WireGuard client; the VM runs a stock WireGuard
peer. iperf3, four TCP connections, tunnel MTU 1440. "Download" is decrypted by
the router, "upload" is encrypted by it. Unless noted, the PC side is Linux in WSL2.

## TCP

Stock module against this one, loaded one after the other with the same network
settings (software flowtable, GRO off), one 7-second run each:

| Mbit/s | Stock | v12 |
|---|---|---|
| Download | 444 | **1623** |
| Upload | 712 | **1488** |
| Both at once, total | 622 | **1639** |

What each part brings, one 4-second run each. The first row is the router as sold:

| Module | Network settings | Down | Up | Both |
|---|---|---|---|---|
| Stock | factory | 487 | 553 | 555 |
| Stock | flowtable, GRO off | 472 | 647 | 624 |
| FastWG, no short path | factory | 635 | 577 | 655 |
| **FastWG, short path** | **factory** | **1296** | **1163** | **1272** |
| FastWG, short path | flowtable, GRO off | 1528 | 1394 | 1562 |

The row in bold is what `install.sh` sets up. After a reboot it gave 1308 and 1334
down, 1238 and 1093 up, 1298 and 1284 for both.

Longer comparison between development versions:

| Mbit/s | First optimized version | v9 | v12 |
|---|---|---|---|
| Download | 639 | 1668 | **1752** |
| Upload | 609 | 1353 | **1343** |
| Both at once, total | 605 | 1628 | **1633** |

- The first column was measured earlier, when WSL used an MTU of 1280, which
  costs roughly 5 to 10 %. The gap to the others is therefore a little overstated.
- v9 and v12 were loaded in turn, twice each: 8 runs each for download, 20 for
  upload, 4 for both. Download ranges do not overlap (1610-1718 and 1729-1790).
  The upload and two-way differences are within the noise.
- With the native Windows iperf3 client, v9 gave 1384 down, 1240-1350 up and
  1458 for both. The client matters as much as the router at these speeds.

## A real profile: the VPN to the home server

A VPN profile of the router, enabled the way its interface does it, v14, short
path on. The server is a stock WireGuard container on the same home network as the
router's WAN port, so this measures the router and that server, not an Internet line.
Windows iperf3 client on the cable, four connections.

| Mbit/s | Down | Up |
|---|---|---|
| Firmware's RPS setting | 493-592 | 770-817 |
| RPS off, server's local address | 741-957 | 897-1055 |
| RPS off, server's public address | 635-804 | 880-987 |
| No VPN, same server | 1335 | 2144 |

Whenever a WireGuard interface comes up, the firmware spreads packets over the CPUs
itself (RPS, script `99-wireguard-irq`). FastWG already does that, and doing it twice
costs up to 40 % of the download. `fastwg.hotplug` turns it off again.

## UDP, v12, 1372-byte payload

| Offered | Download | Upload |
|---|---|---|
| 1100 Mbit/s | 0 % lost | 0.31 % lost |
| 1300 Mbit/s | 0.004 % lost | 32 % lost |
| 1500 Mbit/s | 6.1 % lost | 18 % lost |

Upload degrades sharply once offered more than the router can encrypt.
With 64-byte payloads (v9): 129,000 packets/s down without loss, 61,000 up.

Offered about 190,000 packets of 100 bytes per second in each direction, the
router stops answering SSH for 13 to 14 seconds. The stock module does the same.

## Cryptography, cycles on the router

| | Before | v12 |
|---|---|---|
| ChaCha20, 1600 bytes | 7890 | 6356 |
| Poly1305, 1456 bytes | 2513 | 1917 |
| TCP checksum, 1400 bytes | 1424 | 346 |

"Before" for ChaCha20 is the 4.93 cycles per byte that WireGuard's own NEON code
takes on 1504 bytes, scaled to 1600. Below 512 bytes the new Poly1305 is slower
than the old one, so it is not used there.

## Correctness

- Poly1305: 100,000 random and extreme inputs against the scalar code; ChaCha20:
  5,000; checksum: 384,000. No difference.
- WireGuard's self-tests pass in the router's kernel, plus one that encrypts,
  corrupts and decrypts every length from 0 to 1600 bytes.
- 64 MiB through the tunnel in each direction: identical SHA-256.
- Three load, use and unload cycles.
- WAN cable pulled for some seconds under load: no kernel warning, and the
  tunnel re-established itself. This needed a leftover test rule (`notrack` on
  the WireGuard port) removed: with it, the reloaded firewall dropped the
  handshake replies.
- 32 minutes at full load, 36 runs in turn down, up and both, with a new key every
  2 minutes: throughput and temperature steady, kernel memory did not grow, no
  kernel warning.
- 150 random faults in 19 minutes under load (59 GB): WAN link down for up to 40
  seconds, firewall restarted, peer changing port, packet loss with corruption and
  reordering, MTU changes, UDP overload, short path switched, interface recreated,
  module reloaded. The tunnel came back every time, in 11 seconds at worst, with
  no kernel warning. Kernel memory rose once by 7 MB at the first heavy UDP
  overload, then stayed flat through the remaining 135 faults and 21 reloads.
- The final version, installed on flash, went through 90 more faults (48 GB),
  including the WAN device joining a bridge: back every time, in 9 seconds at worst.
- Cable to Wi-Fi uplink and back, three times: the tunnel followed at once to Wi-Fi
  and in 5 to 8 seconds back to the cable. Over Wi-Fi it carried 422 down, 483 up.
- A profile enabled the way the router's own switch does it: failed up to v13, which
  lacked the events the firmware waits for. With v14 it is connected in 6 seconds,
  and traffic from the LAN goes through it.
- Kill switch of that profile: server replies blocked for 2 minutes. No probe from the
  PC got out, and of the packets the PC sent around the tunnel, all 63 logged were DNS
  queries to a server on the WAN's own local network, which the firmware lets through.
  (Logging started 18 s into the block.) The tunnel was back within 3 seconds.
- A second profile, to a rented server, never connected: the server answers pings but no
  handshake, and the stock module fails there the same way. No throughput measured.
- Not tested: weeks of real use.

## Boot safety, on the router

| Test | Result |
|---|---|
| Normal reboot | FastWG loaded before the network, SSH back after 62 s |
| Real kernel panic in the first 10 minutes (the limit was 10 minutes then, 5 now) | rebooted by itself onto stock, SSH back after 79 s |
| Power lead pulled by accident, about 10 minutes after start | came back by itself on FastWG |
| Third early end in a row | stays on stock |
| Other kernel version, damaged module file | stays on stock |
| Module that does not load | back on stock at once |
| WAN device put in a bridge | refused in v12, works in v13 |

## Tried and dropped

| Idea | Result |
|---|---|
| Send and receive on the CPU that finished the packet | download 1225 instead of 1585 |
| Lock keeping the staged queue in order | no measurable gain |
| Higher priority for ksoftirqd | no gain |
| Poly1305 in the integer registers beside ChaCha20 | no net gain |

2 Gbit/s was not reached. Upload is limited by packets lost in the router's
queue before encryption (0.7 % retransmitted), not by cryptography: Poly1305
24 % faster did not move it.
