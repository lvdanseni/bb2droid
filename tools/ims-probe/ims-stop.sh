#!/system/bin/sh
# ims-stop: shut the VoLTE bring-up down in the reverse order of ims-up.
# The IMS data call ends itself when the stop file appears; imsd and the
# plain data call are killed through their pid files.
# Run as root on the phone:  sh /data/local/tmp/ims-stop.sh

MOD=/data/local/modem
ENVF=$MOD/qmi-ims.env
PID=$MOD/pids

alive() {
    [ -f "$1" ] || return 1
    p=$(cat "$1" 2>/dev/null)
    [ -n "$p" ] && [ -d "/proc/$p" ]
}

killpid() {
    alive "$1" || return 0
    kill "$(cat "$1")" 2>/dev/null
    sleep 1
    alive "$1" && kill -9 "$(cat "$1")" 2>/dev/null
    rm -f "$1"
}

echo "== 1. imsd"
killpid "$PID/imsd.pid"

echo "== 2. IMS data call (stop file)"
if [ -f "$PID/ims-call.pid" ]; then
    touch "$ENVF.stop"
    # qmi-query notices the stop file within a few seconds and closes the call.
    n=0
    while [ "$n" -lt 10 ] && alive "$PID/ims-call.pid"; do
        sleep 1
        n=$((n + 1))
    done
    killpid "$PID/ims-call.pid"
fi

echo "== 3. mobile data"
killpid "$PID/data.pid"

echo "== stopped (env and logs kept in $MOD)"
