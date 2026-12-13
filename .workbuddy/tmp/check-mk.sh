#!/bin/bash
A=/home/builder/android/hardware/qcom-caf/msm8960/audio/hal/Android.mk
echo "=== AUDIO-PRIMARY-MODULE-BLOCK ==="
grep -n -B4 -A22 'LOCAL_MODULE := audio.primary.msm8960' "$A" | head -45
echo "=== LIBAUDIOROUTE-CONTEXT ==="
grep -n -B8 -A4 'libaudioroute' "$A" | head -30
echo "=== LIBHW-HISTORY-AUDIOROUTE ==="
git -C /home/builder/android/hardware/libhardware log --all --oneline -- modules/audio_route 2>/dev/null | head -4
echo "=== UPSTREAM-README-LIBHW ==="
cd /home/builder/bb2droid && git show up-sync/main:android/lineage-18.1/README.md 2>/dev/null | grep -n -B2 -A6 'libhardware\|audio_route' | head -30
