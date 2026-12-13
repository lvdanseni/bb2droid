#!/bin/sh
# chooser-usage.sh - dump boot-chooser.sh subcommand dispatch + rehearsal logic
F=/home/builder/bb2droid/release-dev6/boot-chooser.sh
echo "=== usage text ==="
grep -n -A22 'usage()' "$F" | head -40
echo "=== subcommand dispatch ==="
grep -nE '^\s*(start|boot|now|rehears\w*|set|disable|status|arm)\b' "$F" | head -25
echo "=== rehearsal mentions ==="
grep -n 'rehears' "$F" | head -12