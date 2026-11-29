for r in $(seq 1 60); do
  n=$(( (r % 8) + 1 ))
  for i in $(seq 1 $n); do (while :; do :; done) & done
  sleep 10; kill $(jobs -p) 2>/dev/null; sleep $(( r % 7 + 2 ))
  [ $((r % 5)) = 0 ] && echo "r=$r up=$(cut -d' ' -f1 /proc/uptime) f=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq) t=$(for z in /sys/class/thermal/thermal_zone*; do cat $z/temp; done | sort -n | tail -1) bat=$(cat /sys/class/power_supply/qcom-battery/capacity) $(wscan wlan0 | tail -1)"
  echo "##### SOAK RUNDE $r #####" > /dev/tty0
done; echo SOAK-SURVIVED
