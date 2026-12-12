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
  (`can_rename` is true). **Uitgezocht (2026-12-03):** `openlogi api easy-switch --device
  "<ID>" --channel <N> --name "<NAAM>" --save`, met `<N>` het kanaal **1-gebaseerd** (zoals op
  het apparaat zelf), niet 0-based zoals `host-switch`. **`--save` moet je hier net WEGLATEN**
  — de API geeft zelf de fout "the device keeps Easy-Switch names itself; drop --save": de
  naam wordt rechtstreeks in het apparaat (HID++) weggeschreven, niet in de agent-config.
  Getest op een echte machine (2026-12-03): de nieuwe naam overleefde een echte herstart van
  de OpenLogi-agent (quit + opnieuw opstarten) — een echte, blijvende wijziging, geen
  schijnbare binnen-sessie-fictie. Het `"persistence": "not_saved"`-veld in de JSON-respons
  slaat dus op iets anders (vermoedelijk agent-config, niet de HID++-naam) en is hier
  misleidend; niet op afgaan, wel op testen.
- De OpenLogi-agent moet draaien, anders: "could not connect to the running OpenLogi agent".
- Flow-randdetectie werkt niet onder Wayland; over Bluetooth kwam het toetsenbord vaak niet
  mee; Flow over Bolt werkte goed (en leek weer goed te werken nadat de agent na een crash
  herstart was). In Ctrl-modus kan Ctrl blijven hangen op de machine die je verlaat.
- Linux: GNOME meldt vergrendelen als `ActiveChanged (true,)` op `org.gnome.ScreenSaver`.
  Dat is getest en werkt.

## Ontwerpkeuzes

- Apparaten dynamisch (online + easy_switch, dubbele namen eruit). Niets hardgecodeerd.
- Bestemmingen dynamisch uit `api easy-switch` van één bronapparaat (muis eerst). Het huidige
  kanaal wordt weggelaten. Namen worden overgenomen van Logi; geen eigen naamlaag. Kanalen
  hernoemen kan rechtstreeks vanuit beide trays (✏-item naast elke host): dat schrijft de
  naam via `openlogi api easy-switch --channel --name` (bewust zonder `--save`) rechtstreeks
  op het apparaat zelf, dus zonder een eigen naamlaag te introduceren — de naam blijft
  gewoon van het apparaat komen, wij geven enkel een manier om die te wijzigen. Bevestigd op
  een echte machine (2026-12-03) dat OpenLogi's eigen GUI dit niet aanbiedt, en dat de
  wijziging blijvend is en overal zichtbaar waar hetzelfde apparaat gezien wordt. UX-keuze
  (gebruiker koos expliciet): een apart klein dialoogvenster met één tekstveld (Enter = OK =
  hernoemen, Escape = annuleren), geen inline-bewerkbaar menu-item — dat laatste kan wel,
  maar vraagt custom-controls in beide GUI-frameworks (WinForms `ToolStripControlHost`, GTK
  `Gtk.Entry` in het menu) voor relatief weinig meerwaarde. Getest en werkt (2026-12-03): Enter
  hernoemt, Escape annuleert zonder wijziging. Gebruiker vroeg nadien ook een gesplitste rij
  ("Naar X" + potloodje op dezelfde lijn, twee klikzones) — bewust niet gebouwd, zelfde reden
  (custom-control-complexiteit op beide platformen voor weinig meerwaarde).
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

`install.sh` (Linux) en `install.ps1` (Windows) staan in de repo-root. Repo is gepusht naar
`https://github.com/johantre/openlogi-flow` (branch `main`).

**`install.sh` is echt uitgevoerd en getest op de Linux-machine (johan-Kaisa, 2026-12-03):**
- Verse install: tray + lock-watch draaien als systemd user-services (`~/.config/systemd/user`,
  bestanden in `~/.local/share/openlogi-flow`); de oude `~/bin`-autostart werd correct
  uitgeschakeld (hernoemd naar `*.disabled-by-openlogi-flow-install`) en de oude draaiende
  processen gestopt.
