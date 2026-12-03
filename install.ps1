# Installeert openlogi-flow: kopieert de scripts naar een vaste plek, zet een
# opstartsnelkoppeling en (optioneel) een Taakplanner-taak voor "bij vergrendelen".
#
# Gebruik:
#   powershell -ExecutionPolicy Bypass -File install.ps1
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
#
# 'openlogi' op het PATH en een werkende execution policy zijn harde vereisten: zonder die
# stopt dit script met een FOUT en wordt er niets aangepast. De Taakplanner-taak is geen
# harde vereiste (het tray-icoon werkt zonder); lukt die niet, dan krijg je manuele stappen.
#
# Getest op een echte machine: de Taakplanner-taak ("on workstation lock") vereist een
# PowerShell-venster dat als Administrator gestart is (anders: "Access is denied"). Dit
# script draait zelf als gewone gebruiker (de tray hoort geen adminrechten te hebben), en
# start voor enkel die ene stap een kort, apart elevated subproces (UAC-popup) via
# -RegisterTaskOnly. Weiger je die popup, dan wordt enkel die stap overgeslagen.
param([switch]$Uninstall, [switch]$RegisterTaskOnly, [switch]$UnregisterTaskOnly)

$RepoDir    = $PSScriptRoot
$InstallDir = Join-Path $env:LOCALAPPDATA "openlogi-flow"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$ShortcutPath = Join-Path $StartupDir "openlogi-flow.lnk"
$TaskName   = "openlogi-flow-lock-watch"
$switchScript = Join-Path $InstallDir "logi-switch.ps1"

$script:hadError = $false
function Write-Step($msg) { Write-Host "==> $msg" }
function Write-Warn($msg) { Write-Warning $msg }
function Write-Err($msg)  { Write-Host "FOUT: $msg" -ForegroundColor Red; $script:hadError = $true }

if ($RegisterTaskOnly) {
    # Alleen bedoeld om door onszelf, elevated, aangeroepen te worden (zie hieronder) om
    # precies deze ene stap met voldoende rechten te doen. Niets anders wordt hier gedaan.
    try {
        $action  = New-ScheduledTaskAction -Execute "powershell.exe" `
                   -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$switchScript`""
        $triggerClass = Get-CimClass -ClassName MSFT_TaskSessionStateChangeTrigger `
                        -Namespace "Root/Microsoft/Windows/TaskScheduler"
        $trigger = New-CimInstance -CimClass $triggerClass -ClientOnly
        $trigger.StateChange = 7   # TASK_SESSION_LOCK
        $trigger.Enabled = $true
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
            -Settings $settings -Description "Switch Logitech devices to home machine on lock" `
            -Force -ErrorAction Stop | Out-Null
        exit 0
    } catch {
        exit 1
    }
}

if ($UnregisterTaskOnly) {
    # Zelfde reden als -RegisterTaskOnly hierboven: enkel bedoeld om door onszelf, elevated,
    # aangeroepen te worden voor deze ene stap.
    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        exit 0
    } catch {
        exit 1
    }
}

if ($Uninstall) {
    Write-Step "openlogi-flow verwijderen"
    $running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
    }
    if ($running) {
        Write-Step "Tray-icoon stoppen (PID $($running.ProcessId -join ', '))"
        $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item -Path $ShortcutPath -ErrorAction SilentlyContinue
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        try {
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        } catch {
            Write-Step "Taakplanner-taak verwijderen vereist elevatie (vraagt zo nodig om toestemming)"
            try {
                $proc = Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -UnregisterTaskOnly" -Verb RunAs -Wait -PassThru -ErrorAction Stop
                if ($proc.ExitCode -ne 0 -or (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
                    Write-Warn "Kon Taakplanner-taak '$TaskName' niet verwijderen. Verwijder ze manueel via Taakplanner."
                }
            } catch {
                Write-Warn "De UAC-aanvraag om de Taakplanner-taak te verwijderen is geweigerd of mislukt: $_. Verwijder ze manueel via Taakplanner."
            }
        }
    }
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Step "Klaar. Je configuratiebestand (%APPDATA%\logi-switch\config.json) is NIET verwijderd."
    exit 0
}

# --- Vereisten controleren: harde blokkers, we gaan niet verder als deze falen -----------
if (-not (Get-Command openlogi -ErrorAction SilentlyContinue)) {
    Write-Err ("'openlogi' niet gevonden in het zoekpad. Installeer eerst OpenLogi " +
               "(https://github.com/AprilNEA/OpenLogi) en zorg dat het automatisch start bij inloggen.")
    exit 1
}

