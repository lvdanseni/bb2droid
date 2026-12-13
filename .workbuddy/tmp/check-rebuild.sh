#!/bin/bash
# Check the real state of the re-run build.
echo "=== container ==="
docker ps --format "{{.Names}} {{.Status}}" | head -2
echo "=== build procs in container ==="
docker exec bb2droid-los18-build ps aux 2>/dev/null | grep -E "soong_ui|ckati|ninja" | grep -v grep | head -5
echo "=== log state ==="
ls -la /home/builder/android/out/.build-sysimg.log 2>/dev/null
stat -c "%y" /home/builder/android/out/.build-sysimg.log 2>/dev/null
tail -3 /home/builder/android/out/.build-sysimg.log 2>/dev/null