- Twee keer na elkaar installeren geeft geen dubbele processen: `systemctl --user restart`
  (niet `enable --now`) zorgt dat een herinstall altijd de huidige code oppikt.
- Hard-fail getest met `openlogi` verborgen van `PATH`: stopt met `FOUT`, exit 1, **niets**
  aangepast (geen bestanden gekopieerd, geen services aangeraakt).
- Partiële install getest met GTK/AppIndicator-bindings verborgen: tray-service wordt
  overgeslagen (met een duidelijke `FOUT`-regel), lock-watch wordt wél geïnstalleerd en blijft
  draaien — precies zoals bedoeld, want lock-watch heeft GTK niet nodig.
- Eindcontrole (`systemctl --user is-active`) ving tijdens het testen zelf een falende run op
  (door een foute testopstelling met `env -i` die de D-Bus-env wegveegde) en rapporteerde dat
  correct als `FOUT` in plaats van stilzwijgend "Klaar" te zeggen.
- Onderweg twee bugs gevonden en gefixt: (1) de eerste versie herkende oude processen met een
  `pgrep -f`-substring-match op de bestandsnaam, wat valse treffers gaf (o.a. op de
  testopdracht zelf) — nu wordt het exacte pad uit de oude `Exec=`-regel vergeleken met een
  exact cmdline-argument; (2) `"${arr[@]:-}"` op een lege array voegde een leeg spook-element
  toe, wat een onterechte "ontbrekende pakketten"-prompt gaf — nu gewoon `"${arr[@]}"` (veilig
  onder `set -u` in bash ≥ 4.4).
- Een los wees-proces van de **oude** installatie (al ontkoppeld van zijn ouder vóór het
  testen begon) is er apart bij opgeruimd; geen gevolg van `install.sh`.

**`install.ps1` is echt uitgevoerd en getest op de ThinkPad (Windows, 2026-12-03):**
- Zelfde soort hardening als in `install.sh` (harde exit bij ontbrekende `openlogi` of een
  niet-aanpasbare execution policy, `Test-Path`-verificatie na het kopiëren/de snelkoppeling,
  een `FOUT`-eindsamenvatting in plaats van altijd "Klaar"). Onderweg ook een latente bug
  gefixt: `Write-Warn "a" + "b"` concateneert in PowerShell **niet** als het geen expressie is
  — `+` wordt als los argument doorgegeven en de tweede string werd stilzwijgend weggegooid;
  nu met `(... + ...)` in een expressie.
- **Oudere installatie correct herkend en vervangen:** er draaide al een handmatige, oudere
  tray vanuit `C:\Users\johan\logi-tray.ps1`, autostart via `Logi tray.lnk` in de Startup-map.
  `install.ps1` herkende die (PID + snelkoppeling), schakelde de snelkoppeling uit
  (`.disabled-by-openlogi-flow-install`) en stopte het oude proces — zonder zijn eigen, net
  aangemaakte snelkoppeling/proces aan te raken.
