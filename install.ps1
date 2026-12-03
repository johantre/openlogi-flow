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
# PowerShell-venster dat als Administrator gestart is (anders: "Access is denied"). Draai
# install.ps1 dus bij voorkeur een keer als Administrator om die taak mee te krijgen; zonder
# elevatie wordt enkel die stap overgeslagen (met een duidelijke melding), de rest werkt
# gewoon als gewone gebruiker.
param([switch]$Uninstall)

$RepoDir    = $PSScriptRoot
$InstallDir = Join-Path $env:LOCALAPPDATA "openlogi-flow"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$ShortcutPath = Join-Path $StartupDir "openlogi-flow.lnk"
$TaskName   = "openlogi-flow-lock-watch"

$script:hadError = $false
function Write-Step($msg) { Write-Host "==> $msg" }
function Write-Warn($msg) { Write-Warning $msg }
function Write-Err($msg)  { Write-Host "FOUT: $msg" -ForegroundColor Red; $script:hadError = $true }

if ($Uninstall) {
    Write-Step "openlogi-flow verwijderen"
    Remove-Item -Path $ShortcutPath -ErrorAction SilentlyContinue
    try { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop }
    catch { Write-Warn "Kon Taakplanner-taak '$TaskName' niet verwijderen (bestond ze wel?): $_" }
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

$policy = Get-ExecutionPolicy -Scope CurrentUser
if ($policy -eq "Restricted" -or $policy -eq "AllSigned") {
    Write-Step "Execution policy voor CurrentUser wordt op RemoteSigned gezet"
    try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force -ErrorAction Stop }
    catch { Write-Err "Kon execution policy niet aanpassen: $_"; exit 1 }
}
# Nooit aannemen dat het gelukt is: opnieuw opvragen en pas dan verder gaan.
$policy = Get-ExecutionPolicy -Scope CurrentUser
if ($policy -eq "Restricted" -or $policy -eq "AllSigned") {
    Write-Err ("Execution policy staat nog op '$policy'. Zonder minstens RemoteSigned kan " +
               "Windows de tray-/switch-scripts niet uitvoeren vanaf de snelkoppeling/taak.")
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
    $shortcut.Arguments  = "-WindowStyle Hidden -File `"$trayScript`""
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
    Start-Process -FilePath "powershell.exe" -ArgumentList "-WindowStyle Hidden -File `"$trayScript`"" -WindowStyle Hidden -ErrorAction Stop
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
# Getest op een echte machine: Register-ScheduledTask met deze SessionStateChangeTrigger
# geeft "Access is denied" in een GEWONE PowerShell, en lukt pas in een PowerShell die als
# Administrator gestart is. Dus eerst checken of we elevated draaien, in plaats van de
# poging gewoon te doen en een verwarrende foutmelding te laten zien.
$currentId = [Security.Principal.WindowsIdentity]::GetCurrent()
$isElevated = (New-Object Security.Principal.WindowsPrincipal $currentId).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isElevated) {
    Write-Host ("FOUT (niet kritiek): de Taakplanner-taak '$TaskName' wordt NIET aangemaakt " +
                "omdat dit PowerShell-venster niet als Administrator draait (vereist voor " +
                "dit triggertype).") -ForegroundColor Yellow
    Write-Host ("Herstart install.ps1 in een PowerShell-venster via 'Als administrator " +
                "uitvoeren' om alleen deze stap alsnog te doen. Het tray-icoon zelf werkt " +
                "prima zonder, je schakelt dan gewoon niet automatisch bij vergrendelen.") `
        -ForegroundColor Yellow
} else {
    Write-Step "Taakplanner-taak '$TaskName' aanmaken (trigger: on workstation lock)"
    try {
        $action  = New-ScheduledTaskAction -Execute "powershell.exe" `
                   -Argument "-WindowStyle Hidden -File `"$switchScript`""
        $triggerClass = Get-CimClass -ClassName MSFT_TaskSessionStateChangeTrigger `
                        -Namespace "Root/Microsoft/Windows/TaskScheduler"
        $trigger = New-CimInstance -CimClass $triggerClass -ClientOnly
        $trigger.StateChange = 7   # TASK_SESSION_LOCK
        $trigger.Enabled = $true
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
            -Settings $settings -Description "Switch Logitech devices to home machine on lock" `
            -Force -ErrorAction Stop | Out-Null
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Write-Step "Taak aangemaakt."
        } else {
            Write-Host ("FOUT (niet kritiek): taak '$TaskName' is niet terug te vinden na het " +
                        "aanmaken.") -ForegroundColor Yellow
            Write-Host ("Maak ze manueel aan: trigger 'On workstation lock', actie " +
                        "'powershell -WindowStyle Hidden -File `"$switchScript`"'.") -ForegroundColor Yellow
        }
    } catch {
        Write-Host "FOUT (niet kritiek): kon de Taakplanner-taak niet automatisch aanmaken: $_" `
            -ForegroundColor Yellow
        Write-Host ("Maak ze manueel aan: trigger 'On workstation lock', actie " +
                    "'powershell -WindowStyle Hidden -File `"$switchScript`"'.") -ForegroundColor Yellow
    }
}

if ($script:hadError) {
    Write-Host ""
    Write-Host "FOUT: installatie ONVOLLEDIG afgerond. Zie de FOUT-regels hierboven." -ForegroundColor Red
    exit 1
}

Write-Step "Klaar. Het tray-icoon draait (kijk eventueel bij de verborgen pictogrammen naast de klok)."
Write-Step "Configuratie (optioneel): kopieer config.example.json naar %APPDATA%\logi-switch\config.json"
