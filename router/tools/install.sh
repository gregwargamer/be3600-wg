#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# install.sh <wireguard.ko> [module parameters] | --remove
# Makes the router load FastWG at each boot, through tools/fastwg.init. Takes
# effect at the next reboot. The stock module file is not modified.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); r=${ROUTER:-root@192.168.8.1}
S="ssh -o BatchMode=yes $r"
if [ "$1" = --remove ]; then
	$S -n '/etc/init.d/fastwg disable; rm -rf /etc/fastwg /etc/init.d/fastwg /etc/hotplug.d/iface/99-zz-fastwg; sync; echo "removed, reboot to get stock back"'
	exit
fi
ko=$1; shift
$S -n 'cmp /lib/modules/$(uname -r)/wireguard.ko /rom/lib/modules/$(uname -r)/wireguard.ko && mkdir -p /etc/fastwg && rm -f /etc/fastwg/pending /etc/fastwg/strikes'
scp -qO "$ko" "$r:/etc/fastwg/wireguard.ko"
scp -qO "$here/fastwg.init" "$r:/etc/init.d/fastwg"
scp -qO "$here/fastwg.hotplug" "$r:/etc/hotplug.d/iface/99-zz-fastwg"
$S -n "echo '$*' > /etc/fastwg/params; uname -rv > /etc/fastwg/kernel
sha256sum /etc/fastwg/wireguard.ko /lib/modules/\$(uname -r)/wireguard.ko > /etc/fastwg/sums
chmod 755 /etc/init.d/fastwg /etc/hotplug.d/iface/99-zz-fastwg; /etc/init.d/fastwg enable; sync; /etc/init.d/fastwg status"
[ "$(sha256sum < "$ko")" = "$($S -n 'sha256sum < /etc/fastwg/wireguard.ko')" ] && echo "copy verified, reboot to start using it"
