#!/bin/bash
# Kernel build step of build.sh. Runs inside the builder container (docker mode) or directly (TB_NO_DOCKER=1).
# Input (environment): KSRC (kernel tree), KOUT (build dir), KREPO (this repository),
#                      TAG, CMDLINE, EXTRA_FRAGS (@REPO@ = $KREPO), USE_INITRAMFS (1 = embed initramfs/list)
set -euo pipefail
: "${KSRC:?}" "${KOUT:?}" "${KREPO:?}"
EXTRA_FRAGS=${EXTRA_FRAGS//@REPO@/$KREPO}
INITRAMFS=""
if [ -n "${USE_INITRAMFS:-}" ]; then
  # initramfs/list uses @REPO@ as a placeholder for the repository path; regenerating it also forces a new cpio
  INITRAMFS=$KOUT/initramfs.list
  sed "s|@REPO@|$KREPO|g" "$KREPO/initramfs/list" > "$INITRAMFS"
fi
M="make -C $KSRC O=$KOUT ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j$(nproc)"
if [ ! -f $KOUT/.config ]; then cp $KREPO/config/tb8704f-base.config $KOUT/.config && $M olddefconfig; fi
$KSRC/scripts/kconfig/merge_config.sh -m -O $KOUT $KOUT/.config $KSRC/arch/arm64/configs/msm8953.config $KREPO/config/tb8704f-slim.config $KREPO/config/tb8704f-failsafe.config $KREPO/config/tb8704f-display.config $KREPO/config/tb8704f-drm.config $KREPO/config/tb8704f-wlan.config $KREPO/config/tb8704f-audio.config $KREPO/config/tb8704f-misc.config ${EXTRA_FRAGS:-} >/dev/null
$KSRC/scripts/config --file $KOUT/.config --set-str LOCALVERSION "-tbauto" \
   --set-str INITRAMFS_SOURCE "$INITRAMFS" --set-str CMDLINE "$CMDLINE"
$M olddefconfig >/dev/null
for s in QCOM_WDT PANIC_ON_OOPS PANIC_TIMEOUT HARDLOCKUP_DETECTOR SOFTLOCKUP_DETECTOR DETECT_HUNG_TASK WATCHDOG_OPEN_TIMEOUT USB_G_SERIAL DRM CMDLINE_FORCE; do grep -E "^(# )?CONFIG_$s[= ]" $KOUT/.config || true; done
$M Image dtbs > $KOUT/build.log 2>&1 || { grep -iE "error" $KOUT/build.log | head -20; exit 1; }
