#!/bin/sh
# update-release-screenoff2.sh - refresh release-dev6 with the 0141/0142 kernel
# (panel sleep + idle downclock, new cmdline q20_screenoff=on q20_cpufreq=on).
# The vendor image and the ramdisk are unchanged (0141/0142 are kernel-only).
set -e
cd /home/builder/bb2droid

KOUT=/home/builder/bb2droid/kernel/msm8960/out/q20_android_test_defconfig
WORK=/home/builder/bb2droid/tools/release/out/work/0.1.0-dev6-dev
REL=/home/builder/bb2droid/release-dev6

echo "== kernel zImage =="
ls -la "$KOUT/zImage" || exit 1
echo "== cmdline switches in the emmc boot config =="
grep -o 'q20_screenoff=on\|q20_cpufreq=on' devices/classic/boot/development-emmc.json || {
    echo "!! boot config lacks the new switches" >&2; exit 1; }

echo "== build the boot-emmc bundle (kernel + the existing emmc ramdisk) =="
BB2DROID_BUNDLE_KERNEL="$KOUT" \
BB2DROID_BUNDLE_CONFIG=/home/builder/bb2droid/devices/classic/boot/development-emmc.json \
BB2DROID_BUNDLE_WORK="$WORK/emmc/bundle-0141" \
BB2DROID_BUNDLE_RAMDISK="$WORK/emmc/ramdisk.img" \
BB2DROID_BUNDLE_PARK=0xbff7b000 \
  sh bb10/loader/make-boot-bundle.sh 0xbfefb000
NEW="$WORK/emmc/bundle-0141/boot.bundle"
ls -la "$NEW"
grep 'BUNDLE OK' "$WORK/emmc/bundle-0141/make-boot-bundle.txt" | tail -1
echo "== the bundle's command line =="
grep -i 'cmdline\|q20_screenoff\|q20_cpufreq' "$WORK/emmc/bundle-0141/atags.txt" 2>/dev/null | head -4

echo "== swap into the release and update the manifest =="
cp "$NEW" "$REL/boot-emmc.bundle"
python3 - "$REL" <<'EOF'
import hashlib, json, sys, os
rel = sys.argv[1]
p = os.path.join(rel, 'release.json')
j = json.load(open(p))
for name in ('boot-emmc.bundle',):
    f = os.path.join(rel, name)
    data = open(f, 'rb').read()
    for a in j['assets']:
        if a['file'] == name:
            a['size'] = len(data)
            a['sha256'] = hashlib.sha256(data).hexdigest()
            print(name, a['size'], a['sha256'])
json.dump(j, open(p, 'w'), indent=1)
EOF

echo "== the installer's own verification =="
python3 installer/bb2droid verify --release release-dev6
echo "== release refreshed =="