# ims-probe: the live VoLTE runbook (Q20, 2026-12-16)

Everything in this file ran on the phone and worked. This is the record of
the first end-to-end success of the user-space IMS line (A track): mobile
data up, IMS data call up, P-CSCF received, **SIP REGISTER answered with
200 OK over IPv6 XFRM**, and **imsd holding the registration for 60 s+**.

## The success state

| Step | Result |
|---|---|
| Mobile data (A2) | rmnet0 up, IPv4 10.22.165.125/30, APN ctnet (46011) |
| IMS data call | rmnet1 up via stored profile 2 (BB10-era, carries the P-CSCF request flag), `-K` asks for the P-CSCF list |
| P-CSCF | 240e:67:e000:96::8, 240e:67:e000:44::5 (China Telecom, IPv6-only IMS) |
| Registration | ims-reg -6 → SIP 200 OK over an IPv6 XFRM SA |
| Daemon | imsd -6 registered and stable for 60 s+ (`-X status`) |

## Artifacts

`out/` (git-ignored) holds, for each program, the static ARMv7 binary, its
`.sha256` and a `.uue` (uuencode text, for uudecode on a shell without
base64):

- `ims-reg` — one-shot registration (debug, verbose)
- `ims-call` — SIP call (INVITE/RTP; media is still IPv4-only, see Constraints)
- `imsd` — the daemon: keeps the registration alive, Unix socket control

On the phone everything lives under `/data/local/tmp/`; state under
`/data/local/modem/`.

## Build

WSL `UbuntuBuild`, user `builder` (NDK r23c under `local/android-ndk-r23c/`):

```sh
PATH=/home/builder/bin:$PATH bash /home/builder/bb2droid/tools/ims-probe/build.sh
```

`bash`, not `sh` (the script uses `pipefail`). The build verifies itself:
two independent builds must be byte-identical, the result must be a static
32-bit ARM executable, and the XFRM layouts are checked against
`<linux/xfrm.h>` with `_Static_assert`.

`PATH` gets `/home/builder/bin` because the `.uue` step needs `uuencode`
(sharutils is not installed; a python3 stub lives there).

## Transfer to the phone

```sh
adb push out/imsd out/ims-reg out/ims-call /data/local/tmp/
# or, over the serial console, the .uue text:
#   cat out/imsd.uue | ... uudecode on the phone
```

Verify against `out/*.sha256` before running.

## Bring-up (automated)

Push the three scripts next to the binaries and run as root:

```sh
sh /data/local/tmp/ims-up.sh      # data call → IMS call → imsd → status
sh /data/local/tmp/ims-status.sh  # read-only health check
sh /data/local/tmp/ims-stop.sh    # stop file + kill, reverse order
```

State lives in `/data/local/modem/`: `qmi-ims.env` (the data-call env:
STATE/IFACE/IPV6/PCSCF6/...), `imsd.sock`, logs, pid files.

## Bring-up (manual — the exact live commands)

In one shell per background process (qmi-query data is a resident
process; its stdout is fully buffered, an empty log is normal — watch
`/proc/q20_modem` counters instead):

```sh
# 1. mobile data (rmnet0) — resident
/data/local/tmp/qmi-query data -d /dev/smdcntl1 -a ctnet -i rmnet0

# 2. IMS data call (rmnet1) — resident, env for imsd
/data/local/tmp/qmi-query data -d /dev/smdcntl1 -p 2 -K -i rmnet1 \
    -o /data/local/modem/qmi-ims.env -H 600

# 3. registration, one shot (verbose debug)
/data/local/tmp/ims-reg -6 -d /dev/smdcntl2 \
    -e /data/local/modem/qmi-ims.env -i rmnet1 -t 100 -v

# 4. the daemon (replaces step 3 for steady state)
/data/local/tmp/imsd -6 -d /dev/smdcntl2 \
    -e /data/local/modem/qmi-ims.env -i rmnet1 -u /data/local/modem/imsd.sock

# 5. status query (client through the socket)
/data/local/tmp/imsd -X status -W 8 -u /data/local/modem/imsd.sock
```

## Verify

- `/proc/q20_modem` — dmux/rmnet counters move during the calls
- `cat /data/local/modem/qmi-ims.env` — STATE=up, IFACE=rmnet1, IPV6= and
  PCSCF6= filled
- `ims-reg -6 ... -v` — prints the 200 OK of the REGISTER
- `imsd -X status -W 8 -u ...` — registered state while the daemon runs
- `ip addr show rmnet1` — the global IPv6 address from the env

## Stop

`touch /data/local/modem/qmi-ims.env.stop` ends the IMS data call by
itself (that is what the stop file is for); kill imsd and the plain data
call by pid, or just run `ims-stop.sh`.

## Constraints learned live (do not unlearn)

1. **China Telecom IMS is IPv6-only.** Every attempt to run the IMS data
   call or the registration over IPv4 failed. Everything IMS runs with
   `-6` and rides rmnet1's global IPv6 address.
2. **Stored profile 2** (left over from BB10) already carries the P-CSCF
   request flag. `-I` (which would modify a stored profile) is refused;
   the working form is `-p 2 -K`.
3. **200 OK without an Expires header** is normal for this P-CSCF; it
   does not mean expires=0.
4. **The fork kernel owns all ten dmux channels**, so qmi-query's `-c
   NAME` indirection is refused; the working form is `-d /dev/smdcntlN`
   (smdcntl1 = control for both data calls, smdcntl2 = imsd's QMI).
5. **qmi-query data is a resident process**; its stdout is fully
   buffered and the log stays empty. Progress is judged by
   `/proc/q20_modem` counters.
6. **ims-media.h is IPv4-only.** Registration and signalling are IPv6
   end to end (XFRM SA, SDP contact), but RTP media still assumes v4.
   Next step: the ~300–500-line RTP/SDP/INVITE v6 pass.
7. The `smdcntl` channel numbers above are this device's allocation;
   they were stable across every run, but a modem reboot can renumber
   them — `ims-status.sh` failing on a fresh boot is the first hint.
