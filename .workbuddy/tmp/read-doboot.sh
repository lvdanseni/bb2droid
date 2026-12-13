#!/bin/sh
# Read the full do_boot implementation from the release copy of boot-chooser.sh
F=/home/builder/bb2droid/release-dev6/boot-chooser.sh
[ -f "$F" ] || F=/home/builder/bb2droid/release-dev6/boot-chooser.sh
echo "=== file: $F ==="
grep -n 'do_boot' "$F" | head -5
echo "=== extraction ==="
awk '/^do_boot\(\)/,/^}/' "$F" | head -120