#!/bin/bash
# Installs openlogi-flow: copies the scripts to a fixed location and sets up autostart
# via systemd user services (restarts itself on a crash, logs via journalctl --user).
#
# Usage:
#   ./install.sh              install / update
#   ./install.sh --uninstall  disable services and remove installed files
#
# `openlogi`, `jq` and `gdbus` are hard requirements: without them, this script stops with
# an ERROR and nothing is changed. The GTK/AppIndicator bindings are only needed for the
# tray icon; if they're missing, only lock-watch is installed (which doesn't need them),
# and that's reported clearly -- no silent partial install.
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/.local/share/openlogi-flow"
UNIT_DIR="$HOME/.config/systemd/user"
AUTOSTART_DIR="$HOME/.config/autostart"

log()  { echo "==> $*"; }
warn() { echo "!! $*" >&2; }
err()  { echo "ERROR: $*" >&2; }

uninstall() {
  log "Removing openlogi-flow"
  systemctl --user disable --now openlogi-flow-tray.service openlogi-flow-lock-watch.service 2>/dev/null
  rm -f "$UNIT_DIR/openlogi-flow-tray.service" "$UNIT_DIR/openlogi-flow-lock-watch.service"
  systemctl --user daemon-reload
  rm -rf "$INSTALL_DIR"
  log "Done. Your config file (~/.config/logi-switch/config.json) was NOT removed."
  exit 0
}

[ "${1:-}" = "--uninstall" ] && uninstall

# --- Check requirements --------------------------------------------------
missing_cmds=()
for cmd in jq gdbus openlogi; do
  command -v "$cmd" >/dev/null 2>&1 || missing_cmds+=("$cmd")
done

missing_pkgs=()
python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" \
  >/dev/null 2>&1 || missing_pkgs+=("python3-gi" "gir1.2-gtk-3.0")
python3 -c "import gi; gi.require_version('AyatanaAppIndicator3','0.1'); from gi.repository import AyatanaAppIndicator3" \
  >/dev/null 2>&1 || missing_pkgs+=("gir1.2-ayatanaappindicator3-0.1")

openlogi_missing=0
printf '%s\n' "${missing_cmds[@]}" | grep -qx openlogi && openlogi_missing=1

# Everything installable via apt (not openlogi, that's not an apt package)
apt_missing=()
for c in "${missing_cmds[@]}"; do [ -n "$c" ] && [ "$c" != "openlogi" ] && apt_missing+=("$c"); done
apt_missing+=("${missing_pkgs[@]}")

if [ "${#apt_missing[@]}" -gt 0 ] && command -v apt-get >/dev/null 2>&1; then
  log "Missing packages: ${apt_missing[*]}"
  read -r -p "Install with 'sudo apt-get install'? [y/N] " reply
  if [[ "$reply" =~ ^[Yy]$ ]]; then
    sudo apt-get install -y "${apt_missing[@]}" || warn "Installing packages failed."
  else
    warn "Skipped."
  fi
elif [ "${#apt_missing[@]}" -gt 0 ]; then
  warn "Missing packages (no apt-get found, install manually): ${apt_missing[*]}"
fi

# Check again after the (possible) install attempt -- never assume apt succeeded.
still_missing=()
for cmd in jq gdbus; do
  command -v "$cmd" >/dev/null 2>&1 || still_missing+=("$cmd")
done
tray_ok=1
python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" \
  >/dev/null 2>&1 || tray_ok=0
python3 -c "import gi; gi.require_version('AyatanaAppIndicator3','0.1'); from gi.repository import AyatanaAppIndicator3" \
  >/dev/null 2>&1 || tray_ok=0

fatal=0
if [ "$openlogi_missing" -eq 1 ]; then
  err "'openlogi' not found. Install OpenLogi first: https://github.com/AprilNEA/OpenLogi"
  fatal=1
fi
if [ "${#still_missing[@]}" -gt 0 ]; then
  err "Still missing (hard requirement): ${still_missing[*]}"
  fatal=1
fi
if [ "$fatal" -eq 1 ]; then
  err "Installation aborted, nothing was changed."
  exit 1
fi

if [ "$tray_ok" -eq 0 ]; then
  err "GTK/AppIndicator bindings are still missing -> the tray icon will NOT be installed."
  warn "lock-watch (switch to home on lock) will still be installed, it doesn't need them."
