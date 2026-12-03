#!/bin/bash
# Zet alle actieve Logitech-apparaten (muis, toetsenbord) over naar een andere computer.
#
# Gebruik: logi-switch.sh <host>
#   <host> is het nul-gebaseerde Easy-Switch-kanaal: 0 = kanaal 1, 1 = kanaal 2, 2 = kanaal 3.
#
# Vereist: openlogi (met draaiende agent) en jq.
set -u

HOST="${1:?geef een host op (0, 1 of 2)}"
LOG="${LOGI_SWITCH_LOG:-$HOME/.cache/logi-switch.log}"
mkdir -p "$(dirname "$LOG")"

# Logbestand beperken tot de laatste 200 regels
if [ -f "$LOG" ]; then
  tail -n 200 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

# Actieve apparaten die Easy-Switch ondersteunen (dubbele namen verwijderd)
mapfile -t DEVICES < <(openlogi api devices \
  | jq -r '.data.devices[] | select(.online and .capabilities.easy_switch) | .name' \
  | sort -u)

{
  date '+%F %T'
  echo "naar host $HOST: ${DEVICES[*]:-geen apparaten gevonden}"
  for d in "${DEVICES[@]}"; do
    openlogi diag host-switch --device "$d" --host "$HOST"
  done
} >> "$LOG" 2>&1
