# Safety: how test kernels are kept recoverable

Everything here was learned on a TB-8704F whose eMMC holds the only copy of the vendor system. A mainline test kernel
that hangs, panics or silently resets must bring the tablet back to a safe state *without* manual intervention.
Read this before booting anything.

## Principles

1. **Never flash.** Test kernels are started with `fastboot boot` only. Nothing is written to the eMMC.
2. **The eMMC is read-only.** The test init runs `blockdev --setro` on every block device except a removable SD card
   (device type `SD`); mmcblk numbers are never trusted, the device *type* is checked. Optionally a TEST-ONLY kernel
   patch (`tb_hard_ro=`, not in the production branch) adds a hard write lock on the block layer.
3. **Every test ends in a warm reset into the recovery**, not into Android (Android asks for a PIN because of
   hardware-bound encryption and adb is `unauthorized` before that).
4. **Ramdisk at most 37 MB, boot payload (Image.gz-dtb + ramdisk) at most 50 MB.** The bootloader (LK) loads the ramdisk at
   0x13600000. Measured 2026-11-29: ramdisks up to 37.5 MB boot; 38.7 MB and 48.3 MB (and once a 116 MB payload) sent the device
   into the Qualcomm ramdump mode (USB 05c6:900e) inside the bootloader, before any kernel output. `build.sh` refuses larger test payloads.

## The fail-safe mechanism

- **IMEM restart cookie.** The bootloader reads the restart reason from IMEM. Writing `0x77665502` to
  `0x0860065c` (done very early by the kernel via `tb_restart_cookie=0x0860065c,0x77665502` and again by init) makes
  any *warm* reset land in recovery.
- **PMIC warm reset.** `qcom_pon.warm_reset=1` makes the PMIC use a warm reset for PS_HOLD, so IMEM (and the cookie)
  survives.
- **All restarts go through PS_HOLD.** `msm_poweroff.restart_priority=200`; the test init ends with
  `devmem 0x004ab000 32 0` (PS_HOLD drop) after re-writing the cookie.
- **`panic=-1`, `oops=panic`**, hung-task / soft- / hard-lockup detectors on: any kernel failure becomes an immediate reboot
  via the path above.
- **Hardware watchdog.** `qcom_wdt.start_at_boot=1`; PID 1 (or `tb-guard` in the SD rootfs) keeps `/dev/watchdog` open and
  feeds it only while it makes progress. The file descriptors survive `switch_root`.
- **softdog as a second watchdog** (`softdog.soft_panic=1`): the APSS watchdog stops counting while all CPUs are in power
  collapse, so an idle system with a dead feeder may never be bitten. softdog (hrtimer) panics instead.
- **Test deadline.** The init/guard reboots at `TB_TEST_SECONDS` regardless of what the test does.
- **Never use a PSCI reset in tests.** PSCI `SYSTEM_RESET` is a cold boot into Android (PIN prompt). Also avoid the
  generic `reboot -f` kernel-restart path; use the PS_HOLD sequence above (`touch /run/tb-reboot` asks the init to do it).

## Release kernels

`VARIANT=release` has no fail-safe landing: a reboot is a PSCI cold start into Android and asks for the PIN.
Boot it only when someone is at the device (`boottest.sh` refuses unless `ATTENDED=1`). Before the first release test
after a series of test boots, power the device off completely once (e.g. from the recovery); otherwise the first
`poweroff` may leave the bootloader hanging. The release rootfs clears the IMEM cookie
(`local.d/01-tb8704f-imem.start`).

USB: the test gadget `g_serial` is self-powered (MaxPower 0), which makes dwc3 set the charger input limit to 0 on every
configuration change. The init and `tb-guard` re-apply 900 mA each round; the release image uses a configfs ACM gadget
with MaxPower 500 instead.

## Rules for anyone testing

- **No real suspend without an RTC alarm.** A real `echo mem > /sys/power/state` without a wake-up source may never
  come back. Use `pm_test` levels, or set `rtc0/wakealarm` (at most 60 s) first (`s2test`, `tb-soak` do this).
- **TrustZone-owned GPIOs: 0-3 and 135-138.** Touching them causes a synchronous external abort. They are excluded with
  `gpio-reserved-ranges` in the device tree; never export or toggle them from user space. Similarly SPI6/I2C4 (sensor hub)
  are XPU protected: probing them resets the SoC.
- **Reserved memory.** The stock `other_ext_region` (0x83300000-0x86afffff, TZ/XPU) must stay reserved in the DTS; using it
  as RAM caused the "random" crashes during bring-up.
- **No unlock/lock, no `oem` commands, no partition table changes.** Don't touch FDE keys or `vdc cryptfs`.
- **After a test series boot the device normally** into Android so the data partition stays consistent.
- The SD card is the only writable storage; before writing, verify that the target really is the SD card (size, type `SD`).
  `sdinstall` does so and refuses anything larger than ~2.5 GB.
- Keep the first boot of a new kernel short (`boottest.sh <tag> 3`) and inspect `runs/<tag>-*/` (dmesg, pstore of the
  previous boot, `summary.txt`). If the device does not return, `boottest.sh` creates `DEVICE_LOST` and refuses further runs
  until you remove it manually.
- The root account of the SD rootfs has no password: use it only via the USB serial gadget / local console, never on a network.
