# Installs openlogi-flow: copies the scripts to a fixed location, sets up a startup
# shortcut, and (optionally) a Task Scheduler task for "on lock".
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File install.ps1
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
#
# 'openlogi' on the PATH and a working execution policy are hard requirements: without
# those, this script stops with an ERROR and nothing is changed. The Task Scheduler task is
# not a hard requirement (the tray icon works without it); if it fails, you get manual steps.
#
# Tested on a real machine: the Task Scheduler task ("on workstation lock") requires a
# PowerShell window started as Administrator (otherwise: "Access is denied"). This script
# itself runs as a regular user (the tray shouldn't need admin rights), and for just that one
# step starts a short, separate elevated subprocess (UAC prompt) via -RegisterTaskOnly. If you
# decline that prompt, only that step is skipped.
param([switch]$Uninstall, [switch]$RegisterTaskOnly, [switch]$UnregisterTaskOnly)

$RepoDir    = $PSScriptRoot
$InstallDir = Join-Path $env:LOCALAPPDATA "openlogi-flow"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$ShortcutPath = Join-Path $StartupDir "openlogi-flow.lnk"
$TaskName   = "openlogi-flow-lock-watch"
$trayScript      = Join-Path $InstallDir "logi-tray.ps1"
$switchScript    = Join-Path $InstallDir "logi-switch.ps1"
$trayHiddenVbs   = Join-Path $InstallDir "run-tray-hidden.vbs"
$switchHiddenVbs = Join-Path $InstallDir "run-switch-hidden.vbs"

$script:hadError = $false
function Write-Step($msg) { Write-Host "==> $msg" }
function Write-Warn($msg) { Write-Warning $msg }
function Write-Err($msg)  { Write-Host "ERROR: $msg" -ForegroundColor Red; $script:hadError = $true }

# Windows 11's "Windows Terminal as default terminal app" setting makes a plain
# `powershell.exe -WindowStyle Hidden` launched from a Startup shortcut or a Scheduled Task
# show an empty terminal window anyway -- that flag only tells PowerShell's own console host
# what it would like, but Windows Terminal (not PowerShell) decides the window and ignores it
# (https://github.com/microsoft/terminal/issues/12464). Routing the launch through
# wscript.exe + WScript.Shell.Run(..., 0, False) asks Windows to create the process already
# hidden, which is decided before Windows Terminal gets involved, so there's no window to show.
function Write-HiddenLauncher($VbsPath, $ScriptPath) {
    $content = @"
CreateObject("WScript.Shell").Run "powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File ""$ScriptPath""", 0, False
"@
    Set-Content -Path $VbsPath -Value $content -Encoding ASCII
}

if ($RegisterTaskOnly) {
    # Only meant to be invoked by ourselves, elevated (see below), to do just this one
    # step with sufficient rights. Nothing else happens here.
    try {
        $action  = New-ScheduledTaskAction -Execute "wscript.exe" `
                   -Argument "`"$switchHiddenVbs`""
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
    # Same reason as -RegisterTaskOnly above: only meant to be invoked by ourselves,
    # elevated, for just this one step.
    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        exit 0
    } catch {
        exit 1
    }
}

if ($Uninstall) {
    Write-Step "Removing openlogi-flow"
    $running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
    }
    if ($running) {
        Write-Step "Stopping tray icon (PID $($running.ProcessId -join ', '))"
        $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item -Path $ShortcutPath -ErrorAction SilentlyContinue
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        try {
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        } catch {
            Write-Step "Removing the scheduled task requires elevation (will prompt for permission if needed)"
            try {
                $proc = Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -UnregisterTaskOnly" -Verb RunAs -Wait -PassThru -ErrorAction Stop
                if ($proc.ExitCode -ne 0 -or (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
                    Write-Warn "Could not remove scheduled task '$TaskName'. Remove it manually via Task Scheduler."
                }
            } catch {
                Write-Warn "The UAC prompt to remove the scheduled task was declined or failed: $_. Remove it manually via Task Scheduler."
            }
        }
    }
    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Step "Done. Your config file (%APPDATA%\logi-switch\config.json) was NOT removed."
    exit 0
}