fi

if ! gnome-extensions list --enabled 2>/dev/null | grep -qi appindicator; then
  warn "No active AppIndicator extension found in GNOME Shell (e.g. 'ubuntu-appindicators')."
  warn "Without that extension, GNOME Shell shows no tray icon, even if the service is running."
fi

# --- Place files ------------------------------------------------------------
log "Copying files to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cp "$REPO_DIR/linux/logi-switch.sh" "$REPO_DIR/linux/logi-lock-watch.sh" "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR"/logi-switch.sh "$INSTALL_DIR"/logi-lock-watch.sh
if [ "$tray_ok" -eq 1 ]; then
  cp "$REPO_DIR/linux/logi-tray.py" "$INSTALL_DIR/"
  chmod +x "$INSTALL_DIR"/logi-tray.py
fi

# --- Clean up old autostart files (if they don't point at this install) ------
# We only stop processes where a cmdline argument is EXACTLY equal to the path from the
# old Exec= line (no text-substring match on e.g. "logi-tray.py"), to avoid stopping an
# unrelated, coincidental match (e.g. this installer itself, or an editor/terminal that
# happens to display that text).
cmdline_arg() { tr '\0' '\n' < "/proc/$1/cmdline" 2>/dev/null | sed -n "${2}p"; }

for name in logi-tray logi-lock-watch; do
  f="$AUTOSTART_DIR/$name.desktop"
  [ -f "$f" ] || continue
  exec_line="$(sed -n 's/^Exec=//p' "$f" | head -1)"
  case "$exec_line" in
    *"$INSTALL_DIR"*) continue ;;  # already points at this install, nothing to do
  esac
  log "Found old autostart entry: $f -> disabled"
  mv "$f" "$f.disabled-by-openlogi-flow-install"

  old_path="${exec_line%% *}"  # first word of Exec=, without arguments
  [ -n "$old_path" ] || continue
  for pid in /proc/[0-9]*; do
    pid="${pid#/proc/}"
    [ -r "/proc/$pid/cmdline" ] || continue
    if [ "$(cmdline_arg "$pid" 1)" = "$old_path" ] || [ "$(cmdline_arg "$pid" 2)" = "$old_path" ]; then
      log "Stopping old process: pid $pid ($old_path)"
      kill "$pid" 2>/dev/null
    fi
  done
done

# --- systemd user services ----------------------------------------------------
log "Creating systemd user services in $UNIT_DIR"
mkdir -p "$UNIT_DIR"

if [ "$tray_ok" -eq 1 ]; then
  cat > "$UNIT_DIR/openlogi-flow-tray.service" <<EOF
[Unit]
Description=openlogi-flow tray icon
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=$INSTALL_DIR/logi-tray.py
Restart=on-failure
RestartSec=2

[Install]
WantedBy=graphical-session.target
EOF
fi

cat > "$UNIT_DIR/openlogi-flow-lock-watch.service" <<EOF
[Unit]
Description=openlogi-flow lock-watch (switch to home on screen lock)
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=$INSTALL_DIR/logi-lock-watch.sh
Restart=on-failure
RestartSec=2

[Install]
WantedBy=graphical-session.target
EOF

services=("openlogi-flow-lock-watch.service")
[ "$tray_ok" -eq 1 ] && services+=("openlogi-flow-tray.service")

systemctl --user daemon-reload
systemctl --user enable "${services[@]}"
# restart (instead of enable --now) so a reinstall always picks up the current code and
# two instances can never end up running side by side
systemctl --user restart "${services[@]}"

# --- Final check: never just say "Done" without checking it's actually running ---
sleep 1
fail=0
for svc in "${services[@]}"; do
  if ! systemctl --user is-active --quiet "$svc"; then
    err "$svc is not running. See: systemctl --user status $svc"
    fail=1
  fi
done

if [ "$fail" -eq 1 ] || [ "$tray_ok" -eq 0 ]; then
  err "Installation INCOMPLETE, see the ERROR lines above."
  exit 1
fi

log "Done. Check status: systemctl --user status openlogi-flow-tray openlogi-flow-lock-watch"
log "Logs: journalctl --user -u openlogi-flow-tray -u openlogi-flow-lock-watch -f"
log "Configuration (optional): copy config.example.json to ~/.config/logi-switch/config.json"
