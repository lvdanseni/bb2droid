#!/system/bin/sh
# ims-up: bring up the IMS data call (rmnet3), its IPv6 routes and imsd.
#
# Updated 2026-12-20 from the live VoLTE session:
#   - the modem takes the IMS APN (stored profile 2) on DATA8_CNTL alone
#     (/dev/smdcntl3); DATA6/7/9 control channels are rejected (error 14/204)
#   - the call data lands on DMUX channel 3 = rmnet3 (kernel patch 0204)
#   - table legacy_system is invisible to shell listings but must be
#     populated by hand with the PDP prefix and link-local gateway
#   - qmi-query must be killed once the env file is complete, otherwise
#     imsd fails to open the UIM session (EBUSY)
#   - imsd re-registers on its own when its SIP TCP connection dies, when
#     the IMS data call goes down or its address changes, and again before
#     the security associations' lifetime ends; rerun this script only
#     after a full modem reset or when the daemon itself is gone
#
# Prerequisites (verified live):
#   binaries   /data/local/tmp/{qmi-query,imsd}   (tools/ims-probe/out)
#   kernel     q20_android_test_defconfig + patch 0204 (rmnet3 on ch3)
#   mobile data rmnet0 is rild-built (data gating defaults to on since dev14)
#
# Run as root on the phone:  sh /data/local/tmp/ims-up.sh
# Optional status check:     sh /data/local/tmp/ims-up.sh status
#
# Also launched at boot by /vendor/etc/init/ims-up.rc (service ims-up,
# started on sys.boot_completed=1).  After a cold start the modem and
# SIM take tens of seconds, so the script waits for them and retries
# the whole bring-up a few times before giving up.

TMP=/data/local/tmp
MOD=/data/local/modem
ENVF=$MOD/qmi-ims.env
PID=$MOD/pids
CTL=/dev/smdcntl3
RTTAB=legacy_system

mkdir -p "$MOD" "$PID"

alive() {
    [ -f "$1" ] || return 1
    p=$(cat "$1" 2>/dev/null)
    [ -n "$p" ] && [ -d "/proc/$p" ]
}

# The interface has an IPv6 global address.
addr6() { grep -q "$1\$" /proc/net/if_inet6 2>/dev/null; }

# The env file is complete when the QMI session reports STATE=up; PCSCF6
# alone is written too early (state=starting) to prove the call is live.
env_ok() { [ -s "$ENVF" ] && grep -q '^STATE=up' "$ENVF" 2>/dev/null; }

waitfor() { # <test> <arg> <seconds>
    local n=0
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
    nohup "$@" >"$lf" 2>&1 </dev/null &
    echo $! >"$pf"
}

killpid() {
    alive "$1" || return 0
    kill "$(cat "$1")" 2>/dev/null
    sleep 1
    alive "$1" && kill -9 "$(cat "$1")" 2>/dev/null
    rm -f "$1"
}

# The QMI control channel appears late on a cold boot.
ctl_ready() { [ -e "$CTL" ]; }
# rild reports SIM readiness through this property.
sim_loaded() { [ "$(getprop gsm.sim.state)" = "LOADED" ]; }

if [ "$1" = "status" ]; then
    "$TMP/imsd" -X status -W 8 -u "$MOD/imsd.sock"
    exit $?
fi

# After a cold boot the control channel and the SIM may still be
# coming up; wait for both before the first QMI attempt.
waitfor ctl_ready x 120 || { echo "FAIL: $CTL never appeared"; exit 1; }
waitfor sim_loaded x 90 || echo "WARN: SIM not reported LOADED yet"

