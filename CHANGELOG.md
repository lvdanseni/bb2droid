<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright The bb2droid Authors -->

# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Release dates
are in UTC.

## [Unreleased]

### Added

- Fork: boot chooser setting `unconf_ok_s` (default 0 = off). With storage=emmc there is no
  success-marker channel, so every session ended "unconfirmed" and after `max_fails` launches
  automatic start stopped and the chooser only asked. With `unconf_ok_s=N`, a previous attempt that
  comes back to BB10 N or more seconds after its launch counts as a success (the attempts counter
  goes to 0), so normal use does not stop automatic start; keep `quick_fail_s <= N`, since a session
  shorter than `quick_fail_s` is a quick failure and never counts as a success. Host test S3d. Not
  yet run on a phone.
- Fork: the background map's wait at boot and the full map's timeout raised from 30 s to 120 s
  (the map of the real eMMC images takes about 45 s; the test and the docs now match the code).
- Fork: `Q20_CAMERA_HAL := donor` in the Android 11 tree (dev flavour only, not built yet,
  `docs/hardware/camera.md` section 7b). Motorola's HAL1 camera stack (Moto X 2013) is fetched
  at build time and checked by sha256, never published. It comes with shims for its old symbols,
  a HAL wrapper that keeps the torch, the camera daemon's service and the camera nodes. The ION
  gralloc places camera buffers in the camera's carve-out heap.
- Fork: the rest of the rear camera's kernel stack, test configuration only, written in one go
  and not yet run on a phone (kernel patches 0132-0139, `docs/hardware/camera.md` section 7b). It
  has Motorola's camera daemon commands, physical buffer addresses for camera blocks without an
  IOMMU, the media device model with orientation, and board registers for the lens actuator.
  `q20_cam=stack` also registers CSI PHY 0, CSID 0, ISPIF and VFE with their clocks at the LOW
  corner and the VFE power domain (`board-q20-camclk.c`), a 64 MiB carve-out ION heap with id 25,
  the DRV201 lens and `/proc/q20_camstack`. The rear sensor's clock runs at 24 MHz while the
  camera driver holds it.
- Fork: camera milestone M1, test configuration only (kernel patches 0127-0129,
  `docs/hardware/camera.md` section 7b): with `q20_cam=stack` the camera power file lets a
  camera driver hold the rear camera powered with BB10's sequence, the OmniVision OV8835 driver
  ported from Motorola's MSM8960DT kernel probes the sensor at boot (ID at 0x300A), and the
  camera server registers it. No CSI, VFE or camera clock yet. The first try on a phone panicked
  0.8 s into the boot: the camera core's gesture subdevice registered before the camera server
  existed. Patch 0130 makes the server refuse such early subdevices and registers it at
  arch_initcall.
- Fork: upstream's torch and camera work by meowingwhitey (upstream commits 5aaf200, 210f703,
  c236e73), test configuration only: kernel patches 0117-0125 (GSBI8 I2C and the MAX77387 torch,
  `q20_torch=on`; the camera power and sensor ID probe, `q20_cam=on`, `/proc/q20_cam`; the Krait
  clock switch, `q20_cpufreq=on`; slower polls while the screen is blanked, `q20_screenoff=on`) with
  upstream's image checks, and the torch-only camera HAL `camera.q20` in the Android 11 tree (dev
  flavour), so that the Quick Settings flashlight drives the torch. The probe is
  `board-q20-campower.c` / `CONFIG_Q20_CAMERA_POWER` here, because the fork's read-only camera
  state check (patch 0097) holds upstream's names. The development boot configurations carry
  `q20_torch=on q20_cam=on`. Built and host-tested; not yet run on a phone with Android 11.
- Fork giannoccarol/bb2droid ([FORK.md](FORK.md)): a desktop installer, `installer/gui`, that
  runs `installer/bb2droid` in a window with the look of BlackBerry 10 on Linux, Windows and
  macOS (`bb2droid-desktop.pyw`), with the same checks, steps, log and typed confirmations, and a
  reproducible zip for download (`installer/gui/package.py`). Its server listens on 127.0.0.1
  only and needs the token of its start. Host-tested against the installer's fake phone; not yet
  run with a phone.
