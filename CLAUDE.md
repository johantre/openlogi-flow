# CLAUDE.md — projectcontext voor openlogi-flow

Praat met de gebruiker in het **Nederlands** (Vlaams, informeel). De gebruiker wil software
die altijd werkt, niet soms: kies voorspelbaar boven slim. Doe geen aannames over wat werkt:
test, en zeg eerlijk wat ongetest is.

## Doel

Muis (MX Master 4) en toetsenbord (MX Keys S) met één klik naar een andere computer zetten
via een tray-icoon, en bij het vergrendelen automatisch naar de "thuismachine" laten gaan.
Dit vervangt OpenLogi Flow, dat onbetrouwbaar was.

GitHub-remote (bestaat al, klaar om naar te pushen): `https://github.com/johantre/openlogi-flow.git`.

## Opstelling (drie computers)

- Laptop (Windows, altijd aan, bijna nooit vergrendeld): Easy-Switch-kanaal 1 = host 0. Bolt.
- Desktop (Windows): kanaal 2 = host 1. **Bluetooth.**
- Linux-box (Ubuntu 26.04, GNOME, **Wayland**): kanaal 3 = host 2. Bolt.
- `--host` van `openlogi diag host-switch` is **nul-gebaseerd** (host 0 = kanaal 1).
- Er is ook een MX Anywhere 3 (alleen onderweg); die doet mee zodra hij online is.

## Wat we weten (bevestigd op de machines)

- `openlogi diag host-switch --device "<naam>" --host N` werkt op Linux en Windows, ook voor
  het toetsenbord, en betrouwbaar. Het accepteert de **naam**. Het is fire-and-forget.
- `openlogi api devices` geeft JSON: `.data.devices[]` met `id`, `name`, `kind`, `online` en
  `capabilities.easy_switch`.
- `openlogi api easy-switch --device "<ID>"` verwacht het **exacte ID** (veld `id`, bv.
  `slot 2 on receiver F9FC...`), niet de naam. Het geeft `current_channel` en `channels[]`
  met `channel`, `paired`, `connection` (bolt/bluetooth), `name` (max 24 tekens), `os`.
  Een Bolt-kanaal heet vaak alleen "Logitech Bolt receiver"; hernoemen doe je in OpenLogi
  (`can_rename` is true; welk commando dat is, is niet uitgezocht).
- De OpenLogi-agent moet draaien, anders: "could not connect to the running OpenLogi agent".
- Flow-randdetectie werkt niet onder Wayland; over Bluetooth kwam het toetsenbord vaak niet
  mee; Flow over Bolt werkte goed (en leek weer goed te werken nadat de agent na een crash
  herstart was). In Ctrl-modus kan Ctrl blijven hangen op de machine die je verlaat.
- Linux: GNOME meldt vergrendelen als `ActiveChanged (true,)` op `org.gnome.ScreenSaver`.
  Dat is getest en werkt.

## Ontwerpkeuzes

- Apparaten dynamisch (online + easy_switch, dubbele namen eruit). Niets hardgecodeerd.
- Bestemmingen dynamisch uit `api easy-switch` van één bronapparaat (muis eerst). Het huidige
  kanaal wordt weggelaten. Namen worden overgenomen van Logi; geen eigen naamlaag.
- Configuratie is optioneel en bevat alleen `home` (hostnummer voor vergrendelen, standaard 0).
- Een gedeeltelijke overstap (muis wel, toetsenbord niet) lost de gebruiker op met de
  Easy-Switch-knop op het apparaat; geen code voor nodig.
- Logbestanden zijn beperkt tot de laatste 200 regels.

## Status

Getest op de machines van de gebruiker (vorige versie van de scripts, met dezelfde
apparaatdetectie): Linux tray + `logi-switch.sh` + lock-watch werken; Windows tray
(linkerklik-menu, toetsenbordicoon, dynamische detectie, log) werkt.

Getest in de sandbox met een nagebootste `openlogi`: `logi-switch.sh` (filtering,
ontdubbeling, log) en de logica van `targets()` in `logi-tray.py` (huidig kanaal weglaten,
namen overnemen).

**Getest op de echte Linux-machine (johan-Kaisa, 2026-12-03):**
- `logi-tray.py`: `targets()` geeft tegen de echte `openlogi` de juiste hosts terug (huidig
  kanaal weggelaten, namen overgenomen); de tray start zonder fouten en registreert zich bij
  de AppIndicator-dienst. **Vereist wel de GNOME-extensie `ubuntu-appindicators`** (of
  gelijkaardig) — zonder die extensie toont GNOME Shell geen AppIndicator-icoon. Stond nog
  niet in de vereisten, nu toegevoegd aan README.
