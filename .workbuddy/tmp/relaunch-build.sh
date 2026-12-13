#!/bin/bash
# Relaunch the systemimage+vendorimage build, detached from the Windows console.
LOG=/home/builder/bb2droid/.workbuddy/tmp/build-sysimg.log
BB2DROID_LOS18_TREE=/home/builder/android bash /home/builder/bb2droid/android/lineage-18.1/run.sh 'cd /lineage && source build/envsetup.sh && lunch lineage_classic-userdebug && export BB2DROID_FLAVOUR=dev Q20_AUDIO_HAL=caf Q20_STORAGE=emmc && m systemimage vendorimage' > "$LOG" 2>&1
echo "BUILD_RC=$?" >> "$LOG"
