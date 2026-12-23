#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# dms.sh arm <name> <secs> [action] | cancel <name> | status
# Dead-man switch for the router. BusyBox there has neither setsid nor nohup,
# so use start-stop-daemon and confirm the timer process is really alive.
R="ssh -n -o BatchMode=yes ${ROUTER:-root@192.168.8.1}"; F=/tmp/dms.$2
case $1 in
arm) $R "rm -f $F.cancel; printf '#!/bin/sh\nsleep $3\n[ -e $F.cancel ] || ${4:-/sbin/reboot}\nrm -f $F.sh $F.pid $F.cancel\n' >$F.sh; chmod +x $F.sh
 start-stop-daemon -S -b -m -p $F.pid -x $F.sh; sleep 1; kill -0 \$(cat $F.pid) && echo 'dead-man $2 armed: $3 s'" || { echo "DEAD-MAN NOT ARMED"; exit 1; };;
cancel) $R "touch $F.cancel; kill \$(cat $F.pid) 2>/dev/null; sleep 1; if kill -0 \$(cat $F.pid 2>/dev/null) 2>/dev/null; then echo 'dead-man $2 STILL ALIVE (cancel file set)'; else rm -f $F.sh $F.pid; echo 'dead-man $2 cancelled'; fi";;
status) $R 'ls /tmp/dms.* 2>/dev/null; ps w | grep "[d]ms\."';;
esac
