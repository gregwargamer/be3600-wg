#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# load.sh <wireguard.ko> [module parameters]: RAM-only load on the router.
# Removes the running WireGuard module: every WireGuard interface must be down.
# A reboot always brings the stock module back. Cancel the dead-man switch
# yourself once the router still answers and the tunnel works:
#   dms.sh cancel load
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); r=${ROUTER:-root@192.168.8.1}; ko=$1; shift
scp -qO "$ko" "$r:/tmp/fastwg.ko"
"$here/dms.sh" arm load 180
ssh -n -o BatchMode=yes "$r" "ip -br link show type wireguard | grep . && { echo 'WireGuard interfaces are up, stopping'; exit 1; }
rmmod wireguard 2>/dev/null
for i in 1 2 3; do insmod /tmp/fastwg.ko $* && ip link add wgt type wireguard && ip link set wgt up && ip link del wgt && rmmod wireguard && echo cycle \$i ok || exit 1; done
insmod /tmp/fastwg.ko $* && dmesg | tail -3"