# We checken de policy die zal gelden voor LATERE processen (de Taakplanner-taak, een nieuw
# PowerShell-venster) -- NIET Get-ExecutionPolicy zonder -Scope, want die geeft gewoon "Bypass"
# terug als dit script zelf met -ExecutionPolicy Bypass gestart is (precies de aanbevolen
# manier, zie README) en verbergt zo het echte probleem. Daarom simuleren we Windows' eigen
# prioriteit MachinePolicy > UserPolicy > CurrentUser > LocalMachine zelf (Process bewust
# overgeslagen), met "Restricted" als resultaat wanneer alles "Undefined" is -- dat is de
# echte default op een Windows-CLIENT-editie (Home/Pro/Enterprise, niet Server). Gevonden op
# een echte machine: install.ps1 zelf liep goed onder -Bypass, maar de Taakplanner-taak
# faalde nadien stil omdat de CurrentUser-policy nooit echt aangepast werd.
function Get-FutureEffectivePolicy {
    $list = Get-ExecutionPolicy -List
    foreach ($scope in @("MachinePolicy", "UserPolicy", "CurrentUser", "LocalMachine")) {
        $val = ($list | Where-Object { $_.Scope -eq $scope }).ExecutionPolicy
        if ($val -and $val -ne "Undefined") { return $val }
    }
    return "Restricted"
}

$effectivePolicy = Get-FutureEffectivePolicy
if ($effectivePolicy -eq "Restricted" -or $effectivePolicy -eq "AllSigned") {
    Write-Step "Execution policy voor nieuwe processen is '$effectivePolicy' -> CurrentUser wordt op RemoteSigned gezet"
    # Geen try/catch met -ErrorAction Stop: als dit script zelf met -ExecutionPolicy Bypass
    # gestart is (de aanbevolen manier), waarschuwt Set-ExecutionPolicy dat de HUIDIGE sessie
    # op Bypass blijft (Process-scope wint binnen die sessie) -- onschadelijk, de CurrentUser-
    # waarde wordt wel degelijk weggeschreven voor latere processen. In plaats van te gokken
    # of zo'n melding onschuldig is, vertrouwen we op de her-check hieronder.
    Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force -ErrorAction SilentlyContinue
}
$effectivePolicy = Get-FutureEffectivePolicy
if ($effectivePolicy -eq "Restricted" -or $effectivePolicy -eq "AllSigned") {
    Write-Err ("Execution policy voor nieuwe processen staat nog op '$effectivePolicy'. Zonder " +
               "minstens RemoteSigned kan Windows de tray-/switch-scripts niet uitvoeren vanaf " +
               "de snelkoppeling/taak. Als 'Get-ExecutionPolicy -List' een Restricted/AllSigned " +
               "MachinePolicy of UserPolicy toont, is dit via Group Policy afgedwongen en kan " +
               "enkel een beheerder dit oplossen.")
    exit 1
}

# --- Bestanden plaatsen -------------------------------------------------------
Write-Step "Bestanden kopiëren naar $InstallDir"
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
Copy-Item (Join-Path $RepoDir "windows\logi-tray.ps1")   $InstallDir -Force
Copy-Item (Join-Path $RepoDir "windows\logi-switch.ps1") $InstallDir -Force
$trayScript   = Join-Path $InstallDir "logi-tray.ps1"
$switchScript = Join-Path $InstallDir "logi-switch.ps1"
if (-not (Test-Path $trayScript) -or -not (Test-Path $switchScript)) {
    Write-Err "Kopiëren van de scripts naar $InstallDir is niet gelukt."
    exit 1
}

