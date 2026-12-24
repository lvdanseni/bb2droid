#!/system/bin/sh
# ims-up: bring up user-space VoLTE (IMS IPv6 PDP on rmnet1 + imsd) on BlackBerry Classic Q20.
#
# Background (2026-12-23, dev17):
#   China Telecom 46011 leaves the modem CS-detached (QMI serving: cs=detached ps=attached),
#   so both incoming and outgoing calls must go over VoLTE. The modem's IMSS/IMSA QMI
#   services are unavailable, but the user-space SIP stack imsd registers directly over
#   the WDS IMS PDP (stored profile 2, APN ims, IPv6), and q20-ril bridges calls to it.
#
# The DMUX control-channel numbers are not stable across modem restarts / reflashes:
#   ims-up.sh probes /dev/smdcntl1..9 for the channel that answers WDS profile 2,
#   keeps that qmi-query resident (killing it stops rmnet1 packet forwarding), and picks
#   a different QMI-responsive channel for imsd's UIM session.
#
# Prerequisites: /vendor/bin/{qmi-query,imsd,ims-up.sh}, kernel q20_modem_allow=...,
# mobile data enabled (ro.com.android.mobiledata=true), /dev/smdcntl0..9 present.
#
# Run as root: sh /vendor/bin/ims-up.sh   |   status: sh /vendor/bin/ims-up.sh status

MOD=/data/local/modem
PID=$MOD/pids
ENVF=$MOD/qmi-ims.env
CTL_FILE=$MOD/ims-ctl
IMSD_CTL_FILE=$MOD/imsd-ctl
QMI=/vendor/bin/qmi-query
IMSD=/vendor/bin/imsd
[ -x "$QMI" ] || QMI=/data/local/tmp/qmi-query
[ -x "$IMSD" ] || IMSD=/data/local/tmp/imsd

# Android 11's init has no service-level stdout/stderr keywords (only "console"),
# so init cannot redirect this service's output: init dropped the lines as
# "Invalid keyword" and the log file was never created. init passes the log file
# as the first argument instead, and the script redirects itself. Plain
# redirection, not ">(tee ...)": /system/bin/sh is mksh, no process substitution.
LOGF=$1
[ "$LOGF" = "status" ] && LOGF=
if [ -n "$LOGF" ]; then
    mkdir -p "$(dirname "$LOGF")" 2>/dev/null
    exec >>"$LOGF" 2>&1
    echo "== ims-up.sh started at $(date) =="
fi
RTTAB=legacy_system

mkdir -p "$MOD" "$PID"

alive() {
    [ -f "$1" ] || return 1
    p=$(cat "$1" 2>/dev/null)
    [ -n "$p" ] && [ -d "/proc/$p" ]
}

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
    # setsid, not nohup: init kills the whole process group of a oneshot service when it
    # exits (init: "Killed 2 additional processes from a oneshot process group for
    # service 'ims-up'"), and that killed the resident qmi-query and imsd that this
    # script starts. setsid puts them in their own session and process group, out of
    # reach of that cleanup. Android's toybox has setsid (verified on the phone).
    setsid "$@" >"$lf" 2>&1 </dev/null &
    # setsid forks when it is not already a process-group leader, so $! is the
    # wrapper's pid and the command runs as its child, which init re-parents to
    # itself at once (PPID 1). The parent link is therefore gone before it can
    # be read, and alive() would check the wrong pid and report a false failure.
    # Look the daemon up by name with pidof instead; with several processes of
    # that name, the highest pid is the one just started (the probe loop kills
    # the previous one before starting the next).
    sp=$!
    _name=$(basename "$1")
    sleep 1
    cpid=$(pidof "$_name" 2>/dev/null | tr " " "\n" | sort -n | tail -1)
    [ -n "$cpid" ] || cpid=$sp
    echo "$cpid" >"$pf"
    # Leave init's service cgroup, or init kills the daemon together with the
    # script when the service ends.
    uncgroup "$cpid"
}

