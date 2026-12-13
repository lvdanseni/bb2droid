ls /apps 2>/dev/null
echo ===VAR===
ls /var/bb2droid 2>/dev/null
echo ===FIND===
find /apps /var -name "boot-chooser*" -maxdepth 4 2>/dev/null
