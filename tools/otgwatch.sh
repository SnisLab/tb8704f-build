#!/bin/sh
# OTG test helper: shows Type-C role, USB devices and disks on tty1 for 300 s, logs to /tmp/otg.log
BB=/bin/busybox; [ -x $BB ] || BB=/usr/local/lib/tb/busybox
P=/sys/class/typec/port0; mount -t debugfs none /sys/kernel/debug 2>/dev/null
T=$(ls -d /sys/kernel/debug/usb/tcpm* 2>/dev/null | head -1)
i=300; while [ $i -gt 0 ]; do
  dr=$(cat $P/data_role 2>/dev/null); pr=$(cat $P/power_role 2>/dev/null)
  part=$([ -e /sys/class/typec/port0-partner ] && echo ja || echo nein)
  devs=""; for d in /sys/bus/usb/devices/[0-9]-[0-9]*; do [ -f $d/product ] && devs="$devs [$(cat $d/product)]"; done
  blk=$(ls /sys/block | grep sd | tr "\n" " ")
  echo "noch ${i}s | daten=$dr | strom=$pr | partner=$part | usb:$devs | disk:$blk" > /dev/tty1
  echo "$(cut -d' ' -f1 /proc/uptime) daten=$dr strom=$pr partner=$part usb:$devs disk:$blk" >> /tmp/otg.log
  [ -n "$T" ] && cat $T/log >> /tmp/tcpm.log 2>/dev/null
  i=$((i-1)); $BB sleep 1
done
dmesg | grep -v TBAUTO > /tmp/otg-dmesg.log
echo "OTG-TEST ENDE - PC-Kabel wieder anstecken" > /dev/tty1
