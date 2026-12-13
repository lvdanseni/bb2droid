#!/bin/sh
# keep-window.sh [horizon_seconds] - keep a boot-chooser boot window open until
# the BB10 link drops (= handoff to Android started) or the horizon is reached.
# Runs entirely on the WSL side; no device-side changes beyond restarting the
# (expired/dead) boot flow, which is what the hourly manual re-open did.
W=/home/builder/bb2droid-ssh-wrapper
S=/var/addons/bb2droid/state
CH=/var/addons/bb2droid/data/boot-chooser.sh
HORIZON=${1:-14400}   # default 4 h
START=$(date +%s)
seen_pid=""
seen_at=0
while :; do
    now=$(date +%s); el=$((now - START))
    if [ $el -ge $HORIZON ]; then echo "HORIZON-REACHED after ${el}s"; break; fi
    if ! $W 'echo ok' >/dev/null 2>&1; then
        echo "LINK-GONE after ${el}s (handoff to Android likely started)"
        $W "cat $S/boot.log 2>/dev/null" 2>/dev/null | tail -5
        break
    fi
    pid=$($W "cat $S/run.pid 2>/dev/null" 2>/dev/null | tr -d '\r')
    pid=${pid%% *}
    alive=0
    if [ -n "$pid" ]; then
        if $W "[ -d /proc/$pid ] && echo A" 2>/dev/null | grep -q A; then alive=1; fi
    fi
    if [ $alive = 1 ]; then
        if [ "$pid" != "$seen_pid" ]; then seen_pid=$pid; seen_at=$now; fi
        age=$((now - seen_at))
        if [ $age -gt 4000 ]; then
            echo "flow $pid alive ${age}s (>4000) - treating as stuck, replacing"
            $W "kill -9 $pid 2>/dev/null; rm -f $S/run.pid" 2>/dev/null
            seen_pid=""
            sleep 3
            continue
        fi
        sleep 20
        continue
    fi
    # no live flow: open a new window
    echo "--- elapsed ${el}s: no live flow, opening a new window"
    $W "rm -f $S/run.pid; sh $CH boot > $S/boot-keep.log 2>&1 & sleep 6; cat $S/boot-keep.log" 2>/dev/null | tail -4
    newpid=$($W "cat $S/run.pid 2>/dev/null" 2>/dev/null | tr -d '\r' | awk '{print $1}')
    seen_pid=$newpid
    seen_at=$(date +%s)
    echo "    window pid=$seen_pid"
    sleep 30
done
echo "KEEP-DONE"