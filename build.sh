#!/bin/bash
# Usage: TB_SRC=<kernel tree> [VARIANT=test|release|android] build.sh <tag> [mode=normal|wdtest|panictest|sdroot] [test_seconds=60]
#
# Environment:
#   TB_SRC        (required) kernel source tree (checkout of SnisLab/linux_lenovo_TB8704), mounted read-only
#   TB_OUT        kernel build directory (default: <repo>/out/kbuild)
#   TB_IMAGE      builder image (default: ghcr.io/snislab/tb8704f-build:24.04)
#   TB_NO_DOCKER  1 = do not start docker, run the build directly (for use inside the builder image / CI)
#   NO_OVERLAY    1 = do not append overlay/alpine-noconf.cpio to the test ramdisk
#   EXTRA_CMDLINE, EXTRA_FRAGS, TB_IGNORE_UNUSED, TB_NOWDT, TB_MAXFREQ, TB_WLAN, TB_CLUSTER1, TB_GOV, TB_IDLE: see README
#
# VARIANT=test (default): fail-safe test kernel (TWRP landing, watchdogs, embedded /init),
#   the Alpine tool overlay (overlay/alpine-noconf.cpio) is appended to the fastboot ramdisk.
# VARIANT=release: plain kernel, no test ramdisk, root=/dev/mmcblk1p1 (microSD). A reboot there
#   is a PSCI cold boot into Android (PIN) -> only boot it together with someone present.
# Results: images/<tag>/ (Image, Image.gz-dtb, dtb, config, initramfs.cpio (test), SHA256SUMS)
set -euo pipefail
TAG=${1:?usage: TB_SRC=<kernel tree> build.sh <tag> [mode] [test_seconds]}; MODE=${2:-normal}; SECS=${3:-60}
AUTO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC=${TB_SRC:-}
[ -n "$SRC" ] || { echo "ERROR: TB_SRC is not set (path to the kernel source tree, e.g. a checkout of SnisLab/linux_lenovo_TB8704)" >&2; exit 1; }
[ -f "$SRC/Makefile" ] || { echo "ERROR: TB_SRC=$SRC is not a kernel tree" >&2; exit 1; }
SRC=$(cd "$SRC" && pwd)
OUT=${TB_OUT:-$AUTO/out/kbuild}
IMG=$AUTO/images/$TAG
DTB=apq8053-lenovo-tb8704f
mkdir -p "$OUT" "$IMG" "$AUTO/initramfs/rootfs/etc"
OUT=$(cd "$OUT" && pwd)
cat > $AUTO/initramfs/rootfs/etc/tb.conf <<CONF
TB_TAG=$TAG
TB_MODE=$MODE
TB_TEST_SECONDS=$SECS
TB_NOWDT=${TB_NOWDT:-0}
TB_MAXFREQ=${TB_MAXFREQ:-}
TB_WLAN=${TB_WLAN:-1}
TB_CLUSTER1=${TB_CLUSTER1:-0}
TB_GOV=${TB_GOV:-}
TB_IDLE=${TB_IDLE:-}
CONF
VARIANT=${VARIANT:-test}
case "$VARIANT" in
test)
  CMDLINE="${TB_IGNORE_UNUSED:-} loglevel=8 rdinit=/init panic=-1 msm_poweroff.restart_priority=200 oops=panic qcom_pon.warm_reset=1 tb_restart_cookie=0x0860065c,0x77665502 g_serial.idVendor=0x18d1 g_serial.idProduct=0x5af0 qcom_wdt.start_at_boot=1 softdog.soft_panic=1 ${EXTRA_CMDLINE:-}"
  USE_INITRAMFS=1;;
android)
  # only used when the bootloader passes no command line; normally BOARD_KERNEL_CMDLINE of the boot image applies
  CMDLINE="panic=-1 oops=panic msm_poweroff.restart_priority=200 qcom_pon.warm_reset=1 tb_restart_cookie=0x0860065c,0x77665502 qcom_wdt.start_at_boot=1 ${EXTRA_CMDLINE:-}"
  USE_INITRAMFS=""; EXTRA_FRAGS="@REPO@/config/tb8704f-android.config @REPO@/config/tb8704f-androidboot.config ${EXTRA_FRAGS:-}";;
