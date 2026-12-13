#!/system/bin/sh
# audiocheck-caf.sh - device-side audio path diagnostics for Q20 with the
# real CAF audio HAL. Usage (root): sh /data/local/tmp/audiocheck-caf.sh <pre|post>
# pre  = capture baseline before playback
# post = capture state after a playback attempt
echo "=== mode: $1 ==="
echo "=== vendor HAL ==="
ls -la /vendor/lib/hw/audio.primary.* 2>/dev/null
echo "=== vendor audio conf ==="
ls -la /vendor/etc/mixer_paths.xml /vendor/etc/audio_platform_info.xml /vendor/etc/primary_audio_policy_configuration.xml 2>/dev/null
echo "=== pcm devices and status ==="
for f in /proc/asound/card0/pcm*p/sub0/status /proc/asound/card0/pcm*c/sub0/status; do
    [ -e "$f" ] && echo "$f: $(cat $f 2>/dev/null)"
done
echo "=== amp state ==="
cat /sys/kernel/q20_audio/amp 2>/dev/null
echo "=== codec clock ==="
cat /sys/kernel/q20_audio/codec_clock_cycles 2>/dev/null || cat /sys/kernel/q20_audio/codec_clock 2>/dev/null
echo "=== audioserver ==="
ps -A | grep -E 'audioserver|audio' | grep -v grep
echo "=== kernel audio dmesg ==="
dmesg | grep -i -E 'msm_pcm|routing|slim|codec_clock|q20: snd|No active DSP' | tail -25
echo "=== audio HAL logcat (last 40) ==="
logcat -d -t 40 2>/dev/null | grep -iE 'audio|hal|pcm' | tail -40
echo "=== done ==="