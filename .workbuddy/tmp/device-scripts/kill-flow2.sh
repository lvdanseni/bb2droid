#!/bin/sh
# kill-flow2.sh - run on the PHONE via: ssh ... 'sh -s' < this-file
# Kills every 'boot-chooser.sh boot' flow. The remote shell strips NULs in
# command substitution, so cmdlines read as "sh/.../boot-chooser.shboot"
# (serve reads "...boot-chooser.shserve" -> never matched).
echo "=== enumeration ==="
matches=""
for d in /proc/[0-9]*; do
    c=$(cat "$d/cmdline" 2>/dev/null)
    case "$c" in
        *boot-chooser.shboot*)
            p=${d#/proc/}
            echo "MATCH pid=$p cmd=$c"
            matches="$matches $p"
            ;;
    esac
done
echo "=== killing ==="
for p in $matches; do
    kill -9 "$p" 2>/dev/null && echo "killed $p" || echo "kill FAILED $p"
done
sleep 1
echo "=== recheck ==="
n=0
for d in /proc/[0-9]*; do
    c=$(cat "$d/cmdline" 2>/dev/null)
    case "$c" in
        *boot-chooser.shboot*) echo "STILL pid=${d#/proc/}"; n=1 ;;
    esac
done
[ "$n" = 0 ] && echo "all boot flows gone"
echo "=== serve check ==="
for d in /proc/[0-9]*; do
    c=$(cat "$d/cmdline" 2>/dev/null)
    case "$c" in
        *boot-chooser.shserve*) echo "serve alive pid=${d#/proc/}" ;;
    esac
done
rm -f /var/addons/bb2droid/state/run.pid
rm -f /var/addons/bb2droid/state/boot-keep.log
echo "=== locks cleared ==="