killpid() {
    alive "$1" || { rm -f "$1"; return 0; }
    kill "$(cat "$1")" 2>/dev/null
    sleep 1
    alive "$1" && kill -9 "$(cat "$1")" 2>/dev/null
    rm -f "$1"
}

# Kill every process with the given name, not just the one in a pid file. A stale
# pid file (setsid's wrapper pid, or a number reused after a reboot) leaves the
# old imsd holding the IMS PDP on rmnet1, and the next run then fails with
# "no control channel brought up the IMS PDP".
# Move a process out of init's service cgroup. init kills every pid in a
# service's cgroup when the service ends, whatever its process group is
# (system/core/libprocessgroup/processgroup.cpp: DoKillProcessGroupOnce reads
# the cgroup's cgroup.procs and kills every pid in it), so setsid alone does
# not save the daemons. Writing the pid to the root cgroup moves it out.
# The cpuacct controller is at /acct on this kernel (init falls back to it
# when the memory controller has no per-app group).
uncgroup() {
    for _p in ${1:-}; do
        [ -n "$_p" ] || continue
        for _cg in /acct/cgroup.procs /dev/cpuctl/cgroup.procs /dev/memcg/cgroup.procs; do
            [ -w "$_cg" ] || continue
            if echo "$_p" > "$_cg" 2>/dev/null; then
                echo "   moved pid $_p out of the service cgroup ($_cg)"
                break
            fi
        done
    done
}

killname() {
    for _n in $(ps -A 2>/dev/null | awk -v n="$1" '$NF == n { print $2 }'); do
        kill "$_n" 2>/dev/null
    done
    sleep 1
    for _n in $(ps -A 2>/dev/null | awk -v n="$1" '$NF == n { print $2 }'); do
        kill -9 "$_n" 2>/dev/null
    done
}

ctl_ready() { [ -e /dev/smdcntl1 ]; }
sim_loaded() { [ "$(getprop gsm.sim.state)" = "LOADED" ]; }

if [ "$1" = "status" ]; then
    # imsd runs with "-O 1001" and creates no unix socket, so the status client
    # cannot connect ("no_daemon"). Read the last state lines from its log.
    tail -5 "$MOD/imsd.log" 2>/dev/null
    exit 0
fi

# Wait for the modem control channels and the SIM on a cold boot.
waitfor ctl_ready x 120 || { echo "FAIL: /dev/smdcntl1 never appeared"; exit 1; }
waitfor sim_loaded x 90 || echo "WARN: SIM not reported LOADED yet"

# Mobile data must be up before the IMS PDP can be established on this carrier.
settings put global mobile_data 1
svc data enable 2>/dev/null

# A previous run's imsd holds its control channel and leaves stale IPsec state and
# policy rule 9050 (errno=17 on the next run). Flush before probing.
echo "== 0. clean up any previous imsd"
killpid "$PID/imsd.pid"
killpid "$PID/ims-call.pid"
killname imsd
killname qmi-query
ip -6 xfrm state flush 2>/dev/null
ip -6 xfrm policy flush 2>/dev/null
ip -6 route flush table 9050 2>/dev/null
while ip -6 rule del pref 9050 2>/dev/null; do :; done
sleep 2

echo "== 1. probe DMUX control channel and start IMS PDP (rmnet1, profile 2, APN ims)"
killpid "$PID/ims-call.pid"
rm -f "$ENVF" "$ENVF.stop" "$CTL_FILE" "$IMSD_CTL_FILE"
DATA_CTL=
for n in 1 2 3 4 5 6 7 8 9; do
    c="/dev/smdcntl$n"
    [ -e "$c" ] || continue
    rm -f "$ENVF"
    runbg "$PID/ims-call.pid" "$MOD/ims-call.log" \
        "$QMI" data -d "$c" -p 2 -K -i rmnet1 -o "$ENVF"
    if waitfor env_ok x 45; then
        DATA_CTL=$c
        echo "$c" > "$CTL_FILE"
        echo "   data channel=$c, env STATE=up"
        break
    fi
    killpid "$PID/ims-call.pid"
