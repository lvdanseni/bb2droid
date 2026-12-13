#!/bin/sh
cd /home/builder/bb2droid || exit 1
echo "=== FETCH via ghproxy ==="
timeout 300 git fetch --no-tags https://ghproxy.net/https://github.com/giannoccarol/bb2droid '+refs/heads/*:refs/remotes/up-sync/*' > /tmp/fetch.log 2>&1
echo "FETCH-RC=$?"
tail -4 /tmp/fetch.log
echo "=== REMOTE BRANCHES ==="
git branch -r | grep up-sync | head -10
echo "=== DEFAULT HEAD ==="
timeout 60 git ls-remote --symref https://ghproxy.net/https://github.com/giannoccarol/bb2droid HEAD 2>&1 | head -3
