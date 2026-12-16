#!/system/bin/sh
# ims-status: read-only check of the VoLTE bring-up state (2026-12-16 live set-up).
# Run as root on the phone:  sh /data/local/tmp/ims-status.sh

TMP=/data/local/tmp
MOD=/data/local/modem
ENVF=$MOD/qmi-ims.env
PID=$MOD/pids

alive() {
    [ -f "$1" ] || return 1
    p=$(cat "$1" 2>/dev/null)
    [ -n "$p" ] && [ -d "/proc/$p" ]
}

say() { # <ok|fail> <text>
    if [ "$1" = ok ]; then echo "[ ok ] $2"; else echo "[FAIL] $2"; fi
}

echo "== processes"
if alive "$PID/data.pid"; then say ok "qmi-query data   pid $(cat "$PID/data.pid")"
else say fail "qmi-query data not running (pidfile $PID/data.pid)"; fi
if alive "$PID/ims-call.pid"; then say ok "qmi-query ims    pid $(cat "$PID/ims-call.pid")"
else say fail "qmi-query ims not running (pidfile $PID/ims-call.pid)"; fi
if alive "$PID/imsd.pid"; then say ok "imsd             pid $(cat "$PID/imsd.pid")"
else say fail "imsd not running (pidfile $PID/imsd.pid)"; fi

echo "== interfaces"
if grep -q " rmnet0" /proc/net/route 2>/dev/null; then
    say ok "rmnet0 has an IPv4 route"
else
    say fail "rmnet0: no IPv4 route"
fi
if grep -q 'rmnet1$' /proc/net/if_inet6 2>/dev/null; then
    say ok "rmnet1 has an IPv6 address"
else
    say fail "rmnet1: no IPv6 address"
fi

echo "== IMS env ($ENVF)"
if [ -s "$ENVF" ]; then
    grep -E '^(STATE|IFACE|MODE|IPV6|PCSCF6)=' "$ENVF"
    grep -q '^PCSCF6=..' "$ENVF" && say ok "P-CSCF list present" \
        || say fail "env exists but no P-CSCF addresses"
else
    say fail "env missing or empty"
fi

echo "== registration"
"$TMP/imsd" -X status -W 8 -u "$MOD/imsd.sock" && say ok "imsd answered" \
    || say fail "imsd status query failed (daemon down or not registered)"
