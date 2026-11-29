#!/bin/bash
# Usage: TB_SERIAL=<device serial> boottest.sh <tag> [hold_seconds=20] [max_wait=420]
# Temporary `fastboot boot` of images/<tag> (NEVER flash). Safe landing points:
# recovery (TWRP from the device, via PON reason preset) or fastboot; Android = fallback.
#  1. bring device to fastboot          4. ask /init to reboot (touch /run/tb-reboot)
#  2. fastboot boot payload             5. wait for landing (recovery/fastboot/android)
#  3. via USB shell: collect dmesg,     6. if the kernel never reached USB or died early:
#     pstore(prev boot), diagnostics       boot a reader kernel to fetch its pstore
set -uo pipefail
TAG=$1; HOLD=${2:-20}; MAXWAIT=${3:-420}
SERIAL=${TB_SERIAL:?set TB_SERIAL to the fastboot/adb serial of your device (fastboot devices)}
AUTO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)   # repository root
IMG=$AUTO/images/$TAG
READER=${READER:-$(cat $AUTO/READER 2>/dev/null)}
RUN=$AUTO/runs/$TAG-$(date -u +%Y%m%dT%H%M%SZ)
LOCK=$AUTO/DEVICE_LOST
USBSH="python3 $AUTO/test/usbsh.py"
mkdir -p "$RUN"; LOG=$RUN/timeline.log; t0=$(date +%s)
say() { echo "[$(date -u +%H:%M:%S) +$(( $(date +%s) - t0 ))s] $*" | tee -a "$LOG" >&2; }
fb() { fastboot devices 2>/dev/null | grep -q $SERIAL; }
adbstate() { adb -s $SERIAL get-state 2>/dev/null | tr -d '\r'; }

[ -e "$LOCK" ] && { say "ABORT: $LOCK exists"; exit 3; }
[ -f "$IMG/Image.gz-dtb" ] || { say "ABORT: no payload $IMG"; exit 1; }
# release kernels have no fail-safe landing (reboot = PSCI cold boot -> Android PIN): only boot it with someone present
if grep -q "VARIANT=release" "$IMG/variant.txt" 2>/dev/null && [ "${ATTENDED:-0}" != 1 ]; then
    say "ABORT: release image needs ATTENDED=1"; exit 1
fi
( cd "$IMG" && sha256sum -c SHA256SUMS --quiet ) || { say "ABORT: checksum mismatch"; exit 1; }

to_fastboot() {
    fb && return 0
    for i in $(seq 1 30); do
        st=$(adbstate)
        case "$st" in
            recovery|device) say "adb=$st -> reboot bootloader"; adb -s $SERIAL reboot bootloader; break;;
        esac
        if $USBSH probe >/dev/null 2>&1; then
            say "tbauto kernel running -> request reboot"
            $USBSH run 'touch /run/tb-reboot' 5 >/dev/null 2>&1
        fi
        adb devices | grep -q "$SERIAL.*unauthorized" && { adb kill-server; adb start-server; } >/dev/null 2>&1
        sleep 2
    done
    for i in $(seq 1 90); do fb && return 0; sleep 1; done
    return 1
}

# wait until device lands somewhere safe; prints landing
wait_landing() {
    local start=$(date +%s)
    while :; do
        el=$(( $(date +%s) - start ))
        fb && { echo fastboot; return 0; }
        st=$(adbstate)
        [ "$st" = recovery ] && { echo recovery; return 0; }
        [ "$st" = device ] && { echo android; return 0; }
        adb devices 2>/dev/null | grep -q "$SERIAL.*unauthorized" && { echo android-locked; return 0; }
        [ $el -ge "$1" ] && { echo none; return 1; }
        sleep 2
    done
}

