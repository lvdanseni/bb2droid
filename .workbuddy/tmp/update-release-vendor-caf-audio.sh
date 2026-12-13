#!/bin/sh
# update-release-vendor-caf-audio.sh - refresh release-dev6 with the real CAF
# audio HAL (audio.primary.msm8960.so) replacing the AOSP stub, storage flavour
# emmc. Kernel bundle (0143) untouched.
set -e
cd /home/builder/bb2droid

BUILDLOG=/home/builder/bb2droid/.workbuddy/tmp/build-caf-audio.log
VIMG=/home/builder/android/out/target/product/classic/vendor.img
REL=/home/builder/bb2droid/release-dev6

echo "== build log verdict =="
tail -3 "$BUILDLOG"
grep -q 'build completed successfully' "$BUILDLOG" || {
    echo "!! build did not complete successfully" >&2; exit 1; }

echo "== built vendor.img =="
ls -la "$VIMG"

echo "== verify the real HAL inside vendor.img =="
HWLS=$(debugfs -R 'ls /lib/hw' "$VIMG" 2>/dev/null)
echo "$HWLS" | grep -q 'audio\.primary\.msm8960\.so' || {
    echo "!! audio.primary.msm8960.so missing from vendor.img" >&2; exit 1; }
echo "$HWLS" | grep 'audio\.primary' | sed 's/^/    /'
for x in mixer_paths.xml audio_platform_info.xml primary_audio_policy_configuration.xml; do
    if ! debugfs -R "stat /etc/$x" "$VIMG" >/dev/null 2>&1; then
        echo "!! /etc/$x missing from vendor.img" >&2; exit 1
    fi
    echo "    /etc/$x ok"
done

echo "== backup the stub vendor image =="
if [ ! -f "$REL/vendor-emmc.img.stub-hal" ]; then
    cp "$REL/vendor-emmc.img" "$REL/vendor-emmc.img.stub-hal"
fi
ls -la "$REL/vendor-emmc.img.stub-hal"

echo "== swap into the release and update the manifest =="
cp "$VIMG" "$REL/vendor-emmc.img"
python3 - "$REL" <<'EOF'
import hashlib, json, sys, os
rel = sys.argv[1]
p = os.path.join(rel, 'release.json')
j = json.load(open(p))
data = open(os.path.join(rel, 'vendor-emmc.img'), 'rb').read()
for a in j['assets']:
    if a['file'] == 'vendor-emmc.img':
        a['size'] = len(data)
        a['sha256'] = hashlib.sha256(data).hexdigest()
        print('vendor-emmc.img', a['size'], a['sha256'])
json.dump(j, open(p, 'w'), indent=1)
EOF
echo "== release refreshed =="