#!/bin/bash
# Waits for the screen to lock (GNOME) and then switches the mouse and keyboard
# to the "home machine".
#
# Home machine: key "home" in the config file (optional), otherwise host 0
# (Easy-Switch channel 1).
#
# Requires: gdbus, jq, openlogi.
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
