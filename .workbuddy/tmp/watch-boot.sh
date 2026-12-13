#!/bin/sh
# watch-boot.sh <run-log-name> - watch the BB10->Android boot flow (WSL side).
# Signals: ssh probe failure (the handoff drops the BB10 link), or progress
# markers in the chooser run log. Prints the log tail at each change.
W=/home/builder/bb2droid-ssh-wrapper
RUN=$1
[ -n "$RUN" ] || { echo "usage: watch-boot.sh <run-log-name>"; exit 2; }
prev=""
i=0
while [ $i -lt 390 ]; do
    i=$((i+1))
    sleep 10
    if ! $W 'echo ok' >/dev/null 2>&1; then
        echo "LINK-GONE iter=$i"
        $W "cat /var/addons/bb2droid/state/$RUN 2>/dev/null" 2>/dev/null | tail -6
        break
    fi
    cur=$($W "cat /var/addons/bb2droid/state/$RUN 2>/dev/null" 2>/dev/null)
    if [ "$cur" != "$prev" ]; then
        prev="$cur"
        echo "--- iter $i ---"
        echo "$cur" | tail -5
    fi
    case "$cur" in
        *launch*|*handoff*|*"choice: android"*|*done*|*result*)
            echo "MARKER iter=$i"
            echo "$cur" | tail -6
            break
            ;;
    esac
done
echo "WATCHER-DONE iters=$i"