<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright The bb2droid Authors -->

# Standby: what the phone spends, what was measured, what is fixed and what is still open

Date: 2026-12-28 and 2026-12-29. Phone: SQC100-4 (China Telecom 46011), dev flavour, system and vendor
on the microSD card, kernel `3.4.113-q20+` from `kernel/msm8960`.

The goal this page serves: ten hours of standby with ten per cent of the battery gone.

## How the numbers were taken

Everything below comes from the phone itself:

| What | Where |
| --- | --- |
| the battery's own current, once a minute | the kernel log: `dmesg \| grep healthd` (`healthd: battery l=… v=… c=…`) |
| the charge that is gone, as Android accounts it | `dumpsys batterystats --charged` (`Discharge:`, `Screen on:`, `Device light doze discharge:`) |
| remaining charge in mAh, cell voltage | `/proc/q20_batt` (`gauge-decoded:` line) |
| who wakes the phone, and for how long | `/sys/kernel/debug/wakeup_sources` |
| screen state as the framework sees it | `dumpsys display` (`mActualState`), `dumpsys power` (`mWakefulness`) |
| why the screen lights up | `logcat`, `PowerManagerService: Waking up ... reason=` |
| CPU frequency, idle, suspend | `/proc/q20_cpufreq`, `/proc/q20_idle`, `/sys/kernel/q20_suspend/last` |

**One rule for every number here: the phone has to be on the battery.** With the cable in, the charger is
in its constant current mode (`iusb=500mA`) and the gauge reads the *charge* current: about 400 mA whatever
the phone draws, so a change of the phone's own load does not show up in it at all. A drain measured with the
cable plugged in measures the charger, not the phone. The kernel's minute-by-minute log is the record that
can be read afterwards.

This was measured the wrong way twice, and both times it gave a wrong answer:

- on 2026-12-28 the cable was in, the gauge read about 0 mA, and that was taken for a drain of 5.4 mAh an
  hour. It was not a drain at all: the charger was carrying the phone.
- on 2026-12-29 the cable was in again, this time for a single variable test of the Wi-Fi and of the IMS.
  The battery charged at 334 mA in the first phase and at 398–404 mA in every phase after it, so the test
  said that switching the radio off changed nothing. It said nothing at all: the charge current is pinned by
  the charger, and it was the charger that was measured.

A test of what the phone draws has to be a test on the battery. The phone can run the test by itself: the
script writes its samples to a file on the phone, so the phases that switch the Wi-Fi or the radio off do
not stop it, and the control link (the cable) can stay in place for everything except the measurement.

## What was measured

The night of 2026-12-28 to 2026-12-29, dev42e, the phone on the battery, the screen off:

| | 2026-12-27 → 28 (before the mmc poll fix) | 2026-12-28 22:19 → 2026-12-29 08:00 (dev42e) |
| --- | --- | --- |
| screen | off the whole time | off (58 s of screen on in 9 h 47 min) |
| charge gone | 1937 mAh in 7 h 50 min | 100 % → 11 % in 9 h 45 min |
| per hour | 247 mAh/h (10.3 %/h) | **189 mA average (≈ 8.5–9 %/h)** |
| in ten hours | 10.3 % | **85–90 %** |
| mmc detect wakeups | 8992 on each of mmc0 and mmc1 | 3 |
| application wakelocks | 6 m 33 s in the whole night | none seen |

The first column is `dumpsys batterystats --charged` of the night of 2026-12-27 (the build before the mmc
poll fix). The second is the kernel's minute-by-minute log of the night of 2026-12-28: 664 samples over
662.9 minutes, of which 601 minutes are on the battery, with an average discharge of 189 mA.

Android's own accounting of the same night agrees: `Time on battery: 9h 47m`, `Screen on: 58s (0.2 %)`,
`Discharge: 2065 mAh`, `Device light doze discharge: 2014 mAh`, `Device deep doze discharge: 0 mAh`.

The shape of the current is the interesting part. It is not a constant: it sits at -160 to -180 mA and
every five to ten minutes it jumps to -200…-360 mA and comes back.

## What the numbers say

1. **The floor was not the mmc detect poll.** The poll that woke the phone 38 times a minute all night
   is gone (0.2 a minute now, `drivers/mmc/core/core.c`, `MMC_CAP_NEEDS_POLL`), and the drain did not
   move: 247 mAh/h before, 189 mA now. That was a real defect and a real cost, but not the floor.
