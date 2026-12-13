<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright The bb2droid Authors -->

# Upstream sync 2026-12-13: a04f4a9 merged into the fork, shipped as 0.1.0-dev7

Fork note, 2026-12-13. Second upstream sync of the fork, and the first one done as a real
`git merge` instead of hand-porting. Upstream `a04f4a9` (69 commits since the last common
work) was merged into the fork at `e0e9e9e`, built for the eMMC dev flavour with the CAF
audio HAL, installed, debugged through one failed boot, re-shipped, and verified on the
phone: audio, Wi-Fi and the new QS tiles all work. This page records the full procedure so
the next sync can follow it and avoid the four traps hit this time.

## Result

| Item | Value |
|---|---|
| Merge commit | `1422364` (69 upstream commits; fork then 80 ahead of origin) |
| Follow-up fixes | `9446144` (webview cluster), `958ccaa` (emmc cmdline trim) |
| Kernel patch tree | 190 patches; fork's local 0142/0143 renumbered to 0188/0189; tree hash `9bf34fe` → `fa1ee476` |
| Kernels | test `q20_android_test_defconfig` 4,537,440 B; release `q20_android_defconfig` 3,574,344 B; both RC=0 |
| Android build | system.img 1.25 GB + vendor.img, product `classic`, `BB2DROID_FLAVOUR=dev Q20_AUDIO_HAL=caf Q20_STORAGE=emmc` |
| Release | `release-dev7`, 16 assets, `--storage emmc` install, rehearsal → armed → booted |
| Verified on phone | boot to launcher, speaker audio, Wi-Fi, new upstream QS panel |

## Step 1 — Merge upstream (11 conflicting files)

`git merge a04f4a9`. Conflict resolution, cluster by cluster:

- **Docs** (`CHANGELOG.md`, `README.md`, `docs/status.md`): keep both sides' sections.
- **Boot JSONs** (`devices/classic/boot/development.json`, `development-emmc.json`):
  take upstream's baseline, re-insert the fork's three parameters
  (`board_q20_gpu.chipid=0`, `q20_screenoff`, `q20_cpufreq`); drop `cam=stack` as upstream did.
- **Webview cluster** (`devices/classic/android-11/device/webview/`, 5 files): the trap —
  upstream carries two trees, `android/` (LOS 19.1, Chromium **158**) and `android-11/`
  (LOS 18.1, Chromium **156**). The merge first took the 158-anchored files into the 18.1
  tree, which the build rejects because the LOS tree ships the 156 prebuilt APK
  (`0dc261c3…`/98,126,751 B vs expected `e41069f9…`/98,976,335 B). Correct resolution:
  upstream's **android-11** variant (156 anchor, 23 host tests, wider patch window).
  Fixed in `9446144`, host tests 23/23.
- **`android-11/device/device.mk`**: the merge union-added the Q20WebView module block
  twice; keep upstream's block, drop the fork's stale one.
- **`bb10/boot-chooser/boot-chooser.sh`**: functional union — fork's `unconf_ok_s` +
  upstream's `locked_ok`/`devmode_on`/EMMC_FILES rework, and keep the fork's 120 s
  emmc-map timeout. `bash -n` before committing; fix the four glued line breaks the
  conflict markers left.

## Step 2 — Kernel patch renumbering and rebuild

- Upstream now occupies 0142–0187; rename the fork's local 0142/0143 to **0188/0189**.
- Hand-adapt upstream's eMMC extents patch at 0153 (fork commit `9bf34fe` already carries
  the 64→256 extents change).
- Trap: 0188 (screen-off cpufreq) referenced `q20_cf_screen`, which only exists under
  `CONFIG_Q20_CPUFREQ_MUX` — the release defconfig doesn't enable it. Guard the
  declaration and calls with `#ifdef CONFIG_Q20_CPUFREQ_MUX` (empty static inline
  otherwise). After the fix the 190-patch series applies cleanly on both defconfigs.
- Build both kernels serially (test first, then release): both RC=0.

## Step 3 — Android build (three attempts)

Sync the device tree into the LOS tree, then build. Two things must be done together or
the build fails later:

1. `install-device-tree.sh` with **`BB2DROID_DEVICE_TREE=android-11`** — the default
   copies the upstream main tree (LOS 19.1) which is wrong for this build.
2. Apply the LOS 18.1 patch series: `apply-patches.sh` with
   **`BB2DROID_PATCH_SERIES=android/lineage-18.1/series.txt`** (6 patches: 3 audio HAL +
   3 frameworks/base). Skipping this leaves the `q20_qs_*` colors undefined and the
   SystemUI resource link fails at 97%. The script is idempotent (already-applied
   patches are skipped; one reported "conflict" was only its skip-detection blind spot —
   verify tree content, not the exit code, before re-running).

Build command (kept in `out/.build-merge-cmd.sh`):
`BB2DROID_FLAVOUR=dev Q20_AUDIO_HAL=caf Q20_STORAGE=emmc m systemimage vendorimage`.

