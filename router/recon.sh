#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Read-only check for the GL-BE3600 (BusyBox ash safe). Changes nothing.
# Run:  ssh root@192.168.8.1 "sh -s" < router/recon.sh > recon-router.txt
# Private and preshared keys are filtered out, but the output still holds public IPs,
# MAC addresses and peer public keys: read it before you share it.

s() { echo; echo "===== $*"; sh -c "$*" 2>&1; }
have() { command -v "$1" >/dev/null 2>&1 && echo "$1: yes" || echo "$1: MISSING"; }

echo "### SYSTEM"
s 'uname -a; cat /proc/version'
s 'cat /etc/glversion /etc/glproduct 2>/dev/null; cat /etc/openwrt_release'
s 'uptime; free; df -h /tmp /overlay / 2>/dev/null'
s 'for t in modinfo strings conntrack perf ethtool iperf3 tcpdump nft iptables iptables-legacy irqbalance taskset; do command -v $t >/dev/null 2>&1 && echo "$t: yes" || echo "$t: MISSING"; done'

echo; echo "### CPU"
s 'cat /proc/cpuinfo'
s 'for c in /sys/devices/system/cpu/cpu[0-9]*; do echo "$c: gov=$(cat $c/cpufreq/scaling_governor 2>/dev/null) cur=$(cat $c/cpufreq/scaling_cur_freq 2>/dev/null) min=$(cat $c/cpufreq/scaling_min_freq 2>/dev/null) max=$(cat $c/cpufreq/scaling_max_freq 2>/dev/null) avail=$(cat $c/cpufreq/scaling_available_frequencies 2>/dev/null)"; done'
s 'cat /sys/devices/system/cpu/cpuidle/current_driver 2>/dev/null; ls /sys/devices/system/cpu/cpu0/cpuidle 2>/dev/null'
s 'grep -E "^(name|driver|module|priority)" /proc/crypto | paste - - - - 2>/dev/null || grep -E "^(name|driver|priority)" /proc/crypto'

echo; echo "### KERNEL BUILD (for ABI-matching the module)"
s 'zcat /proc/config.gz | grep -E "WIREGUARD|MODVERSIONS|MODULE_UNLOAD|MODULE_SIG|PREEMPT|SMP=|NR_CPUS|KALLSYMS|NEON|KERNEL_MODE_NEON|CRYPTO_(CHACHA|POLY|LIB)|RPS|XPS|NET_FLOW_LIMIT|GRO|KASAN|KMEMLEAK|DEBUG_INFO|HZ=|NO_HZ|ARM64_(VA|PA)_BITS|ARM64_PAGE|CC_VERSION|GCC_VERSION|LD_VERSION|RANDSTRUCT|STACKPROTECTOR|CFI"'
s 'cp /proc/config.gz /tmp/kconfig-be3600.gz && ls -l /tmp/kconfig-be3600.gz'
s 'ls -l /lib/modules/$(uname -r)/ | head -5; ls /lib/modules/$(uname -r)/ | grep -iE "wireguard|ecm|nss|sfe|udp_tunnel|ip6_udp|curve|chacha|poly" '
s 'for f in /lib/modules/$(uname -r)/wireguard.ko; do grep -a -o -E "(vermagic|depends|srcversion|version|name)=[[:print:]]*" $f; done'
s 'lsmod'

echo; echo "### WIREGUARD STATE (keys hidden)"
s 'wg show all 2>/dev/null | grep -v -iE "private key|preshared"'
s 'uci show network 2>/dev/null | grep -iE "wg|wireguard" | grep -v -iE "private_key|preshared_key"'
s 'uci show wireguard 2>/dev/null | grep -v -iE "private_key|preshared_key" | head -60'
s 'ip -d link show'
s 'ip -4 addr; ip -6 addr | grep -E "inet6|mtu"'
s 'ip route show table all | head -60; ip rule'

