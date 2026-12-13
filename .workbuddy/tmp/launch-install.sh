#!/bin/bash
# Non-interactive install of release-dev6 (new caf system.img) to phone emmc
# dev flavour needs DEV_PHRASE on stdin; feed it several times to cover any repeat prompts
export BB2DROID_SSH=/home/builder/bb2droid/.workbuddy/tmp/bb2droid-ssh-wrapper
PHRASE='open to anyone with a cable'
LOG=/home/builder/bb2droid/.workbuddy/tmp/install-sys-caf.log

{
  printf '%s\n%s\n%s\n' "$PHRASE" "$PHRASE" "$PHRASE" | \
  python3 /home/builder/bb2droid/installer/bb2droid install \
    --release /home/builder/bb2droid/release-dev6 \
    --flavour dev --storage emmc
  echo "INSTALL_RC=$?"
} > "$LOG" 2>&1
