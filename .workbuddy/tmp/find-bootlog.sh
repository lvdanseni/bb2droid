#!/bin/bash
ls -R /var/addons/bb2droid/data 2>/dev/null | head -40
echo "=== find boot.log ==="
find /var/addons/bb2droid -name "boot.log" 2>/dev/null
find /var/bb2droid -name "boot.log" 2>/dev/null
