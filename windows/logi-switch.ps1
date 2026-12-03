# Zet alle actieve Logitech-apparaten (muis, toetsenbord) over naar een andere computer.
#
# Gebruik:  logi-switch.ps1 [-TargetHost <n>]
#   <n> is het nul-gebaseerde Easy-Switch-kanaal: 0 = kanaal 1, 1 = kanaal 2, 2 = kanaal 3.
#   Zonder -TargetHost wordt "home" uit het configuratiebestand gebruikt, anders 0.
#
# Bedoeld voor het tray-icoon en voor Taakplanner (bij vergrendelen).
# Vereist: openlogi in het zoekpad, met een draaiende OpenLogi-agent.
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
    "$(Get-Date -Format s) fout bij ophalen apparaten: $_" | Add-Content $logPath
}

"$(Get-Date -Format s) naar host $TargetHost : $($names -join ', ')" | Add-Content $logPath
foreach ($d in $names) {
    & openlogi diag host-switch --device $d --host $TargetHost *>> $logPath
}

# Logbestand beperken tot de laatste 200 regels
# Bewust NIET in één pipeline: Get-Content kan de leeshandle nog open hebben wanneer
# Set-Content al wil schrijven naar hetzelfde pad -- gaf op een echte machine effectief
# "The process cannot access the file [...] because it is being used by another process."
$lastLines = @(Get-Content $logPath -Tail 200)
Set-Content -Path $logPath -Value $lastLines
