#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# chaos.sh <events> [seed]: weeks of travel in an hour. Breaks things at random
# on a tunnel under full load and checks after each event that it comes back.
# Lab only: PC on the LAN, stock WireGuard peer (PEER) on the WAN side running
# iperf3 -s, reachable from here at TARGET through the tunnel.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
n=$1; RANDOM=${2:-1}; r=${ROUTER:-root@192.168.8.1}; peer=${PEER:?set PEER to your test peer, e.g. root@192.0.2.10}
wg=${WG:-fastwg0}; pwg=${PEER_WG:-wgfast}; ip=${PEER_IP:-10.99.88.2}; target=${TARGET:-192.168.8.1}
M=(-o BatchMode=yes -o ConnectTimeout=5 -o ControlMaster=auto -o ControlPath=/tmp/chaos-%C -o ControlPersist=60)
R() { timeout 60 ssh -n "${M[@]}" "$r" "$@"; }
P() { timeout 60 ssh -n "${M[@]}" "$peer" "$@"; }
stop=/tmp/chaos.stop; rm -f $stop
load() { while [ ! -e $stop ]; do iperf3 -c "$target" -t 20 "$@" >/dev/null 2>&1 </dev/null || sleep 1; done; }
finish() { touch $stop; pkill -P $$ 2>/dev/null; R "echo '$short0' > /sys/module/wireguard/parameters/outer_dev"; P "tc qdisc del dev eth0 root 2>/dev/null; wg set $pwg listen-port 51821" ; "$here/dms.sh" cancel chaos; }
short0=$(R "cat /sys/module/wireguard/parameters/outer_dev")
trap finish EXIT
bytes() { P "wg show $pwg transfer" | awk '{printf "%d", ($2 + $3) / 1000000}'; }
# iperf3 servers crash now and then, so systemd restarts them
P 'for p in 5201 5202 5203; do systemctl is-active -q lab-iperf-$p || systemd-run -q --unit=lab-iperf-$p -p Restart=always iperf3 -s -p $p; done'; mb0=$(bytes)
load -P 4 --bidir & load -P 2 -u -b 5M -l 100 --bidir -p "${PORT2:-5201}" &

events=(unplug unplug_long firewall badnet mtu recreate port shortpath flood reload bridge)
declare -A count; fails=0; worst=0; up0=$(R 'cut -d. -f1 /proc/uptime'); t0=$SECONDS
R "umask 077; wg showconf $wg > /tmp/chaos.conf; dmesg -c >/dev/null"
for ((i = 1; i <= n; i++)); do
	((i % 10 == 1)) && { "$here/dms.sh" cancel chaos >/dev/null 2>&1; "$here/dms.sh" arm chaos 1500 >/dev/null || exit 1; }
	e=${events[RANDOM % ${#events[@]}]}; s=$((RANDOM % 6 + 1)); count[$e]=$((${count[$e]:-0} + 1))
	mk="ip link add $wg type wireguard && wg setconf $wg /tmp/chaos.conf && ip addr add ${WG_ADDR:-10.99.88.1/24} dev $wg && ip link set $wg mtu 1440 up"
	case $e in
	unplug) R "ip link set eth0 down; sleep $s; ip link set eth0 up" ;;
	unplug_long) R "ip link set eth0 down; sleep $((s * 5 + 10)); ip link set eth0 up" ;;
	firewall) R 'fw4 -q restart' ;;
	badnet) P "tc qdisc replace dev eth0 root netem delay ${s}ms 3ms loss $s% duplicate 1% corrupt 1% reorder 10%; sleep $((s * 3)); tc qdisc del dev eth0 root" ;;
	mtu) R "ip link set $wg mtu $((RANDOM % 161 + 1280)); sleep $s; ip link set $wg mtu 1440" ;;
	recreate) R "ip link del $wg; $mk" ;;
	port) P "wg set $pwg listen-port $((RANDOM % 1000 + 52000)); sleep $s"; R "wg syncconf $wg /tmp/chaos.conf"; P "wg set $pwg listen-port 51821" ;;
	shortpath) R "cd /sys/module/wireguard/parameters; [ -n \"\$(cat outer_dev)\" ] && echo > outer_dev || echo eth0 > outer_dev" ;;
	bridge) R "brctl addbr brt; brctl addif brt eth0 || echo BRIDGE REFUSED; sleep $s; brctl delif brt eth0; brctl delbr brt; ip link set eth0 down; ip link set eth0 up" ;;
	flood) timeout 30 iperf3 -c "$target" -u -b 1500M -l 1300 -t $((s * 2)) --bidir -p "${PORT3:-5201}" >/dev/null 2>&1 </dev/null ;;
	reload) R "o=\$(cat /sys/module/wireguard/parameters/outer_dev); ip link del $wg; rmmod wireguard && insmod ${KO:-/tmp/wg6.ko} \${o:+outer_dev=\$o} && $mk" ;;
	esac
	# a flowtable forgets a deleted interface, and Linux 5.4 cannot add one later
	[[ $e = re* ]] && "$here/tune.sh" on "$wg" eth0
	t=$SECONDS; back=no
	while ((SECONDS - t < 60)); do R "ping -c1 -W1 -q $ip" >/dev/null 2>&1 && { back=$((SECONDS - t)); break; }; done
	set -- $(R 'cut -d. -f1 /proc/uptime; dmesg | grep -cE "Oops|BUG:|WARNING: CPU|Call trace|stall"; awk "/^SUnreclaim/{print \$2}" /proc/meminfo')
	up=${1:-0}; bad=${2:-?}
	[ "$back" = no ] && fails=$((fails + 1)) || { ((back > worst)) && worst=$back; }
	echo "$i $e back ${back}s kernel-warnings $bad slab ${3:-?}"
	((up < up0)) && { echo "ROUTER REBOOTED"; exit 1; }
	[ "$bad" = 0 ] || { R 'dmesg | tail -60'; exit 1; }
	up0=$up
done
echo "$(( ($(bytes) - mb0) / 1000 )) GB went through the tunnel"
echo "DONE $n events in $((SECONDS - t0)) s, not recovered: $fails, slowest recovery: $worst s"
for e in "${!count[@]}"; do echo -n "$e ${count[$e]}  "; done; echo
