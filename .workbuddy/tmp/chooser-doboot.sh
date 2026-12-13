#!/bin/sh
# chooser-doboot.sh - show do_boot / go / set / do_set implementations
F=/home/builder/bb2droid/release-dev6/boot-chooser.sh
echo "=== do_boot ==="
awk '/^do_boot\(\)/,/^}/' "$F" | head -50
echo "=== do_set ==="
awk '/^do_set\(\)/,/^}/' "$F" | head -25