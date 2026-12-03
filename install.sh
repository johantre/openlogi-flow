#!/bin/bash
# Installeert openlogi-flow: kopieert de scripts naar een vaste plek en zet autostart op
# via systemd user-services (herstart zelf bij een crash, logt via journalctl --user).
#
# Gebruik:
#   ./install.sh              installeren / bijwerken
#   ./install.sh --uninstall  services uitschakelen en geïnstalleerde bestanden verwijderen
#
# `openlogi`, `jq` en `gdbus` zijn harde vereisten: zonder die stopt dit script met een FOUT
# en wordt er niets aangepast. De GTK/AppIndicator-bindings zijn alleen nodig voor het
# tray-icoon; ontbreken die, dan wordt alléén lock-watch geïnstalleerd (dat heeft ze niet
# nodig) en wordt dat duidelijk gemeld, geen stille halve installatie.
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/.local/share/openlogi-flow"
UNIT_DIR="$HOME/.config/systemd/user"
AUTOSTART_DIR="$HOME/.config/autostart"

log()  { echo "==> $*"; }
warn() { echo "!! $*" >&2; }
err()  { echo "FOUT: $*" >&2; }

uninstall() {
  log "openlogi-flow verwijderen"
  systemctl --user disable --now openlogi-flow-tray.service openlogi-flow-lock-watch.service 2>/dev/null
  rm -f "$UNIT_DIR/openlogi-flow-tray.service" "$UNIT_DIR/openlogi-flow-lock-watch.service"
  systemctl --user daemon-reload
  rm -rf "$INSTALL_DIR"
  log "Klaar. Je configuratiebestand (~/.config/logi-switch/config.json) is NIET verwijderd."
  exit 0
}

[ "${1:-}" = "--uninstall" ] && uninstall

# --- Vereisten controleren --------------------------------------------------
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

# Alles wat via apt te installeren is (openlogi niet, dat is geen apt-pakket)
apt_missing=()
for c in "${missing_cmds[@]}"; do [ -n "$c" ] && [ "$c" != "openlogi" ] && apt_missing+=("$c"); done
apt_missing+=("${missing_pkgs[@]}")

if [ "${#apt_missing[@]}" -gt 0 ] && command -v apt-get >/dev/null 2>&1; then
  log "Ontbrekende pakketten: ${apt_missing[*]}"
  read -r -p "Installeren met 'sudo apt-get install'? [y/N] " reply
  if [[ "$reply" =~ ^[Yy]$ ]]; then
    sudo apt-get install -y "${apt_missing[@]}" || warn "Installatie van pakketten mislukt."
  else
    warn "Overgeslagen."
  fi
elif [ "${#apt_missing[@]}" -gt 0 ]; then
  warn "Ontbrekende pakketten (geen apt-get gevonden, installeer manueel): ${apt_missing[*]}"
fi

# Opnieuw checken na de (eventuele) installatiepoging — nooit aannemen dat apt geslaagd is.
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
  err "'openlogi' niet gevonden. Installeer eerst OpenLogi: https://github.com/AprilNEA/OpenLogi"
  fatal=1
fi
if [ "${#still_missing[@]}" -gt 0 ]; then
  err "Nog steeds ontbrekend (hard vereist): ${still_missing[*]}"
  fatal=1
fi
if [ "$fatal" -eq 1 ]; then
  err "Installatie afgebroken, er is niets aangepast."
  exit 1
fi

if [ "$tray_ok" -eq 0 ]; then
  err "GTK/AppIndicator-bindings ontbreken nog -> het tray-icoon wordt NIET geïnstalleerd."
  warn "lock-watch (overstap bij vergrendelen) wordt wel geïnstalleerd, die heeft ze niet nodig."
fi

if ! gnome-extensions list --enabled 2>/dev/null | grep -qi appindicator; then
  warn "Geen actieve AppIndicator-extensie in GNOME Shell gevonden (bv. 'ubuntu-appindicators')."
  warn "Zonder die extensie toont GNOME Shell geen tray-icoon, ook al draait de service."
fi

# --- Bestanden plaatsen ------------------------------------------------------
log "Bestanden kopiëren naar $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cp "$REPO_DIR/linux/logi-switch.sh" "$REPO_DIR/linux/logi-lock-watch.sh" "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR"/logi-switch.sh "$INSTALL_DIR"/logi-lock-watch.sh
if [ "$tray_ok" -eq 1 ]; then
  cp "$REPO_DIR/linux/logi-tray.py" "$INSTALL_DIR/"
  chmod +x "$INSTALL_DIR"/logi-tray.py
fi

# --- Oude autostart-bestanden opruimen (als ze niet naar deze installatie wijzen) ------
# We stoppen alleen processen waarvan een cmdline-argument EXACT gelijk is aan het pad uit
# de oude Exec=-regel (geen tekst-substring-match op bv. "logi-tray.py"), om te voorkomen dat
# een toevallige, ongerelateerde match (bv. deze installer zelf, of een editor/terminal die
# die tekst toont) wordt gestopt.
cmdline_arg() { tr '\0' '\n' < "/proc/$1/cmdline" 2>/dev/null | sed -n "${2}p"; }

for name in logi-tray logi-lock-watch; do
  f="$AUTOSTART_DIR/$name.desktop"
  [ -f "$f" ] || continue
  exec_line="$(sed -n 's/^Exec=//p' "$f" | head -1)"
  case "$exec_line" in
    *"$INSTALL_DIR"*) continue ;;  # wijst al naar deze installatie, niets te doen
  esac
  log "Oude autostart-entry gevonden: $f -> uitgeschakeld"
  mv "$f" "$f.disabled-by-openlogi-flow-install"

  old_path="${exec_line%% *}"  # eerste woord van Exec=, zonder argumenten
  [ -n "$old_path" ] || continue
  for pid in /proc/[0-9]*; do
    pid="${pid#/proc/}"
    [ -r "/proc/$pid/cmdline" ] || continue
    if [ "$(cmdline_arg "$pid" 1)" = "$old_path" ] || [ "$(cmdline_arg "$pid" 2)" = "$old_path" ]; then
      log "Oud proces stoppen: pid $pid ($old_path)"
      kill "$pid" 2>/dev/null
    fi
  done
done

# --- systemd user-services ----------------------------------------------------
log "systemd user-services aanmaken in $UNIT_DIR"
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
# restart (i.p.v. enable --now) zodat een herinstall altijd de huidige code oppikt en er nooit
# twee instanties naast elkaar kunnen blijven draaien
systemctl --user restart "${services[@]}"

# --- Eindcontrole: nooit zomaar "Klaar" zeggen zonder te checken dat het ook echt draait ---
sleep 1
fail=0
for svc in "${services[@]}"; do
  if ! systemctl --user is-active --quiet "$svc"; then
    err "$svc draait niet. Zie: systemctl --user status $svc"
    fail=1
  fi
done

if [ "$fail" -eq 1 ] || [ "$tray_ok" -eq 0 ]; then
  err "Installatie ONVOLLEDIG afgerond, zie de FOUT-regels hierboven."
  exit 1
fi

log "Klaar. Status bekijken: systemctl --user status openlogi-flow-tray openlogi-flow-lock-watch"
log "Logs: journalctl --user -u openlogi-flow-tray -u openlogi-flow-lock-watch -f"
log "Configuratie (optioneel): kopieer config.example.json naar ~/.config/logi-switch/config.json"
