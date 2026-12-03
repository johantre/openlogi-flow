# Switch all active Logitech devices (mouse, keyboard) to another computer.
#
# Usage:  logi-switch.ps1 [-TargetHost <n>]
#   <n> is the zero-based Easy-Switch channel: 0 = channel 1, 1 = channel 2, 2 = channel 3.
#   Without -TargetHost, "home" from the config file is used, otherwise 0.
#
# Meant for the tray icon and for Task Scheduler (on lock).
# Requires: openlogi on the PATH, with a running OpenLogi agent.
param([Nullable[int]]$TargetHost = $null)

$configPath = if ($env:LOGI_SWITCH_CONFIG) { $env:LOGI_SWITCH_CONFIG }
              else { Join-Path $env:APPDATA "logi-switch\config.json" }
$logPath = Join-Path $HOME "logi-switch.log"

if ($null -eq $TargetHost) {
    $TargetHost = 0
    if (Test-Path $configPath) {
        $config = Get-Content $configPath -Raw | ConvertFrom-Json
        if ($null -ne $config.home) { $TargetHost = [int]$config.home }
    }
}

$names = @()
try {
    $json = & openlogi api devices | ConvertFrom-Json
    $names = $json.data.devices |
        Where-Object { $_.online -and $_.capabilities.easy_switch } |
        Select-Object -ExpandProperty name -Unique
} catch {
    "$(Get-Date -Format s) error fetching devices: $_" | Add-Content $logPath
}

"$(Get-Date -Format s) to host $TargetHost : $($names -join ', ')" | Add-Content $logPath
foreach ($d in $names) {
    & openlogi diag host-switch --device $d --host $TargetHost *>> $logPath
}

# Trim the log file to the last 200 lines
# Deliberately NOT in one pipeline: Get-Content may still hold the read handle when
# Set-Content tries to write to the same path -- on a real machine this actually gave
# "The process cannot access the file [...] because it is being used by another process."
$lastLines = @(Get-Content $logPath -Tail 200)
Set-Content -Path $logPath -Value $lastLines
