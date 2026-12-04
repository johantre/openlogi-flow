#!/bin/bash
# Installs openlogi-flow on macOS: copies the scripts to a fixed location and sets up
# autostart via launchd user agents (restarts itself on a crash, logs to a file).
#
# Usage:
#   ./install-macos.sh              install / update
#   ./install-macos.sh --uninstall  disable agents and remove installed files
#
# `openlogi` and `jq` are hard requirements: without them, this script stops with an
# ERROR and nothing is changed. `rumps` (tray) and `pyobjc-framework-Cocoa` (lock-watch)
# are installed with `pip3 install --user` if missing; if rumps still can't be imported
# afterwards, only lock-watch is installed (which doesn't need it), and that's reported
# clearly -- no silent partial install. Same idea as install.sh on Linux.
#
# NOT YET TESTED ON REAL HARDWARE -- see the repo README for status. This script, and
# everything under macos/, was written and syntax/logic-checked (including in CI, see
# .github/workflows/macos-ci.yml) without an actual Mac available. Treat it as a draft
# for whoever picks up real-machine testing, not as a confirmed-working installer.
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/Library/Application Support/openlogi-flow"
AGENT_DIR="$HOME/Library/LaunchAgents"
LOG_DIR="$HOME/Library/Logs/openlogi-flow"
TRAY_LABEL="com.openlogi-flow.tray"
LOCKWATCH_LABEL="com.openlogi-flow.lock-watch"
UID_NUM="$(id -u)"

log()  { echo "==> $*"; }
warn() { echo "!! $*" >&2; }
err()  { echo "ERROR: $*" >&2; }

agent_loaded() {
  launchctl print "gui/$UID_NUM/$1" >/dev/null 2>&1
}

unload_agent() {
  agent_loaded "$1" && launchctl bootout "gui/$UID_NUM/$1" 2>/dev/null
}

uninstall() {
  log "Removing openlogi-flow"
  unload_agent "$TRAY_LABEL"
  unload_agent "$LOCKWATCH_LABEL"
  rm -f "$AGENT_DIR/$TRAY_LABEL.plist" "$AGENT_DIR/$LOCKWATCH_LABEL.plist"
  rm -rf "$INSTALL_DIR"
  log "Done. Your config file (~/Library/Application Support/logi-switch/config.json) was NOT removed."
  exit 0
}

[ "${1:-}" = "--uninstall" ] && uninstall

# --- Check requirements --------------------------------------------------
missing_cmds=()
for cmd in jq openlogi; do
  command -v "$cmd" >/dev/null 2>&1 || missing_cmds+=("$cmd")
done

openlogi_missing=0
for c in "${missing_cmds[@]}"; do [ "$c" = "openlogi" ] && openlogi_missing=1; done

brew_missing=()
for c in "${missing_cmds[@]}"; do [ -n "$c" ] && [ "$c" != "openlogi" ] && brew_missing+=("$c"); done

if [ "${#brew_missing[@]}" -gt 0 ] && command -v brew >/dev/null 2>&1; then
  log "Missing packages: ${brew_missing[*]}"
  read -r -p "Install with 'brew install'? [y/N] " reply
  if [[ "$reply" =~ ^[Yy]$ ]]; then
    brew install "${brew_missing[@]}" || warn "Installing packages failed."
  else
    warn "Skipped."
  fi
elif [ "${#brew_missing[@]}" -gt 0 ]; then
  warn "Missing packages (no brew found, install manually): ${brew_missing[*]}"
fi

# Check again after the (possible) install attempt -- never assume brew succeeded.
still_missing=()
command -v jq >/dev/null 2>&1 || still_missing+=("jq")

PYTHON_BIN="$(command -v python3 || true)"
if [ -z "$PYTHON_BIN" ]; then
  err "'python3' not found. Install it first (e.g. 'brew install python')."
  still_missing+=("python3")
fi

fatal=0
if [ "$openlogi_missing" -eq 1 ]; then
  err "'openlogi' not found. Install OpenLogi first: brew install --cask openlogi"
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

# --- Python packages: rumps (tray) and pyobjc (lock-watch) ------------------
tray_ok=1
"$PYTHON_BIN" -c "import rumps" >/dev/null 2>&1 || tray_ok=0
if [ "$tray_ok" -eq 0 ]; then
  log "Installing 'rumps' (tray menu) with pip3 --user"
  "$PYTHON_BIN" -m pip install --user rumps >/dev/null 2>&1
  "$PYTHON_BIN" -c "import rumps" >/dev/null 2>&1 && tray_ok=1