- Fork: the installer reaches the root shell also as `devuser` through a root helper
  (`login_user`, `root_helper` in the file `config`), for phones rooted with Development Mode and
  a helper such as `/base/bin/__root` instead of a root SSH key. `status` has run on a phone
  this way; an installation has not.
- Fork: groundwork for the roadmap items of FORK.md, one study per item in `docs/hardware/` and
  what could be written without a phone: charge control `q20_chg=limit` and `chg=stop` (kernel
  0085-0088), a checked TSENS calibration (0089) and an optional Thermal HAL, a bounded test
  suspend in the test configuration (0090-0091), USB fixes for adb and MTP (0092-0093), the
  notification LED driver, off unless `q20_led=` (0094-0095), no `/dev/reset_modem` (0096), a
  read-only camera and flash state report in the test configuration (0097-0098), swipe lock in
  dev images, and read-only probes (`tools/charge-probe`, `thermal-probe`, `led-probe`,
  `gnss-probe`, `audio-probe`, `modem-probe`). Built and host-tested; none of it has run on a
  phone yet.
- Fork: the boot chooser exports the TrustZone watchdog state at the pet itself, tried again each
  second for a few seconds, instead of after a status call: on a phone a late check had cost a
  whole period of 480 s. From `go` to the switch now takes about two and a half minutes there
  ([docs/boot-time.md](docs/boot-time.md)).
- Fork: the installation on the internal storage through the installer: `install --storage emmc
  [--userdata-gib N]` (`installer/phone/emmc.sh`, `installer/lib/emmc.py`), the boot chooser's
  `storage=emmc` with the map re-checked before every start, the desktop installer's choice, kernel
  eMMC support in `q20_android_defconfig` (patch 0084), BB10's Wi-Fi, Bluetooth and GPU files in a
  mapped `firmware.img` (dm-3), and the map slot of a release ramdisk (`--emmc-map-slot`).
  Run on a phone through the desktop installer (docs/emmc-install-guide.md, with screenshots), with
  `--without-app` for a phone whose app installer does not take the unsigned app.
- Fork: Android 11 (LineageOS 18.1) started from the internal storage, to the launcher:
  `android/emmc-init` (a first step in the ramdisk that checks the map, seals the kernel's allow
  table and builds the device-mapper devices) and the device tree's `Q20_STORAGE=emmc`. Not yet
  part of the installer or the boot chooser.
- Fork: `tools/release/assemble.py` makes releases of the Android 11 tree (`--device-tree
  android-11`) and adds the files of the installation on the internal storage (`--emmc-ramdisk`,
  `--emmc-vendor`, `--emmc-build-record`): `emmc-map`, `boot-emmc.bundle` (the eMMC ramdisk with
  `android/emmc-init` and the empty map slot, checked to take a map through `installer/lib/emmc.py`)
  and `vendor-emmc.img`. A release without these options is unchanged. Host-tested; no release made
  this way has been installed on a phone yet.
- Fork: `tools/host-run/handoff.sh` stops before the handoff when the screen is off, because the
  kernel then finds no panel and Android's graphics restart in a loop.
- Fork: the eMMC on SDCC1 behind a write fence in the test kernel (patches 0081, 0082,
  `q20_emmc=on|rw`, `/proc/q20_emmc`). Run on a phone: reads, refusals, and a write inside the
  sealed allow table read back from BB10.
- Fork: `bb10/emmc-map`, the first piece of the installation on the internal storage
  ([docs/emmc-install.md](docs/emmc-install.md)): it creates the image files in BB10's data
  partition, prints where they lie on the eMMC and proves it by reading the sectors back. It
  never writes to a device. Run on a phone with a test file: the map is verified, and files in
  `/var` turn out to be stored unencrypted on the eMMC.
