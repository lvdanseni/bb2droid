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

**One rule for every number here: the phone has to be on the battery.** With the cable in, the charger
carries the system and the battery is only topped up: the gauge then reads about nothing (0 mA) whatever
the phone draws. A drain measured with the cable plugged in measures the battery, not the phone, and is
worthless. The kernel's minute-by-minute log is the record that can be read afterwards.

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

The kernel is ready for it, and the framework never asks for it.

- The kernel side is in place: `q20_suspend=test,10,auto` replaces `msm_pm_enter()` with a bounded path
  (at most ten seconds per suspend, the application processor's and the PMIC's watchdogs petted while it
  sleeps, a margin against TrustZone), and `auto` leaves the wakelock that would block the framework's
  autosuspend alone. `/sys/kernel/q20_suspend/last` shows `count=0` on a phone that has been up for hours.
- The framework side is missing: the device registers 102 HALs and none of them is
  `android.hardware.power`. `PowerManagerService` asks its native power service to switch the device into
  auto-suspend mode when the screen is off and nothing holds a wakelock (`mHalAutoSuspendModeEnabled` is
  true in `dumpsys power`), but the native service has no power HAL to hand the request to, so nobody ever
  writes `mem` to `/sys/power/state`.
- The kernel path itself works. Written by hand, it reaches the suspend code and stops at the USB
  controller:

  ```
  PM: suspend entry
  PM: Entering mem sleep
  PM: Device msm_otg failed to suspend: error -16
  PM: Some devices failed to suspend
  ```

  `-16` is `-EBUSY`: with the cable in the OTG controller, the device refuses to suspend. Unplugged, the
  same path would go on to the application processor's own suspend.

What a real suspend would still need, and why it is not switched on yet: the fork's suspend path is a
*test* path. It stops the second processor and sleeps in `WFI` with the interrupts off; it does not vote the
RPM down, does not put the PMIC into its low power state and does not let the modem sleep. Writing `mem`
automatically would buy a ten second nap every time the framework found the phone idle, with the modem
still awake, and would change the timing of every wakeup in the system. That is a change of its own, with
its own measurements, not something to switch on inside a release that is meant to fix the drain.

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
   in, the charger carries the phone and the gauge reads nothing.
2. `adb shell input keyevent KEYCODE_SLEEP`, and leave the phone alone: every press of the power key
   lights the screen up and the wakeup it causes shows in the numbers.
3. Read the current once a minute (`grep -oE 'current=-?[0-9]+mA' /proc/q20_batt`), or read the
   kernel's own minute-by-minute log afterwards (`dmesg | grep healthd`), and keep the wakeup counters.
4. Change one thing, then measure the same window again. The millimetres are in the counters: `mmc*_detect`,
   `wlan_*_wake`, `msm_otg`, and the `q20_suspend` count.
