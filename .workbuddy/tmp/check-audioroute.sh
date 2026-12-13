#!/bin/bash
# 检查 vendor.img 与源树中的 libaudioroute
V=/home/builder/android/out/target/product/classic/vendor.img
echo "=== VENDOR-IMG-LIBAUDIOROUTE ==="
debugfs -R "ls -l /lib" "$V" 2>/dev/null | grep -i audioroute
debugfs -R "ls -l /lib64" "$V" 2>/dev/null | grep -i audioroute
echo "=== DEVICE-CHECK ==="
adb_not_available_here=1
echo "=== SOURCE-TREE-FIND ==="
find /home/builder/android/hardware/libhardware -iname '*audio_route*' 2>/dev/null | head -5
find /home/builder/android/hardware/qcom-caf/msm8960/audio -iname '*audio_route*' -o -iname '*audioroute*' 2>/dev/null | head -8
echo "=== OUT-TREE ==="
ls -la /home/builder/android/out/soong/.intermediates/hardware/libhardware/libaudioroute 2>/dev/null | head -4
find /home/builder/android/out/soong/.intermediates -maxdepth 3 -name 'libaudioroute*' 2>/dev/null | head -5
echo "=== OUT-VENDOR-LIBS ==="
ls /home/builder/android/out/target/product/classic/vendor/lib/libaudioroute.so /home/builder/android/out/target/product/classic/vendor/lib64/libaudioroute.so 2>&1 | head -4