attempt() {
# imsd keeps the control channel open; kill it first or the fresh
# qmi-query open fails with device_open_failed.  The rild bridge
# reconnects within 5 s once imsd is back.
killpid "$PID/imsd.pid"
# A killed imsd leaves stale SAs with the old PDP address; after a
# rebuild they shadow the new ones and inbound ESP is dropped.  imsd
# recreates both states and policies at REGISTER time.
ip -6 xfrm state flush 2>/dev/null
ip -6 xfrm policy flush 2>/dev/null
# A killed imsd also leaves its policy rules and table entry (both 9050)
# behind, and the fresh run then fails with EEXIST (seen live 2026-12-21:
# even the daemon's own leftover removal missed a rule whose source was a
# stale PDP address).  Flushing here is safe: imsd is not running, and it
# recreates the rule and the entry at REGISTER time.  table 9050 is not
# the table legacy_system the routes of step 2 go into.
ip -6 route flush table 9050 2>/dev/null
while ip -6 rule del pref 9050 2>/dev/null; do :; done
sleep 3  # let the kernel release the control channel before reopening
echo "== 1. IMS data call (rmnet3, stored profile 2, DATA8_CNTL, -K PCSCF)"
rm -f "$ENVF" "$ENVF.stop"
killpid "$PID/ims-call.pid"
runbg "$PID/ims-call.pid" "$MOD/ims-call.log" \
    "$TMP/qmi-query" data -d "$CTL" -p 2 -K -i rmnet3 -o "$ENVF" -H 600
# qmi-query holds the UIM session; kill it or imsd will fail with EBUSY.
# The modem keeps the PDP session after the kill.
if waitfor env_ok x 90; then
    killpid "$PID/ims-call.pid"
    echo "   env written: $(grep '^PCSCF6=' "$ENVF")"
else
    killpid "$PID/ims-call.pid"
    echo "   TIMEOUT: env never reached STATE=up, see $MOD/ims-call.log"
    return 1
fi
waitfor addr6 rmnet3 30 || echo "   WARN: no global v6 address on rmnet3 yet"

echo "== 2. IPv6 routes (table $RTTAB, hand-populated)"
# PREFIX6 in the env is the prefix length, not a subnet; the on-link
# subnet comes from the interface address IPV6 (first four hextets /64).
GATEWAY6=$(sed -n 's/^GATEWAY6=//p' "$ENVF")
ADDR6=$(sed -n 's/^IPV6=//p' "$ENVF")
SUBNET6=$(echo "$ADDR6" | cut -d: -f1-4)::
if [ -z "$GATEWAY6" ] || [ -z "$SUBNET6" ]; then
    echo "   FAIL: GATEWAY6/IPV6 missing from env"; return 1
fi
ip -6 route replace "$SUBNET6/64" dev rmnet3 table "$RTTAB"
ip -6 route replace default via "$GATEWAY6" dev rmnet3 table "$RTTAB"
echo "   $SUBNET6/64 via $GATEWAY6 on rmnet3"

echo "== 3. imsd (IPv6)"
if alive "$PID/imsd.pid"; then
    killpid "$PID/imsd.pid"
fi
# -O 1001 (AID_RADIO): rild connects to this socket as the radio user.
# Without it imsd chowns the socket to root:root 0660 and refuses the peer,
# and the rild bridge silently retries forever (no ims routing, CS dial).
runbg "$PID/imsd.pid" "$MOD/imsd.log" \
    "$TMP/imsd" -6 -d "$CTL" -e "$ENVF" -i rmnet3 -u "$MOD/imsd.sock" -O 1001
sleep 2
if alive "$PID/imsd.pid"; then
    echo "   imsd running, pid $(cat "$PID/imsd.pid")"
else
    echo "   FAILED to start imsd, see $MOD/imsd.log"
    return 1
fi

}

t=1
while :; do
    if attempt; then
        break
    fi
    if [ "$t" -ge 3 ]; then
        echo "== giving up after $t attempts (rerun ims-up.sh or reboot)"
        exit 1
    fi
    echo "== attempt $t failed; retrying in 15 s"
    t=$((t + 1))
    sleep 15
done

echo "== 4. registration status"
"$TMP/imsd" -X status -W 8 -u "$MOD/imsd.sock"
echo "== done (logs in $MOD, pids in $PID)"
