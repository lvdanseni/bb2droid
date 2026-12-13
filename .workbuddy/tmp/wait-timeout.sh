#!/bin/sh
# wait-timeout.sh - confirm the lock-wait timeout line and clean flow exit
W=/home/builder/bb2droid-ssh-wrapper
L=/var/addons/bb2droid/state/boot-run3.log
i=0
while [ $i -lt 18 ]; do
    i=$((i+1))
    sleep 10
    T=$($W "cat $L 2>/dev/null" 2>/dev/null)
    case "$T" in
        *"waited 900"*)
            echo "=== timeout line appeared (iter $i) ==="
            echo "$T" | tail -3
            exit 0
            ;;
    esac
done
echo "=== no timeout line yet ==="
$W "cat $L 2>/dev/null" 2>/dev/null | tail -3