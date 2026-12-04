#!/bin/bash
# Switch all active Logitech devices (mouse, keyboard) to another computer.
#
# Usage: logi-switch.sh <host>
#   <host> is the zero-based Easy-Switch channel: 0 = channel 1, 1 = channel 2, 2 = channel 3.
#
# Requires: openlogi (with a running agent) and jq.
#
# NOT YET TESTED ON REAL HARDWARE -- see the repo README for status. The logic mirrors
# linux/logi-switch.sh exactly; only the paths are macOS-specific, and the device-array
# loop uses a plain `while read` instead of `mapfile` (macOS's built-in /bin/bash is 3.2,
# which doesn't have mapfile -- that's a bash 4+ feature).
set -u

HOST="${1:?give a host (0, 1 or 2)}"
LOG="${LOGI_SWITCH_LOG:-$HOME/Library/Logs/openlogi-flow/logi-switch.log}"
mkdir -p "$(dirname "$LOG")"

# Trim the log file to the last 200 lines
if [ -f "$LOG" ]; then
  tail -n 200 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

# Active devices that support Easy-Switch (duplicate names removed)
DEVICES=()
while IFS= read -r d; do
  [ -n "$d" ] && DEVICES+=("$d")
done < <(openlogi api devices \
  | jq -r '.data.devices[] | select(.online and .capabilities.easy_switch) | .name' \
  | sort -u)

{
  date '+%F %T'
  echo "to host $HOST: ${DEVICES[*]:-no devices found}"
  for d in "${DEVICES[@]}"; do
    openlogi diag host-switch --device "$d" --host "$HOST"
  done
} >> "$LOG" 2>&1
