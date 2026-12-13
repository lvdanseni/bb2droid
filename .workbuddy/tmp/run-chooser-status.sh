#!/bin/bash
# Run on the WSL side: pipe the chooser-status script to the phone over SSH stdin.
exec /home/builder/bb2droid/.workbuddy/tmp/bb2droid-ssh-wrapper "sh -s" < /home/builder/bb2droid/.workbuddy/tmp/chooser-status.sh
