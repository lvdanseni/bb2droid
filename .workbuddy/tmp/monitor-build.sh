#!/bin/bash
# Monitor the detached build until BUILD_RC appears (max ~110 min), then print verdict.
LOG=/home/builder/android/out/.build-sysimg.log
for i in $(seq 1 110); do
    grep -q BUILD_RC "$LOG" 2>/dev/null && break
    sleep 60
done
echo ===MONITOR-DONE===
grep BUILD_RC "$LOG" 2>/dev/null || echo NO-RC-YET
tail -6 "$LOG" 2>/dev/null