- Initial import of the project: the BB10-side loader, payload, boot chooser and boot chooser
  app; the MSM8960 kernel patch series with its build and check scripts; the LineageOS 19.1
  build environment, source patches and device tree for the BlackBerry Classic; the SD-card
  writer; developer tools; documentation.
- An installer and uninstaller, `installer/bb2droid` (`install`, `uninstall`, `status`, `logs`).
  They run on a computer and do their work through the phone over SSH: they check a release
  folder, lay out the microSD card that is in the phone and write `system` and `vendor` to it
  after a typed confirmation, place the BB10-side programs and the boot chooser app, and keep a
  manifest on the phone that removal follows and from which an interrupted run continues. The
  autostart hook is placed only on request (`--with-autostart`). `--wipe-android-data` erases
  the Android user data and keeps the rest of the card. A host test runs both against a fake
  phone that has only the commands and objects of a real one.
  - Step `wifi-bt`: on the phone, copies BB10's own Wi-Fi firmware, Wi-Fi calibration file,
    Bluetooth patch file and GPU microcode for chips of patch level 5 into a firmware area of
    the card (MiB 1 to 3, outside every partition), after checking them against pinned SHA-256
    values and sizes. `uninstall`
    overwrites the area with zeros. Not yet run on a phone.
  - The app step stops with a message when the phone is locked; the next `install` continues
    from there.
  - Changes after the first run on a phone: the SSH algorithms the phone completes, the battery
    level read from the object BB10 has, the `cksum` answer with three fields, no `rmdir` (BB10
    has none), an app package path short enough for the stock installer, a hook folder with dots
    in its name in the manifest, the boot chooser's run folder created, a folder of older tools
    alone no longer taken for an older installation; `finish` starts the boot chooser's
    service; a lock that cannot be released is reported with the option that breaks it.
- `tools/release/assemble.py` makes the release folder the installer takes from finished build
  outputs. It builds nothing: it checks the kernel, the ramdisk and the images against their
  build records and the flavour's rules, makes the ramdisk and the boot bundle, writes
  `release.json` and `release-info.txt`, and reads the folder back with the installer's own
  module. For images with the Bluetooth HAL it requires `q20_bt=on` on the command line.
- Two image flavours, `standard` and `dev`, defined in `devices/classic/android/flavours.json`
  and read by the Android build (`android/build/flavour.py`) and the release assembly.
  `standard`: the builder's own keys, the plain ramdisk, no USB root shell, no copy of logcat
  into the kernel log, the stock lock screen and setup wizard, and no BlackBerry files in the
  images. `BB2DROID_FLAVOUR` is required. No `standard` image has been built yet.
- The hardware test app (`tools/hwtest-app`) is part of every image of both flavours as
  `/vendor/app/Q20HwTest`, compiled from source by the Android build and signed with the image's
  default key. `install-device-tree.sh` copies its sources into the device tree; the build record's
  device tree state covers them.
- Signing with the builder's own keys: `BB2DROID_SIGNING_KEYS` names a key folder that
  `android/build/run.sh` mounts read-only for the build. `standard` requires one and refuses the
  AOSP test keys; `BB2DROID_SIGNING_KEYS=aosp-test` signs a `dev` build with the public AOSP
  test keys through the same path.
- The build record `bb2droid-build.json` (flavour, switches, signing certificates, hash and file
  list of each image, the certificate of every app, the state of the device tree), and
  `android/build/export.sh`, which copies the record and its images out of the build volume and
  checks their hashes.
- A boot-loop failsafe in the autostart hook: after three starts in a row that did not stay up
  ten minutes the hook stops starting the boot chain; Volume Down held at boot skips one start.
  Host test only; not yet run on a phone.
- `CONFIG_Q20_AUDIO_PROBE`, in the test kernel configuration only (patches 0065 to 0067): with
  `q20_audio=state` the kernel logs the audio clocks, the codec's pins and rails; with
  `q20_audio=probe` it also brings up the SLIMbus manager, resets the WCD9310 codec and reads
  its ID. No sound card. `tools/audio-probe` has read-only scripts for BB10 and the Linux test
  shell. Not yet run on a phone.
