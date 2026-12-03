# Tray-icoon voor Windows om muis en toetsenbord naar een andere computer te zetten.
#
# Het menu wordt opgebouwd uit de Easy-Switch-kanalen van het apparaat zelf
# (`openlogi api easy-switch`): de namen komen uit het apparaat, het kanaal waarop je nu zit
# wordt weggelaten. Wil je een andere naam, hernoem het kanaal dan in OpenLogi.
#
# Vereist: openlogi in het zoekpad, met een draaiende OpenLogi-agent.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$switchScript = Join-Path $PSScriptRoot "logi-switch.ps1"

function Get-Targets {
    try {
        $dev = (& openlogi api devices | ConvertFrom-Json).data.devices |
            Where-Object { $_.online -and $_.capabilities.easy_switch } |
            Sort-Object { $_.kind -ne "mouse" } |      # muis eerst
            Select-Object -First 1
        if (-not $dev) { return @() }
        $info = (& openlogi api easy-switch --device $dev.id | ConvertFrom-Json).data
        foreach ($ch in $info.channels) {
            if (-not $ch.paired -or $ch.channel -eq $info.current_channel) { continue }
            $name = if ($ch.name) { $ch.name } else { "Kanaal $($ch.channel)" }
            [pscustomobject]@{ Host = $ch.channel - 1; Name = $name }   # host is nul-gebaseerd
        }
    } catch {
        @()
    }
}

function New-GlyphIcon([string]$text) {
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $font = New-Object System.Drawing.Font("Segoe UI Symbol", 18)
    $g.DrawString($text, $font, [System.Drawing.Brushes]::White, -1, 3)
    $g.Dispose()
    [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

$icon = New-Object System.Windows.Forms.NotifyIcon
$icon.Icon = New-GlyphIcon ([string][char]0x2328)   # toetsenbordteken
$icon.Text = "Logi switch"
$icon.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip

# Het menu wordt bij elk openen opnieuw opgebouwd, zodat het altijd klopt.
$menu.Add_Opening({
    param($sender, $e)
    $sender.Items.Clear()
    $targets = @(Get-Targets)
    if ($targets.Count -eq 0) {
        $none = $sender.Items.Add("Geen verbonden apparaten gevonden")
        $none.Enabled = $false
    }
    foreach ($t in $targets) {
        $item = $sender.Items.Add("Naar $($t.Name)")
        $item.Tag = $t.Host
        $item.Add_Click({ param($s, $a) & $switchScript -TargetHost ([int]$s.Tag) })
    }
    $quit = $sender.Items.Add("Afsluiten")
    $quit.Add_Click({ $icon.Visible = $false; [System.Windows.Forms.Application]::Exit() })
})
$icon.ContextMenuStrip = $menu

# Linkerklik opent ook het menu (Windows doet dat standaard alleen bij rechtsklik)
$icon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $flags = [System.Reflection.BindingFlags]"NonPublic,Instance"
        [System.Windows.Forms.NotifyIcon].GetMethod("ShowContextMenu", $flags).Invoke($s, $null)
    }
})

[System.Windows.Forms.Application]::Run()
