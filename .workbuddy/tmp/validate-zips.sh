#!/bin/bash
# Count and validate zip-family files modified in the kill window (11:00-11:03 local).
cd /home/builder/android/out
echo "=== count modified 11:00-11:03 ==="
find target/common/obj target/product/classic/obj -newermt "2026-12-13 11:00" ! -newermt "2026-12-13 11:03" -type f \( -name "*.jar" -o -name "*.apk" \) 2>/dev/null > /tmp/kill-window-zips.txt
wc -l < /tmp/kill-window-zips.txt
echo "=== validate each with unzip -t (collect failures) ==="
fail=0
while IFS= read -r f; do
    if ! unzip -tqq "$f" >/dev/null 2>&1; then
        echo "CORRUPT: $f"
        fail=$((fail+1))
    fi
done < /tmp/kill-window-zips.txt
echo "corrupt-count=$fail"