- `tools/modem-probe`: a read-only check of the modem's shared-memory state, on BB10 and in the
  Linux test shell, with a decoder that compares snapshots from before and after the handoff. It
  can show crash and stop markers; it cannot show that the modem is alive.
- `tools/perf`: performance measurements on a running phone (boot timeline, app launch,
  scrolling, memory, CPU, battery) through the USB root shell of the development configuration,
  and their summaries and comparisons on the computer. The phone side prints only measurement
  records.
- Host tests of the sensors HAL against a fake sysfs, of the Android boot helpers and the files
  that implement the flavours (`android/hosttest`), of the boot bundle script, the start-up code,
  the release assembly, the failsafe, the audio and modem probe scripts and the performance
  scripts.
- Continuous integration: `host-tests` runs the new host tests; `bb10-host` runs the boot bundle
  script, release assembly and start-up code tests; `kernel-build` also builds
  `q20_android_defconfig` without the GPU microcode (`kernel/msm8960/no-gpu-firmware.config`)
  and runs `check-android-config.py` and the second core's entry test on it.
- Fork: a working WebView. The upstream APK's `libwebviewchromium.so` refuses the Adreno 225
  (Chromium 156 dropped the OpenGL ES 2.0 fallback in the GPU info collector), so every page drew
  in software and video stayed black. `devices/classic/android-11/device/webview/patch-webview.py`
  finds four sites in the library by byte windows and rewrites five instructions: the ES version
  check now accepts ES 2.0, and WebGL, WebGL 2 and WebGPU are always reported as disabled (the
  Adreno 225 has no usable WebGL). The build fetches the APK, patches the library, repacks and
  signs it (`Android.mk`), and `Q20WebViewProviders` (a runtime resource overlay) makes
  `com.android.webview` the only provider. Host tests in `webview/hosttest/`. On a phone: pages
  render on the GPU compositor, and `<video>` plays VP8 and VP9 WebM (ffmpeg); H.264 still does
  not play because the tree registers no qcom hardware video decoder and the C2 software AVC
  decoder fails.

### Changed

- Fork, kernel 0131: WFI after the SPM check (`CONFIG_Q20_IDLE`, patch 0092) is built in the release
  kernel too, and `q20_idle=wfi` is on the release command lines (`default.json`,
  `default-emmc.json`) and the development eMMC one. Tried live on a phone: the cores idle in WFI
  instead of spinning at 1512 MHz, every IPI round answered, the SoC about 3 °C cooler. The image and
  configuration checks apply the idle checks to the release profile and require the option there.

- Fork, Android 11, performance (first batch of `docs/performance-research.md`, not yet measured
  on a phone):
  - the five scheduling profiles join groups of the cpu controller (`configs/task_profiles.json`
    and the `/dev/cpuctl` groups of `init.classic.rc`), so background apps no longer get the same
    CPU share as the app on screen on a kernel without schedtune and cpuset;
  - `sys.use_fifo_ui=1`, dex2oat on CPU0 only after boot (`dalvik.vm.dex2oat-cpu-set`), at most
    three background services starting at once after boot;
  - read-ahead of 512 KiB during boot and 128 KiB afterwards also on `dm-0`, `dm-1` and `dm-2`;
  - system_server compiled with `speed` instead of `speed-profile`;
  - zram of 768 MiB, started at `sys.boot_completed`; KSM after boot on the deferrable timer;
  - kernel 0116: the ROW I/O scheduler is built, and init picks it for the eMMC.

- The BB10-side programs are linked with the project's own start-up code
  (`bb10/common/start.S`, `start-libc.c`) instead of start-up objects of the BlackBerry SDK.
  Every build checks its link map and fails when SDK code is linked in.
