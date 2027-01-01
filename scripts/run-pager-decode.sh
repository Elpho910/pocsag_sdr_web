#!/usr/bin/env bash
set -euo pipefail

# systemd loads the EnvironmentFile; never execute it as shell code.
: "${RTL_DEVICE:=0}"
: "${RTL_FREQUENCY:=148.7125M}"
: "${RTL_SAMPLE_RATE:=22050}"
: "${RTL_ATAN_MODE:=${RTL_AGC_MODE:-fast}}"
: "${RTL_FIR_SIZE:=0}"
: "${RTL_GAIN:=}"
: "${RTL_PPM:=}"
: "${POCSAG_MODES:=POCSAG512 POCSAG1200 POCSAG2400}"
: "${BCH_LEVEL:=${MULTIMON_BATCH:-1}}"
: "${DEDUP_WINDOW:=60}"
export DEDUP_WINDOW

set -f
[[ $RTL_ATAN_MODE =~ ^(std|fast|lut)$ && $BCH_LEVEL =~ ^[012]$ && $DEDUP_WINDOW =~ ^[0-9]+$ ]] || exit 2
[[ $RTL_PPM =~ ^(-?[0-9]+)?$ && $RTL_FIR_SIZE =~ ^[0-9]+$ ]] || exit 2
mkdir -p /var/lib/pager
rtl_cmd=(rtl_fm -d "$RTL_DEVICE" -E dc -F "$RTL_FIR_SIZE" -A "$RTL_ATAN_MODE")
if [[ -n "$RTL_GAIN" ]]; then
  rtl_cmd+=(-g "$RTL_GAIN")
fi
if [[ -n "$RTL_PPM" ]]; then
  rtl_cmd+=(-p "$RTL_PPM")
fi
rtl_cmd+=(-f "$RTL_FREQUENCY" -s "$RTL_SAMPLE_RATE" -)

mm_cmd=(multimon-ng -q -b "$BCH_LEVEL" -c)
for mode in $POCSAG_MODES; do
  [[ $mode =~ ^POCSAG(512|1200|2400)$ ]] || exit 2
  mm_cmd+=(-a "$mode")
done
mm_cmd+=(-f alpha -t raw /dev/stdin)

# A failed pipeline exits; systemd owns restart policy.
"${rtl_cmd[@]}" 2>>/var/lib/pager/rtl_fm.err | "${mm_cmd[@]}" | /usr/local/bin/pager-clean-filter.py >> /var/lib/pager/messages.log
