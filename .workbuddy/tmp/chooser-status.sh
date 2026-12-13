ls /var/bb2droid/chooser/
echo ===CFG===
for f in /var/bb2droid/chooser/*.cfg /var/bb2droid/chooser/settings* /var/bb2droid/chooser/state*; do
    [ -f "$f" ] && { echo "-- $f"; cat "$f"; }
done
