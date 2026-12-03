#!/bin/bash
# Wacht op het vergrendelen van het scherm (GNOME) en zet dan muis en toetsenbord
# over naar de "thuismachine".
#
# Thuismachine: sleutel "home" in het configuratiebestand (optioneel), anders host 0
# (Easy-Switch-kanaal 1).
#
# Vereist: gdbus, jq, openlogi.
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${LOGI_SWITCH_CONFIG:-$HOME/.config/logi-switch/config.json}"

HOME_HOST=0
if [ -f "$CONFIG" ]; then
  HOME_HOST="$(jq -r '.home // 0' "$CONFIG")"
fi

gdbus monitor --session --dest org.gnome.ScreenSaver | while read -r line; do
  case "$line" in
    *"ActiveChanged (true,)"*) "$DIR/logi-switch.sh" "$HOME_HOST" ;;
  esac
done
