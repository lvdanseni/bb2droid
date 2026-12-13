ls /apps/bb2droid/
echo ===STATE-PATHS===
grep -n "STATE\|state\|armed" /apps/bb2droid/boot-chooser.sh 2>/dev/null | sed -n 1,20p