fi

lockwatch_ok=1
"$PYTHON_BIN" -c "import Foundation" >/dev/null 2>&1 || lockwatch_ok=0
if [ "$lockwatch_ok" -eq 0 ]; then
  log "Installing 'pyobjc-framework-Cocoa' (lock detection) with pip3 --user"
  "$PYTHON_BIN" -m pip install --user pyobjc-framework-Cocoa >/dev/null 2>&1
  "$PYTHON_BIN" -c "import Foundation" >/dev/null 2>&1 && lockwatch_ok=1
fi

if [ "$lockwatch_ok" -eq 0 ]; then
  err "pyobjc-framework-Cocoa is still missing -> lock-watch cannot be installed."
fi
if [ "$tray_ok" -eq 0 ]; then
  err "rumps is still missing -> the tray icon will NOT be installed."
  warn "lock-watch (switch to home on lock) will still be installed if pyobjc is available."
fi
if [ "$lockwatch_ok" -eq 0 ] && [ "$tray_ok" -eq 0 ]; then
  err "Neither component can be installed. Installation aborted, nothing was changed."
  exit 1
fi

# --- Place files ------------------------------------------------------------
log "Copying files to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR" "$LOG_DIR"
cp "$REPO_DIR/macos/logi-switch.sh" "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR/logi-switch.sh"
if [ "$lockwatch_ok" -eq 1 ]; then
  cp "$REPO_DIR/macos/logi-lock-watch.py" "$INSTALL_DIR/"
  chmod +x "$INSTALL_DIR/logi-lock-watch.py"
fi
if [ "$tray_ok" -eq 1 ]; then
  cp "$REPO_DIR/macos/logi-tray.py" "$INSTALL_DIR/"
  chmod +x "$INSTALL_DIR/logi-tray.py"
fi

# --- launchd user agents -----------------------------------------------------
log "Creating launchd user agents in $AGENT_DIR"
mkdir -p "$AGENT_DIR"

write_plist() {
  local label="$1" program="$2" arg="$3" log_file="$4"
  cat > "$AGENT_DIR/$label.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$label</string>
    <key>ProgramArguments</key>
    <array>
        <string>$program</string>
        <string>$arg</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>StandardOutPath</key>
    <string>$log_file</string>
    <key>StandardErrorPath</key>
    <string>$log_file</string>
</dict>
</plist>
EOF
}

services=()
if [ "$tray_ok" -eq 1 ]; then
  write_plist "$TRAY_LABEL" "$PYTHON_BIN" "$INSTALL_DIR/logi-tray.py" "$LOG_DIR/tray.log"
  services+=("$TRAY_LABEL")
fi
if [ "$lockwatch_ok" -eq 1 ]; then
  write_plist "$LOCKWATCH_LABEL" "$PYTHON_BIN" "$INSTALL_DIR/logi-lock-watch.py" "$LOG_DIR/lock-watch.log"
  services+=("$LOCKWATCH_LABEL")
fi

# (re)load every agent so a reinstall always picks up the current code and two instances
# can never end up running side by side -- same reasoning as install.sh's "restart" on Linux
for label in "${services[@]}"; do
  unload_agent "$label"
  launchctl bootstrap "gui/$UID_NUM" "$AGENT_DIR/$label.plist" || warn "Could not load $label."
done

# --- Final check: never just say "Done" without checking it's actually running ---
sleep 1
fail=0
for label in "${services[@]}"; do
  if ! agent_loaded "$label"; then
    err "$label is not running. See: launchctl print gui/$UID_NUM/$label"
    fail=1
  fi
done

if [ "$fail" -eq 1 ] || [ "$tray_ok" -eq 0 ] || [ "$lockwatch_ok" -eq 0 ]; then
  err "Installation INCOMPLETE, see the ERROR lines above."
  exit 1
fi

log "Done. Check status: launchctl print gui/$UID_NUM/$TRAY_LABEL"
log "Logs: $LOG_DIR/tray.log and $LOG_DIR/lock-watch.log"
log "Configuration (optional): copy config.example.json to ~/Library/Application Support/logi-switch/config.json"