- **Belangrijke, bevestigde bevinding:** de Taakplanner-taak ("on workstation lock", via
  `MSFT_TaskSessionStateChangeTrigger`/`StateChange = 7`) faalt met "Access is denied" in een
  **gewone** PowerShell, en lukt pas in een PowerShell die **als Administrator** gestart is
  (zelfde script, zelfde machine, geen conflicterende bestaande taak). Dit is dus een echte
  vereiste, geen toeval. Gekozen oplossing (gebruiker koos expliciet voor "zelf-elevaten via
  UAC" boven de voorspelbaardere "zelf als Administrator herstarten"-aanpak): `install.ps1`
  draait zelf altijd als gewone gebruiker, en start voor enkel de taak-registratie zichzelf
  opnieuw op met `-RegisterTaskOnly` via `Start-Process -Verb RunAs -Wait -PassThru`, wat één
  UAC-popup toont. Weigert de gebruiker die, dan vangt de `catch` dat netjes op en krijg je de
  manuele GUI-stappen als fallback.
- `install.ps1` start/herstart de tray nu altijd (net als `install.sh` op Linux met
  `systemctl --user restart`): niet enkel starten als er nog niets draait, maar bij elke
  install-run eerst stoppen en dan opnieuw starten (een draaiend proces heeft anders de OUDE
  scriptinhoud in het geheugen, ook al staan de nieuwe bestanden al op schijf — gevonden door
  de gebruiker). Nieuwe tray-iconen landen soms nog in het "verborgen
  pictogrammen"-overflow-menu bij de klok — dat blijft Windows-gedrag, niet iets om op te
  lossen.
- **Echte bug gevonden via de live-lock-test op de desktop (Windows 11 Pro, 2026-12-03):**
  de Taakplanner-taak faalde stil (`LastTaskResult : 1`, geen nieuwe logregel). Manueel
  dezelfde actie draaien gaf de echte oorzaak: "running scripts is disabled on this system".
  `install.ps1` checkte enkel de letterlijke `Get-ExecutionPolicy -Scope CurrentUser`-waarde
  tegen `"Restricted"`/`"AllSigned"`; op een verse Windows-CLIENT-editie (Home/Pro/Enterprise,
  niet Server) staan alle scopes standaard op `"Undefined"`, en de EFFECTIEVE policy is dan
  `"Restricted"` — maar `"Undefined"` matcht die letterlijke check niet, dus sloeg het script
  `Set-ExecutionPolicy` stilzwijgend over. `install.ps1` zelf liep wel goed, want het was
  gestart met `-ExecutionPolicy Bypass` (een tijdelijke process-scope-override die niet
  blijft hangen voor latere processen zoals de Taakplanner-taak of een nieuw PowerShell-
  venster). Eerste fix-poging (`Get-ExecutionPolicy` zonder `-Scope`) bleek zelf nog
  onvoldoende: die geeft dan gewoon `"Bypass"` terug (de Process-scope van dat install-
  venster), nog steeds niet `"Restricted"`, dus de check bleef stil overgeslagen worden —
  bevestigd op de echte machine (`Get-ExecutionPolicy -Scope CurrentUser` bleef `Undefined`
  na een `install.ps1`-run die netjes "Klaar" meldde). Uiteindelijke fix: een eigen
  `Get-FutureEffectivePolicy`-functie die Windows' prioriteit `MachinePolicy > UserPolicy >
  CurrentUser > LocalMachine` simuleert (Process bewust overgeslagen, want die is enkel voor
  dit install-venster relevant), met `"Restricted"` als uitkomst wanneer alles `"Undefined"`
  is. Dit verklaart meteen ook waarom dit niet op de ThinkPad opviel: die had blijkbaar al
  een niet-Undefined CurrentUser-policy van eerder gebruik.
- **Vervolgbug, meteen daarna gevonden op dezelfde desktop:** `Set-ExecutionPolicy -Scope
  CurrentUser RemoteSigned -Force -ErrorAction Stop` gaf zelf een `FOUT`, met de melding
  "Windows PowerShell updated your execution policy successfully, but the setting is
  overridden by a policy defined at a more specific scope [...] your shell will retain its
  current effective execution policy of Bypass." Dat is onschadelijk (de CurrentUser-waarde
  werd wél weggeschreven — enkel de HUIDIGE sessie, gestart met `-ExecutionPolicy Bypass`,
  blijft zelf op Bypass omdat Process-scope daarbinnen voorrang heeft) maar `-ErrorAction
  Stop` maakte er toch een harde afbreker van. Fix: geen try/catch meer rond die aanroep, in
  plaats daarvan vertrouwen op de al bestaande her-check (`Get-FutureEffectivePolicy` opnieuw
  aanroepen).
- **Extra robuustheid, op vraag van de gebruiker ("moeten we dat niet opvangen... en een
  error tonen?"):** een execution-policy-blokkade op het moment dat PowerShell een `.ps1`-
  bestand wil LADEN kan het script zelf niet opvangen (er draait nog geen eigen code). In
  plaats van enkel te vertrouwen op de persistente `CurrentUser`-instelling (die later kan
  terugveranderen door Windows Update, een beleidswijziging, of een gebruiker die zelf
  `Set-ExecutionPolicy Restricted` draait), bakt `install.ps1` nu `-ExecutionPolicy Bypass`
  rechtstreeks in elke `powershell.exe`-aanroep die het zelf aanmaakt: de Taakplanner-actie,
  de opstartsnelkoppeling, en het tray-herstartcommando. De install-time hard-check
  (`Get-FutureEffectivePolicy`) blijft daarnaast bestaan, voor het geval een Group Policy
  (`MachinePolicy`/`UserPolicy`) zelfs de `-Bypass`-vlag zou overrulen — dat kan enkel een
  beheerder oplossen.
- Live-lock-test op de desktop daarna echt gelukt (2026-12-03): vergrendelen stuurde
  muis/toetsenbord naar de ThinkPad, bevestigd door de gebruiker. Nog één bug gevonden via
  een handmatige test (`logi-switch.ps1` los draaien): `Get-Content $logPath -Tail 200 |
  Set-Content $logPath` faalde met "The process cannot access the file [...] because it is
  being used by another process" — Get-Content kan de leeshandle nog open hebben wanneer
  Set-Content op hetzelfde pad al wil schrijven. Brak stilletjes de "log beperkt tot 200
  regels"-garantie op Windows (de switch zelf werkte al; dit was de laatste regel). Fix in
  `windows/logi-switch.ps1`: eerst volledig inlezen in het geheugen, dan pas schrijven. De
  Linux-kant (`linux/logi-switch.sh`) had dit niet — die gebruikt al tijdelijk bestand +
  atomic `mv`.
- **Echte bug gevonden bij het testen van de nieuwe hernoem-feature:** het ✏-teken in het
  Windows-tray-menu toonde `âœ` (mojibake) in plaats van een potlood. Oorzaak: Windows
  PowerShell 5.1 leest een `.ps1`-bestand zonder UTF-8-BOM met de verkeerde codepage (CP1252),
  dus elk niet-ASCII-teken in het bestand wordt fout ingelezen — niet enkel een
  schermweergave-kwestie, de STRING zelf klopt dan al niet meer in het geheugen. Dit verklaart
  ook met terugwerkende kracht de eerder als "gewoon een console-ding" afgedane
  `"kopiÃ«ren"`-output van `install.ps1`: dat was dezelfde bug. Fix: een UTF-8-BOM toegevoegd
  aan `install.ps1`, `windows/logi-tray.ps1` en `windows/logi-switch.ps1` (de enige
  `.ps1`-bestanden met niet-ASCII-tekens). **Nooit BOM toevoegen aan `.sh`/`.py`-bestanden**
  — dat breekt de shebang-regel bij bash-scripts en is bij Python sowieso niet nodig (UTF-8
  is al de standaard brontekst-encoding). ✅ Bevestigd op een echte machine (2026-12-03): het
  potlood-teken en de `kopiëren`-tekst in `install.ps1`'s output tonen nu correct.

## Openstaande taken

a. ✅ Live-lock-test op de Linux-machine (2026-12-03): werkte perfect, ook met Ctrl+Win.
   Daarbij nogmaals bevestigd (geen nieuwe bevinding): OpenLogi's eigen Flow-randdetectie van
   de ThinkPad naar de Linux-box werkt niet, consistent met de al bekende Wayland-beperking.
a2. ✅ Live-lock-test op de desktop (Windows): na de execution-policy-fixes gelukt — zie
    hierboven. Vergrendelen stuurt muis/toetsenbord correct naar de ThinkPad.
b. Installatiescripts testen op de echte machines:
   b.1. ✅ `install.sh` op de Linux-machine: gedaan (zie hierboven). Nog open: nagaan of de
        tray na een her-login (uitloggen/inloggen of reboot) blijft draaien.
   b.2. ✅ `install.ps1` op de ThinkPad: volledig gedaan, incl. de elevatie-fix (UAC-popup) en
        het meteen (her)starten van de tray. Gebruiker bevestigt: switchen van en naar de
        Linux-machine werkte perfect.
   b.3. ✅ `install.ps1` op de desktop (Windows, Bluetooth), als bare machine voor deze repo:
        OpenLogi stond er al (dus geen blocker daar), maar `git` niet — apart geïnstalleerd
        via `winget install --id Git.Git -e --source winget`. Verse execution policy
        (Restricted) blokkeerde zelfs het stárten van `install.ps1`; opgelost met de al in de
        README gedocumenteerde `powershell -ExecutionPolicy Bypass -File install.ps1`. Daarna
        volledig geslaagd, en gebruiker bevestigt: switchen van en naar de Linux-machine
        werkte perfect, ook over deze Bluetooth-verbinding. Alle drie machines zijn nu
        getest.
c. Uitzoeken waarom de oude tray (`~/bin/logi-tray.py`) rond 14:52 gestopt is. Met de nieuwe
   systemd-service (`Restart=on-failure`) is dit minder kritisch, maar de oorzaak is nog
   onbekend.
1. Overige ongetest onderdelen (Windows) op echte machines testen en fouten herstellen.
2. ✅ Desktop (Windows, Bluetooth): bevestigd dat switchen van/naar de Linux-machine werkt
   (zie b.3). Afsluiten/herstarten (gebeurtenis 1074) onderzocht, geen actie nodig: na een
   herstart blijven muis/toetsenbord gewoon op de desktop staan — er is geen shutdown-trigger
   gebouwd, enkel een lock-trigger. Gebruiker merkt terecht op: OpenLogi zelf heeft geen
   "thuiskanaal bij lock/afsluiten"-concept in zijn instellingen; dat is precies waarom dit
   project bestaat.
3. ✅ Herstart-test op Windows (desktop, 2026-12-03): na een echte herstart overleefde de
   Taakplanner-taak (`State: Ready`) en startte de tray automatisch op via de Startup-
   snelkoppeling (bevestigd via `Get-CimInstance Win32_Process` én zichtbaar in de systray) —
   geen handmatige actie nodig. Linux-kant (systemd user-services) niet herbevestigd, maar
   niets daar is gewijzigd sinds de eerdere, al geslaagde installatietest (zie b.1). OpenLogi-
   autostart op Windows zelf (niet onze eigen tray) blijft ongetest.
4. ✅ Uitgezocht: `openlogi api easy-switch --device <ID> --channel <N> --name <NAAM> --save` (zie "Wat we weten" hierboven).
   Daarop verder gebouwd: beide trays tonen nu ook een hernoem-rij voor het **huidige**
   kanaal (onderaan het menu, geen "Naar X" erbij — switchen naar jezelf heeft geen zin).
   Getest en bevestigd werkend op zowel Linux als Windows (2026-12-03).
5. Eventueel bugs melden bij OpenLogi (Flow en Bluetooth, Flow en Wayland).
6. Andere talen ondersteunen (op dit moment is alle UI-tekst in de tray-menu's/dialogen
   Nederlands, hardgecodeerd).
7. ✅ Alle code (comments, log-/foutmeldingen, UI-strings) omgezet naar het Engels — geen
   Nederlands meer in de code zelf (2026-12-03, zuiver mechanische vertaling, geen
   logicawijzigingen). CLAUDE.md zelf blijft wél Nederlands (dat is projectcontext voor de
   gebruiker, geen code). Getest op Linux: install/uninstall/reinstall draaien proper met
   Engelse output, tray-menu toont Engelse labels ("Switch to X", "Rename X...", "Quit").
   Bevestigd werkend op Windows (2026-12-03): zelfde Engelse output en menu-labels.
8. ✅ Uninstall getest op de desktop (Windows, 2026-12-03) én op Linux (2026-12-03, geen
   bugs gevonden: services/units/install-dir/processen correct weg, config terecht
   onaangeroerd — op deze machine stond er nooit een). Beide platformen hadden al een
   uninstall (`./install.sh --uninstall`, `install.ps1 -Uninstall`), maar bij het testen twee
   echte bugs gevonden en gefixt in `install.ps1 -Uninstall` (Linux's `--uninstall` had deze
   niet): (1) de draaiende tray werd niet gestopt (enkel snelkoppeling/taak/bestanden), dus
   bleef doorlopen tot de volgende uitlog/herstart, wijzend naar verwijderde bestanden — fix:
   dezelfde `Get-CimInstance Win32_Process`-detectie als bij install, nu ook bij uninstall;
   (2) het verwijderen van de Taakplanner-taak gaf "Access is denied" in een gewone
   PowerShell — bleek, net als het aanmaken ervan, elevatie te vereisen. Fix: dezelfde
   self-elevatie-truc (`-UnregisterTaskOnly`, kort elevated subproces via UAC). Beide fixes
   nadien bevestigd op de echte desktop-machine.
9. macOS-poort gebouwd (2026-12-04). **Expliciet nog NIET getest op een echte Mac** —
   gebruiker koos daar bewust voor: "laten we dat bouwen, en het testen laten voor iemand die
   daar veel goesting in heeft." OpenLogi zelf is officieel beschikbaar op macOS (bevestigd
   via websearch: `brew install --cask openlogi`); wat hier gebouwd is, is enkel
   openlogi-flow's eigen drie scripts + installer:
   - `macos/logi-switch.sh`: zelfde logica als `linux/logi-switch.sh`, maar met een gewone
     `while read`-lus in plaats van `mapfile` (bash 4+ only) — macOS' eigen `/bin/bash` is nog
     versie 3.2 (Apple levert geen nieuwere mee, om GPLv3-redenen).
   - `macos/logi-lock-watch.py`: GNOME's D-Bus-signaal bestaat niet op macOS; dit luistert in
     de plaats daarvan naar de `com.apple.screenIsLocked` distributed notification via
     PyObjC (`NSDistributedNotificationCenter`) — een bekende, gedocumenteerde techniek, maar
     nog nergens op een echte Mac bevestigd dat vergrendelen die notificatie ook werkelijk
     afvuurt.
   - `macos/logi-tray.py`: GTK/AyatanaAppIndicator bestaat niet op macOS; dit gebruikt
     `rumps` (een lichte, pure-Python menubalk-library) met dezelfde menu-opbouw- en
     hernoem-logica als `linux/logi-tray.py`.
   - `install-macos.sh` (repo-root, naast `install.sh` en `install.ps1`): zelfde
     hard-fail-stijl als `install.sh` (harde stop bij ontbrekende `openlogi`/`jq`/`python3`,
     geen stille gedeeltelijke install), maar met `launchd` user agents
     (`~/Library/LaunchAgents/com.openlogi-flow.tray.plist` /
     `...lock-watch.plist`, `KeepAlive`/`SuccessfulExit:false` als macOS-equivalent van
     systemd's `Restart=on-failure`) in plaats van systemd, en `pip3 install --user` voor de
     twee Python-dependencies (`rumps`, `pyobjc-framework-Cocoa`) in plaats van `apt-get`.
   - `.github/workflows/macos-ci.yml`: draait op een macOS GitHub Actions-runner en
     controleert enkel wat zonder een echte Mac + echte Logitech-hardware te controleren ís:
     dat `openlogi` na een cask-install op PATH staat, dat de gegenereerde `launchd`-plist
     geldig is (`plutil -lint`), dat het tray-proces niet meteen crasht bij opstarten, en dat
     `logi-lock-watch.py` correct reageert op een **synthetisch geplaatste**
     `com.apple.screenIsLocked`-notificatie (met een nep-`openlogi`-stub in plaats van echte
     hardware). Test dus NIET het échte vergrendelen, en NIET het échte Easy-Switch-schakelen
     — dat kan sowieso niet zonder fysieke hardware.
   - README kreeg een eigen "Installation on macOS (untested)"-sectie met een expliciete
     ⚠️-waarschuwing bovenaan; dit CLAUDE.md-item is er de volledigere versie van.
10. Architectuurdiagram (`res/architecture-diagram.svg` + de bijbehorende Claude-artifact):
    de tweede Windows-box (kanaal 1 · Bolt) is eruit; de overblijvende boxen staan nu
    chronologisch van links naar rechts op kanaalnummer (Windows kanaal 2, dan Linux kanaal
    3, macOS blijft uiterst rechts staan — die heeft nog geen kanaal). De woorden
    "Bolt"/"Bluetooth" in elke subtitel zijn vervangen door de échte Bolt- en
    Bluetooth-icoontjes (met een "/" ertussen), rechtstreeks uitgeknipt uit
    `res/connection-types-legend.png` (dezelfde bron als de legende bovenaan de figuur) —
    geen nieuwe download, enkel een crop van wat er al stond.
11. macOS-poort (zie 9 hierboven) nog **niet** getest op een echte Mac: een echte
    vergrendeling die `logi-lock-watch.py` ook echt triggert, een tray-icoon dat echt in de
    menubalk verschijnt, en een echte Easy-Switch-kanaalwissel via `openlogi`. Bewust nog
    niet opgepakt door mij — gebruiker liet dit expliciet voor iemand anders die daar zin in
    heeft; zie 9 hierboven voor wat CI wél al gecontroleerd heeft zonder hardware.
12. ✅ README-sectiekoppen (Installation on Linux/Windows/macOS) tonen nu dezelfde echte
    OS-logo's (Tux, Windows, Apple — Simple Icons, CC0) als het architectuurdiagram, in
    plaats van de generieke 🐧/🪟/🍎-emoji. De drie vector-paths zijn 1-op-1 overgenomen uit
    `res/architecture-diagram.svg` naar losse bestanden (`res/os-linux-icon.svg`,
    `res/os-windows-icon.svg`, `res/os-apple-icon.svg`, elk met een vaste `fill="#8b949e"`
    i.p.v. `currentColor`, want een `<img>`-tag in GitHub-markdown erft geen themakleur van
    de pagina), ingevoegd via een inline `<img width="20" height="20">` net voor de koptekst.
13. ✅ README-installatiesectie herstructureerd: één gedeelde `## Installation`-header met
    enkel de `git clone` + `cd openlogi-flow`, daaronder drie `###`-subkoppen (Linux/Windows/
    macOS, zelfde ankers als voorheen: `#installation-on-linux` etc. blijven werken) met
    telkens enkel het platform-specifieke installatiecommando — de git clone/cd-regels stonden
    voorheen dubbel in alle drie de codeblokken. TOC genest onder één "Installation"-item.
14. ✅ "Useful commands afterwards:"-blokken op alle drie platformen gelijkgetrokken (Windows
    miste het label zelfs helemaal — had enkel een los uninstall-commando). Vaste volgorde nu
    overal: status-commando('s), dan log-commando('s), dan uninstall, telkens met een inline
    `# comment`. Windows kreeg er twee echte PowerShell-commando's bij die er nog niet stonden
    (tray-status via `Get-CimInstance Win32_Process` + `-match "logi-tray\.ps1"`, zelfde
    matching als `install.ps1` zelf intern gebruikt; lock-watch-status via
    `Get-ScheduledTask -TaskName "openlogi-flow-lock-watch"`); de losse "Log: ..."-zin verviel
    omdat die nu in het commando-blok zit. macOS kreeg er een `launchctl print ...lock-watch`
    status-regel bij naast de al bestaande tray-status-regel, voor symmetrie met de andere
    twee platformen (die ook apart tray- en lock-watch-status tonen).
15. Twee echte bugs gevonden en (ongetest, zie onder) gefixt in `install.ps1`, vastgesteld
    door de gebruiker op de ThinkPad (12/12/2026, zie zijn `openlogi-flow-bugs.md`, niet
    ingecheckt):
    - **Keuzelijstje "Select an app to open this file"-bij het aanmelden:** de oude cleanup
      (regel ~162 van de vorige versie) deed een `Rename-Item` van een verouderde
      `.lnk`-snelkoppeling naar `...disabled-by-openlogi-flow-install`, maar liet het bestand
      gewoon staan in de map Opstarten. Windows probeert bij het aanmelden elk bestand daar te
      "openen"; een bestand met een onherkende extensie geeft dan die keuzelijst. Fix: het
      bestand wordt nu volledig uit de map Opstarten weg**verplaatst** naar `$InstallDir`
      (`Move-Item` i.p.v. `Rename-Item` in place) — wordt sowieso mee opgeruimd bij een latere
      `-Uninstall` (die `$InstallDir` volledig wist).
    - **Leeg terminalvenster met tabtitel "openlogi-flow" bij het opstarten:** vermoedelijke
      oorzaak (bevestigd via een bekend, gedocumenteerd Windows Terminal-issue, niet op deze
      machine zelf getest): met "Windows Terminal als standaardterminal" (Windows 11-default)
      negeert Windows Terminal de `-WindowStyle Hidden`-vlag van een rechtstreeks gestart
      `powershell.exe` vanuit een snelkoppeling of Taakplanner-taak
      (https://github.com/microsoft/terminal/issues/12464) en toont het toch een venster. Fix:
      zowel de opstartsnelkoppeling als de Taakplanner-taak-actie starten nu `wscript.exe` met
      een kleine gegenereerde `run-tray-hidden.vbs` / `run-switch-hidden.vbs`
      (`CreateObject("WScript.Shell").Run "...", 0, False`) in plaats van rechtstreeks
      `powershell.exe -WindowStyle Hidden` — dat verbergt het venster al bij het aanmaken van
      het proces, vóór Windows Terminal een kans krijgt om dat te overrulen. Dit is een
      bekende, veelgebruikte omweg voor exact dit Windows Terminal-gedrag, geen eigen
      verzinsel; de door de gebruiker zelf gesuggereerde `conhost.exe --headless`-omweg is
      bewust NIET gebruikt (expliciet ongedocumenteerd/ongetest, zie zijn bugmeldingen).
    - **Expliciet ongetest:** ik heb hier geen Windows-machine en geen lokale PowerShell
      (ook `pwsh` installeren via snap werd geweigerd) — dus enkel manueel nagelezen
      (haakjes/aanhalingstekens geteld, VBScript-escaping met de hand nagerekend), niet
      effectief uitgevoerd. Moet nog bevestigd worden op de ThinkPad: geen keuzelijst, geen
      leeg venster, tray werkt nog, vergrendelen schakelt nog om, herinstalleren/`-Uninstall`
      geeft geen dubbele processen (zie "Na de fix testen" in de bugmelding van de gebruiker).

## Conventies

- Geen hardgecodeerde machinenamen of apparaatnamen in scripts.
- `config.json` hoort niet in git (staat in `.gitignore`); alleen `config.example.json`.
- Houd scripts klein en leesbaar; log naar bestand, beperkt tot 200 regels.
