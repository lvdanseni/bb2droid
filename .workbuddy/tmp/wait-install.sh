#!/bin/sh
# wait-install.sh - wait for the installer to finish (bounded ~6 min), show tail
LOG=/home/builder/bb2droid/.workbuddy/tmp/install-caf-audio.log
i=0
while [ $i -lt 24 ]; do
    if grep -q INSTALL_RC "$LOG" 2>/dev/null; then
        break
    fi
    i=$((i+1))
    sleep 15
done
echo "=== waited $((i*15))s ==="
tail -n 25 "$LOG"