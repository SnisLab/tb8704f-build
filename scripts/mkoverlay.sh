#!/bin/bash
# Recreates overlay/alpine-noconf.cpio: Alpine 3.24 aarch64 userland (audio/WLAN/GPIO/I2C tools, chroot "/alpine",
# run in the ramdisk via /bin/alp) + the helper scripts from overlay/stage-bin in /bin.
# It is appended to the fastboot ramdisk by build.sh (VARIANT=test).
# Package list/trimming derived from the originally used cpio (file lists compared; musik.wav is regenerated).
# Needs: network, python3, openssl, cpio, dpkg-deb, TB_SRC (+docker or TB_NO_DOCKER=1) for tools/vibe.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
umask 022
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
A=$W/alpine
alpine_fetch "$A" musl musl-utils alsa-utils alsa-ucm-conf iw wpa_supplicant evtest libgpiod i2c-tools qrtr dialog pax-utils
# trimming (as in the original overlay): drop unused pax-utils tools and libcap
rm -f "$A"/usr/bin/{dumpelf,pspax,scanmacho,symtree} "$A"/usr/lib/libcap.so.2* "$A"/usr/lib/libpsx.so.2*
mkdir -p "$A"/{dev,proc,run,sys,tmp,bin,var/lib/alsa,var/run}
fetch_busybox "$W/bb"
install -m 755 "$W/bb/busybox" "$A/bin/busybox"; ln -sf busybox "$A/bin/sh"
# UCM profile + test music
cp -r "$REPO/ucm2/." "$A/usr/share/alsa/ucm2/"
mkdir -p "$A/usr/share/sounds"; python3 "$REPO/scripts/gen-musik.py" "$A/usr/share/sounds/musik.wav"
# /bin helpers
mkdir -p "$W/bin"
cp "$REPO"/overlay/stage-bin/* "$W/bin/"
[ -f "$REPO/tools/vibe" ] || "$REPO/tools/build-vibe.sh"
install -m 755 "$REPO/tools/vibe" "$W/bin/vibe"
chmod 755 "$W"/bin/*
# newc archive, root:root, deterministic order
( cd "$W" && find alpine bin | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet ) > "$REPO/overlay/alpine-noconf.cpio"
ls -l "$REPO/overlay/alpine-noconf.cpio"
