#!/bin/sh
# verify-vendor-img2.sh - sizes of caf HAL + audio conf files inside vendor.img
V=/home/builder/android/out/target/product/classic/vendor.img
show_size() {
    debugfs -R "stat $1" "$V" 2>/dev/null | grep 'Size:' | sed 's/.*Size:[[:space:]]*//'
}
echo "audio.primary.msm8960.so  $(show_size /lib/hw/audio.primary.msm8960.so)"
echo "audio.primary.default.so  $(show_size /lib/hw/audio.primary.default.so)"
for x in mixer_paths.xml audio_platform_info.xml primary_audio_policy_configuration.xml; do
    echo "/etc/$x  $(show_size /etc/$x)"
done