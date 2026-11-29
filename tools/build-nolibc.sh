#!/bin/sh
# usage: build-nolibc.sh <name>   -> builds tools/<name>.c into tools/<name> (static aarch64, nolibc, stripped)
# Needs TB_SRC (kernel tree providing tools/include/nolibc and the uapi headers).
# TB_NO_DOCKER=1: run directly (inside the builder image); otherwise in docker (TB_IMAGE).
set -e
N=${1:?usage: build-nolibc.sh <name>}
cd "$(dirname "$0")"
[ -n "${TB_SRC:-}" ] || { echo "ERROR: TB_SRC is not set" >&2; exit 1; }
SRC=$(cd "$TB_SRC" && pwd)
CMD="make -s -C \$S ARCH=arm64 INSTALL_HDR_PATH=/tmp/hdr O=/tmp/ob headers_install >/dev/null 2>&1; aarch64-linux-gnu-gcc -static -nostdlib -fno-stack-protector -O2 -Wall -Wno-unused-function -I/tmp/hdr/include -include \$S/tools/include/nolibc/nolibc.h -o \$T/$N \$T/$N.c -lgcc && aarch64-linux-gnu-strip \$T/$N"
if [ "${TB_NO_DOCKER:-0}" = 1 ]; then
  S=$SRC T=$PWD sh -c "$CMD"
else
  docker run --rm --network none -v "$SRC":/src:ro -v "$PWD":/t -w /t -e S=/src -e T=/t \
    "${TB_IMAGE:-ghcr.io/snislab/tb8704f-build:24.04}" sh -c "$CMD"
fi
