#!/usr/bin/env bash
set -euo pipefail
dir=/var/lib/pager
log=$dir/messages.log
rtl=0
mm=0
# Restrict process checks to this decoder on unified cgroup systems.
group=/sys/fs/cgroup/system.slice/pager-decode.service/cgroup.procs
if [[ -f /sys/fs/cgroup/cgroup.controllers ]]; then
  if [[ -r $group ]]; then
    while read -r pid; do
      name=$(cat "/proc/$pid/comm" 2>/dev/null || true)
      case "$name" in rtl_fm) rtl=1;; multimon-ng) mm=1;; esac
    done < "$group"
  fi
else
  pidof rtl_fm >/dev/null && rtl=1
  pidof multimon-ng >/dev/null && mm=1
fi
now=$(date +%s)
age=999999
size=0
if [[ -f $log ]]; then
  read -r modified size < <(stat -c '%Y %s' "$log")
  age=$((now-modified))
fi
status=degraded
if (( rtl && mm )); then
  status=running
  if (( size > 0 && age <= 1200 )); then status=live; fi
fi
tmp=$(mktemp "$dir/.health.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf '{"status":"%s","rtl_fm":%s,"multimon":%s,"log_age_sec":%s,"log_bytes":%s,"updated_at":%s}\n' \
  "$status" "$rtl" "$mm" "$age" "$size" "$now" > "$tmp"
chmod 644 "$tmp"
mv -fT "$tmp" "$dir/health.json"
