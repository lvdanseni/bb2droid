#!/bin/bash
tail -40 /var/addons/bb2droid/data/state/boot.log 2>/dev/null || cat /var/addons/bb2droid/data/boot.log 2>/dev/null || echo NO-BOOTLOG
echo "=== serve proc ==="
ps -eo pid,args | grep -i chooser | grep -v grep
