# Tray icon for Windows to move the mouse and keyboard to another computer.
#
# The menu is built from the device's own Easy-Switch channels
# (`openlogi api easy-switch`): the names come straight from the device. The channel you're
# currently on doesn't get a "Switch to X" (switching to yourself is pointless), but it does
# get a rename item, at the bottom of the menu. You can rename a channel right from this menu
# (the pencil item next to each host): it writes the name straight onto the device itself via
# `openlogi api easy-switch --channel --name` (confirmed on a real machine that this is
# permanent, and visible from every computer that sees the same device -- the name lives on
# the device, not in OpenLogi's own configuration, and OpenLogi's own GUI doesn't offer this).
#
# Requires: openlogi on the PATH, with a running OpenLogi agent.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$switchScript = Join-Path $PSScriptRoot "logi-switch.ps1"

function Get-Targets {
    try {
        $dev = (& openlogi api devices | ConvertFrom-Json).data.devices |
            Where-Object { $_.online -and $_.capabilities.easy_switch } |
            Sort-Object { $_.kind -ne "mouse" } |      # mouse first
            Select-Object -First 1
        if (-not $dev) { return @() }
        $info = (& openlogi api easy-switch --device $dev.id | ConvertFrom-Json).data
        foreach ($ch in $info.channels) {
            if (-not $ch.paired) { continue }
            $name = if ($ch.name) { $ch.name } else { "Channel $($ch.channel)" }
            [pscustomobject]@{
                Host      = $ch.channel - 1   # host is zero-based
                Name      = $name
                Channel   = $ch.channel       # channel is ONE-based (as on the device itself)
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
    $form.Text = "Rename channel"
    $form.Size = New-Object System.Drawing.Size(300, 130)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.TopMost = $true

    $label = New-Object System.Windows.Forms.Label
    $label.Text = "New name (max 24 characters):"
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
    $form.AcceptButton = $okButton   # Enter in the text field = OK, not a switch

    $cancelButton = New-Object System.Windows.Forms.Button
    $cancelButton.Text = "Cancel"
    $cancelButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $cancelButton.Location = New-Object System.Drawing.Point(195, 70)
    $form.Controls.Add($cancelButton)
    $form.CancelButton = $cancelButton   # Escape = Cancel

    $form.Add_Shown({ $textbox.Focus(); $textbox.SelectAll() })

    if ($form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $textbox.Text.Trim()
    }
    return $null
}

function Invoke-Rename($Target) {
    $newName = Show-RenameDialog $Target.Name
    if ($newName -and $newName -ne $Target.Name) {
        # Deliberately NO --save: the device keeps Easy-Switch names itself (OpenLogi's own
        # error message if you do pass --save: "the device keeps Easy-Switch names itself").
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
$icon.Icon = New-GlyphIcon ([string][char]0x2328)   # keyboard glyph
$icon.Text = "Logi switch"
$icon.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip

# The menu is rebuilt every time it opens, so it's always up to date.
$menu.Add_Opening({
    param($sender, $e)
    $sender.Items.Clear()
    $all = @(Get-Targets)
    $others = @($all | Where-Object { -not $_.IsCurrent })
    $current = $all | Where-Object { $_.IsCurrent } | Select-Object -First 1
    if ($all.Count -eq 0) {
        $none = $sender.Items.Add("No connected devices found")
        $none.Enabled = $false
    }
    foreach ($t in $others) {
        $item = $sender.Items.Add("Switch to $($t.Name)")
        $item.Tag = $t.Host
        $item.Add_Click({ param($s, $a) & $switchScript -TargetHost ([int]$s.Tag) })

        $renameItem = $sender.Items.Add("✏ Rename $($t.Name)...")
        $renameItem.Tag = $t
        $renameItem.Add_Click({ param($s, $a) Invoke-Rename $s.Tag })
    }
    if ($current) {
        # Rename only, no "Switch to X": switching to your own current channel is pointless.
        $renameItem = $sender.Items.Add("✏ Rename $($current.Name)... (this device)")
        $renameItem.Tag = $current
        $renameItem.Add_Click({ param($s, $a) Invoke-Rename $s.Tag })
    }
    $quit = $sender.Items.Add("Quit")
    $quit.Add_Click({ $icon.Visible = $false; [System.Windows.Forms.Application]::Exit() })
})
$icon.ContextMenuStrip = $menu

# Left-click also opens the menu (Windows only does that on right-click by default)
$icon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $flags = [System.Reflection.BindingFlags]"NonPublic,Instance"
        [System.Windows.Forms.NotifyIcon].GetMethod("ShowContextMenu", $flags).Invoke($s, $null)
    }
})

[System.Windows.Forms.Application]::Run()
