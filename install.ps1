# Installeert openlogi-flow: kopieert de scripts naar een vaste plek, zet een
# opstartsnelkoppeling en (optioneel) een Taakplanner-taak voor "bij vergrendelen".
#
# Gebruik:
#   powershell -ExecutionPolicy Bypass -File install.ps1
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
#
# Opmerking: de Taakplanner-taak voor "on workstation lock" is nog niet getest op een
# echte machine. Lukt dat niet, maak de taak dan manueel aan (zie README).
param([switch]$Uninstall)

$RepoDir    = $PSScriptRoot
$InstallDir = Join-Path $env:LOCALAPPDATA "openlogi-flow"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$ShortcutPath = Join-Path $StartupDir "openlogi-flow.lnk"
$TaskName   = "openlogi-flow-lock-watch"

function Write-Step($msg) { Write-Host "==> $msg" }
function Write-Warn($msg) { Write-Warning $msg }

if ($Uninstall) {
    Write-Step "openlogi-flow verwijderen"
    Remove-Item -Path $ShortcutPath -ErrorAction SilentlyContinue
    try { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop }
    catch { Write-Warn "Kon Taakplanner-taak '$TaskName' niet verwijderen (bestond ze wel?): $_" }
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Step "Klaar. Je configuratiebestand (%APPDATA%\logi-switch\config.json) is NIET verwijderd."
    exit 0
}

# --- Vereisten controleren ---------------------------------------------------
if (-not (Get-Command openlogi -ErrorAction SilentlyContinue)) {
    Write-Warn "'openlogi' niet gevonden in het zoekpad. Installeer eerst OpenLogi " +
               "(https://github.com/AprilNEA/OpenLogi) en zorg dat het automatisch start bij inloggen."
}

$policy = Get-ExecutionPolicy -Scope CurrentUser
if ($policy -eq "Restricted" -or $policy -eq "AllSigned") {
    Write-Step "Execution policy voor CurrentUser wordt op RemoteSigned gezet"
    try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force }
    catch { Write-Warn "Kon execution policy niet aanpassen: $_" }
}

# --- Bestanden plaatsen -------------------------------------------------------
Write-Step "Bestanden kopiëren naar $InstallDir"
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
Copy-Item (Join-Path $RepoDir "windows\logi-tray.ps1")   $InstallDir -Force
Copy-Item (Join-Path $RepoDir "windows\logi-switch.ps1") $InstallDir -Force

# --- Opstartsnelkoppeling ------------------------------------------------------
Write-Step "Opstartsnelkoppeling aanmaken: $ShortcutPath"
New-Item -ItemType Directory -Path $StartupDir -Force | Out-Null
$trayScript = Join-Path $InstallDir "logi-tray.ps1"
$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($ShortcutPath)
$shortcut.TargetPath = "powershell.exe"
$shortcut.Arguments  = "-WindowStyle Hidden -File `"$trayScript`""
$shortcut.WorkingDirectory = $InstallDir
$shortcut.Description = "openlogi-flow tray icon"
$shortcut.Save()

# --- Taakplanner-taak: bij vergrendelen naar de thuismachine -----------------
Write-Step "Taakplanner-taak '$TaskName' aanmaken (trigger: on workstation lock)"
try {
    $switchScript = Join-Path $InstallDir "logi-switch.ps1"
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
    Write-Step "Taak aangemaakt."
} catch {
    Write-Warn "Kon de Taakplanner-taak niet automatisch aanmaken: $_"
    Write-Warn "Maak ze manueel aan: trigger 'On workstation lock', actie " +
               "'powershell -WindowStyle Hidden -File `"$InstallDir\logi-switch.ps1`"'."
}

Write-Step "Klaar. Start het icoon nu met: powershell -WindowStyle Hidden -File `"$trayScript`""
Write-Step "Configuratie (optioneel): kopieer config.example.json naar %APPDATA%\logi-switch\config.json"
