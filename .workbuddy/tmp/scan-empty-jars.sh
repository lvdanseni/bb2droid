#!/bin/bash
# Find zero-byte zip artifacts left by the killed build, and report their module dirs.
cd /home/builder/android/out
echo "=== empty .jar/.apk in common/obj ==="
find target/common/obj -name "*.jar" -size 0 2>/dev/null
find target/common/obj -name "*.apk" -size 0 2>/dev/null
echo "=== empty .jar/.apk in product obj ==="
find target/product/classic/obj -name "*.jar" -size 0 2>/dev/null
find target/product/classic/obj -name "*.apk" -size 0 2>/dev/null
echo "=== empty .vdex/.odex/.art in product ==="
find target/product/classic -name "*.vdex" -size 0 2>/dev/null | head -10
find target/product/classic -name "*.odex" -size 0 2>/dev/null | head -10
echo "=== SNAP intermediates state ==="
ls -la target/common/obj/APPS/Snap_intermediates/ 2>/dev/null | head -15
