# Tray-icoon voor Windows om muis en toetsenbord naar een andere computer te zetten.
#
# Het menu wordt opgebouwd uit de Easy-Switch-kanalen van het apparaat zelf
# (`openlogi api easy-switch`): de namen komen uit het apparaat. Het kanaal waarop je nu zit
# krijgt geen "Naar X" (switchen naar jezelf heeft geen zin), maar wel een hernoem-item,
# onderaan het menu. Een kanaal hernoemen kan rechtstreeks via dit menu (het potlood-item
# naast elke host): dat schrijft de naam rechtstreeks op het apparaat zelf weg via
# `openlogi api easy-switch --channel --name` (bevestigd op een echte machine dat dit blijvend
# is, ook zichtbaar vanop andere computers die hetzelfde apparaat zien -- de naam zit op het
# apparaat, niet in OpenLogi's eigen configuratie, en OpenLogi's GUI biedt dit zelf niet aan).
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
            if (-not $ch.paired) { continue }
            $name = if ($ch.name) { $ch.name } else { "Kanaal $($ch.channel)" }
            [pscustomobject]@{
                Host      = $ch.channel - 1   # host is nul-gebaseerd
                Name      = $name
                Channel   = $ch.channel       # kanaal is EEN-gebaseerd (zoals op het apparaat)
                DeviceId  = $dev.id
                IsCurrent = ($ch.channel -eq $info.current_channel)
            }
        }
    } catch {
        @()
    }
}

function Show-RenameDialog([string]$CurrentName) {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Kanaal hernoemen"
    $form.Size = New-Object System.Drawing.Size(300, 130)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.TopMost = $true

    $label = New-Object System.Windows.Forms.Label
    $label.Text = "Nieuwe naam (max 24 tekens):"
    $label.AutoSize = $true
    $label.Location = New-Object System.Drawing.Point(10, 15)
    $form.Controls.Add($label)

    $textbox = New-Object System.Windows.Forms.TextBox
    $textbox.Text = $CurrentName
    $textbox.MaxLength = 24
    $textbox.Width = 260
    $textbox.Location = New-Object System.Drawing.Point(10, 40)
    $form.Controls.Add($textbox)

    $okButton = New-Object System.Windows.Forms.Button
    $okButton.Text = "OK"
    $okButton.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $okButton.Location = New-Object System.Drawing.Point(115, 70)
    $form.Controls.Add($okButton)
    $form.AcceptButton = $okButton   # Enter in het tekstveld = OK, geen switch

    $cancelButton = New-Object System.Windows.Forms.Button
    $cancelButton.Text = "Annuleren"
    $cancelButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancelButton.Location = New-Object System.Drawing.Point(195, 70)
    $form.Controls.Add($cancelButton)
    $form.CancelButton = $cancelButton   # Escape = Annuleren

    $form.Add_Shown({ $textbox.Focus(); $textbox.SelectAll() })

    if ($form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $textbox.Text.Trim()
    }
    return $null
}

function Invoke-Rename($Target) {
    $newName = Show-RenameDialog $Target.Name
    if ($newName -and $newName -ne $Target.Name) {
        # Bewust GEEN --save: het apparaat bewaart Easy-Switch-namen zelf (OpenLogi's eigen
        # foutmelding als je --save wel meegeeft: "the device keeps Easy-Switch names itself").
        & openlogi api easy-switch --device $Target.DeviceId --channel $Target.Channel --name $newName | Out-Null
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
    $all = @(Get-Targets)
    $others = @($all | Where-Object { -not $_.IsCurrent })
    $current = $all | Where-Object { $_.IsCurrent } | Select-Object -First 1
    if ($all.Count -eq 0) {
        $none = $sender.Items.Add("Geen verbonden apparaten gevonden")
        $none.Enabled = $false
    }
    foreach ($t in $others) {
        $item = $sender.Items.Add("Naar $($t.Name)")
        $item.Tag = $t.Host
        $item.Add_Click({ param($s, $a) & $switchScript -TargetHost ([int]$s.Tag) })

        $renameItem = $sender.Items.Add("✏ $($t.Name) hernoemen...")
        $renameItem.Tag = $t
        $renameItem.Add_Click({ param($s, $a) Invoke-Rename $s.Tag })
    }
    if ($current) {
        # Enkel hernoemen, geen "Naar X": switchen naar je eigen huidige kanaal heeft geen zin.
        $renameItem = $sender.Items.Add("✏ $($current.Name) hernoemen... (dit toestel)")
        $renameItem.Tag = $current
        $renameItem.Add_Click({ param($s, $a) Invoke-Rename $s.Tag })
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