2. **The application processor is not the cause.** While the phone drains, the CPUs sit at 384 MHz (the
   screen-off frequency the fork's own switch asks for), the idle counter counts about 940 000 WFI
   entries and 8.6 of the 9.96 million milliseconds of uptime are spent in WFI, and `top` shows 160 %
   idle. The display is off (`mActualState=OFF`).
3. **The radio is the suspect.** The cellular radio is registered (LTE `IN_SERVICE`, the fork's IMS
   stack up, VoLTE registered) and the Wi-Fi is associated and awake: `wlan_rx_wake` 244 times a minute,
   `wlan_wd_wake` 103 times a minute with the processor held awake 14.5 % of the time. A modem that
   stays attached to the network draws 150 to 250 mA on its own.
4. **The system suspend that would let the modem sleep never happens.** See the next section.
5. **The screen comes on by itself only when a key is pressed.** Over the evening the screen came on
   about ten times, each time `PowerManagerService: Waking up ... reason=WAKE_REASON_POWER_BUTTON`, each
   time with a key press of 120 to 210 ms in the kernel log (`q20: kbd: power (PWRKEY press)`). These are
   presses of the physical power key, not false reports. Each of those wakeups is what pulls the GPU out
   of its sleep, and the GPU's clock prepare is what brings the multimedia fabric back up to 76 800 kHz
   (`q20: standby: the GPU wakes while blanked`). Nothing in the tree wakes the fabric on its own.

## The system suspend that never happens

This is the whole of the remaining drain, and it was measured on 2026-12-29 with the phone on the battery.
The chain is known from the top (the framework) to the bottom (the RPM's own registers), and it breaks in
two places, neither of them where the earlier account of this said it did.

### What is in place

- The kernel side is in place: `q20_suspend=test,10,auto` replaces `msm_pm_enter()` with a bounded path
  (at most ten seconds per suspend, the application processor's and the PMIC's watchdogs petted while it
  sleeps, a margin against TrustZone), and `auto` leaves the wakelock that would block the framework's
  autosuspend alone.
- The framework side is in place as well, and this was the part that was believed to be missing.
  `PowerManagerService` switches the device into auto-suspend mode when the screen goes off
  (`mHalAutoSuspendModeEnabled` is true in `dumpsys power`), all four suspend blockers hold a reference count
  of zero, and the suspend control service is there: `android.system.suspend@1.0::ISystemSuspend/default`
  runs as its own process (PID 211) and `dumpsys suspend_control` answers. The request does not need an
  `android.hardware.power` HAL: `nativeSetAutoSuspend()` in `com_android_server_power_PowerManagerService.cpp`
  goes to `ISuspendControlService::enableAutosuspend()` and lets the control service do the rest.
- The drivers are there too. The kernel that is actually running has `CONFIG_MSM_PM8X60=y`,
  `CONFIG_MSM_RPM=y`, `CONFIG_MSM_SPM_V2=y` and `CONFIG_SUSPEND=y` (`kernel.config` of the release build,
  not the defconfig: the defconfig does not list them, the product does).

### Where it breaks

- **The framework never asks.** `dumpsys suspend_control` counts `success: 0`, `fail: 0`, and every one of
  `failed_freeze`, `failed_prepare`, `failed_suspend`, `failed_suspend_noirq` is zero as well: the request was
  never made, it was not made and refused. The control service only suspends out of deep doze, and the phone
  never goes there: `mDeviceIdleMode=false` in `dumpsys power`, and the doze settings ask for an hour of
  inactivity (`idle_to=+1h0m0s0ms`) with `wait_for_unlock=true`. Forcing it by hand
  (`dumpsys deviceidle force-idle`) does put the phone into `mDeviceIdleMode=true`, and the suspend counters
  still stay at zero, so the doze state alone is not what the service waits for.
- **The kernel's suspend path is the one that saves nothing.** The bounded test path spins on the processor
  for the whole of its sleep. Its own header says so: "The CPU spins all the time, so this saves no power."
  The path that would save power is `msm_pm_enter()`'s power collapse, which the board cannot reach yet: the
  SPM programs, the RPM sleep sets and TrustZone's warm boot address all stand on state BB10 owns.
- **Two things have to be true before that path is even reached**, and only one of them was true:
  - With the cable in, the OTG controller refuses the suspend, because the charging detection is running:
    `PM: Device msm_otg failed to suspend: error -16`. `-16` is `-EBUSY`. The cable has to come out.
  - With the second processor online, the suspend is refused in `begin()`, before any device is suspended.
    The second processor was taken offline by hand (`echo 0 > /sys/devices/system/cpu/cpu1/online`), and
    after that the same `echo mem > /sys/power/state` reached `PM: Entering mem sleep` and stopped at the same
    USB controller. The second processor cannot be brought back without a reboot: the fork's path takes it
    offline once (`/proc/q20_smp` shows `attempts 2 lost 1`).

So the order is: the cable out, the second processor offline, and then the real suspend path instead of the
test path. The first two are done from the shell; the third is the work itself.

### What a real suspend would still need

Writing `mem` automatically would buy a ten second nap every time the framework found the phone idle, with the
modem still awake, and would change the timing of every wakeup in the system. That is a change of its own,
with its own measurements, not something to switch on inside a release that is meant to fix the drain.

## The multimedia fabric that never comes down

The standby module's own log says the fabric is at rest:

```
q20: standby: mmfab: nothing uses the fabric while blanked: at rest
```

and the RPM's own registers say it is not:

```
q20: clk: rpm: mmfab request 0 kHz: ACK after 457 us (ACK_CTX_0 0x00000001 ack value 0);
      status MM_FABRIC_CLK 222000 -> 222000 kHz, SEQUENCE 0x48d2a -> 0x48d2a,
      mmfab measured 222003535 -> 222002096 Hz
```

The RPM takes the request and answers it, the acknowledge value is the 0 kHz that was asked for, and the
clock does not move: 222 MHz before and after, and 222 MHz measured with the clock counter. A request of
3375 kHz by hand does the same. The fabric is held at 222 MHz by another holder of the resource, and the
kernel's request cannot outvote it.

The module takes that answer for success: it sets the part to "rested" and prints the line above. The
feature has therefore never worked, and it has cost a round trip to the RPM every few seconds: twelve
requests of 0 kHz and twelve of 76 800 kHz in the log of a single evening, each one a message to the RPM
that changes nothing. Two things follow from this:

- the `q20_standby=mmfab` line in the command line buys nothing today, and the module should say so
  instead of claiming the fabric is at rest;
- the GPU's wakeups are not the cause of the fabric staying up. The log shows the GPU waking and the
  fabric coming back with it (`the GPU wakes while blanked`), but the fabric was at 222 MHz before that
  too, so the GPU is not what holds it up.

## What is fixed in this tree

| Where | What |
| --- | --- |
| `kernel/msm8960/patches/0499-*` | the CPU frequency switch accepts the handoff loader's 1242 MHz state (`L 0x2e`) instead of refusing it |
| `kernel/msm8960/patches/0499-*` | the mmc detect poll runs once a minute with a card in the slot |
| `kernel/msm8960/patches/0499-*` | the suspend test's quiet gate, with `linux/ratelimit.h` for its rate limited log |
| `kernel/msm8960/patches/0499-*` | the trackpad's click arrives as `BTN_MOUSE` on `event5`, next to the pointer's motion |
| `devices/classic/boot/powersave.json` | the command line with the camera on, under the kernel's 1024 bytes |
| `devices/classic/boot/development.json` | the same, for the development flavour: it was 1049 bytes and would have been cut off at its end |
| `tools/release/assemble.py` | a release refuses a command line that does not fit in the kernel's `COMMAND_LINE_SIZE` |
| `devices/classic/android/flavours.json` | the development flavour builds with the fork's telephone (`Q20_WITH_TELEPHONY=true`) and with upstream's camera HAL 3 (`Q20_CAMERA_HAL=camera`) |

## How to repeat the measurement

1. Install the release, boot into Android, let the phone settle, and **unplug the cable**: with the cable
   in, the charger is in its constant current mode and the gauge reads the charge current, which says
   nothing about the phone's own draw.
2. `adb shell input keyevent KEYCODE_SLEEP`, and leave the phone alone: every press of the power key
   lights the screen up and the wakeup it causes shows in the numbers.
3. Read the current once a minute (`grep -oE 'current=-?[0-9]+mA' /proc/q20_batt`), or read the
   kernel's own minute-by-minute log afterwards (`dmesg | grep healthd`), and keep the wakeup counters.
4. Change one thing, then measure the same window again. The millimetres are in the counters: `mmc*_detect`,
   `wlan_*_wake`, `msm_otg`, and the `q20_suspend` count.
5. Two things make the measurement possible that the earlier account of this did not know: the second
   processor has to be offline (`echo 0 > /sys/devices/system/cpu/cpu1/online`), because the kernel
   refuses a suspend while it is online; and the cable has to be out, because the OTG controller refuses
   the suspend while the charging detection runs. A phone that runs the test by itself writes its samples
   to a file on the phone, so the phases that cut the radio or the Wi-Fi do not interrupt it.
