#!/bin/sh
# rebuild tools/btscan (static, nolibc); see build-nolibc.sh for TB_SRC / TB_IMAGE / TB_NO_DOCKER
exec "$(dirname "$0")/build-nolibc.sh" btscan
