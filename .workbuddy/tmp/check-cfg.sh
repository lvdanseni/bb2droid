#!/bin/sh
# Check how unlock_wait_s is configured and what keys cfg_set accepts
F=/home/builder/bb2droid/release-dev6/boot-chooser.sh
echo "=== UNLOCK_WAIT_S refs ==="
grep -n 'UNLOCK_WAIT_S' "$F" | head -8
echo "=== load_cfg unlock line ==="
grep -n 'unlock_wait' "$F" | head -8
echo "=== cfg_set allowed keys ==="
awk '/^cfg_set\(\)/,/^}/' "$F" | head -40
echo "=== cfg file location ==="
grep -nE '^CFG=|^CFG=' "$F" | head -4
grep -n 'CFG=' "$F" | head -6