# --- Oudere installatie opruimen (als die niet naar deze installatie wijst) --------------
# We herkennen een oude snelkoppeling/proces aan "logi-tray.ps1" of "logi-switch.ps1" in het
# doel/de commandline, maar sluiten alles uit dat al naar $InstallDir wijst (onze eigen,
# nieuwe installatie) — zo vervangen we alleen een ECHT oudere installatie, nooit onszelf.
Write-Step "Oudere installatie controleren"
$wshCleanup = New-Object -ComObject WScript.Shell
Get-ChildItem $StartupDir -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {
    $sc = $wshCleanup.CreateShortcut($_.FullName)
    $target = "$($sc.TargetPath) $($sc.Arguments)"
    if (($target -match "logi-tray\.ps1" -or $target -match "logi-switch\.ps1") `
            -and ($target -notlike "*$InstallDir*")) {
        Write-Step "Oude opstartsnelkoppeling gevonden: $($_.FullName) -> uitgeschakeld"
        Rename-Item $_.FullName "$($_.Name).disabled-by-openlogi-flow-install" -Force -ErrorAction SilentlyContinue
    }
}
Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match "^(powershell|pwsh)(\.exe)?$" -and
    ($_.CommandLine -match "logi-tray\.ps1" -or $_.CommandLine -match "logi-switch\.ps1") -and
    ($_.CommandLine -notlike "*$InstallDir*")
} | ForEach-Object {
    Write-Step "Oud proces stoppen: PID $($_.ProcessId) ($($_.CommandLine))"
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}

# --- Opstartsnelkoppeling ------------------------------------------------------
Write-Step "Opstartsnelkoppeling aanmaken: $ShortcutPath"
New-Item -ItemType Directory -Path $StartupDir -Force | Out-Null
try {
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = "powershell.exe"
    $shortcut.Arguments  = "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$trayScript`""
    $shortcut.WorkingDirectory = $InstallDir
    $shortcut.Description = "openlogi-flow tray icon"
    $shortcut.Save()
} catch {
    Write-Err "Kon de opstartsnelkoppeling niet aanmaken: $_"
}
if (-not (Test-Path $ShortcutPath)) {
    Write-Err "Opstartsnelkoppeling $ShortcutPath bestaat niet na het aanmaken."
}

# --- Tray-icoon (opnieuw) starten ---------------------------------------------
# Altijd stoppen-en-starten, ook als er al eentje draait: net als `systemctl --user restart`
# op Linux. Een al draaiend proces heeft de OUDE scriptinhoud in het geheugen, ook al staan
# de nieuwe bestanden al op schijf na het kopiëren hierboven.
$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
}
if ($running) {
    Write-Step "Tray-icoon herstarten (was al actief: PID $($running.ProcessId -join ', '))"
    $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
} else {
    Write-Step "Tray-icoon starten"
}
try {
    Start-Process -FilePath "powershell.exe" -ArgumentList "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$trayScript`"" -WindowStyle Hidden -ErrorAction Stop
} catch {
    Write-Err "Kon het tray-icoon niet starten: $_"
}
Start-Sleep -Seconds 2
$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
}
if (-not $running) {
    Write-Err "Tray-icoon draait niet (meer) na het starten. Zie het log: %USERPROFILE%\logi-switch.log"
}

# --- Taakplanner-taak: bij vergrendelen naar de thuismachine -----------------
# Geen harde vereiste: zonder deze taak werkt het tray-icoon prima, alleen schakelt hij niet
# automatisch bij vergrendelen. Daarom hier geen Write-Err/$hadError, wel een duidelijk
# zichtbare melding en de manuele stappen als fallback.
#
# Getest op een echte machine: Register-ScheduledTask met deze SessionStateChangeTrigger geeft
# "Access is denied" in een GEWONE PowerShell, en lukt pas in een PowerShell die als
# Administrator gestart is. In plaats van dit hele script (en dus ook het tray-icoon) als
# Administrator te laten draaien, starten we voor precies deze stap een kort, apart elevated
# subproces (zichzelf, met -RegisterTaskOnly) — dat vraagt om toestemming (UAC) maar laat de
# tray zelf als gewone gebruiker draaien.
Write-Step "Taakplanner-taak '$TaskName' aanmaken (trigger: on workstation lock, vraagt zo nodig om toestemming)"
try {
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -RegisterTaskOnly" -Verb RunAs -Wait -PassThru -ErrorAction Stop
    if ($proc.ExitCode -eq 0 -and (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
        Write-Step "Taak aangemaakt."
    } else {
        Write-Host "FOUT (niet kritiek): kon de Taakplanner-taak niet aanmaken (exitcode $($proc.ExitCode))." -ForegroundColor Yellow
        Write-Host "Maak ze manueel aan: trigger 'On workstation lock', actie 'powershell -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$switchScript`"'." -ForegroundColor Yellow
    }
} catch {
    Write-Host "FOUT (niet kritiek): de UAC-aanvraag voor de Taakplanner-taak is geweigerd of mislukt: $_" -ForegroundColor Yellow
    Write-Host "Maak ze manueel aan: trigger 'On workstation lock', actie 'powershell -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$switchScript`"'." -ForegroundColor Yellow
}

if ($script:hadError) {
    Write-Host ""
    Write-Host "FOUT: installatie ONVOLLEDIG afgerond. Zie de FOUT-regels hierboven." -ForegroundColor Red
    exit 1
}

Write-Step "Klaar. Het tray-icoon draait (kijk eventueel bij de verborgen pictogrammen naast de klok)."
Write-Step "Configuratie (optioneel): kopieer config.example.json naar %APPDATA%\logi-switch\config.json"
