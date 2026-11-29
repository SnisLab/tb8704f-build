# Firmware

Proprietary Qualcomm/Lenovo firmware is **not** part of this repository and must not be committed or redistributed.
Every file below is read from the partitions of **your own device**. Access is strictly read-only
(`blockdev --setro`, mounts with `ro`; ext4 additionally with `noload` so the journal is not replayed).

## Files the mainline kernel needs

The board device tree (`apq8053-lenovo-tb8704f.dts`) loads these with `firmware-name`; they are looked up under
`/lib/firmware/qcom/msm8953/lenovo/tb8704f/`:

| File(s) | Used by | Source partition (Android name) | Path inside the partition |
|---|---|---|---|
| `wcnss.mdt`, `wcnss.b00` ... `wcnss.bNN` | WLAN/Bluetooth (Pronto/WCNSS remoteproc) | `modem` (vfat) | `image/wcnss.*` |
| `adsp.mdt`, `adsp.b00` ... `adsp.bNN` | audio DSP, sensor hub (ADSP remoteproc) | `modem` (vfat) | `image/adsp.*` |
| `WCNSS_qcom_wlan_nv.bin` | WLAN calibration/NV data | `persist` (ext4) | `/WCNSS_qcom_wlan_nv.bin` |
| `a506_zap.mdt`, `a506_zap.b00` ... `a506_zap.b02` | Adreno 506 secure-mode zap shader | `system` (ext4) | `system/vendor/firmware/a506_zap.*` |

Additionally:

| File | Used by | Source | Target |
|---|---|---|---|
| `a530_pm4.fw`, `a530_pfp.fw` | Adreno 5xx microcode | `system` partition, `system/vendor/firmware/` | `/lib/firmware/qcom/` (and `/lib/firmware/`) |
| `sensors/sns.reg` | sensor registry served to the ADSP sensor hub by the in-kernel `sns-reg` driver | `persist` partition, `/sensors/sns.reg` | `/lib/firmware/qcom/sensors/sns.reg` |
| `WCNSS_qcom_wlan_nv.bin` (legacy path) | older prima-style lookup | `persist` | `/lib/firmware/wlan/prima/` |

(Partition names are the GPT partition names; find them by `PARTNAME` in `/sys/class/block/mmcblk*p*/uevent`.
Select the eMMC by `/sys/block/mmcblkN/device/type == MMC`, never by the number: the numbering of eMMC and SD card
has swapped before.)

## How the test kernel does it

`initramfs/rootfs/init` (`fw_setup`) mounts `modem`, `persist` and `system` read-only below `/fw`, builds a symlink tree
`/fw/lib/...` with the layout above, and points `firmware_class.path` at it. With `TB_MODE=sdroot` it then copies the
(dereferenced) tree once to `/lib/firmware` on the SD card root filesystem (`.tb-fw-copied` marks it).
The copy on the SD card is what the **release** kernel uses (`local.d/10-tb8704f-remoteproc.start` starts the ADSP and
WCNSS remoteprocs once `/lib/firmware` exists, because the built-in drivers probe before the rootfs is mounted).

So the simplest way to populate a fresh SD card is: install the rootfs (`overlay/sdroot.tar.gz`), boot a test kernel
in `sdroot` mode once on that card, then use the same card with the release kernel.

## Manual copy

If you prefer to do it by hand, boot any shell on the device (or a rooted Android), mount the partitions read-only and copy
the files listed above into `/lib/firmware/...` of the SD card. Never write to the eMMC.