release)
  CMDLINE="root=/dev/mmcblk1p1 rootwait rw ${EXTRA_CMDLINE:-}"
  USE_INITRAMFS=""; EXTRA_FRAGS="@REPO@/config/tb8704f-release.config ${EXTRA_FRAGS:-}";;
*) echo "unknown VARIANT $VARIANT"; exit 1;;
esac
if [ "${TB_NO_DOCKER:-0}" = 1 ]; then
  # already inside the builder image (CI): same inner script, no container
  KSRC=$SRC KOUT=$OUT KREPO=$AUTO TAG="$TAG" CMDLINE="$CMDLINE" EXTRA_FRAGS="${EXTRA_FRAGS:-}" USE_INITRAMFS="$USE_INITRAMFS" \
    bash "$AUTO/scripts/kbuild-inner.sh"
else
  TB_IMAGE=${TB_IMAGE:-ghcr.io/snislab/tb8704f-build:24.04}
  docker run --rm --network none \
    --mount type=bind,src=$SRC,dst=/src,readonly \
    --mount type=bind,src=$AUTO,dst=/auto,readonly \
    --mount type=bind,src=$OUT,dst=/out \
    --workdir /out -e KSRC=/src -e KOUT=/out -e KREPO=/auto \
    -e TAG="$TAG" -e CMDLINE="$CMDLINE" -e EXTRA_FRAGS="${EXTRA_FRAGS:-}" -e USE_INITRAMFS="$USE_INITRAMFS" \
    "$TB_IMAGE" /bin/bash /auto/scripts/kbuild-inner.sh
fi
cp $OUT/arch/arm64/boot/Image $IMG/Image
cp $OUT/arch/arm64/boot/dts/qcom/$DTB.dtb $IMG/$DTB.dtb
cp $OUT/.config $IMG/config
gzip -9 -n -c $IMG/Image > $IMG/Image.gz
cat $IMG/Image.gz $IMG/$DTB.dtb > $IMG/Image.gz-dtb
strings $IMG/Image | grep -m1 "Linux version" > $IMG/version.txt || true
echo "VARIANT=$VARIANT" > $IMG/variant.txt
if [ "$VARIANT" = test ]; then
  # same cpio as embedded, passed as fastboot ramdisk (proven v87 path) + Alpine tool overlay
  cp $OUT/usr/initramfs_data.cpio $IMG/initramfs-base.cpio
  cp $AUTO/initramfs/rootfs/etc/tb.conf $IMG/tb.conf
  grep -q "TB_TAG=$TAG" $IMG/initramfs-base.cpio || { echo "tag missing in cpio"; exit 1; }
  if [ -f $AUTO/overlay/alpine-noconf.cpio ] && [ "${NO_OVERLAY:-0}" != 1 ]; then
    cat $IMG/initramfs-base.cpio $AUTO/overlay/alpine-noconf.cpio > $IMG/initramfs.cpio
  else
    cp $IMG/initramfs-base.cpio $IMG/initramfs.cpio
  fi
  ( cd $IMG && sha256sum Image Image.gz-dtb $DTB.dtb config initramfs.cpio > SHA256SUMS )
  sz=$(( $(stat -c %s $IMG/Image.gz-dtb) + $(stat -c %s $IMG/initramfs.cpio) ))
  rd=$(stat -c %s $IMG/initramfs.cpio)
  # LK puts the ramdisk at 0x13600000; >= 38.7 MB crashed the device (ramdump), 37.5 MB is proven
  [ $rd -le 37000000 ] || { echo "ramdisk $rd > 37 MB (LK load area)"; exit 1; }
  [ $sz -le 50000000 ] || { echo "boot payload $sz > 50 MB"; exit 1; }
else
  ( cd $IMG && sha256sum Image Image.gz-dtb $DTB.dtb config > SHA256SUMS )
fi
python3 -c "import struct;d=open('$IMG/Image','rb').read(32);print('image_size=%.1fMB'%(struct.unpack('<Q',d[16:24])[0]/1e6))" | tee $IMG/image_size.txt
echo "BUILD OK: $IMG"; cat $IMG/version.txt