- `q20_android_defconfig` is the release kernel: the Classic's drivers with the same options as
  the test configuration, without the built-in initramfs, `/dev/mem`, the input event log (now
  `CONFIG_Q20_INPUT_LOG`, test configuration only) and `user.*` attributes on tmpfs, and with
  the kernel log restricted to privileged readers. `bb10/loader/make-boot-bundle.sh` takes it by
  default and refuses a command line with a switch the kernel has no code for. Not yet booted on
  a phone. The two boot configurations no longer have `q20_clkmeas=on` and the `debug` words of
  `q20_touch=` and `q20_tpad=`.
- `android/ramdisk/mk-q20-ramdisk.py` makes the plain ramdisk by default; `--debug` makes the
  debug ramdisk of the `dev` flavour.
- Bluetooth is in the default build (`Q20_WITH_BLUETOOTH=false` leaves it out). The radio is off
  after a fresh installation (`def_bluetooth_on=false`). Not yet run on a phone in this form.
- The Wi-Fi and Bluetooth files come from the card's firmware area instead of the vendor image.
  At boot Android takes the copies whose SHA-256 and size are listed in
  `/vendor/etc/q20-firmware.txt` and places them in a read-only tmpfs; the release kernel's
  Wi-Fi driver looks there by default (patch 0068). `Q20_FIRMWARE_IN_IMAGE=true` still puts the
  files into a `dev` vendor image. Not yet run on a phone.
- No kernel builds in the GPU microcode `a225p5_pm4.fw` any more, for which no licence to
  redistribute is known (patches 0071, 0072). The Classic's GPU, given chip id 2.2.0.6, runs
  `a225_pm4.fw` and `a225_pfp.fw`, which stay built in. With the chip id set to patch level 5
  the kernel asks the file system for `a225p5_pm4.fw`: the installer copies BB10's own copy into
  the card's firmware area, Android checks it and ueventd serves it from
  `/mnt/vendor/q20-firmware`. `check-image.py`, `check-android-config.py` and the `standard`
  flavour refuse a kernel that has it; `standard` images must not carry it. Not yet run on a
  phone.
- A GPU microcode file that cannot be read fails the open of `/dev/kgsl-3d0` instead of
  stopping the kernel (patch 0070), and a successful read logs the names, sizes and versions of
  the microcode. Not yet run on a phone.

### Removed

- Writing a card from the computer: the `mac:` and `qnx` targets of
  `installer/sdcard/sdcard-write.sh`, and the scripts `sdcard-put.sh` (in `installer/sdcard`)
  and `sd-put.sh` (in `tools/host-run`). The installer writes the card, through the phone;
  `sdcard-write.sh` applies a plan to an ordinary file only.

### Fixed

