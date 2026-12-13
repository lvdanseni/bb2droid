#!/bin/sh
# kill-flow.sh - kill every 'boot-chooser.sh boot' flow on the phone (keep serve).
# QNX side: finds pids whose /proc/<pid>/cmdline mentions "boot-chooser.sh boot"
# (serve's cmdline is "boot-chooser.sh serve" -> not matched) and kill -9 them.
echo "=== catching ==="
for d in /proc/[0-9]*; do
    p=${d#/proc/}
    c=$(cat "$d/cmdline" 2>/dev/null | tr '\0' ' ')
    case "$c" in
        *boot-chooser.sh" boot"*)
            echo "pid=$p cmd=$c"
            echo "$p"
            ;;
    esac
done > /tmp/flowlist.txt 2>/dev/null
cat /tmp/flowlist.txt
echo "=== killing ==="
while read -r p; do
    case "$p" in
        pid=*) continue ;;
    esac
    kill -9 "$p" 2>/dev/null && echo "killed $p" || echo "kill failed $p"
done < /tmp/flowlist.txt
sleep 1
echo "=== remaining ==="
left=0
for d in /proc/[0-9]*; do
    p=${d#/proc/}
    c=$(cat "$d/cmdline" 2>/dev/null | tr '\0' ' ')
    case "$c" in
        *boot-chooser.sh" boot"*) echo "STILL: pid=$p cmd=$c"; left=1 ;;
    esac
done
[ $left = 0 ] && echo "none left"
echo "=== serve alive? ==="
for d in /proc/[0-9]*; do
    p=${d#/proc/}
    c=$(cat "$d/cmdline" 2>/dev/null | tr '\0' ' ')
    case "$c" in
        *boot-chooser.sh" serve"*) echo "serve pid=$p cmd=$c" ;;
    esac
done
rm -f /proc/../var/addons/bb2droid/state/run.pid 2>/dev/null
rm -f /var/addons/bb2droid/state/run.pid /var/addons/bb2droid/state/boot-keep.log
echo "=== locks cleared ==="