- `logi-lock-watch.sh`: config-logica getest (geen bestand → host 0, `home: 1` → host 1, lege
  config → host 0) en de `case`-match op het dbus-signaal; het script start zonder fouten en
  blijft correct wachten op `gdbus monitor`. **Nog niet getest: een echte vergrendeling**
  (zou nu echt muis/toetsenbord naar host 0 sturen) — zie taak (a) hieronder.

**Bijvangst bij dat testen (niet door het testen veroorzaakt):**
- Er draait op de Linux-machine nog een **oudere, hardgecodeerde versie** vanuit
  `~/bin/logi-tray.py` en `~/bin/logi-lock-watch.sh`, aangemaakt via `~/.config/autostart`
  (dus niet deze repo). Die oude tray is rond 14:52 lokale tijd vanzelf gestopt, ruim voor het
  testen begon — er draait dus momenteel geen tray-icoon.
- `~/bin/logi-lock-watch.sh` draait daar dubbel (twee processen, mogelijk een dubbele
  autostart-entry).

**Nog niet op echte machines getest:**
- `logi-tray.ps1` met het dynamische `Opening`-menu en het aanroepen van `logi-switch.ps1`
  (let op: `$switchScript` in event-handlers, `$PSScriptRoot`).
- `logi-switch.ps1` en het lezen van `home` uit de config.

## Installatiescripts

`install.sh` (Linux) en `install.ps1` (Windows) staan in de repo-root. `install.sh` is
syntax-gecheckt en de detectielogica (dependencies, oude autostart-entry, oude draaiende
processen) is droog getest tegen de echte machine. Belangrijk gevonden en gefixt tijdens het
testen: de eerste versie herkende oude processen met een `pgrep -f`-substring-match op de
bestandsnaam, wat valse treffers gaf (o.a. op de testopdracht zelf). Nu wordt het exacte pad
uit de oude `Exec=`-regel vergeleken met een exact cmdline-argument, geen substring-match meer.

`install.sh` is **niet echt uitgevoerd** op de Linux-machine (dat zou nu de bestaande oude
`~/bin`-autostart uitschakelen en de twee draaiende oude `logi-lock-watch.sh`-processen
stoppen — een reële wijziging, bewust niet zonder akkoord gedaan).

`install.ps1` is alleen geschreven en nagelezen; er is hier geen Windows/PowerShell om het te
testen. De Taakplanner-trigger "on workstation lock" gebruikt
`MSFT_TaskSessionStateChangeTrigger` met `StateChange = 7` (TASK_SESSION_LOCK) via CIM — dit is
de manier die ook de Taakplanner-GUI gebruikt, maar is **ongetest** op een echte
Windows-machine.

## Openstaande taken

a. Live-lock-test op de Linux-machine: écht vergrendelen met de repo-versie van
   `logi-lock-watch.sh` actief, en controleren dat de apparaten echt naar host 0 gaan.
b. Installatiescripts testen op de echte machines:
   b.1. `install.sh` echt uitvoeren op de Linux-machine (vervangt de oude `~/bin`-autostart
        door de systemd user-services) en nagaan of de tray na een her-login blijft draaien.
   b.2. `install.ps1` uitvoeren op de Windows-machines; vooral de Taakplanner-taak controleren
        (valt terug op manuele instructies als de CIM-aanpak niet werkt).
c. Uitzoeken waarom de oude tray (`~/bin/logi-tray.py`) rond 14:52 gestopt is. Met de nieuwe
   systemd-service (`Restart=on-failure`) is dit minder kritisch, maar de oorzaak is nog
   onbekend.
1. Overige ongetest onderdelen (Windows) op echte machines testen en fouten herstellen.
2. Desktop (Windows, Bluetooth): controleren of `openlogi api devices` de apparaten daar als
   `online` toont; eventueel afsluiten (gebeurtenis 1074 in het System-log) afhandelen.
3. Herstart-tests: systemd user-services op Linux (overleven een her-login/reboot), autostart
   op Windows, en OpenLogi-autostart op Windows.
4. Uitzoeken of OpenLogi een commando heeft om kanalen te hernoemen (`openlogi api --help`).
5. Eventueel bugs melden bij OpenLogi (Flow en Bluetooth, Flow en Wayland).

## Conventies

- Geen hardgecodeerde machinenamen of apparaatnamen in scripts.
- `config.json` hoort niet in git (staat in `.gitignore`); alleen `config.example.json`.
- Houd scripts klein en leesbaar; log naar bestand, beperkt tot 200 regels.
