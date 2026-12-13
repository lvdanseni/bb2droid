#!/bin/bash
tail -12 /var/addons/bb2droid/data/state/run.log 2>/dev/null
echo "=== attempt ==="
cat /var/addons/bb2droid/data/state/attempt 2>/dev/null
echo
echo "=== serve alive? ==="
ps -eo pid,args 2>/dev/null | grep -c "[b]oot-chooser" || true
