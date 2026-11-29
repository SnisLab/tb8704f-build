#!/bin/bash
# Recreates the binaries that are NOT committed but referenced by initramfs/list:
#   initramfs/rootfs/bin/busybox  Ubuntu busybox-static 1:1.37.0-7ubuntu1 (arm64), sha256 pinned in scripts/lib.sh
#   initramfs/rootfs/usr/share/licenses/busybox-static/copyright   (from the same .deb)
#   initramfs/rootfs/bin/wscan, bin/btscan   tools/*.c built with nolibc (needs TB_SRC, docker or TB_NO_DOCKER=1)
# Needs: curl, dpkg-deb, and docker (or TB_NO_DOCKER=1 inside the builder image).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
R=$REPO/initramfs/rootfs
mkdir -p "$R/bin" "$R/usr/share/licenses/busybox-static"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fetch_busybox "$T"
install -m 755 "$T/busybox" "$R/bin/busybox"
install -m 644 "$T/copyright" "$R/usr/share/licenses/busybox-static/copyright"
for n in wscan btscan; do
    "$REPO/tools/build-$n.sh"
    install -m 755 "$REPO/tools/$n" "$R/bin/$n"
done
( cd "$R" && sha256sum bin/busybox bin/wscan bin/btscan )