done
[ -n "$DATA_CTL" ] || { echo "FAIL: no control channel brought up the IMS PDP"; exit 1; }
# Important: keep qmi-query resident. Killing it drops rmnet1 packet forwarding
# even though the modem keeps the PDP session, and SIP REGISTER then times out.

echo "== 2. pick a different QMI channel for imsd"
IMSD_CTL=
for n in 2 1 3 4 5 6 7 8 9; do
    c="/dev/smdcntl$n"
    [ "$c" != "$DATA_CTL" ] || continue
    [ -e "$c" ] || continue
    if "$QMI" query -d "$c" -t 2000 version >/dev/null 2>&1; then
        IMSD_CTL=$c
        echo "$c" > "$IMSD_CTL_FILE"
        echo "   imsd control channel=$c"
        break
    fi
done
[ -n "$IMSD_CTL" ] || { echo "FAIL: no second QMI control channel for imsd"; exit 1; }

echo "== 3. IPv6 routes (table $RTTAB and main)"
GATEWAY6=$(sed -n 's/^GATEWAY6=//p' "$ENVF")
ADDR6=$(sed -n 's/^IPV6=//p' "$ENVF")
SUBNET6=$(echo "$ADDR6" | cut -d: -f1-4)::
if [ -z "$GATEWAY6" ] || [ -z "$SUBNET6" ]; then
    echo "   FAIL: GATEWAY6/IPV6 missing from env"; exit 1
fi

# Every run of this script asks the modem for the IMS PDP and the modem adds
# another IPv6 address to rmnet1. The old ones stay, each with its own /64
# route, so the kernel can pick one of them as the source address and the
# P-CSCF's answer then follows a route that does not lead back: the
# registration fails with "answer stage=protected status=none" although the
# P-CSCF answers a ping. Remove the addresses that are not the current one.
for _a in $(ip -6 addr show dev rmnet1 2>/dev/null | awk '/inet6 /{print $2}'); do
    case "$_a" in
        "$ADDR6"/*) continue ;;
    esac
    _p=${_a%%/*}
    ip -6 addr del "$_p" dev rmnet1 2>/dev/null && echo "   removed the stale address $_a from rmnet1"
done
ip -6 route replace "$SUBNET6/64" dev rmnet1 table "$RTTAB"
ip -6 route replace default via "$GATEWAY6" dev rmnet1 table "$RTTAB"
ip -6 route replace "$SUBNET6/64" dev rmnet1
ip -6 route replace default via "$GATEWAY6" dev rmnet1
echo "   $SUBNET6/64 via $GATEWAY6 on rmnet1"

echo "== 4. imsd (IPv6, -O 1001 so rild can connect as AID_RADIO)"
runbg "$PID/imsd.pid" "$MOD/imsd.log" \
    "$IMSD" -6 -d "$IMSD_CTL" -e "$ENVF" -i rmnet1 -u "$MOD/imsd.sock" -O 1001
sleep 3
if ! alive "$PID/imsd.pid"; then
    echo "   FAILED to start imsd, see $MOD/imsd.log"; exit 1
fi
echo "   imsd running, pid $(cat "$PID/imsd.pid")"

# imsd runs with "-O 1001" so that rild can connect as AID_RADIO; in that mode
# imsd does not create the unix socket, and "imsd -X status -u $MOD/imsd.sock"
# answers "no_daemon". Read the state from imsd.log, where imsd writes it.
n=0
while [ "$n" -lt 90 ]; do
    if grep -q 'registration state=registered' "$MOD/imsd.log" 2>/dev/null; then
        echo "== 5. VoLTE registered (data=$DATA_CTL, imsd=$IMSD_CTL)"
        exit 0
    fi
    sleep 1
    n=$((n + 1))
done
echo "== VoLTE registration did not complete in 90 s, see $MOD/imsd.log"
exit 1