- Fork, Android 11: the power key left the backlight burning behind a black picture. Android
  asks the lights HAL for brightness 0 on a screen off (and for every level while lit), but the
  vendor image shipped without the HAL's backend module: `android.hardware.light@2.0-impl` could
  not open any lights module (`lights.msm8960`; this tree has no hardware/qcom-caf/msm8960/display
  and the msm8974 display tree is not wired in), so every request was refused ("Light requested
  not available on this device") and the brightness stayed at whatever BB10 had left, while the
  composer's `setPowerMode` is a no-op on this framebuffer and blanks nothing. The backend module
  is now built from the device tree (`devices/classic/android-11/device/lights/`, the QCOM
  liblight sources with their original notices; the module name is fixed to `lights.msm8960`
  instead of `lights.$(TARGET_BOARD_PLATFORM)`, and its flags no longer come from the display
  tree's common.mk). With it, a screen off writes 0 to `/sys/class/leds/lcd-backlight/brightness`
  and the kernel's patch 0140 turns that into a real dark screen: the LM3585 backlight goes to
  frame 0. Verified on the phone: brightness 200 from the settings slider reads back 200 through
  the HAL, and after the power key the node reads 0 and the screen is black with no backlight
  (previously 41, the lowest level, kept burning). The keyboard backlight error the new module
  triggers in the log is benign: the kernel's `q20_kbl=auto` owns the keyboard light, which the
  QCOM module does not cover.
- Fork, kernel 0141 and 0142: more of screen-off #23. With the backlight at 0 (patch 0140) the
  panel now sleeps too: 0141 sends Display Off (28h) and Sleep In (10h) when the screen goes
  off and Sleep Out + Display On when it comes back (the dispon/sleepout steps the driver
  already had). The dev cmdlines gained q20_screenoff=on (kernel 0124, slower polls while
  blanked: 40 ms keypad, 2 s display, 60 s gauge, 10 s usb/tsens) and q20_cpufreq=on (kernel
  0123, the cores drop to 384 MHz while the screen is off). Verified on the phone: after the
  power key or the timeout the kernel logs diswoff: 28h+10h: 0, /proc/q20_screenoff reports
  blanked with the slower poll table, and both cores count ms at 384 while blanked. On the
  fuel gauge over USB the screen-off current (154-263 mA) moved with the CPU frequency inside
  a round but not between screen on and off, so a clean comparison waits for the phone on
  battery alone.
- Fork, Android 11: SystemUI stopped whenever a Quick Settings tile opened an activity; the
  assist manager is now created on the main thread
  (`android/patches/frameworks_base-q20-assist-manager-on-the-main-thread.patch`).
- Fork, Android 11: nothing decoded was heard (ringtones, notification sounds, media). The Codec2
  software decoders could not allocate buffers from the 3.4 kernel's ION and stopped at start;
  `vendor.prop` sets `debug.stagefright.c2-poolmask` so that linear buffers come from shared
  memory (the BLOB allocator). With the test kernel's sound card the speaker plays.
- Fork, Android 11: the display density is 280 instead of 240. At 240 everything looked smaller
  than on BB10; 280 is what Settings → Display size "Large" gave on the phone, and it read well.
- Fork, Android 11: the end key goes to the home screen by default, as on BB10 (`end=home` in
  `q20-keys.sh` and the keys app; `close` is still offered).
- Fork, kernel 0115: in `q20_kbl=auto` a touch on the screen lights the keyboard as a key does,
  at most twice a second, so the keys are lit before typing; `q20_kbl_touch=off` leaves touch
  out.
- Fork: `tools/host-run/serial-push.sh` checks the copy with `md5sum` where `md5` is missing.
- Fork, installer: on a Classic of the `classicna_7` hardware variant, Wi-Fi never came up. The
  installer copies only the BB10 files whose SHA-256 it has pinned, and the one pinned calibration
  variant (`classicrow_7`) is the developer's: the phone's own calibration file was refused, the
  firmware area held no `wifi-cal` entry, Android placed no `nvram_net.txt`, and the first bring-up
  of `wlan0` failed at the NVRAM download (`_dhdsdio_download_firmware: dongle nvram file download
  failed`). `classicna_7` (1831 bytes) is pinned now in `installer/lib/profile.py`, the device
  trees' `q20-firmware.txt` and the Wi-Fi diagnostics stage script. On the phone the firmware area
  was recomposed and the vendor image re-pushed with the added pin line; verified end to end
  (firmware import, chip bring-up, scan, association, DHCP, internet).
- Fork, Android 11: the stock browser, and every app that asked for the codec list, stopped at
  once. The OMX service was not declared in the VINTF manifest, and on Android 11 a missing
  `IOmxStore` fails the whole `MediaCodecList`; the device manifest declares it now.
- Sensors: the gyroscope feature is declared, and the magnetometer's calibration attribute
  `cal`, which holds the chip's serial number, is readable by root only (patch 0069).
- The boot chooser reads the battery level from the object BB10 has; an unreadable level is
  reported and the check skipped.
- `kernel/msm8960/build.sh` exited with status 0 when the build failed; a build with a
  configuration fragment recorded a wrong tree state.
- `bb10/loader/make-boot-bundle.sh` printed the command line cut short.

[Unreleased]: https://github.com/meowingwhitey/bb2droid/commits/main