Attempt log: #1 failed at the webview step (anchor mismatch, fixed by Step 1's
`9446144`); #2 failed at 97% on SystemUI colors (fixed by the patch series); #3 passed in
23 minutes because ~97% of the artifacts were reused.

## Step 4 — Storage variants

`Q20_STORAGE` only switches the fstab (`device.mk`): `emmc` → dm-0/1/2 device-mapper
fstab, `sd` → microSD fstab. The main build above produced the emmc variant. Then:

- Back up `vendor.img` and `ramdisk.img` as the emmc variants.
- Rebuild with `Q20_STORAGE=sd m ramdisk vendorimage` for the sd variant.
- Verify both ramdisks by unpacking inside the build container (the tree is mounted at
  `/lineage` there, not `/home/builder/android`; the ramdisk is gzip, `1f 8b 08`) and
  checking which fstab landed in `root/`.

## Step 5 — Assemble 0.1.0-dev7

`tools/release/assemble.py --flavour dev --version 0.1.0-dev7 --device-tree android-11
--kernel q20_android_test_defconfig` plus the sd trio and the emmc pair (16 assets).

Trap: the emmc bundle's kernel cmdline was **1053 B > COMMAND_LINE_SIZE (1024)**. The
merge brought upstream's new parameters (`q20_wifi_dma=on`, `q20_emmc_dma=on` — DMA is
default-off and PIO caps at ~6 MB/s, so they are real wins; `q20_charge=on`; `batt=…,adc`),
on top of the fork's own three. Trimmed in `958ccaa`:
- drop `board_q20_gpu.chipid=0` (the kernel default chip id works; upstream never sets it),
- drop `q20_idle=wfi` on the emmc config (falls back to spin idle — costs some power, loses nothing else).

1017 B, assembly passes.

## Step 6 — Install, rehearsal, arm

`installer --storage emmc`, feeding the Development Mode phrase on stdin. Two refusals
are normal: RC=3 while the chooser is switching (never install during a handoff) and
RC=4 once the phone sits in Android (BB10 sshd is gone). To get back to BB10: reboot from
Android's power menu, then hold **Volume Down** during the chooser countdown.

Install takes ~9.5 min (1200 MiB system + 128 MiB vendor, sector-by-sector read-back on
emmc-map). Because the tools/bundle changed, the installer automatically puts the chooser
back into **rehearsal mode** (`armed=0`): rehearse once from the Boot Chooser app, then
`sh /var/addons/bb2droid/data/boot-chooser.sh set armed 1`. Safety nets:
`max_fails=2` (auto-fallback to BB10 after two failed boots) and Volume Down to stay on BB10.

## Step 7 — The failed first boot and its fix

First real boot died 21 s in, before bootanim; the chooser's fail counter hit 3 and
stopped auto-boot. Diagnosis chain (all from the BB10 side):

1. `boot-chooser.sh status` / history — loader layer 100 %, quick-fail after launch.
2. Breadcrumb page at `0xBFEFC000` (`physmem-read peek`): all initcall stages written
   (0x30–0x58), `word[0]=0x60` = `q20_wdt_bite` — the kernel asked for the restart itself.
3. `ram_console` at `0xBFF3B000` (header `0x43474244`, text at +0xC): the smoking gun —

```
q20-emmc-init: file line refused: file marker.img bytes 1048576 inplace 1
q20-emmc-init: FAILED: nothing set up
init: partition(s) not found after polling timeout: dm-0
init: Restarting system with command 'bootloader'
```

Root cause: upstream commit `e528008` introduced **marker.img** as a fifth emmc-mapped
file, and the new installer writes it into emmc.map. The `q20-emmc-init` binary that
`assemble.py` picked up was a **stale out/ build from 12-10** that only knew four files,
so it refused the whole map — no dm-0, init times out, fatal reboot. `assemble.py` only
checks the `.sha256` sidecar, never staleness.

Fix: rebuild `android/emmc-init` (`build.sh`, NDK static), re-assemble, re-install
(1 m 23 s — only the bundle changed), rehearse, arm. Boot succeeded.

## Checklist for the next sync

1. Record the merge base commit before starting; resolve conflicts cluster by cluster,
   and for every device-tree cluster check **which upstream tree** (android vs
   android-11) the correct source is.
2. If the merge touched compiled helper sources (`bb10/`, `android/emmc-init/`), rebuild
   their `out/` artifacts — stale binaries are invisible to `assemble.py`.
3. Sync step is two commands, not one: `BB2DROID_DEVICE_TREE=android-11
   install-device-tree.sh` **and** the `lineage-18.1/series.txt` patch application.
4. After the merge, re-check boot JSON cmdline length budgets (1024 B); look up each new
   upstream parameter's semantics in the kernel source before trimming.
5. `Q20_STORAGE=emmc` and `=sd` variants both need fresh ramdisk+vendor; verify fstab
   content by unpacking the ramdisks in the container.
6. Install → rehearse → arm is mandatory whenever the bundle changed; never install
   while the chooser is mid-handoff.
7. If a boot fails: chooser status → breadcrumb page → ram_console, in that order.
