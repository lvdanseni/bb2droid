#!/bin/bash
# Delete the 5 corrupt zips and all zero-byte vdex/odex, then report.
cd /home/builder/android/out
echo "=== deleting corrupt zips ==="
for f in \
  target/common/obj/APPS/Snap_intermediates/classes.jar \
  target/common/obj/APPS/LiveWallpapersPicker_intermediates/package-export.apk \
  target/product/classic/obj/APPS/PackageInstaller_intermediates/package.apk \
  target/product/classic/obj/APPS/SettingsProvider_intermediates/package.apk \
  target/product/classic/obj/APPS/DeskClock_intermediates/package.apk ; do
  rm -f "$f" && echo "deleted: $f"
done
echo "=== deleting zero-byte vdex/odex/art ==="
find target/product/classic -type f \( -name "*.vdex" -o -name "*.odex" -o -name "*.art" \) -size 0 2>/dev/null > /tmp/empty-oat.txt
wc -l < /tmp/empty-oat.txt
while IFS= read -r f; do rm -f "$f"; done < /tmp/empty-oat.txt
echo "=== also check zero-byte dex inside intermediates ==="
find target/common/obj -type f -name "*.dex" -size 0 2>/dev/null
find target/product/classic/obj -type f -name "*.dex" -size 0 2>/dev/null
echo CLEAN-DONE
