#!/bin/bash
# Recreates overlay/sdroot.tar.gz: Alpine 3.24 aarch64 root filesystem for the microSD card (label tbroot, ext4).
# Install it with overlay/stage-bin/sdinstall from a running test kernel (see README).
# Package list taken from the originally used rootfs (file lists compared 1:1).
# Needs: network, python3, openssl, dpkg-deb, tar.
#
# DEV IMAGE: root has NO password (Alpine default); access only via the USB serial gadget / local console.
# Do not expose this image to a network (dropbear is installed but not enabled).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
umask 022
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
R=$W/root; L=$REPO/overlay/sdroot-local
alpine_fetch "$R" alpine-baselayout alpine-release alpine-keys apk-tools busybox busybox-openrc busybox-mdev-openrc \
    busybox-binsh mdev-conf openrc tzdata e2fsprogs alsa-utils alsa-ucm-conf iw wpa_supplicant chrony dropbear \
    dropbear-openrc evtest libgpiod
cd "$R"
printf 'https://dl-cdn.alpinelinux.org/alpine/v3.24/main\nhttps://dl-cdn.alpinelinux.org/alpine/v3.24/community\n' > etc/apk/repositories
echo tb8704f > etc/hostname
echo "TB-8704F sdroot $(date -u +%F)" > etc/tb-sdroot
mkdir -p etc/local.d usr/local/{sbin,lib/tb} lib/firmware
cp "$L"/*.start etc/local.d/; chmod 755 etc/local.d/*.start
cp "$L/99-tb8704f.conf" etc/sysctl.d/
cp "$L/fstab" "$L/inittab" etc/
install -m 755 "$L"/sbin/* usr/local/sbin/
fetch_busybox "$W/bb"; install -m 755 "$W/bb/busybox" usr/local/lib/tb/busybox
cp -r "$REPO/ucm2/." usr/share/alsa/ucm2/
mkdir -p usr/share/sounds; python3 "$REPO/scripts/gen-musik.py" usr/share/sounds/musik.wav
# OpenRC runlevels
rl() { lvl=$1; shift; mkdir -p etc/runlevels/$lvl; for s in "$@"; do ln -sf /etc/init.d/$s etc/runlevels/$lvl/$s; done; }
rl sysinit devfs dmesg mdev
rl boot bootmisc hostname sysctl syslog
rl default local
rl shutdown killprocs mount-ro savecache
tar --numeric-owner --owner=0 --group=0 --sort=name -czf "$REPO/overlay/sdroot.tar.gz" .
ls -l "$REPO/overlay/sdroot.tar.gz"