# --- Check requirements: hard blockers, we don't continue if these fail -----------
if (-not (Get-Command openlogi -ErrorAction SilentlyContinue)) {
    Write-Err ("'openlogi' not found on the PATH. Install OpenLogi first " +
               "(https://github.com/AprilNEA/OpenLogi) and make sure it starts automatically at login.")
    exit 1
}

# We check the policy that will apply to LATER processes (the Task Scheduler task, a new
# PowerShell window) -- NOT Get-ExecutionPolicy without -Scope, since that just returns
# "Bypass" if this script itself is started with -ExecutionPolicy Bypass (exactly the
# recommended way, see README) and so hides the real problem. So we simulate Windows' own
# priority MachinePolicy > UserPolicy > CurrentUser > LocalMachine ourselves (Process
# deliberately skipped), with "Restricted" as the result when everything is "Undefined" --
# that's the real default on a Windows CLIENT edition (Home/Pro/Enterprise, not Server).
# Found on a real machine: install.ps1 itself ran fine under -Bypass, but the Task
# Scheduler task later failed silently because the CurrentUser policy was never actually changed.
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
    Write-Step "Execution policy for new processes is '$effectivePolicy' -> setting CurrentUser to RemoteSigned"
    # No try/catch with -ErrorAction Stop: if this script itself was started with
    # -ExecutionPolicy Bypass (the recommended way), Set-ExecutionPolicy warns that the
    # CURRENT session stays on Bypass (Process scope wins within that session) -- harmless,
    # the CurrentUser value is genuinely written for later processes. Instead of guessing
    # whether such a warning is harmless, we rely on the re-check below.
    Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force -ErrorAction SilentlyContinue
}
$effectivePolicy = Get-FutureEffectivePolicy
if ($effectivePolicy -eq "Restricted" -or $effectivePolicy -eq "AllSigned") {
    Write-Err ("Execution policy for new processes is still '$effectivePolicy'. Without at " +
               "least RemoteSigned, Windows can't run the tray/switch scripts from the " +
               "shortcut/task. If 'Get-ExecutionPolicy -List' shows a Restricted/AllSigned " +
               "MachinePolicy or UserPolicy, this is enforced via Group Policy and only an " +
               "administrator can fix it.")
    exit 1
}

# --- Place files -------------------------------------------------------
Write-Step "Copying files to $InstallDir"
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
Copy-Item (Join-Path $RepoDir "windows\logi-tray.ps1")   $InstallDir -Force
Copy-Item (Join-Path $RepoDir "windows\logi-switch.ps1") $InstallDir -Force
if (-not (Test-Path $trayScript) -or -not (Test-Path $switchScript)) {
    Write-Err "Copying the scripts to $InstallDir failed."
    exit 1
}
Write-HiddenLauncher $trayHiddenVbs $trayScript
Write-HiddenLauncher $switchHiddenVbs $switchScript
if (-not (Test-Path $trayHiddenVbs) -or -not (Test-Path $switchHiddenVbs)) {
    Write-Err "Writing the hidden-launcher scripts to $InstallDir failed."
    exit 1
}

