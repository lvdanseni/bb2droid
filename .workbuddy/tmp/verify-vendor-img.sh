#!/bin/sh
# verify-vendor-img.sh - verify the built vendor.img carries the caf HAL and
# the three audio conf files. Run from WSL.
set -e
V=/home/builder/android/out/target/product/classic/vendor.img
echo "=== image ==="
ls -la "$V"

echo "=== primary HAL modules in /lib/hw ==="
debugfs -R 'ls /lib/hw' "$V" 2>/dev/null | grep -oE 'audio\.primary\.[a-z0-9.-]+\.so' | sort -u

echo "=== sizes ==="
for f in audio.primary.msm8960.so audio.primary.default.so; do
    printf '%-30s ' "$f"
    debugfs -R "stat /lib/hw/$f" "$V" 2>/dev/null | awk '/^Size:/{print $2}'
done

echo "=== audio conf files in /etc ==="
for x in mixer_paths.xml audio_platform_info.xml primary_audio_policy_configuration.xml; do
    printf '%-40s ' "/etc/$x"
    debugfs -R "stat /etc/$x" "$V" 2>/dev/null | awk '/^Size:/{print $2}' || echo MISSING
done

echo "=== all audio.primary entries (raw) ==="
debugfs -R 'ls /lib/hw' "$V" 2>/dev/null | grep 'audio.primary'
echo "=== done ==="