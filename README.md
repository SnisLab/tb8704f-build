# tb8704f-build

Build environment and tools for **mainline Linux on the Lenovo Tab 4 8 Plus (TB-8704F, APQ8053/MSM8953)**.

The kernel itself lives in [SnisLab/linux_lenovo_TB8704](https://github.com/SnisLab/linux_lenovo_TB8704)
(branch `tb8704f/6.12.y`, tags `tb8704f-v6.12.N-1`). This repository contains everything around it:
a reproducible builder image, the kernel configuration fragments, the fail-safe test ramdisk, the
Alpine-based tool/rootfs generators, and the host scripts to boot test kernels safely.

> **Safety first.** Read [docs/safety.md](docs/safety.md) before booting anything. Test kernels are only ever started with
> `fastboot boot`; nothing is flashed and the eMMC is kept read-only.
> Proprietary firmware is not included, see [docs/firmware.md](docs/firmware.md).

## Quick start

```sh
docker pull ghcr.io/snislab/tb8704f-build:24.04
git clone https://github.com/SnisLab/tb8704f-build && cd tb8704f-build
git clone --branch tb8704f/6.12.y https://github.com/SnisLab/linux_lenovo_TB8704 ../linux

# initramfs binaries (busybox, wscan, btscan) are not committed; and the Alpine overlay / SD rootfs:
export TB_SRC=$PWD/../linux
scripts/prepare-initramfs.sh
scripts/mkoverlay.sh            # -> overlay/alpine-noconf.cpio
scripts/mkrootfs.sh             # -> overlay/sdroot.tar.gz

# fail-safe test kernel (images/mytag/)
./build.sh mytag
# plain release kernel, root=/dev/mmcblk1p1 (images/mytag-rel/)
VARIANT=release ./build.sh mytag-rel
```

`build.sh <tag> [mode=normal|sdroot|wdtest|panictest] [test_seconds]`; results go to `images/<tag>/`
(`Image.gz-dtb`, `*.dtb`, `config`, `initramfs.cpio` for test builds, `SHA256SUMS`).

| Variable | Meaning |
|---|---|
| `TB_SRC` | **required**: kernel source tree |
| `TB_OUT` | kernel build dir (default `out/kbuild`; keep one per kernel version) |
| `TB_IMAGE` | builder image (default `ghcr.io/snislab/tb8704f-build:24.04`) |
| `TB_NO_DOCKER=1` | run the build directly, e.g. when already inside the builder image (used by CI) |
| `VARIANT` | `test` (default) or `release` |
| `NO_OVERLAY=1` | do not append `overlay/alpine-noconf.cpio` to the test ramdisk |
| `EXTRA_CMDLINE`, `EXTRA_FRAGS`, `TB_IGNORE_UNUSED`, `TB_NOWDT`, `TB_MAXFREQ`, `TB_WLAN`, `TB_CLUSTER1`, `TB_GOV`, `TB_IDLE` | extra kernel command line / Kconfig fragments / test-init knobs, see `build.sh` and `initramfs/rootfs/init` |

A fresh configuration starts from `config/tb8704f-base.config` (not from defconfig) and merges the fragments in `config/`.
Test payloads: ramdisk at most 37 MB and kernel + ramdisk at most 50 MB; `build.sh` enforces it. The bootloader loads the ramdisk at 0x13600000; a 37.5 MB ramdisk boots, 38.7 MB and more send the device into the Qualcomm ramdump mode.
`build.sh` writes `initramfs/rootfs/etc/tb.conf` (git-ignored) for the embedded init.

## Booting

Test kernel (temporary, with automatic fall-back to recovery; device in fastboot mode):

```sh
fastboot boot images/mytag/Image.gz-dtb images/mytag/initramfs.cpio
# or with logging/pstore collection and safe landing handling:
TB_SERIAL=<fastboot serial> test/boottest.sh mytag [hold_seconds] [max_wait]
RUNCMD="$(cat test/soak.cmd)" TB_SERIAL=... test/boottest.sh mytag 3     # run a command in the test kernel
python3 test/usbsh.py run 'cmd' [timeout] | get <remote> <local> | put <local> <remote>   # USB serial shell
```

Release kernel (with SD card rootfs; **no** fail-safe landing, only boot with someone present):

```sh
fastboot boot images/mytag-rel/Image.gz-dtb      # ATTENDED=1 is required by boottest.sh
```

Modes of the test kernel: `normal` (BusyBox ramdisk plus Alpine tools via `/bin/alp <cmd>`), `sdroot`
(set up firmware/ADSP/WLAN and `switch_root` into Alpine 3.24 on the microSD labelled `tbroot`; `tb-guard` keeps the
watchdogs fed and enforces the test duration).

Installing the SD rootfs: boot a `normal` test kernel, then
`python3 test/usbsh.py put overlay/sdroot.tar.gz /tmp/sdroot.tar.gz && python3 test/usbsh.py run /bin/sdinstall 300`
(`sdinstall` checks the device is an SD card of at most ~2.5 GB, and formats it ext4).

> **The SD rootfs is a development image: root has no password.** Log in only via the USB serial gadget or the local
> console. `dropbear` is installed but not enabled. Do not connect it to untrusted networks.

## Directory overview

| Path | Content |
|---|---|
| `docker/` | builder image (Ubuntu 24.04 + aarch64 cross toolchain) |
| `build.sh`, `scripts/kbuild-inner.sh` | kernel build (docker or `TB_NO_DOCKER=1`) |
| `config/` | Kconfig fragments merged by `build.sh` |
| `initramfs/` | test ramdisk: `list` and `rootfs/init` (fail-safe init: watchdogs, firmware, WLAN, sdroot) |
| `overlay/` | `stage-bin/` helper scripts for the ramdisk, `sdroot-local/` files for the SD rootfs (blobs are generated, not committed) |
| `scripts/` | `prepare-initramfs.sh`, `mkoverlay.sh`, `mkrootfs.sh`, `gen-musik.py`, `lib.sh` |
| `keys/alpine/` | Alpine package signing keys (public), used by `tools/alpine-fetch.py` |
| `tools/` | `alpine-fetch.py` (verified Alpine package download, nothing is executed), `wscan`/`btscan`/`vibe` sources + builders, `otgwatch.sh` |
| `ucm2/` | ALSA UCM profile `lenovo-tb8704f` (copied into both Alpine trees) |
| `test/` | `boottest.sh`, `usbsh.py`, `soak.cmd`, `stress.cmd`, `stress4.cmd` |
| `docs/` | [safety.md](docs/safety.md), [firmware.md](docs/firmware.md) |
| `.github/workflows/` | builder image (`docker.yml`) and kernel compile check (`kernel.yml`) |

### Where the not-committed binaries come from

| Generated file | Source |
|---|---|
| `initramfs/rootfs/bin/busybox` | Ubuntu `busybox-static` 1:1.37.0-7ubuntu1 arm64 (sha256 pinned in `scripts/lib.sh`); byte-identical to the one used so far |
| `initramfs/rootfs/bin/wscan`, `btscan`, `tools/vibe` | `tools/*.c`, static nolibc build against the kernel tree's headers (byte-identical when built against the 6.12.0 tree; other trees give functionally identical but different binaries) |
| `overlay/alpine-noconf.cpio` | `scripts/mkoverlay.sh`: Alpine v3.24 aarch64 packages via `tools/alpine-fetch.py` + `stage-bin/` + `ucm2/` |
| `overlay/sdroot.tar.gz` | `scripts/mkrootfs.sh`: Alpine v3.24 aarch64 packages + `sdroot-local/` + OpenRC runlevels |

Alpine tracks `v3.24` (rolling patch updates), so package versions drift over time. The package lists were reconstructed
by comparing file lists with the originally used archives and match them exactly at the time of writing.
The signing keys in `keys/alpine/` are the aarch64 keys shipped by the `alpine-keys` package
(`/etc/apk/keys` of an Alpine system; `usr/share/apk/keys/aarch64/`); compare their fingerprints with
<https://alpinelinux.org/downloads/> if you want to verify them independently.
The test music `musik.wav` is generated by `scripts/gen-musik.py` (same kind of file, not bit-identical).

## CI

* `docker.yml` builds and pushes `ghcr.io/snislab/tb8704f-build` (`24.04`, `latest`) when `docker/**` changes on `main`, weekly, or on demand.
* `kernel.yml` is a compile check of a kernel ref (default `tb8704f/6.12.y`) for the release and test variants inside the builder image
  (`TB_NO_DOCKER=1`, `NO_OVERLAY=1`) and uploads `Image.gz-dtb`, dtb, config and `SHA256SUMS`. Trigger: manual, weekly, or `repository_dispatch` type `kernel-push`.

The **update check for new upstream 6.12.y stable releases runs in the kernel repository**
(`.github/workflows/stable-check.yml` in SnisLab/linux_lenovo_TB8704) and uses only the built-in `GITHUB_TOKEN`;
nothing has to be configured here. It creates a parentless snapshot of the new stable tag, rebases our patches onto it as
branch `update/6.12.N`, runs the build with this repository, and opens an issue `6.12.N available` with the result.
The kernel repo also has a `build.yml` that builds a ref with this repository's tooling and publishes releases for
`tb8704f-v*` tags.

## Updating to a new 6.12.y

1. `stable-check` opens the issue and pushes `update/6.12.N` (never `tb8704f/6.12.y` itself).
2. Build and **test on the device manually** (test variant first, then release with someone present).
3. If good: tag `tb8704f-v6.12.N-1` on the update branch and force-push it to `tb8704f/6.12.y`
   (the branch history starts at the snapshot commit `Linux 6.12.N`).
4. Run the kernel repo's `build` workflow for the tag to publish the release files.

## Android 16 (work in progress)

- `config/tb8704f-android.config`: Kconfig fragment for Android 16 (AOSP `kernel/configs` `b/android-6.12`
  base requirements; ACK-only options skipped). Use it as the last fragment: `EXTRA_FRAGS=/auto/config/tb8704f-android.config`.
  With it, a test payload including the Alpine overlay is ~43 MB (ramdisk 29 MB).
- `VARIANT=android ./build.sh <tag>`: kernel for Android boot images (no embedded ramdisk, command line from the boot
  image, configfs USB for adb; fragments `tb8704f-android.config` + `tb8704f-androidboot.config`).
- `test/sdflash.py`: partition the 32 GB microSD and write images to it from a running test kernel over the USB shell
  (~4 MB/s, sha256 per chunk and of the whole partition; refuses anything but an SD card of 29–33 GB on sdhc_2).
- `docker/aosp/Dockerfile` → `ghcr.io/snislab/tb8704f-aosp:24.04`: build environment for LineageOS 23.x / PixelOS.

## Related repositories

* [SnisLab/linux_lenovo_TB8704](https://github.com/SnisLab/linux_lenovo_TB8704): kernel
* [SnisLab/android_device_lenovo_TB8704](https://github.com/SnisLab/android_device_lenovo_TB8704): Android device tree
* [SnisLab/android_recovery_lenovo_TB8704](https://github.com/SnisLab/android_recovery_lenovo_TB8704): recovery (TWRP), the landing point of the fail-safe

## License

Scripts and tools: GPL-2.0 (see `LICENSE`). Alpine and Ubuntu packages that the scripts download keep their own licenses.