# --- Clean up an older installation (if it doesn't point at this one) --------------
# We recognize an old shortcut/process by "logi-tray.ps1" or "logi-switch.ps1" in its
# target/command line, but exclude anything that already points at $InstallDir (our own,
# new installation) -- so we only ever replace a GENUINELY older install, never ourselves.
Write-Step "Checking for an older installation"
$wshCleanup = New-Object -ComObject WScript.Shell
Get-ChildItem $StartupDir -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {
    $sc = $wshCleanup.CreateShortcut($_.FullName)
    $target = "$($sc.TargetPath) $($sc.Arguments)"
    if (($target -match "logi-tray\.ps1" -or $target -match "logi-switch\.ps1") `
            -and ($target -notlike "*$InstallDir*")) {
        # Moved out of the Startup folder entirely, not just renamed in place: Windows tries
        # to open every file left in Startup at login, and a file with no recognized
        # extension (like the old ".disabled-by-..." suffix) triggers an
        # "Select an app to open this file" picker instead of being quietly ignored.
        $disabledPath = Join-Path $InstallDir "$($_.Name).disabled-by-openlogi-flow-install"
        Write-Step "Found an old startup shortcut: $($_.FullName) -> moved to $disabledPath"
        Move-Item $_.FullName $disabledPath -Force -ErrorAction SilentlyContinue
    }
}
Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match "^(powershell|pwsh)(\.exe)?$" -and
    ($_.CommandLine -match "logi-tray\.ps1" -or $_.CommandLine -match "logi-switch\.ps1") -and
    ($_.CommandLine -notlike "*$InstallDir*")
} | ForEach-Object {
    Write-Step "Stopping old process: PID $($_.ProcessId) ($($_.CommandLine))"
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}

# --- Startup shortcut ------------------------------------------------------
Write-Step "Creating startup shortcut: $ShortcutPath"
New-Item -ItemType Directory -Path $StartupDir -Force | Out-Null
try {
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = "wscript.exe"
    $shortcut.Arguments  = "`"$trayHiddenVbs`""
    $shortcut.WorkingDirectory = $InstallDir
    $shortcut.Description = "openlogi-flow tray icon"
    $shortcut.Save()
} catch {
    Write-Err "Could not create the startup shortcut: $_"
}
if (-not (Test-Path $ShortcutPath)) {
    Write-Err "Startup shortcut $ShortcutPath doesn't exist after creating it."
}

# --- (Re)start the tray icon ---------------------------------------------
# Always stop-then-start, even if one is already running: just like `systemctl --user
# restart` on Linux. An already-running process has the OLD script contents in memory,
# even though the new files are already on disk after copying above.
$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
}
if ($running) {
    Write-Step "Restarting tray icon (was already active: PID $($running.ProcessId -join ', '))"
    $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
} else {
    Write-Step "Starting tray icon"
}
try {
    Start-Process -FilePath "wscript.exe" -ArgumentList "`"$trayHiddenVbs`"" -WindowStyle Hidden -ErrorAction Stop
} catch {
    Write-Err "Could not start the tray icon: $_"
}
Start-Sleep -Seconds 2
$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.CommandLine -match "logi-tray\.ps1" -and $_.CommandLine -like "*$InstallDir*"
}
if (-not $running) {
    Write-Err "Tray icon is not running after starting it. See the log: %USERPROFILE%\logi-switch.log"
}

# --- Scheduled task: switch to the home machine on lock -----------------
# Not a hard requirement: the tray icon works fine without this task, it just won't switch
# automatically on lock. So no Write-Err/$hadError here, just a clearly visible message and
# the manual steps as a fallback.
#
# Tested on a real machine: Register-ScheduledTask with this SessionStateChangeTrigger gives
# "Access is denied" in a REGULAR PowerShell, and only succeeds in a PowerShell started as
# Administrator. Instead of running this whole script (and so the tray icon too) as
# Administrator, we start a short, separate elevated subprocess for just this one step
# (itself, with -RegisterTaskOnly) -- that prompts for permission (UAC) but leaves the
# tray itself running as a regular user.
Write-Step "Creating scheduled task '$TaskName' (trigger: on workstation lock, will prompt for permission if needed)"
try {
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -RegisterTaskOnly" -Verb RunAs -Wait -PassThru -ErrorAction Stop
    if ($proc.ExitCode -eq 0 -and (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
        Write-Step "Task created."
    } else {
        Write-Host "ERROR (not critical): could not create the scheduled task (exit code $($proc.ExitCode))." -ForegroundColor Yellow
        Write-Host "Create it manually: trigger 'On workstation lock', action 'wscript.exe `"$switchHiddenVbs`"'." -ForegroundColor Yellow
    }
} catch {
    Write-Host "ERROR (not critical): the UAC prompt for the scheduled task was declined or failed: $_" -ForegroundColor Yellow
    Write-Host "Create it manually: trigger 'On workstation lock', action 'wscript.exe `"$switchHiddenVbs`"'." -ForegroundColor Yellow
}

if ($script:hadError) {
    Write-Host ""
    Write-Host "ERROR: installation INCOMPLETE. See the ERROR lines above." -ForegroundColor Red
    exit 1
}

Write-Step "Done. The tray icon is running (check the hidden icons next to the clock if you don't see it)."
Write-Step "Configuration (optional): copy config.example.json to %APPDATA%\logi-switch\config.json"