echo; echo "### OFFLOAD / ACCELERATION (ECM, PPE, flow offload)"
s 'ls /sys/kernel/debug/ecm 2>/dev/null; for f in /sys/kernel/debug/ecm/gl_front_end_ipv4_stop /sys/kernel/debug/ecm/front_end_ipv4_stop /sys/kernel/debug/ecm/ecm_db/connection_count_simple; do [ -e $f ] && echo "$f=$(cat $f)"; done'
s 'uci show firewall | grep -iE "flow_offload|offload|defaults"'
s 'uci show glconfig 2>/dev/null | grep -iE "accel|offload|nss|ecm|sfe" '
s 'ls /etc/init.d/ | tr "\n" " "'
s 'ps w | grep -iE "irqbalance|openvpn_irq|ecm|nss|wg|gl_" | grep -v grep'
s 'cat /usr/bin/openvpn_irq 2>/dev/null | head -80'

echo; echo "### FIREWALL"
s 'nft list tables 2>/dev/null; nft list ruleset 2>/dev/null | wc -l'
s 'nft list chain inet fw4 input_wan 2>/dev/null; nft list chain inet fw4 raw_prerouting 2>/dev/null'
s 'iptables -t raw -S 2>/dev/null; iptables -S 2>/dev/null | head -40'
s 'cat /proc/sys/net/netfilter/nf_conntrack_count /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null'

echo; echo "### IRQ / SOFTIRQ / RPS"
s 'cat /proc/interrupts'
s 'for i in /proc/irq/[0-9]*; do n=${i##*/}; echo "irq $n aff=$(cat $i/smp_affinity 2>/dev/null) list=$(cat $i/smp_affinity_list 2>/dev/null) $(ls $i | grep -v -E "smp_|affinity|node|spurious" | tr "\n" " ")"; done'
s 'cat /proc/softirqs'
s 'cat /proc/net/softnet_stat'
s 'for q in /sys/class/net/*/queues/*-*; do echo "$q rps=$(cat $q/rps_cpus 2>/dev/null) xps=$(cat $q/xps_cpus 2>/dev/null) flow=$(cat $q/rps_flow_cnt 2>/dev/null)"; done'
s 'for d in /sys/class/net/*; do n=${d##*/}; echo "$n mtu=$(cat $d/mtu) txqlen=$(cat $d/tx_queue_len) driver=$(basename $(readlink $d/device/driver 2>/dev/null) 2>/dev/null) threaded=$(cat $d/threaded 2>/dev/null) gro_flush=$(cat $d/gro_flush_timeout 2>/dev/null) defer=$(cat $d/napi_defer_hard_irqs 2>/dev/null)"; done'
s 'for n in $(ls /sys/class/net); do command -v ethtool >/dev/null && { echo "--- $n"; ethtool -i $n; ethtool -k $n | grep -E "offload|scatter|checksum|gro|gso|tso"; ethtool -l $n; ethtool -g $n; } ; done'
s 'tc qdisc show'

echo; echo "### SYSCTLS"
s 'sysctl -a 2>/dev/null | grep -E "^net\.core\.(rmem|wmem|netdev_budget|netdev_max_backlog|dev_weight|busy|default_qdisc|rps|flow_limit)|^net\.ipv4\.(tcp_congestion|tcp_available_cong|udp_|tcp_rmem|tcp_wmem|ip_forward)|^net\.netfilter\.nf_conntrack_(max|count|udp)|^kernel\.(sched|timer)"'

echo; echo "### KERNEL LOG"
s 'dmesg | grep -iE "nss|edma|ppe|ecm|wireguard|wg|crypto|neon|cpu|irq" | tail -80'
s 'opkg list-installed 2>/dev/null | grep -iE "wireguard|kmod-(qca|nss|ecm)|ecm|nss|irq|perf|ethtool|iperf|conntrack"'
echo; echo "### DONE"
