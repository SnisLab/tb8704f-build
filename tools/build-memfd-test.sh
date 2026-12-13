#!/bin/sh
# Build tools/memfd-ashmem-test (static aarch64, nolibc). Needs TB_SRC like build-nolibc.sh.
# Default TB_SRC: the android 6.12.119 kernel tree.
export TB_SRC=${TB_SRC:-/work/tb8704f/mainline/src/claude-6.12.119}
exec "$(dirname "$0")/build-nolibc.sh" memfd-ashmem-test
