#!/bin/bash
O=/home/builder/android/out/target/product/classic
echo "=== OUT-IMG-TIMES ==="
ls -la --time-style=+%m-%d_%H:%M "$O/system.img" "$O/vendor.img" 2>/dev/null
echo "=== OUT-SYSTEM-IMG-HAS-AUDIOROUTE ==="
debugfs -R "ls -l /lib" "$O/system.img" 2>/dev/null | grep -i audioroute
echo "=== REPO-MIXERPATHS-SLIMBUS ==="
grep -n 'SLIMBUS_0_RX Audio Mixer\|deep-buffer' /home/builder/bb2droid/devices/classic/android-11/device/audio/mixer_paths.xml | head -8
echo "=== UPSTREAM-MIXERPATHS-SLIMBUS ==="
cd /home/builder/bb2droid && git show up-sync/main:devices/classic/android-11/device/audio/mixer_paths.xml | grep -n 'SLIMBUS_0_RX Audio Mixer\|deep-buffer' | head -8
