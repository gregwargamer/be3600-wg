#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# tune.sh on|off <wg interface> [wan device]: RAM-only settings used with the module.
# on: forwarded TCP/UDP flows of the tunnel skip netfilter after 40 packets
# (software flowtable), and the WAN device uses the driver's list receive path.
# Flows in a flowtable no longer meet later firewall rules: a rule added
# afterwards does not stop a connection that is already running.
set -euo pipefail
r=${ROUTER:-root@192.168.8.1}; wg=$2; wan=${3:-eth0}
if [ "$1" = off ]; then
	ssh -n "$r" "nft delete table inet fastwg_ft 2>/dev/null; ethtool -K $wan gro on"
	exit
fi
ssh "$r" "ethtool -K $wan gro off; nft delete table inet fastwg_ft 2>/dev/null; nft -f -" <<N
table inet fastwg_ft {
	flowtable ft { hook ingress priority 0; devices = { $wg, br-lan }; }
	chain offl {
		type filter hook forward priority 10; policy accept;
		meta l4proto { tcp, udp } oifname "$wg" ct packets > 40 flow add @ft
		meta l4proto { tcp, udp } iifname "$wg" ct packets > 40 flow add @ft
	}
}
N
