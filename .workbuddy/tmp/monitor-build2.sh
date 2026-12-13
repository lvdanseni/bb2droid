#!/bin/bash
# Monitor the detached build until a FRESH BUILD_RC appears (log must be newer
# than this monitor's start, so a stale BUILD_RC from a previous run is ignored).
LOG=/home/builder/android/out/.build-sysimg.log
MARKER=$(mktemp)
sleep 2
for i in $(seq 1 110); do
    if [ -f "$LOG" ]; then
        if [ "$LOG" -nt "$MARKER" ] && grep -q BUILD_RC "$LOG" 2>/dev/null; then
            break
        fi
    fi
    sleep 60
done
rm -f "$MARKER"
echo ===MONITOR-DONE===
grep BUILD_RC "$LOG" 2>/dev/null || echo NO-RC-YET
tail -6 "$LOG" 2>/dev/null