collect_usb() {  # $1 = prefix
    local p=$1
    $USBSH run 'dmesg' 60 > "$RUN/$p-dmesg.txt" 2>&1
    $USBSH run 'ls -la /sys/fs/pstore' 20 > "$RUN/$p-pstore.ls" 2>&1
    for f in $($USBSH run "ls /sys/fs/pstore" 10 2>/dev/null | tr -d "\r" | grep -E "^[a-z]"); do
        $USBSH get /sys/fs/pstore/$f "$RUN/$p-prev-$f" >/dev/null 2>&1
    done
    $USBSH run 'cat /sys/class/watchdog/watchdog0/state /sys/class/watchdog/watchdog0/timeout; cat /proc/uptime' 10 > "$RUN/$p-state.txt" 2>&1
}

boot_payload() {  # $1 image dir; 0=USB shell up, 1=nothing, 2=back in fastboot
    say "fastboot boot $(basename $1) (temporary, no flash)"
    local rd=""; [ -f "$1/initramfs.cpio" ] && rd="$1/initramfs.cpio"
    fastboot -s $SERIAL ${FB_ARGS:-} boot "$1/Image.gz-dtb" $rd >> "$LOG" 2>&1
    sleep 3
    for i in $(seq 1 60); do
        $USBSH probe >/dev/null 2>&1 && return 0
        fb && return 2
        sleep 1
    done
    return 1
}

to_fastboot || { say "FAIL: cannot reach fastboot"; touch "$LOCK"; exit 2; }
tb=$(date +%s)
boot_payload "$IMG"; r=$?
if [ $r = 0 ]; then
    for i in $(seq 1 20); do
        $USBSH run 'echo RE""ADY' 3 2>/dev/null | grep -q READY && break
        sleep 1
    done
    say "USB shell up after $(( $(date +%s) - tb ))s; holding ${HOLD}s"
    if [ -n "${RUNCMD:-}" ]; then
        $USBSH run "$RUNCMD" "${RUNCMD_TIMEOUT:-60}" > "$RUN/run-cmd.txt" 2>&1
        say "RUNCMD done ($(wc -l < "$RUN/run-cmd.txt") lines)"
    fi
    sleep "$HOLD"
    if $USBSH probe >/dev/null 2>&1; then
        collect_usb run
        say "collected; requesting reboot"
        $USBSH run 'touch /run/tb-reboot' 5 >/dev/null 2>&1
        RESULT=USB_OK
    else
        say "USB shell vanished during hold"; RESULT=USB_LOST
    fi
else
    say "no USB shell (r=$r)"; RESULT=NO_USB
fi

land=$(wait_landing "$MAXWAIT")
say "landed: $land after $(( $(date +%s) - tb ))s"
if [ "$land" = none ]; then
    say "FAIL: no safe landing within ${MAXWAIT}s"; touch "$LOCK"; echo "NO_RETURN" > "$RUN/RESULT"; exit 2
fi
[ "$land" = android-locked ] && say "WARN: Android PIN screen – needs a person to enter the PIN"

# crash/early death: fetch pstore with a reader kernel
if [ "$RESULT" != USB_OK ] && [ -n "$READER" ] && [ "$land" != android-locked ]; then
    say "booting reader $READER for pstore"
    if to_fastboot && boot_payload "$AUTO/images/$READER"; then
        collect_usb reader; $USBSH run 'touch /run/tb-reboot' 5 >/dev/null 2>&1
    fi
    land=$(wait_landing "$MAXWAIT"); say "reader landed: $land"
fi

{
  echo "tag=$TAG result=$RESULT landing=$land"
  for f in "$RUN"/run-dmesg.txt "$RUN"/reader-prev-console-ramoops*; do
      [ -f "$f" ] || continue
      echo "== $(basename $f)"
      grep -aE "Linux version|Kernel panic|Internal error|Unable to handle|BUG:|Oops|lockup|watchdog|reboot mode" "$f" | head -15
      grep -aE "^\s+[a-z_0-9.]+\+0x" "$f" | head -8
  done
} > "$RUN/summary.txt"
echo "$RESULT $land" > "$RUN/RESULT"
say "run dir: $RUN"; cat "$RUN/summary.txt"
