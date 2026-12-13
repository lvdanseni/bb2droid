#!/bin/bash
# 用新构建的 system.img 替换 release-dev6 的 system.img 并刷新 manifest
set -e
REL=/home/builder/bb2droid/release-dev6
OUT=/home/builder/android/out/target/product/classic
NEW="$OUT/system.img"

echo "== 1. build completed? =="
grep -q 'BUILD_RC=0' /home/builder/android/out/.build-sysimg.log || { echo "BUILD NOT OK"; exit 1; }
tail -2 /home/builder/bb2droid/.workbuddy/tmp/build-sysimg.log

echo "== 2. verify libaudioroute inside new system.img =="
debugfs -R "stat /system/lib/libaudioroute.so" "$NEW" 2>/dev/null | grep -E 'Inode|Size:' | head -2 || { echo "NO libaudioroute in new system.img"; exit 1; }

echo "== 3. verify HAL audio files still in vendor-emmc.img =="
debugfs -R "stat /lib/hw/audio.primary.msm8960.so" "$REL/vendor-emmc.img" 2>&1 | grep -E 'Inode:' | head -1

echo "== 4. backup old system.img =="
cp "$REL/system.img" "$REL/system.img.pre-caf-audio"
ls -la "$REL/system.img.pre-caf-audio"

echo "== 5. swap in new system.img =="
cp "$NEW" "$REL/system.img"

echo "== 6. refresh release.json (size+sha256) =="
python3 - << 'EOF'
import json, hashlib
rel = '/home/builder/bb2droid/release-dev6'
p = f'{rel}/system.img'
size = len(open(p,'rb').read())
h = hashlib.sha256()
with open(p,'rb') as f:
    for chunk in iter(lambda: f.read(1<<20), b''):
        h.update(chunk)
sha = h.hexdigest()
d = json.load(open(f'{rel}/release.json'))
for a in d['assets']:
    if a.get('file') == 'system.img':
        a['size'] = size
        a['sha256'] = sha
json.dump(d, open(f'{rel}/release.json','w'), indent=2)
print('system.img ->', size, sha[:16])
EOF

echo "== 7. final state =="
ls -la "$REL/system.img" "$REL/vendor-emmc.img"
echo SWAP-OK
