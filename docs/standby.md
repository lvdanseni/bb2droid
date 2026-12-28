<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright The bb2droid Authors -->

# Standby: what the phone spends, what was measured, what is fixed and what is still open

Date: 2026-12-28. Phone: SQC100-4 (China Telecom 46011), dev flavour, system and vendor on the microSD
card, kernel `3.4.113-q20+` from `kernel/msm8960`.

The goal this page serves: ten hours of standby with ten per cent of the battery gone.

## How the numbers were taken

Everything below comes from the phone itself, read over `adb`:

| What | Where |
| --- | --- |
| remaining charge in mAh, cell voltage, current | `/proc/q20_batt` (`gauge-decoded:` line) |
| state of charge, mixed and raw | `/proc/q20_batt` (`repsoc`, `socmix`, `remcapmix`) |
| who wakes the phone, and for how long | `/sys/kernel/debug/wakeup_sources` |
| screen state as the framework sees it | `dumpsys display` (`mActualState`), `dumpsys power` (`mWakefulness`) |
| why the screen lights up | `logcat`, `PowerManagerService: Waking up ... reason=` |
| CPU frequency, idle, suspend | `/proc/q20_cpufreq`, `/proc/q20_idle`, `/sys/kernel/q20_suspend/last` |
| the fabric clock and the GPU | `dmesg` (`q20: standby:`, `q20: clk: rpm:`), `/sys/class/kgsl/kgsl-3d0/` |

`remcap` (milliamp-hours left) is the measure of record: it is the fuel gauge's own coulomb counter, and
`repsoc` moves in steps of 1/256 of a per cent, which is far too coarse for a window of minutes.

## What was measured

| | 2026-12-27, 22:40 to 2026-12-28 09:19 | 2026-12-28, 20:49 to 21:03 (dev42e) |
| --- | --- | --- |
| build | before the mmc poll fix | dev42e, round 1 |
| screen | off the whole time | off (the clean part of the window) |
| charge gone | 1937 mAh in 7 h 50 min | 1 mAh in 11 min |
| per hour | **247 mAh/h (10.3 %/h)** | **5.4 mAh/h (0.23 %/h)** |
| in ten hours | 10.3 % | 2.3 % |
| mmc detect wakeups | 8992 on each of mmc0 and mmc1 (38/min) | 3 (0.2/min) |
| wlan wakeups | 20343 in 7 h 50 min (43/min) | 6171 in 14 min (436/min) |
| application wakelocks | 6 m 33 s in the whole night | (none seen) |
| CPU time | 12.7 s user, 2 m 18 s system | (idle) |

The first column is `dumpsys batterystats --charged` of the night of 2026-12-27 (build before the mmc poll
fix); the second is the fuel gauge read every minute over the `adb` link.

## What the numbers say

1. **The floor was the mmc detect poll.** With a card in the slot the driver asked the card for its status
   once a second, and every answer was a wakeup: 38 a minute, all night. The poll now runs once a minute
   (`drivers/mmc/core/core.c`, `MMC_CAP_NEEDS_POLL`), and with the card in the slot the wakeups are 0.2 a
   minute. With that gone the drain of the night fell by a factor of forty.

2. **Wi-Fi is what is left on the application processor.** With the screen off, `wlan_wake` runs at 436 a
   minute (the DTIM beacon of the access point, one a second at a listen interval of ten beacons),
   `wlan_rx_wake` at 244 a minute with the processor held awake 13 % of the time, and `wlan_wd_wake` at
   103 a minute with it held awake 14.5 % of the time. These are the largest remaining holders of the
   processor.

3. **The USB cable holds the processor awake for good.** `msm_otg` is active the whole time a cable is
   plugged in, and it is also the one device that refuses to suspend (see below).

4. **The screen wakes by itself only when a key is pressed.** Over the evening the screen came on about
   ten times, each time `PowerManagerService: Waking up ... reason=WAKE_REASON_POWER_BUTTON`, each time
   with a key press of 120 to 210 ms in the kernel log (`q20: kbd: power (PWRKEY press)`). These are
   presses of the physical power key, not false reports: the driver decodes bit 3 of the PM8921 interrupt
   block 6, and the block is read again with the same bit set when the key is pressed again. Each of those
   wakeups is what pulls the GPU out of its sleep, and the GPU's clock prepare is what brings the
   multimedia fabric back up to 76 800 kHz (`q20: standby: the GPU wakes while blanked`). Nothing in the
   tree wakes the fabric on its own.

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

1. Install the release, boot into Android, let the phone settle.
2. `adb shell input keyevent KEYCODE_SLEEP`, and leave the phone alone: every press of the power key lights
   the screen up and the wakeup it causes shows in the numbers.
3. Read `/proc/q20_batt` once a minute and keep `remcap`, `current` and the `wakeup_sources` counters; the
   difference in `remcap` over the window is the drain.
4. Change one thing, then measure the same window again. The millimetres are in the counters: `mmc*_detect`,
   `wlan_*_wake`, `msm_otg`, and the `q20_suspend` count.
