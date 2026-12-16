#!/system/bin/sh
# ims-up: bring up mobile data (rmnet0), the IMS data call (rmnet1) and imsd.
#
# Solidified 2026-12-16 from the live Q20 session: China Telecom (46011),
# IPv6-only IMS, the BB10-era stored profile 2 carries the P-CSCF request
# flag, so the call is opened with -p 2 -K and imsd runs with -6.
#
# Prerequisites (all verified live):
#   binaries   /data/local/tmp/{qmi-query,imsd}        (tools/ims-probe/out/, tools/modem-sim)
#   kernel     CONFIG_Q20_MODEM=y, q20_modem_allow contains ims
#   APN        ctnet inserted and set preferred (rild data path, rmnet0)
#   channels   smdcntl1 = QMI control (both data calls), smdcntl2 = imsd's QMI
#
# Run as root on the phone:  sh /data/local/tmp/ims-up.sh

TMP=/data/local/tmp
MOD=/data/local/modem
ENVF=$MOD/qmi-ims.env
PID=$MOD/pids
CTL=/dev/smdcntl1
IMSCTL=/dev/smdcntl2

mkdir -p "$MOD" "$PID"

alive() {
    [ -f "$1" ] || return 1
    p=$(cat "$1" 2>/dev/null)
    [ -n "$p" ] && [ -d "/proc/$p" ]
}

# The interface has a route (v4) / an address (v6).
addr4() { grep -q " $1" /proc/net/route 2>/dev/null; }
addr6() { grep -q "$1\$" /proc/net/if_inet6 2>/dev/null; }

# The IMS env file has been written and carries the P-CSCF list.
env_ok() { [ -s "$ENVF" ] && grep -q '^PCSCF6=' "$ENVF" 2>/dev/null; }

waitfor() { # <test> <arg> <seconds>
    n=0
    while [ "$n" -lt "$3" ]; do
        "$1" "$2" && return 0
        sleep 1
        n=$((n + 1))
    done
    return 1
}

runbg() { # <pidfile> <logfile> <command...>
    pf=$1; shift
    lf=$1; shift
    rm -f "$lf"
    nohup "$@" >"$lf" 2>&1 &
    echo $! >"$pf"
}

killpid() {
    alive "$1" || return 0
    kill "$(cat "$1")" 2>/dev/null
    sleep 1
    alive "$1" && kill -9 "$(cat "$1")" 2>/dev/null
    rm -f "$1"
}

echo "== 1. mobile data (rmnet0, apn ctnet)"
if addr4 rmnet0; then
    echo "   rmnet0 already up"
else
    killpid "$PID/data.pid"
    runbg "$PID/data.pid" "$MOD/data.log" \
        "$TMP/qmi-query" data -d "$CTL" -a ctnet -i rmnet0
    if waitfor addr4 rmnet0 30; then
        echo "   rmnet0 up"
    else
        echo "   TIMEOUT: no route on rmnet0, see $MOD/data.log"
    fi
fi

echo "== 2. IMS data call (rmnet1, stored profile 2, -K PCSCF request)"
rm -f "$ENVF" "$ENVF.stop"
if addr6 rmnet1; then
    echo "   rmnet1 already has an address; restarting the call anyway for a fresh env"
fi
killpid "$PID/ims-call.pid"
runbg "$PID/ims-call.pid" "$MOD/ims-call.log" \
    "$TMP/qmi-query" data -d "$CTL" -p 2 -K -i rmnet1 -o "$ENVF" -H 600
if waitfor env_ok 60; then
    echo "   env written: $(grep '^PCSCF6=' "$ENVF")"
else
    echo "   TIMEOUT: no env/PCSCF6, see $MOD/ims-call.log"
    exit 1
fi

echo "== 3. imsd (IPv6)"
if alive "$PID/imsd.pid"; then
    killpid "$PID/imsd.pid"
fi
runbg "$PID/imsd.pid" "$MOD/imsd.log" \
    "$TMP/imsd" -6 -d "$IMSCTL" -e "$ENVF" -i rmnet1 -u "$MOD/imsd.sock"
sleep 2
if alive "$PID/imsd.pid"; then
    echo "   imsd running, pid $(cat "$PID/imsd.pid")"
else
    echo "   FAILED to start imsd, see $MOD/imsd.log"
    exit 1
fi

echo "== 4. registration status"
"$TMP/imsd" -X status -W 8 -u "$MOD/imsd.sock"
echo "== done (logs in $MOD, pids in $PID)"
